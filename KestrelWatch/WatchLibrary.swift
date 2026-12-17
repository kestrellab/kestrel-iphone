import Foundation
import Observation
import WatchConnectivity

/// The games on the watch, sent from the iPhone app (a game's page › Send to Apple Watch). Each game has its own folder
/// in Documents/Games: the game file, info.json (title and system), cover.jpg and the battery save.
@Observable
final class WatchLibrary: NSObject, WCSessionDelegate {
    struct Game: Identifiable, Hashable {
        let folder: URL
        let title: String
        let system: WatchSystem
        let file: URL
        var id: String { folder.lastPathComponent }
        var cover: URL? {
            let url = folder.appendingPathComponent("cover.jpg")
            return FileManager.default.fileExists(atPath: url.path) ? url : nil
        }
    }

    private(set) var games: [Game] = []
    private(set) var theme = WatchTheme.saved()

    static var folder: URL {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Games", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static var systemFolder: URL {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    override init() {
        super.init()
        migrateLooseFiles()
        reload()
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }

    func reload() {
        let fm = FileManager.default
        let folders = (try? fm.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)) ?? []
        games = folders.compactMap { folder -> Game? in
            guard let data = try? Data(contentsOf: folder.appendingPathComponent("info.json")),
                  let info = try? JSONSerialization.jsonObject(with: data) as? [String: String],
                  let title = info["title"], let system = info["system"].flatMap(WatchSystem.init(rawValue:)),
                  let fileName = info["file"] else { return nil }
            let file = folder.appendingPathComponent(fileName)
            guard fm.fileExists(atPath: file.path) else { return nil }
            return Game(folder: folder, title: title, system: system, file: file)
        }
        .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    func delete(_ game: Game) {
        try? FileManager.default.removeItem(at: game.folder)
        reload()
    }

    /// Build 370 kept games as loose files with a save beside them; each goes into a folder of its own.
    private func migrateLooseFiles() {
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)) ?? []
        for file in files where !file.hasDirectoryPath {
            let ext = file.pathExtension.lowercased()
            guard let system = WatchSystem(fileExtension: ext) else { continue }
            let folder = Self.folder.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
            try? fm.moveItem(at: file, to: folder.appendingPathComponent("game." + ext))
            let save = file.deletingPathExtension().appendingPathExtension("sav")
            if fm.fileExists(atPath: save.path) { try? fm.moveItem(at: save, to: folder.appendingPathComponent("game.sav")) }
            write(info: ["title": file.deletingPathExtension().lastPathComponent, "system": system.rawValue, "file": "game." + ext], in: folder)
        }
    }

    private func write(info: [String: String], in folder: URL) {
        if let data = try? JSONSerialization.data(withJSONObject: info) {
            try? data.write(to: folder.appendingPathComponent("info.json"), options: .atomic)
        }
    }

    private func apply(context: [String: Any]) {
        guard let values = context["theme"] as? [String: Any] else { return }
        UserDefaults.standard.set(values, forKey: WatchTheme.key)
        let theme = WatchTheme(values)
        DispatchQueue.main.async { self.theme = theme }
    }

    // MARK: WCSessionDelegate

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        apply(context: session.receivedApplicationContext)
        askForMissingCovers(session)
    }

    /// Games without a cover (sent before covers went along) get theirs from the phone, once a session.
    private func askForMissingCovers(_ session: WCSession) {
        guard session.activationState == .activated else { return }
        let missing = games.filter { $0.cover == nil && UUID(uuidString: $0.id) != nil }.map(\.id)
        if !missing.isEmpty { session.transferUserInfo(["needCovers": missing]) }
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        apply(context: applicationContext)
    }

    func session(_ session: WCSession, didReceive file: WCSessionFile) {
        // The received file is deleted when this returns, so it is moved now.
        let fm = FileManager.default
        let metadata = file.metadata ?? [:]
        switch metadata["kind"] as? String {
        case "game":
            guard let id = metadata["game"] as? String, UUID(uuidString: id) != nil,
                  let systemName = metadata["system"] as? String, let system = WatchSystem(rawValue: systemName) else { return }
            var ext = (metadata["ext"] as? String ?? file.fileURL.pathExtension).filter { $0.isLetter || $0.isNumber }
            if ext.isEmpty { ext = "bin" }
            let folder = Self.folder.appendingPathComponent(id, isDirectory: true)
            try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
            let target = folder.appendingPathComponent("game." + ext)
            try? fm.removeItem(at: target)
            try? fm.moveItem(at: file.fileURL, to: target)
            write(info: ["title": metadata["title"] as? String ?? "Game", "system": system.rawValue, "file": target.lastPathComponent], in: folder)
        case "art":
            guard let id = metadata["game"] as? String, UUID(uuidString: id) != nil else { return }
            let folder = Self.folder.appendingPathComponent(id, isDirectory: true)
            try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
            let target = folder.appendingPathComponent("cover.jpg")
            try? fm.removeItem(at: target)
            try? fm.moveItem(at: file.fileURL, to: target)
        case "system":
            guard metadata["name"] as? String == "lynxboot.img" else { return }
            let target = Self.systemFolder.appendingPathComponent("lynxboot.img")
            try? fm.removeItem(at: target)
            try? fm.moveItem(at: file.fileURL, to: target)
        default:
            return
        }
        DispatchQueue.main.async { self.reload() }
    }
}
