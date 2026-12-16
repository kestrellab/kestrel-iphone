import Foundation
import Observation
import WatchConnectivity

/// Sends Game Boy, Game Boy Color and Game Boy Advance games to the Apple Watch app (KestrelWatch). Files go through
/// WatchConnectivity's file transfer, which keeps going in the background and finishes when the watch is near.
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
        [.gb, .gbc, .gba].contains(system)
    }

    func send(_ file: URL, game: UUID, name: String) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else {
            states[game] = .failed("Your iPhone isn't connected to an Apple Watch.".localized)
            return
        }
        guard WCSession.default.isWatchAppInstalled else {
            states[game] = .failed("Install Kestrel Lab on your Apple Watch first: open the Watch app on your iPhone and find it under Available Apps.".localized)
            return
        }
        states[game] = .sending
        let transfer = WCSession.default.transferFile(file, metadata: ["name": name, "game": game.uuidString])
        _ = transfer
    }

    // MARK: WCSessionDelegate

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        DispatchQueue.main.async { self.watchAppInstalled = session.isWatchAppInstalled }
    }

    func sessionWatchStateDidChange(_ session: WCSession) {
        DispatchQueue.main.async { self.watchAppInstalled = session.isWatchAppInstalled }
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
        guard let id = (fileTransfer.file.metadata?["game"] as? String).flatMap(UUID.init) else { return }
        DispatchQueue.main.async {
            self.states[id] = error.map { .failed($0.localizedDescription) } ?? .sent
        }
    }
}
