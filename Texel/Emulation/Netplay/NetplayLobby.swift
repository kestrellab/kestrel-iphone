import Foundation
import GameKit
import Observation
import QuartzCore
import UIKit

/// One match as both games start it: who hosts, and the settings both play with.
struct NetplayMatch: Equatable {
    let id: UUID
    let gameID: UUID
    let isHost: Bool
    let settings: NetSettings
    /// GameCube: the GCI folder both players' memory card reads during the match (`KESTREL_NETPLAY_GCI_A`).
    let saveFolder: URL?
    let friendName: String

    /// The host is player 1, the guest player 2.
    var localPort: Int { isHost ? 0 : 1 }
}

/// Game Center for online play with a friend: signing in, inviting or finding a player, checking both have the same
/// game, agreeing the settings, then carrying the match's messages. Apple relays the traffic when the two phones can't
/// reach each other directly, so mobile data and strict routers work, and no server of ours is involved.
///
/// Main thread, except `send`, which the emulation thread also calls.
@Observable
final class NetplayLobby {
    static let shared = NetplayLobby()

    enum Stage: Equatable {
        case idle
        case signingIn
        case checkingGame
        case findingPlayer
        /// Connected; comparing games and agreeing settings.
        case agreeing
        /// Both sides agreed: the game can start.
        case ready
        case playing
        case ended(String)
    }

    private(set) var stage = Stage.idle
    /// The latest round trip to the friend, in seconds.
    private(set) var roundTrip: Double?
    private(set) var friendName: String?
    private(set) var match: NetplayMatch?
    private(set) var friendPaused = false
    /// The last preset message the friend sent, and when.
    private(set) var friendMessage: (text: String, at: Date)?
    /// What the engine reports, for the in-game badge.
    private(set) var engineStatus = NetplayEngine.Report()
    /// Both players agreed on this game: its page opens it (`RootView`), or the game already running restarts into the
    /// match (`PlayerView`).
    var gameToOpen: UUID?
    /// The game on screen now, if any (`PlayerView`).
    @ObservationIgnored var runningGame: UUID?

    /// The library, for finding the game a friend invited this player to.
    @ObservationIgnored weak var library: LibraryStore?

    @ObservationIgnored private let bridge = NetplayGameKitBridge()
    @ObservationIgnored private let sendLock = NSLock()
    @ObservationIgnored private var gkMatch: GKMatch?
    @ObservationIgnored private var localGame: (game: Game, file: URL, hello: NetHello)?
    @ObservationIgnored private var remoteHello: NetHello?
    @ObservationIgnored private var sentHello = false
    @ObservationIgnored private var blobs = NetBlobAssembler()
    @ObservationIgnored private var nextBlobID: UInt32 = 1
    @ObservationIgnored private var receivedSaveFiles: [(name: String, data: Data)]?
    @ObservationIgnored private var pingTimer: Timer?
    @ObservationIgnored private var pingID: UInt32 = 0
    @ObservationIgnored private var settingsSent = false
    @ObservationIgnored private weak var engine: NetplayEngine?
    /// Messages for the engine that arrived before the game had started it.
    @ObservationIgnored private var pendingEngineMessages: [NetMessage] = []
    @ObservationIgnored private let engineLock = NSLock()
    @ObservationIgnored private var listening = false
    /// The match the game is playing, kept after leaving it so the host's GameCube saves still come home at the end.
    @ObservationIgnored private var runningMatch: NetplayMatch?

    private init() {
        bridge.lobby = self
    }

    var isActive: Bool {
        switch stage {
        case .idle, .ended: false
        default: true
        }
    }

    /// The match a game should start with, if this is the game the friend agreed to.
    func match(for gameID: UUID) -> NetplayMatch? {
        guard stage == .ready || stage == .playing, let match, match.gameID == gameID else { return nil }
        return match
    }

    // MARK: Signing in

    private static let usedKey = "netplay.used"

    /// At launch: once a player has used online play, sign in quietly so a friend's invite reaches them.
    func signInIfUsedBefore() {
        guard UserDefaults.standard.bool(forKey: Self.usedKey), !GKLocalPlayer.local.isAuthenticated else {
            if GKLocalPlayer.local.isAuthenticated { listenForInvites() }
            return
        }
        authenticate(presenting: false) { _ in }
    }

