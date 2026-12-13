import Foundation
import os

/// In Google Drive the sync folder is an ordinary one, "Kestrel Lab Sync" in My Drive, with the folders of SyncLayout.
/// The app only sees the files it made. Drive's hidden appDataFolder (connections from before that) and a Dropbox App
/// Folder both expose a flat collection.
/// ROMs travel from disk or in bounded chunks, including disc images larger than 4 GB.
final class AccountSyncStorage: SyncStorage {
    private let connection: SyncConnection
    private let session: URLSession
    private let refreshToken: (UUID) throws -> String
    private let access = Access()
    private var google: Bool { connection.service == .google }
    private var visible: Bool { google && connection.visible == true }
    private let folders = Folders()
    private static let folderType = "application/vnd.google-apps.folder"
    private let drive = "https://www.googleapis.com/drive/v3/files"
    private let rpc = "https://api.dropboxapi.com/2/files/"
    private let content = "https://content.dropboxapi.com/2/files/"

    init(_ connection: SyncConnection, session: URLSession = .shared, refreshToken: @escaping (UUID) throws -> String = SyncCredentials.read) {
        self.connection = connection
        self.session = session
        self.refreshToken = refreshToken
        // A session of its own for each upload under way: one session would send them all through one connection, which
        // Google gives no more speed than a single upload.
        let sessions = connection.service == .google ? (0..<Self.lanes).map { _ in URLSession(configuration: .ephemeral) } : []
        all = sessions
        idle = OSAllocatedUnfairLock(uncheckedState: sessions)
    }

    deinit { all.forEach { $0.finishTasksAndInvalidate() } }

    private static let lanes = 3
    private let all: [URLSession]
    private let idle: OSAllocatedUnfairLock<[URLSession]>

    /// Dropbox's uploads stay one at a time: it refuses writes that overlap.
    var atOnce: Int { google ? Self.lanes : 1 }

    /// The access token, asked for once however many uploads need it at the same moment.
    private actor Access {
        private var saved: (token: String, expires: Date)?
        private var running: Task<CloudToken, Error>?

        func token(_ fetch: @escaping @Sendable () async throws -> CloudToken) async throws -> String {
            if let saved, saved.expires > Date() { return saved.token }
            if let running { return try await running.value.access_token }
            let task = Task { try await fetch() }
            running = task
            defer { running = nil }
            let token = try await task.value
            saved = (token.access_token, Date().addingTimeInterval(TimeInterval((token.expires_in ?? 3600) - 60)))
            return token.access_token
        }

        func forget() { saved = nil }
    }

    /// The Drive folders of the visible sync folder, by path ("" is the sync folder itself). Each is made once, however
    /// many uploads need it at the same moment.
    private actor Folders {
        private var known: [String: String] = [:]
        private var running: [String: Task<String, Error>] = [:]

        func found(_ folders: [String: String]) { known.merge(folders) { $1 } }

        func id(_ path: String, make: @escaping @Sendable () async throws -> String) async throws -> String {
            if let id = known[path] { return id }
            if let task = running[path] { return try await task.value }
            let task = Task { try await make() }
            running[path] = task
            defer { running[path] = nil }
            let id = try await task.value
            known[path] = id
            return id
        }
    }

    private func folder(_ path: String) async throws -> String {
        try await folders.id(path) {
            if path.isEmpty { return try await self.makeFolder("Kestrel Lab Sync", in: nil) }
            let (parent, name) = Self.split(path)
            return try await self.makeFolder(name, in: try await self.folder(parent))
        }
    }

    private static func split(_ path: String) -> (folder: String, name: String) {
        guard let slash = path.lastIndex(of: "/") else { return ("", path) }
        return (String(path[..<slash]), String(path[path.index(after: slash)...]))
    }

