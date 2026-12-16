import Foundation
import Observation
import UIKit
import WatchConnectivity

/// Sends games to the Apple Watch app (KestrelWatch) with WatchConnectivity's file transfer, which keeps going in the
/// background and finishes when the watch is near. Each game goes with its system and title (metadata), then a small
/// cover picture; the app's colour theme goes as the application context, so the watch matches the phone.
@Observable
final class WatchTransfer: NSObject, WCSessionDelegate {
    static let shared = WatchTransfer()

    enum State: Equatable { case idle, sending, sent, failed(String) }

    private(set) var states: [UUID: State] = [:]
    /// The watch app is installed on a paired watch.
    private(set) var watchAppInstalled = false

    private override init() {
        super.init()
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }

    /// The systems the watch app plays.
    static func supports(_ system: GameSystem) -> Bool {
        [.gb, .gbc, .gba, .nes, .masterSystem, .gameGear, .sg1000, .pcEngine, .ngp, .wonderSwan, .lynx, .pokemonMini]
            .contains(system)
    }

    func send(_ game: Game, file: URL) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else {
            states[game.id] = .failed("Your iPhone isn't connected to an Apple Watch.".localized)
            return
        }
        guard WCSession.default.isWatchAppInstalled else {
            states[game.id] = .failed("Install Kestrel Lab on your Apple Watch first: open the Watch app on your iPhone and find it under Available Apps.".localized)
            return
        }
        states[game.id] = .sending
        sendTheme()
        let session = WCSession.default
        let id = game.id.uuidString
        session.transferFile(file, metadata: [
            "kind": "game", "game": id, "title": game.displayTitle, "system": game.system.rawValue,
            "ext": file.pathExtension.lowercased(),
        ])
        if let art = coverThumbnail(for: game.id) {
            session.transferFile(art, metadata: ["kind": "art", "game": id])
        }
        // Lynx games start without it, but the player's own boot ROM runs the console's start-up first, as on the phone.
        if game.system == .lynx {
            let boot = SystemFile.system.appending(path: "lynxboot.img")
            if FileManager.default.fileExists(atPath: boot.path) {
                session.transferFile(boot, metadata: ["kind": "system", "name": "lynxboot.img"])
            }
        }
    }

    /// The theme's colours, for the watch's own look.
    func sendTheme() {
        guard WCSession.default.activationState == .activated, WCSession.default.isWatchAppInstalled else { return }
        let c = ThemeStore.shared.palette.colors
        let values: [String: Any] = [
            "violet": Int(c.violet), "u": Int(c.u), "v": Int(c.v), "rose": Int(c.rose),
            "graphite": Int(c.graphite), "substrate": Int(c.substrate),
            "middle": [Int(c.middle.0), Int(c.middle.1), Int(c.middle.2)],
            "bottom": [Int(c.bottom.0), Int(c.bottom.1), Int(c.bottom.2)],
        ]
        try? WCSession.default.updateApplicationContext(["theme": values])
    }

    /// The game's box art (or another kind), 240 pixels across, as a JPEG in the temporary folder.
    private func coverThumbnail(for id: UUID) -> URL? {
        guard let source = [ArtKind.box, .portrait, .wide].lazy.map({ CoverFiles.url(for: id, kind: $0) })
                .first(where: { FileManager.default.fileExists(atPath: $0.path) }),
              let image = UIImage(contentsOfFile: source.path) else { return nil }
        let scale = min(1, 240 / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        guard let data = small.jpegData(compressionQuality: 0.8) else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("watch-art-\(id.uuidString).jpg")
        return (try? data.write(to: url)) != nil ? url : nil
    }

    // MARK: WCSessionDelegate

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        DispatchQueue.main.async {
            self.watchAppInstalled = session.isWatchAppInstalled
            self.sendTheme()
        }
    }

    func sessionWatchStateDidChange(_ session: WCSession) {
        DispatchQueue.main.async {
            self.watchAppInstalled = session.isWatchAppInstalled
            self.sendTheme()
        }
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
        let metadata = fileTransfer.file.metadata
        guard metadata?["kind"] as? String == "game", let id = (metadata?["game"] as? String).flatMap(UUID.init) else { return }
        DispatchQueue.main.async {
            self.states[id] = error.map { .failed($0.localizedDescription) } ?? .sent
        }
    }
}