    private func authenticate(presenting: Bool, _ done: @escaping (String?) -> Void) {
        if GKLocalPlayer.local.isAuthenticated {
            listenForInvites()
            done(nil)
            return
        }
        GKLocalPlayer.local.authenticateHandler = { [weak self] controller, error in
            DispatchQueue.main.async {
                if let controller {
                    if presenting { Self.present(controller) } else { done("Sign in to Game Center to play online.".localized) }
                    return
                }
                if GKLocalPlayer.local.isAuthenticated {
                    self?.listenForInvites()
                    done(nil)
                } else {
                    let reason = error?.localizedDescription ?? "Game Center isn't signed in.".localized
                    done(String(format: "Couldn't sign in to Game Center: %@".localized, reason))
                }
            }
        }
    }

    private func listenForInvites() {
        guard !listening else { return }
        listening = true
        GKLocalPlayer.local.register(bridge)
    }

    // MARK: Starting a match

    enum Search { case invite, automatch }

    /// From the game page or the pause menu: checks the game, signs in, then shows Game Center's invite or matching
    /// screen.
    func begin(_ search: Search, game: Game, file: URL) {
        guard !isActive || stage == .ready else { return }
        reset()
        UserDefaults.standard.set(true, forKey: Self.usedKey)
        stage = .signingIn
        authenticate(presenting: true) { [weak self] problem in
            guard let self else { return }
            if let problem { self.fail(problem); return }
            if GKLocalPlayer.local.isMultiplayerGamingRestricted {
                self.fail("Multiplayer games are turned off in Screen Time on this device.".localized)
                return
            }
            self.stage = .checkingGame
            self.prepareHello(game: game, file: file) { hello in
                guard let hello else { return }
                self.showMatchmaker(search, hello: hello)
            }
        }
    }

    private func prepareHello(game: Game, file: URL, _ done: @escaping (NetHello?) -> Void) {
        guard let kind = LibretroCore.Kind.forGame(game, file: file), Netplay.mode(for: game.system, kind: kind) != nil else {
            fail(Netplay.exclusionReason(for: game.system).localized)
            done(nil)
            return
        }
        let files = NetHash.contentFiles(for: file)
        let key = game.id.uuidString
        Task.detached(priority: .userInitiated) {
            let hash = try? NetHash.content(of: files, cacheKey: key)
            await MainActor.run {
                guard let hash else {
                    self.fail("Couldn't read this game's file.".localized)
                    done(nil)
                    return
                }
                let hello = NetHello(protocolVersion: Netplay.protocolVersion, build: Self.build, system: game.system.rawValue,
                                     core: kind.rawValue, title: game.title, contentHash: hash, size: game.sizeBytes)
                self.localGame = (game, file, hello)
                done(hello)
            }
        }
    }

