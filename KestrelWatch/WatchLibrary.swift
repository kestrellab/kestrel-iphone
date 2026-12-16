import Foundation
import Observation
import WatchConnectivity

/// The games on the watch: files the iPhone app sent (Kestrel Lab › a game › Send to Apple Watch), kept in the watch
/// app's Documents/Games with their battery saves beside them.
@Observable
final class WatchLibrary: NSObject, WCSessionDelegate {
    struct Game: Identifiable, Hashable {
        let url: URL
        var id: String { url.lastPathComponent }
        var title: String { url.deletingPathExtension().lastPathComponent }
        var system: String {
            switch url.pathExtension.lowercased() {
            case "gba": "GBA"
            case "gbc": "GBC"
            default: "GB"
            }
        }
    }

    private(set) var games: [Game] = []
    private(set) var receiving = false

    static var folder: URL {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Games", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    override init() {
        super.init()
        reload()
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }

    func reload() {
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)) ?? []
        games = files.filter { WatchCoreKind(fileExtension: $0.pathExtension) != nil }
            .map(Game.init).sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    func delete(_ game: Game) {
        try? FileManager.default.removeItem(at: game.url)
        try? FileManager.default.removeItem(at: game.url.deletingPathExtension().appendingPathExtension("sav"))
        reload()
    }

    // MARK: WCSessionDelegate

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {}

    func session(_ session: WCSession, didReceive file: WCSessionFile) {
        // The file is deleted when this returns, so it is moved now. Its name comes from the phone (metadata "name").
        let name = (file.metadata?["name"] as? String).map { ($0 as NSString).lastPathComponent } ?? file.fileURL.lastPathComponent
        guard WatchCoreKind(fileExtension: (name as NSString).pathExtension) != nil else { return }
        let target = Self.folder.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: target)
        try? FileManager.default.moveItem(at: file.fileURL, to: target)
        DispatchQueue.main.async { self.reload() }
    }
}
