import Foundation

/// Google Drive as a game source, as on the PC: sign in once, browse My Drive or Shared with me, scan the chosen
/// folders for games, and download the ones picked into a temporary folder, from which Add games imports them like
/// any picked file. Read-only access, kept in Keychain on this device. Separate from Cloud Sync's own Google Drive
/// connection, which only reaches the files the app made.
enum GoogleDriveGames {
    /// Where the sign-in is kept in Keychain.
    private static let credential = UUID(uuidString: "6B7E0D52-5A43-4C1B-9D0E-6A8E4D5F2C11")!
    private static let scope = "https://www.googleapis.com/auth/drive.readonly"
    private static let api = "https://www.googleapis.com/drive/v3/"

    static var configured: Bool { SyncService.google.configured }
    static var connected: Bool { (try? SyncCredentials.read(credential)) != nil }

    @MainActor private static var access: (token: String, until: Date)?

    @MainActor static func connect() async throws {
        _ = try await CloudSignIn().connect(.google, scope: scope, id: credential)
        access = nil
    }

    @MainActor static func disconnect() {
        SyncCredentials.forget(credential)
        access = nil
    }

    @MainActor private static func token() async throws -> String {
        if let access, access.until > Date() { return access.token }
        let refresh = try SyncCredentials.read(credential)
        let answer = try await CloudToken.request(.google, fields: ["grant_type": "refresh_token", "refresh_token": refresh])
        access = (answer.access_token, Date().addingTimeInterval(TimeInterval((answer.expires_in ?? 3600) - 60)))
        return answer.access_token
    }

    // MARK: Browsing

    struct Item: Identifiable, Hashable {
        let id: String
        let name: String
        let isFolder: Bool
        let size: Int64
        var ext: String { (name as NSString).pathExtension.lowercased() }
    }

    static let myDrive = "root"
    static let sharedWithMe = "shared"

    /// Whether Kestrel Lab plays files with this name; .bin only counts through its .cue.
    static func isGame(_ name: String) -> Bool {
        let ext = (name as NSString).pathExtension.lowercased()
        guard !ext.isEmpty, ext != "bin", ext != "m3u" else { return false }
        return !RomIdentifier.systems(opening: ext).isEmpty || ArchiveExtractor.nestedExtensions.contains(ext)
    }

    @MainActor static func list(_ folder: String) async throws -> [Item] {
        let query = folder == sharedWithMe ? "sharedWithMe and trashed = false" : "'\(folder.replacingOccurrences(of: "'", with: "\\'"))' in parents and trashed = false"
        var items: [Item] = []
        var page: String?
        repeat {
            var url = URLComponents(string: api + "files")!
            url.queryItems = [
                URLQueryItem(name: "pageSize", value: "1000"), URLQueryItem(name: "supportsAllDrives", value: "true"),
                URLQueryItem(name: "includeItemsFromAllDrives", value: "true"), URLQueryItem(name: "q", value: query),
                URLQueryItem(name: "fields", value: "nextPageToken,files(id,name,mimeType,size,shortcutDetails)"),
            ] + (page.map { [URLQueryItem(name: "pageToken", value: $0)] } ?? [])
            let json = try await get(url.url!)
            for file in json["files"] as? [[String: Any]] ?? [] {
                var id = file["id"] as? String ?? ""
                var mime = file["mimeType"] as? String ?? ""
                if mime == "application/vnd.google-apps.shortcut", let target = file["shortcutDetails"] as? [String: Any] {
                    id = target["targetId"] as? String ?? id
                    mime = target["targetMimeType"] as? String ?? mime
                }
                let folder = mime == "application/vnd.google-apps.folder"
                if !folder && mime.hasPrefix("application/vnd.google-apps.") { continue }
                items.append(Item(id: id, name: file["name"] as? String ?? "", isFolder: folder, size: Int64(file["size"] as? String ?? "") ?? 0))
            }
            page = json["nextPageToken"] as? String
        } while page != nil
        return items.sorted { $0.isFolder != $1.isFolder ? $0.isFolder : $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// A game found by a scan, with the files it needs beside it (a .cue's tracks).
    struct Found: Identifiable, Hashable {
        let file: Item
        let companions: [Item]
        let folder: String
        var id: String { file.id }
        var size: Int64 { file.size + companions.reduce(0) { $0 + $1.size } }
    }

    /// The games in the chosen folders and files, through every subfolder.
    @MainActor static func scan(_ chosen: [Item], progress: (String) -> Void) async throws -> [Found] {
        var found: [Found] = []
        var seen = Set<String>()
        var queue = chosen.map { ($0, $0.name) }
        var folders = 0
        while !queue.isEmpty {
            try Task.checkCancellation()
            let (item, place) = queue.removeFirst()
            guard seen.insert(item.id).inserted else { continue }
            if !item.isFolder {
                if isGame(item.name) { found.append(Found(file: item, companions: [], folder: place)) }
                continue
            }
            folders += 1
            progress(String(format: "Looking in %@… (%d folders, %d games so far)".localized, item.name, folders, found.count))
            let inside = try await list(item.id)
            for child in inside {
                if child.isFolder { queue.append((child, child.name)); continue }
                if child.ext == "cue" {
                    let stem = (child.name as NSString).deletingPathExtension.lowercased()
                    let tracks = inside.filter { !$0.isFolder && $0.ext == "bin" && $0.name.lowercased().hasPrefix(stem) }
                    if seen.insert(child.id).inserted { found.append(Found(file: child, companions: tracks, folder: item.name)) }
                } else if isGame(child.name), seen.insert(child.id).inserted {
                    found.append(Found(file: child, companions: [], folder: item.name))
                }
            }
        }
        return found.sorted { $0.file.name.localizedStandardCompare($1.file.name) == .orderedAscending }
    }

    // MARK: Downloading

    /// Downloads a game and its companions into the temporary folder and returns the main file.
    @MainActor static func download(_ game: Found) async throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Google Drive", isDirectory: true)
            .appendingPathComponent(game.file.id, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for file in [game.file] + game.companions {
            let target = folder.appendingPathComponent(file.name.replacingOccurrences(of: "/", with: "_"))
            if let size = try? target.resourceValues(forKeys: [.fileSizeKey]).fileSize, Int64(size) == file.size { continue }
            var request = URLRequest(url: URL(string: api + "files/\(file.id)?alt=media&supportsAllDrives=true&acknowledgeAbuse=true")!)
            request.setValue("Bearer " + (try await token()), forHTTPHeaderField: "Authorization")
            let (temporary, response) = try await URLSession.shared.download(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                throw SyncProblem(String(format: "Google Drive didn't send %@.".localized, file.name))
            }
            try? FileManager.default.removeItem(at: target)
            try FileManager.default.moveItem(at: temporary, to: target)
        }
        return folder.appendingPathComponent(game.file.name.replacingOccurrences(of: "/", with: "_"))
    }

    @MainActor private static func get(_ url: URL) async throws -> [String: Any] {
        for attempt in 0..<4 {
            var request = URLRequest(url: url)
            request.setValue("Bearer " + (try await token()), forHTTPHeaderField: "Authorization")
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 401 && attempt == 0 { access = nil; continue }
            if (status == 429 || status >= 500) && attempt < 3 { try await Task.sleep(for: .seconds(1 << attempt)); continue }
            guard (200..<300).contains(status), let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw SyncProblem(String(format: "Google Drive answered %d.".localized, status))
            }
            return json
        }
        throw SyncProblem("Google Drive didn't answer.".localized)
    }
}