    static var build: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"
    }

    private func showMatchmaker(_ search: Search, hello: NetHello) {
        let request = GKMatchRequest()
        request.minPlayers = 2
        request.maxPlayers = 2
        // Automatic matching only pairs players with the same game on the same build.
        request.playerGroup = NetHash.playerGroup(contentHash: hello.contentHash, build: hello.build)
        request.inviteMessage = String(format: "Play %@ with me in Kestrel Lab".localized, hello.title)
        guard let controller = GKMatchmakerViewController(matchRequest: request) else {
            fail("Game Center couldn't open matchmaking.".localized)
            return
        }
        controller.matchmakingMode = search == .invite ? .inviteOnly : .automatchOnly
        controller.matchmakerDelegate = bridge
        stage = .findingPlayer
        Self.present(controller)
    }

    /// A friend's invite, accepted from Game Center's notification.
    fileprivate func accepted(_ invite: GKInvite) {
        guard !isActive || stage == .findingPlayer else { return }
        reset()
        guard let controller = GKMatchmakerViewController(invite: invite) else { return }
        controller.matchmakerDelegate = bridge
        stage = .findingPlayer
        Self.present(controller)
    }

    fileprivate func matchmakerFinished(_ found: GKMatch?, error: Error?, controller: UIViewController) {
        controller.dismiss(animated: true)
        if let found {
            connect(found)
        } else if let error {
            fail(String(format: "Game Center: %@".localized, error.localizedDescription))
        } else {
            stage = .idle
        }
    }

    // MARK: Connected

    private func connect(_ found: GKMatch) {
        gkMatch = found
        found.delegate = bridge
        stage = .agreeing
        friendName = found.players.first?.displayName
        startPings()
        if found.expectedPlayerCount == 0 { sendHelloIfReady() }
    }

    fileprivate func playerChanged(_ player: GKPlayer, connected: Bool) {
        if connected {
            friendName = player.displayName
            sendHelloIfReady()
        } else {
            friendLeft("Your friend disconnected.".localized)
        }
    }

    private var isHost: Bool {
        guard let friend = gkMatch?.players.first else { return false }
        return GKLocalPlayer.local.gamePlayerID < friend.gamePlayerID
    }

    private func sendHelloIfReady() {
        guard !sentHello, let hello = localGame?.hello, gkMatch?.expectedPlayerCount == 0 else { return }
        sentHello = true
        send(.hello(hello))
        compareIfBothReady()
    }

    /// Messages arrive on any thread; the engine's go straight to it, the rest come here on the main thread.
    fileprivate func received(_ data: Data) {
        guard let message = NetMessage(data) else { return }
        switch message {
        case .ping(let id, let sent):
            send(.pong(id: id, sent: sent))
        case .pong(_, let sent):
            let trip = CACurrentMediaTime() - sent
            DispatchQueue.main.async { self.noteRoundTrip(trip) }
        case .inputs, .checksum:
            deliverToEngine(message)
        case .blob(let kind, _, _, _, _) where kind == .start || kind == .resync:
            deliverToEngine(message)
        case .control(let control, _) where [.loaded, .start, .desync].contains(control):
            deliverToEngine(message)
        default:
            DispatchQueue.main.async { self.handle(message) }
        }
    }

    private func handle(_ message: NetMessage) {
        switch message {
        case .hello(let hello):
            remoteHello = hello
            if localGame == nil { findInvitedGame(hello) } else { compareIfBothReady() }
        case .blob(let kind, let id, let index, let count, let bytes):
            guard let whole = blobs.add(id: id, index: index, count: count, bytes: bytes) else { return }
            if kind == .saveFiles { receivedSaveFiles = NetBlob.unpack(whole) ?? [] }
            if kind == .settings, let settings = try? JSONDecoder().decode(NetSettings.self, from: whole) { receivedSettings(settings) }
        case .control(.accept, let argument):
            if argument == 1, case .agreeing = stage, let pending = pendingHostMatch {
                match = pending
                pendingHostMatch = nil
                stage = .ready
                gameToOpen = pending.gameID
            } else if argument == 0 {
                fail("Your friend's game couldn't use these settings.".localized)
            }
        case .control(.paused, _): friendPaused = true
        case .control(.resumed, _): friendPaused = false
        case .control(.quickMessage, let index):
            if Int(index) < Netplay.quickMessages.count { friendMessage = (Netplay.quickMessages[Int(index)].localized, Date()) }
        case .control(.bye, let reason):
            friendLeft(Self.leaveText(NetLeaveReason(rawValue: reason) ?? .left))
        default:
            break
        }
    }

    private static func leaveText(_ reason: NetLeaveReason) -> String {
        switch reason {
        case .left: "Your friend left the match.".localized
        case .differentGame: "Your friend has a different copy of this game. Both players need exactly the same file.".localized
        case .differentBuild: "Your friend has a different Kestrel Lab build. Both players need the same one.".localized
        case .unsupported: "This game can't be played online.".localized
        case .cancelled: "Your friend cancelled.".localized
        case .desync: "The games fell out of step and couldn't be put back together.".localized
        case .failed: "Your friend's game couldn't start.".localized
        }
    }

    /// The invited player hasn't picked a game: find the friend's game in the library, the same file.
    private func findInvitedGame(_ hello: NetHello) {
        guard let library, let system = GameSystem(rawValue: hello.system) else {
            leave(.differentGame, message: "This game isn't in your library.".localized)
            return
        }
        // The same size first: usually the right file, found without reading the others.
        let all = library.games.filter { $0.system == system && !$0.isDemo }
        let candidates = all.filter { $0.sizeBytes == hello.size } + all.filter { $0.sizeBytes != hello.size }
        let files = candidates.map { (game: $0, file: GameCubeDiscSet.launch(for: $0, in: library).file) }
        stage = .checkingGame
        Task.detached(priority: .userInitiated) {
            var found: (game: Game, file: URL, hash: String)?
            for candidate in files {
                if let hash = try? NetHash.content(of: NetHash.contentFiles(for: candidate.file), cacheKey: candidate.game.id.uuidString),
                   hash == hello.contentHash {
                    found = (candidate.game, candidate.file, hash)
                    break
                }
            }
            await MainActor.run {
                if let running = self.runningGame, running != found?.game.id {
                    self.leave(.cancelled, message: "Close the game you're playing, then accept the invite again.".localized)
                    return
                }
                guard let found, let kind = LibretroCore.Kind.forGame(found.game, file: found.file) else {
                    self.leave(.differentGame, message: String(format: "%@ (%@) isn't in your library as the same file your friend has.".localized,
                                                               hello.title, GameSystem(rawValue: hello.system)?.name ?? hello.system))
                    return
                }
                self.localGame = (found.game, found.file,
                                  NetHello(protocolVersion: Netplay.protocolVersion, build: Self.build, system: found.game.system.rawValue,
                                           core: kind.rawValue, title: found.game.title, contentHash: found.hash, size: found.game.sizeBytes))
                self.stage = .agreeing
                self.sendHelloIfReady()
            }
        }
    }

    @ObservationIgnored private var pendingHostMatch: NetplayMatch?

    private func compareIfBothReady() {
        guard sentHello, let local = localGame, let remote = remoteHello else { return }
        if remote.protocolVersion != Netplay.protocolVersion || remote.build != local.hello.build {
            leave(.differentBuild, message: String(format: "You and your friend have different Kestrel Lab builds (you: %@, friend: %@). Both need the same one.".localized,
                                                   local.hello.build, remote.build))
            return
        }
        if remote.system != local.hello.system || remote.contentHash != local.hello.contentHash || remote.core != local.hello.core {
            leave(.differentGame, message: String(format: "Your friend has a different game or a different copy of it (%@). Both players need exactly the same file.".localized, remote.title))
            return
        }
        guard isHost, !settingsSent else { return }
        // Wait for a first round trip (up to two seconds) to pick the input delay.
        let deadline = Date().addingTimeInterval(2)
        func sendWhenMeasured() {
            if roundTrip == nil && Date() < deadline {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { sendWhenMeasured() }
                return
            }
            sendSettings(local.game, file: local.file)
        }
        sendWhenMeasured()
    }

    /// The host decides: engine, delay, options, clock, and for the GameCube its saves for this game.
    private func sendSettings(_ game: Game, file: URL) {
        guard !settingsSent, case .agreeing = stage, let kind = LibretroCore.Kind.forGame(game, file: file),
              let mode = Netplay.mode(for: game.system, kind: kind) else { return }
        settingsSent = true
        let preferences = GamePreferences.read(game.id)
        let options = kind.optionDefaults(for: game.system, file: file)
            .merging(preferences.launchOptions(for: game.system, kind: kind)) { _, chosen in chosen }
            .filter { !Netplay.isLocalOption($0.key) }
        let settings = NetSettings(mode: mode, inputDelay: Netplay.inputDelay(rtt: roundTrip ?? 0.12, mode: mode),
                                   options: options, clock: UInt64(Date().timeIntervalSince1970), title: game.title)
        var folder: URL?
        if kind == .dolphin {
            let saves = NetplaySaves.hostGameCubeSaves(game: game, file: file)
            folder = NetplaySaves.writeMatchFolder(saves)
            sendBlob(.saveFiles, NetBlob.pack(saves))
        }
        guard let data = try? JSONEncoder().encode(settings) else { return }
        sendBlob(.settings, data)
        pendingHostMatch = NetplayMatch(id: UUID(), gameID: game.id, isHost: true, settings: settings, saveFolder: folder,
                                        friendName: friendName ?? "Friend".localized)
    }

    private func receivedSettings(_ settings: NetSettings) {
        guard !isHost, let local = localGame, case .agreeing = stage else { return }
        let kind = LibretroCore.Kind.forGame(local.game, file: local.file)
        guard Netplay.mode(for: local.game.system, kind: kind) == settings.mode else {
            send(.control(.accept, argument: 0))
            fail("This game can't be played with your friend's settings.".localized)
            return
        }
        var folder: URL?
        if kind == .dolphin { folder = NetplaySaves.writeMatchFolder(receivedSaveFiles ?? []) }
        match = NetplayMatch(id: UUID(), gameID: local.game.id, isHost: false, settings: settings, saveFolder: folder,
                             friendName: friendName ?? "Friend".localized)
        send(.control(.accept, argument: 1))
        stage = .ready
        gameToOpen = local.game.id
    }

    private func sendBlob(_ kind: NetBlob.Kind, _ payload: Data) {
        let id = nextBlobID
        nextBlobID += 1
        for message in NetBlob.messages(kind: kind, id: id, payload: payload) { send(message) }
    }

    // MARK: Sending

    /// Any thread.
    func send(_ message: NetMessage) {
        sendLock.lock()
        let target = gkMatch
        sendLock.unlock()
        guard let target else { return }
        try? target.sendData(toAllPlayers: message.encoded(), with: message.isReliable ? .reliable : .unreliable)
    }

    /// A blob from the engine (a start or resync state), any thread.
    func sendEngineBlob(_ kind: NetBlob.Kind, _ payload: Data) {
        sendLock.lock()
        let id = nextBlobID
        nextBlobID += 1
        sendLock.unlock()
        for message in NetBlob.messages(kind: kind, id: id, payload: payload) { send(message) }
    }

    func sendQuickMessage(_ index: Int) { send(.control(.quickMessage, argument: UInt32(index))) }

    func setPaused(_ paused: Bool) {
        guard stage == .playing else { return }
        send(.control(paused ? .paused : .resumed, argument: 0))
    }

    // MARK: The engine

    /// The game started the match's engine: it gets whatever arrived for it meanwhile.
    func attach(_ engine: NetplayEngine) {
        engineLock.lock()
        self.engine = engine
        let waiting = pendingEngineMessages
        pendingEngineMessages = []
        engineLock.unlock()
        waiting.forEach(engine.receive)
        runningMatch = match
        stage = .playing
        friendPaused = false
    }

    private func deliverToEngine(_ message: NetMessage) {
        engineLock.lock()
        if let engine {
            engineLock.unlock()
            engine.receive(message)
        } else {
            pendingEngineMessages.append(message)
            engineLock.unlock()
        }
    }

    private func startPings() {
        pingTimer?.invalidate()
        pingTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.pingID &+= 1
            self.send(.ping(id: self.pingID, sent: CACurrentMediaTime()))
            self.engineLock.lock()
            let engine = self.engine
            self.engineLock.unlock()
            if let engine {
                let report = engine.report()
                if report != self.engineStatus { self.engineStatus = report }
                if case .ended(let reason) = report.state, self.stage == .playing { self.friendLeft(reason) }
            }
        }
    }

    private func noteRoundTrip(_ trip: Double) {
        guard trip >= 0, trip < 10 else { return }
        let smoothed = roundTrip.map { $0 * 0.7 + trip * 0.3 } ?? trip
        roundTrip = smoothed
        engineLock.lock()
        let engine = self.engine
        engineLock.unlock()
        engine?.setRoundTrip(smoothed)
    }

    // MARK: Ending

    /// The game closed. The host keeps what the match wrote to the GameCube memory card; the guest's own saves were never
    /// touched.
    func gameStopped(_ gameID: UUID) {
        guard let played = runningMatch, played.gameID == gameID else { return }
        runningMatch = nil
        if played.isHost, let folder = played.saveFolder, let library, let game = library.games.first(where: { $0.id == gameID }) {
            NetplaySaves.copyBack(from: folder, game: game, file: library.fileURL(for: game))
        }
        if let folder = played.saveFolder { try? FileManager.default.removeItem(at: folder) }
        if stage == .playing { leave(.left, message: nil) }
    }

    /// Leaves the match (or the lobby), telling the friend why.
    func leave(_ reason: NetLeaveReason = .cancelled, message: String? = nil) {
        if gkMatch != nil { send(.control(.bye, argument: reason.rawValue)) }
        engineLock.lock()
        let engine = self.engine
        engineLock.unlock()
        // The game carries on alone (EmulatorSession.leaveNetplay).
        engine?.friendLeft(message ?? "You left the online match.".localized)
        let folder = match?.saveFolder
        close()
        // A folder the game is still playing from stays until the game closes (`gameStopped`).
        if runningMatch == nil, let folder { try? FileManager.default.removeItem(at: folder) }
        if let message { stage = .ended(message) } else { stage = .idle }
        match = nil
    }

    private func friendLeft(_ text: String) {
        guard isActive else { return }
        engineLock.lock()
        let engine = self.engine
        engineLock.unlock()
        engine?.friendLeft(text)
        close()
        stage = .ended(text)
    }

    private func fail(_ text: String) {
        close()
        stage = .ended(text)
    }

    func dismissEnded() {
        if case .ended = stage { stage = .idle }
    }

    private func close() {
        pingTimer?.invalidate()
        pingTimer = nil
        sendLock.lock()
        let old = gkMatch
        gkMatch = nil
        sendLock.unlock()
        old?.delegate = nil
        old?.disconnect()
        engineLock.lock()
        engine = nil
        pendingEngineMessages = []
        engineLock.unlock()
    }

    private func reset() {
        close()
        localGame = nil
        remoteHello = nil
        sentHello = false
        settingsSent = false
        receivedSaveFiles = nil
        pendingHostMatch = nil
        blobs = NetBlobAssembler()
        roundTrip = nil
        friendName = nil
        friendPaused = false
        friendMessage = nil
        engineStatus = NetplayEngine.Report()
        match = nil
        gameToOpen = nil
    }

    // MARK: Presenting Game Center's screens

    private static func present(_ controller: UIViewController) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap(\.windows).first { $0.isKeyWindow } ?? scenes.first?.windows.first
        var top = window?.rootViewController
        while let presented = top?.presentedViewController, !presented.isBeingDismissed { top = presented }
        top?.present(controller, animated: true)
    }
}