    /// `parent` nil: the sync folder, in My Drive, marked so it is found again after being renamed or moved.
    private func makeFolder(_ name: String, in parent: String?) async throws -> String {
        try await patiently(name, repeatable: true) {
            var request = try await authorized(URL(string: drive + "?fields=id,name")!, method: "POST")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            var metadata: [String: Any] = ["name": name, "mimeType": Self.folderType]
            if let parent { metadata["parents"] = [parent] } else { metadata["appProperties"] = ["kestrel": "sync"] }
            request.httpBody = try JSONSerialization.data(withJSONObject: metadata)
            let (data, response) = try await session.data(for: request)
            _ = try await driveChecked(data, response)
            return try JSONDecoder().decode(DriveFile.self, from: data).id
        }
    }

    /// Works out every file's path from its folders. Only what is inside the sync folder counts.
    private func place(_ files: [DriveFile]) async -> [CloudObject] {
        let isFolder = { (file: DriveFile) in file.mimeType == Self.folderType }
        let roots = files.filter { isFolder($0) && $0.appProperties?["kestrel"] == "sync" }.map(\.id).sorted()
        var paths = Dictionary(uniqueKeysWithValues: roots.map { ($0, "") })
        var waiting = files.filter { isFolder($0) && paths[$0.id] == nil }
        while !waiting.isEmpty {
            let before = waiting.count
            waiting.removeAll { file in
                guard let parent = file.parents?.first, let above = paths[parent] else { return false }
                paths[file.id] = above.isEmpty ? file.name : above + "/" + file.name
                return true
            }
            if waiting.count == before { break }
        }
        var ids: [String: String] = [:]
        for (id, path) in paths.sorted(by: { $0.key < $1.key }) where ids[path] == nil { ids[path] = id }
        await folders.found(ids)
        return files.compactMap { file in
            guard !isFolder(file), let parent = file.parents?.first, let above = paths[parent] else { return nil }
            return object(file, name: above.isEmpty ? file.name : above + "/" + file.name)
        }
    }