/// Game Center's delegates, forwarded to the lobby.
private final class NetplayGameKitBridge: NSObject, GKMatchmakerViewControllerDelegate, GKMatchDelegate, GKLocalPlayerListener {
    weak var lobby: NetplayLobby?

    func matchmakerViewControllerWasCancelled(_ viewController: GKMatchmakerViewController) {
        DispatchQueue.main.async { self.lobby?.matchmakerFinished(nil, error: nil, controller: viewController) }
    }

    func matchmakerViewController(_ viewController: GKMatchmakerViewController, didFailWithError error: Error) {
        DispatchQueue.main.async { self.lobby?.matchmakerFinished(nil, error: error, controller: viewController) }
    }

    func matchmakerViewController(_ viewController: GKMatchmakerViewController, didFind match: GKMatch) {
        DispatchQueue.main.async { self.lobby?.matchmakerFinished(match, error: nil, controller: viewController) }
    }

    func match(_ match: GKMatch, didReceive data: Data, fromRemotePlayer player: GKPlayer) {
        lobby?.received(data)
    }

    func match(_ match: GKMatch, player: GKPlayer, didChange state: GKPlayerConnectionState) {
        DispatchQueue.main.async { self.lobby?.playerChanged(player, connected: state == .connected) }
    }

    func match(_ match: GKMatch, didFailWithError error: Error?) {
        DispatchQueue.main.async {
            self.lobby?.playerChanged(GKLocalPlayer.local, connected: false)
        }
    }

    func player(_ player: GKPlayer, didAccept invite: GKInvite) {
        DispatchQueue.main.async { self.lobby?.accepted(invite) }
    }
}

/// GameCube saves for a match: the host's GCI files for the game, copied into a folder of the match's own on both
/// phones. The guest's own memory card is never opened, so nothing of theirs is overwritten.
enum NetplaySaves {
    private static var support: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0] }

    private static func cardFolder(game: Game, file: URL) -> (folder: URL, gameCode: String)? { cardFolder(file: file) }

    private static func cardFolder(file: URL) -> (folder: URL, gameCode: String)? {
        guard let files = GameCubeSaveFiles(disc: file, support: support) else { return nil }
        var url = support
        for component in ["System", "User", "GC", files.suggestedRegion.rawValue, GameCubeSaveFiles.Slot.a.rawValue] {
            url.appendPathComponent(component, isDirectory: true)
        }
        return (url, String(files.title.gameID.prefix(4)))
    }

    /// The host's GCI files whose game code matches this disc.
    static func hostGameCubeSaves(game: Game, file: URL) -> [(name: String, data: Data)] {
        hostGameCubeSaves(file: file)
    }

    /// The same, by the disc alone (a room's match, from the emulation thread).
    static func hostGameCubeSaves(file: URL) -> [(name: String, data: Data)] {
        guard let card = cardFolder(file: file),
              let names = try? FileManager.default.contentsOfDirectory(atPath: card.folder.path) else { return [] }
        var saves: [(name: String, data: Data)] = []
        for name in names.sorted() where name.lowercased().hasSuffix(".gci") {
            guard let data = try? Data(contentsOf: card.folder.appendingPathComponent(name)), data.count >= 64,
                  String(data: data.prefix(4), encoding: .ascii) == card.gameCode else { continue }
            saves.append((name, data))
        }
        return saves
    }

    /// A fresh folder holding the match's saves, or holding them `inside` a folder of its own (an arcade game's
    /// "mame/nvram/<set>", the match folder then being MAME's save folder).
    static func writeMatchFolder(_ saves: [(name: String, data: Data)], inside: String? = nil) -> URL? {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("NetplayCard-" + UUID().uuidString, isDirectory: true)
        let into = inside.map { folder.appendingPathComponent($0, isDirectory: true) } ?? folder
        do {
            try FileManager.default.createDirectory(at: into, withIntermediateDirectories: true)
            for save in saves where !save.name.contains("/") && !save.name.hasPrefix(".") {
                try save.data.write(to: into.appendingPathComponent(save.name), options: .atomic)
            }
            return folder
        } catch {
            return nil
        }
    }

    /// The host keeps what the match saved for this game.
    static func copyBack(from folder: URL, game: Game, file: URL) {
        // An arcade game: MAME's NVRAM for the set from the match folder (its save folder) into System's, where MAME keeps it.
        if game.system == .arcade {
            let path = ArcadeSets.nvramPath(of: file)
            let from = folder.appendingPathComponent(path, isDirectory: true)
            let into = support.appendingPathComponent("System", isDirectory: true).appendingPathComponent(path, isDirectory: true)
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: from.path) else { return }
            try? FileManager.default.createDirectory(at: into, withIntermediateDirectories: true)
            for name in names where !name.hasPrefix(".") {
                guard let data = try? Data(contentsOf: from.appendingPathComponent(name)) else { continue }
                let target = into.appendingPathComponent(name)
                if (try? Data(contentsOf: target)) != data { try? data.write(to: target, options: .atomic) }
            }
            return
        }
        guard let card = cardFolder(game: game, file: file),
              let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return }
        try? FileManager.default.createDirectory(at: card.folder, withIntermediateDirectories: true)
        for name in names where name.lowercased().hasSuffix(".gci") {
            guard let data = try? Data(contentsOf: folder.appendingPathComponent(name)),
                  String(data: data.prefix(4), encoding: .ascii) == card.gameCode else { continue }
            let target = card.folder.appendingPathComponent(name)
            if (try? Data(contentsOf: target)) != data { try? data.write(to: target, options: .atomic) }
        }
    }
}