    private func authorized(_ url: URL, method: String = "GET") async throws -> URLRequest {
        let connection = self.connection, session = self.session, refreshToken = self.refreshToken
        let token = try await access.token {
            try await CloudToken.request(connection.service, fields: [
                "grant_type": "refresh_token", "refresh_token": try refreshToken(connection.id)
            ], session: session)
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        return request
    }

    private func checked(_ response: URLResponse, allowing: Set<Int> = []) async throws -> HTTPURLResponse {
        guard let http = response as? HTTPURLResponse else { throw SyncProblem("The cloud service returned an unreadable response.") }
        guard (200..<300).contains(http.statusCode) || allowing.contains(http.statusCode) else {
            if http.statusCode == 401 { await access.forget() }
            throw SyncProblem(String(format: "%@ returned HTTP %lld. Check the account and available storage, then sync again.".localized, connection.service.title, http.statusCode))
        }
        return http
    }

    private func dropboxJSON(_ endpoint: String, _ body: [String: Any]) async throws -> Data {
        var request = try await authorized(URL(string: rpc + endpoint)!, method: "POST")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await session.data(for: request)
        _ = try await checked(response)
        return data
    }

    private struct DriveFile: Decodable { var id: String; var name: String; var version: String?; var size: String?
        var mimeType: String?; var parents: [String]?; var appProperties: [String: String]? }
    private struct DropboxFile: Decodable { var name: String; var rev: String? }
    // Both collections are flat: a sync path's "/" is stored as "∕" (U+2215) and read back as "/" (SyncLayout).
    private static func stored(_ name: String) -> String { name.replacingOccurrences(of: "/", with: "\u{2215}") }
    private static func path(_ stored: String) -> String { stored.replacingOccurrences(of: "\u{2215}", with: "/") }
    private func object(_ file: DriveFile, name: String) -> CloudObject {
        CloudObject(name: name, id: file.id, revision: file.version, size: file.size.flatMap(Int64.init))
    }
    private func object(_ file: DropboxFile) -> CloudObject { CloudObject(name: Self.path(file.name), id: "/" + file.name, revision: file.rev) }

    func list() async throws -> [CloudObject] {
        var result: [CloudObject] = []
        var files: [DriveFile] = []
        var cursor: String?
        repeat {
            try Task.checkCancellation()
            if google {
                struct Page: Decodable { var files: [DriveFile]; var nextPageToken: String? }
                var url = URLComponents(string: drive)!
                let placed = visible ? ",mimeType,parents,appProperties" : ""
                var fields = ["spaces": visible ? "drive" : "appDataFolder", "q": "trashed = false", "pageSize": "1000",
                              "fields": "nextPageToken,files(id,name,version,size\(placed))"]
                fields["pageToken"] = cursor
                url.queryItems = fields.map(URLQueryItem.init)
                let (data, response) = try await session.data(for: authorized(url.url!))
                _ = try await checked(response)
                let page = try JSONDecoder().decode(Page.self, from: data)
                files.append(contentsOf: page.files)
                cursor = page.nextPageToken
            } else {
                struct Page: Decodable { var entries: [DropboxFile]; var has_more: Bool; var cursor: String }
                let data = try await dropboxJSON(cursor == nil ? "list_folder" : "list_folder/continue",
                                                 cursor.map { ["cursor": $0] } ?? ["path": ""])
                let page = try JSONDecoder().decode(Page.self, from: data)
                result.append(contentsOf: page.entries.filter { $0.rev != nil }.map(object))
                cursor = page.has_more ? page.cursor : nil
            }
        } while cursor != nil
        if visible { return await place(files) }
        return result + files.map { object($0, name: Self.path($0.name)) }
    }

    private func dropboxRequest(_ endpoint: String, _ args: [String: Any]) async throws -> URLRequest {
        var request = try await authorized(URL(string: content + endpoint)!, method: "POST")
        let data = try JSONSerialization.data(withJSONObject: args)
        request.setValue(String(decoding: data, as: UTF8.self), forHTTPHeaderField: "Dropbox-API-Arg")
        return request
    }

    func download(_ object: CloudObject, to destination: URL) async throws {
        let request: URLRequest
        if google {
            var url = URLComponents(url: URL(string: drive)!.appendingPathComponent(object.id), resolvingAgainstBaseURL: false)!
            url.queryItems = [URLQueryItem(name: "alt", value: "media")]
            request = try await authorized(url.url!)
        } else {
            request = try await dropboxRequest("download", ["path": object.id])
        }
        let (temp, response) = try await session.download(for: request)
        _ = try await checked(response)
        try FileManager.default.moveItem(at: temp, to: destination)
    }

    // MARK: Google Drive uploads

    /// An answer worth another try. `refused`: nothing was done, so it can always be sent again.
    private struct Busy: Error {
        let refused: Bool
        let after: Double?
        let problem: SyncProblem
    }

    private func driveChecked(_ data: Data, _ response: URLResponse) async throws -> HTTPURLResponse {
        guard let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) else { return try await checked(response) }
        struct Answer: Decodable {
            struct Failure: Decodable {
                struct Detail: Decodable { var reason: String? }
                var errors: [Detail]?
            }
            var error: Failure
        }
        let reasons = Set((try? JSONDecoder().decode(Answer.self, from: data))?.error.errors?.compactMap(\.reason) ?? [])
        if reasons.contains("storageQuotaExceeded") {
            throw SyncProblem("Your Google Drive is full. Free up space or add storage, then sync again.")
        }
        let problem = SyncProblem(String(format: "%@ returned HTTP %lld. Check the account and available storage, then sync again.".localized, connection.service.title, http.statusCode))
        let after = http.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init)
        switch http.statusCode {
        case 401:
            await access.forget()
            throw Busy(refused: true, after: nil, problem: problem)
        case 403 where !reasons.isDisjoint(with: ["rateLimitExceeded", "userRateLimitExceeded"]), 429:
            throw Busy(refused: true, after: after, problem: problem)
        case 500, 502, 503, 504:
            throw Busy(refused: false, after: after, problem: problem)
        default:
            throw problem
        }
    }

    /// Tries again, waiting longer each time, when Google asks to slow down or the connection drops for a moment.
    /// `repeatable`: sending the same file twice does no harm, so it also goes again when it isn't known to have failed.
    private func patiently<T>(_ name: String, repeatable: Bool, _ body: () async throws -> T) async throws -> T {
        var wait = 1.0, left = 5
        while true {
            let reason: Error, asked: Double?
            do { return try await body() } catch let busy as Busy {
                guard left > 0, busy.refused || repeatable else { throw busy.problem }
                reason = busy.problem
                asked = busy.after
            } catch let error as URLError {
                let passing: Set<URLError.Code> = [.networkConnectionLost, .timedOut, .notConnectedToInternet, .cannotConnectToHost,
                                                   .cannotFindHost, .dnsLookupFailed]
                guard left > 0, repeatable, passing.contains(error.code) else { throw error }
                reason = error
                asked = nil
            }
            let pause = max(wait, min(asked ?? 0, 60)) + Double.random(in: 0...0.5)
            SyncLog.write("\(name): again in \(Int(pause.rounded())) s: \(SyncLog.describe(reason))")
            try await Task.sleep(for: .seconds(pause))
            wait *= 2
            left -= 1
        }
    }

    private func uploadToDrive(_ file: URL, size: Int, name: String, replacing previous: CloudObject?, repeatable: Bool) async throws -> CloudObject {
        let lane = idle.withLockUnchecked { $0.popLast() }
        defer { if let lane { idle.withLockUnchecked { $0.append(lane) } } }
        let session = lane ?? self.session
        return try await patiently(name, repeatable: repeatable) {
            var url = URL(string: "https://www.googleapis.com/upload/drive/v3/files")!
            if let previous { url.appendPathComponent(previous.id) }
            // A small file goes in one request with its name. A large one opens an upload first, then sends its bytes.
            let small = size <= 4 << 20
            url.append(queryItems: [.init(name: "uploadType", value: small ? "multipart" : "resumable"), .init(name: "fields", value: "id,name,version")])
            let (path, last) = Self.split(name)
            var metadata: [String: Any] = ["name": visible ? last : Self.stored(name)]
            if previous == nil {
                if visible { metadata["parents"] = [try await folder(path)] } else { metadata["parents"] = ["appDataFolder"] }
            }
            let described = try JSONSerialization.data(withJSONObject: metadata)
            var request = try await authorized(url, method: previous == nil ? "POST" : "PATCH")
            if small {
                let boundary = "kestrel-" + UUID().uuidString
                var body = Data("--\(boundary)\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n".utf8)
                body.append(described)
                body.append(Data("\r\n--\(boundary)\r\nContent-Type: application/octet-stream\r\n\r\n".utf8))
                body.append(try Data(contentsOf: file))
                body.append(Data("\r\n--\(boundary)--\r\n".utf8))
                request.setValue("multipart/related; boundary=" + boundary, forHTTPHeaderField: "Content-Type")
                let (data, finished) = try await session.upload(for: request, from: body)
                _ = try await driveChecked(data, finished)
                return object(try JSONDecoder().decode(DriveFile.self, from: data), name: name)
            }
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("application/octet-stream", forHTTPHeaderField: "X-Upload-Content-Type")
            request.setValue(String(size), forHTTPHeaderField: "X-Upload-Content-Length")
            request.httpBody = described
            let (answer, response) = try await session.data(for: request)
            guard let location = try await driveChecked(answer, response).value(forHTTPHeaderField: "Location"), let target = URL(string: location),
                  target.scheme == "https", target.host?.hasSuffix(".googleapis.com") == true else {
                throw SyncProblem("Google Drive could not start the upload.")
            }
            var put = URLRequest(url: target)
            put.httpMethod = "PUT"
            put.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            let (data, finished) = try await session.upload(for: put, fromFile: file)
            _ = try await driveChecked(data, finished)
            return object(try JSONDecoder().decode(DriveFile.self, from: data), name: name)
        }
    }

    /// A game's or save's file: its name carries its contents' hash, so a second copy of it is harmless.
    func upload(_ file: URL, name: String, hash: String) async throws -> CloudObject {
        guard google, let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize else {
            return try await upload(file, name: name, replacing: nil)
        }
        return try await uploadToDrive(file, size: size, name: name, replacing: nil, repeatable: true)
    }

    func freeSpace() async -> Int64? {
        struct About: Decodable {
            struct Quota: Decodable { var limit: String?; var usage: String? }
            var storageQuota: Quota
        }
        guard google, let url = URL(string: "https://www.googleapis.com/drive/v3/about?fields=storageQuota(limit,usage)"),
              let request = try? await authorized(url), let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200, let about = try? JSONDecoder().decode(About.self, from: data),
              let limit = about.storageQuota.limit.flatMap(Int64.init), let usage = about.storageQuota.usage.flatMap(Int64.init) else { return nil }
        return max(0, limit - usage)
    }

    func upload(_ file: URL, name: String, replacing previous: CloudObject?) async throws -> CloudObject {
        guard let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize else { throw SyncProblem("Cannot determine the upload size.") }
        if google { return try await uploadToDrive(file, size: size, name: name, replacing: previous, repeatable: previous != nil) }

        let mode: Any = previous?.revision.map { [".tag": "update", "update": $0] as Any } ?? ("add" as Any)
        let commit: [String: Any] = ["path": "/" + Self.stored(name), "mode": mode, "autorename": false, "mute": true]
        let chunkSize = 8 << 20
        if size <= chunkSize {
            var request = try await dropboxRequest("upload", commit)
            request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            let (data, response) = try await session.upload(for: request, fromFile: file)
            _ = try await checked(response)
            return object(try JSONDecoder().decode(DropboxFile.self, from: data))
        }

        let input = try FileHandle(forReadingFrom: file)
        defer { try? input.close() }
        var sessionID: String?
        var offset = 0
        while offset < size {
            try Task.checkCancellation()
            guard let bytes = try input.read(upToCount: min(chunkSize, size - offset)), !bytes.isEmpty else {
                throw SyncProblem("A file changed during upload. Sync again.")
            }
            let last = offset + bytes.count == size
            var args: [String: Any] = [:]
            if let sessionID { args["cursor"] = ["session_id": sessionID, "offset": offset] as [String: Any] }
            if last { args["commit"] = commit }
            let endpoint = sessionID == nil ? "start" : (last ? "finish" : "append_v2")
            var request = try await dropboxRequest("upload_session/" + endpoint, args)
            request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            let (data, response) = try await session.upload(for: request, from: bytes)
            _ = try await checked(response)
            if last { return object(try JSONDecoder().decode(DropboxFile.self, from: data)) }
            if sessionID == nil {
                struct Started: Decodable { let session_id: String }
                sessionID = try JSONDecoder().decode(Started.self, from: data).session_id
            }
            offset += bytes.count
        }
        throw SyncProblem("Dropbox did not finish the upload.")
    }

    func remove(_ object: CloudObject) async throws {
        if google {
            try await patiently(object.name, repeatable: true) {
                let request = try await authorized(URL(string: drive)!.appendingPathComponent(object.id), method: "DELETE")
                let (data, response) = try await session.data(for: request)
                if (response as? HTTPURLResponse)?.statusCode != 404 { _ = try await driveChecked(data, response) }
            }
        } else {
            _ = try await dropboxJSON("delete_v2", ["path": object.id])
        }
    }
}
