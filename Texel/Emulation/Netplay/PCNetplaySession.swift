import CryptoKit
import Foundation

// Online play with Kestrel Lab for Windows, in its own netplay (its docs/netplay.md and src/Kestrel/Netplay): a room
// code from the lobby, then one UDP socket between the PC and the phone and delay-based lockstep with the host as the
// hub. Separate from the Game Center netplay (NetplayLobby, NetplayEngine), which two phones use with each other.
// Every packet here must stay byte for byte what NetplaySession.cs sends and reads.


/// Room events go to kestrel-log.txt (Files › On My iPhone › Kestrel Lab), so why a room ended can be read afterwards.
fileprivate func roomLog(_ format: String, _ args: CVarArg...) {
    KestrelLog.write("online room: " + String(format: format, arguments: args))
}

/// What the host plays: the joiner needs the same game, core and core options (the PC's NetplayGame record).
struct PCNetplayGame: Equatable {
    var title: String
    var system: String
    var sha256: String?
    var contentKey: String?
    var size: Int64
    var core: String
    var options: [String: String]
    /// Everything about the core that has to match (kestrel-android docs/online-cores.md, section 1):
    /// `<core>@<revision's first 8>+<patch set>:<cpu>`. nil from a host older than welcome version 2.
    var build: String?
    /// The system files the host's core reads, by name and SHA-256 (online-cores.md section 2). Never the files.
    var bios: [(name: String, sha256: String)] = []

    static func == (a: Self, b: Self) -> Bool {
        a.title == b.title && a.system == b.system && a.sha256 == b.sha256 && a.contentKey == b.contentKey && a.size == b.size
            && a.core == b.core && a.options == b.options && a.build == b.build
            && a.bios.map(\.name) == b.bios.map(\.name) && a.bios.map(\.sha256) == b.bios.map(\.sha256)
    }

    var json: [String: Any] {
        var value: [String: Any] = ["title": title, "system": system, "size": NSNumber(value: size), "core": core, "options": options]
        if let build { value["build"] = build }
        if !bios.isEmpty { value["bios"] = bios.map { ["name": $0.name, "sha256": $0.sha256] } }
        value["sha256"] = sha256.map { $0 as Any } ?? NSNull()
        value["contentKey"] = contentKey.map { $0 as Any } ?? NSNull()
        return value
    }

    init(title: String, system: String, sha256: String?, contentKey: String?, size: Int64, core: String, options: [String: String]) {
        self.title = title
        self.system = system
        self.sha256 = sha256
        self.contentKey = contentKey
        self.size = size
        self.core = core
        self.options = options
    }

    init?(json: Any?) {
        guard let object = json as? [String: Any] else { return nil }
        func text(_ key: String) -> String? {
            if let value = object[key] as? String { return value }
            if let value = object[key] as? NSNumber { return value.stringValue }
            return nil
        }
        var options: [String: String] = [:]
        if let list = object["options"] as? [String: Any] {
            for (key, value) in list {
                if let string = value as? String { options[key] = string } else if let number = value as? NSNumber { options[key] = number.stringValue }
            }
        }
        self.init(title: text("title") ?? "", system: text("system") ?? "", sha256: text("sha256"), contentKey: text("contentKey"),
                  size: (object["size"] as? NSNumber)?.int64Value ?? 0, core: text("core") ?? "", options: options)
        build = text("build")
        bios = ((object["bios"] as? [[String: Any]]) ?? []).compactMap { entry in
            guard let name = entry["name"] as? String, let sha = entry["sha256"] as? String else { return nil }
            return (name, sha.lowercased())
        }
    }
}

/// What the emulation thread lends the session each frame (the PC's INetplayGame). Every call is on the emulation thread,
/// holding the core lock.
protocol PCNetplayHost: AnyObject {
    func pcNetplaySerialize() -> Data?
    func pcNetplayUnserialize(_ state: Data) -> Bool
    /// Runs `body` with every player's buttons released, as the PC does around the host's state take and the joiner's
    /// load: on some cores (mupen64plus-next) those run a hidden frame that reads the buttons.
    func pcNetplayWithoutInput<T>(_ body: () -> T) -> T
    /// This phone's Player 1 controls: libretro joypad bits and the two sticks.
    func pcNetplayLocalInput() -> NetInput
    var pcNetplayFps: Double { get }
    /// The console's main memory (RETRO_MEMORY_SYSTEM_RAM), empty when the core gives none: the memory check.
    func pcNetplayMemory() -> UnsafeRawBufferPointer
    /// A large console, the host's (kestrel-android docs/online-cores.md, section 4): the saves a match starts from, by
    /// name. "battery" is the core's save memory; the others are files of the console's save folder (GameCube: slot A's
    /// .gci files of this game).
    func pcNetplaySavePackage() -> [(name: String, data: Data)]
}

// MARK: The lobby

/// The netplay lobby (the PC's server/lobby, a Cloudflare Worker): a room code, and the few messages the players swap to
/// find each other. No game data goes through it.
final class PCLobbyClient: @unchecked Sendable {
    static let defaultAddress = "https://kestrel-lobby.kestrellab.workers.dev"
    /// `-pcNetplayLobby <url>` (or the same user default) points at a test copy of the lobby.
    static var address: String {
        if let test = UserDefaults.standard.string(forKey: "pcNetplayLobby"), !test.isEmpty {
            return test.hasSuffix("/") ? String(test.dropLast()) : test
        }
        return defaultAddress
    }

    var onMessage: (([String: Any]) -> Void)?
    var onClosed: (() -> Void)?

    private let session: URLSession
    private let lock = NSLock()
    private var task: URLSessionWebSocketTask?
    private var keepAlive: DispatchSourceTimer?
    private var finished = false

    init() {
        session = URLSession(configuration: .ephemeral)
    }

    static func newRoom() async throws -> String {
        guard let url = URL(string: address + "/rooms") else { throw PCNetplayError("The lobby's address isn't valid.".localized) }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.httpMethod = "POST"
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let code = json["code"] as? String, !code.isEmpty
        else { throw PCNetplayError("The lobby didn't give a room code.".localized) }
        return code
    }

    func connect(code: String, name: String) async throws {
        let base = Self.address.replacingOccurrences(of: "https://", with: "wss://").replacingOccurrences(of: "http://", with: "ws://")
        guard let url = URL(string: base + "/rooms/" + code) else { throw PCNetplayError("That room code isn't valid.".localized) }
        // A long request timeout: a quiet room (a host waiting for a friend) mustn't count as one that stopped answering.
        // Connecting has its own 10 seconds below.
        var request = URLRequest(url: url)
        request.timeoutInterval = 300
        let task = session.webSocketTask(with: request)
        task.maximumMessageSize = 1 << 20
        lock.withLock { self.task = task }
        task.resume()
        receive(task)
        let hello = Self.encode(["t": "hello", "name": name, "app": "kestrel-ios", "v": 1])
        let failure = "The lobby didn't answer.".localized
        // The first send finishes once the connection is open; give up after 10 seconds.
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask { try await task.send(.string(hello)) }
            group.addTask {
                try await Task.sleep(nanoseconds: 10_000_000_000)
                task.cancel(with: .goingAway, reason: nil)
                throw PCNetplayError(failure)
            }
            _ = try await group.next()
            group.cancelAll()
        }
        // A WebSocket ping every 20 seconds keeps a quiet connection (a host waiting for a friend) open.
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
        timer.schedule(deadline: .now() + 20, repeating: 20)
        timer.setEventHandler { [weak self] in
            guard let self, let current = self.lock.withLock({ self.task }) else { return }
            current.sendPing { _ in }
        }
        lock.withLock { keepAlive = timer }
        timer.resume()
    }

    private func receive(_ task: URLSessionWebSocketTask) {
        task.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let message):
                var data: Data?
                switch message {
                case .string(let text): data = Data(text.utf8)
                case .data(let bytes): data = bytes
                @unknown default: data = nil
                }
                if let data, let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] { self.onMessage?(json) }
                self.receive(task)
            case .failure:
                self.finish()
            }
        }
    }

    private func finish() {
        let first: Bool = lock.withLock {
            defer { finished = true }
            return !finished
        }
        if first { onClosed?() }
    }

    static func encode(_ message: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: message) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }

    func send(_ message: [String: Any]) async {
        guard let task = lock.withLock({ self.task }) else { return }
        try? await task.send(.string(Self.encode(message)))
    }

    func signal(to: String, _ data: [String: Any]) async {
        await send(["t": "signal", "to": to, "data": data])
    }

    func close() {
        let (task, timer): (URLSessionWebSocketTask?, DispatchSourceTimer?) = lock.withLock {
            let old = (self.task, keepAlive)
            self.task = nil
            keepAlive = nil
            finished = true
            return old
        }
        timer?.cancel()
        task?.cancel(with: .goingAway, reason: nil)
        session.invalidateAndCancel()
    }
}

// MARK: The session

/// Kestrel netplay with a PC: every machine runs the same game from the same start, and before each frame they all have
/// every player's buttons for it (lockstep), so the games stay identical. Each machine's buttons are sent a few frames
/// before they're used (the input delay, set from the round trip) so nobody waits on a good connection. The host is the
/// hub: it collects everyone's buttons and sends each frame's full set to the others, sends its game's state when someone
/// joins, and compares a fingerprint of the game every 300 frames, sending its state again if a game drifted.
///
/// A port of the PC's NetplaySession.cs. Threads: the socket's receive thread, the lobby's, a ticker thread and the
/// emulation thread, all under one recursive lock (the PC's `lock`, which C# lets a thread take again).
final class PCNetplaySession: @unchecked Sendable {
    static let maxPlayers = 4
    private static let ring = 512
    private static let mark: UInt8 = 0xC5
    private static let kindProbe: UInt8 = 1, kindProbeAck: UInt8 = 2, kindInputs: UInt8 = 3, kindReliable: UInt8 = 4,
        kindAck: UInt8 = 5, kindPing: UInt8 = 6, kindPong: UInt8 = 7
    private static let msgHello: UInt8 = 10, msgBegin: UInt8 = 12, msgChunk: UInt8 = 13, msgReady: UInt8 = 14, msgGo: UInt8 = 15,
        msgCheck: UInt8 = 16, msgResync: UInt8 = 17, msgLeave: UInt8 = 18, msgStart: UInt8 = 20, msgMemory: UInt8 = 21,
        msgLobby: UInt8 = 22, msgStatus: UInt8 = 23
    /// The room lobby's version (kestrel-android docs/online-cores.md, section 7): everyone joins first, the host starts.
    static let lobbyVersion = 3
    private static let chunkSize = 1000, checkEvery = 300
    /// Consoles checked by their memory (message 21) and never by their state (message 16): their states differ between
    /// devices while their games don't (kestrel-android docs/online-cores.md, "21 memory, exactly").
    // Neo Geo's state holds the clock chip, started from each device's time; ClownMDEmu's Sega CD state differs for a
    // while from a cold start (kestrel-android docs/online-cores.md): both are compared by memory.
    private static let memoryChecked: Set<String> = ["ps1", "intellivision", "neoGeo", "segaCD", "saturn", "n64"]
    /// Large consoles (online-cores.md section 4, "20 start, exactly"): no state is ever sent. When a friend arrives the
    /// host sends its saves (message 20), every device starts the game again from cold with only those and the host's
    /// clock, and the room is closed to newcomers. Checked by memory; a difference or a leaver ends the match.
    private static let largeSystems: Set<String> = ["gamecube", "arcade"]
    /// Large consoles checked by their state instead of their memory (online-cores.md section 4): MAME, whose memory for
    /// libretro pairs one memory bank's start with another's size, so it isn't safe to read. The SHA-1 of the state every
    /// 600 frames, sent as 16 check, never 21.
    private static let stateChecked: Set<String> = ["arcade"]
    private static let stateCheckEvery = 600
    /// A save package, unpacked.
    private static let maxPackage = 16 << 20

    let isHost: Bool
    let code: String
    /// Shown to the player: someone joined, left, the game is being sent, waiting for someone. Main thread.
    var onNotice: ((String) -> Void)?
    /// Netplay ended (the host left, the connection was lost); the game goes on alone. Main thread.
    var onEnded: ((String) -> Void)?

    private let lock = NSRecursiveLock()
    private let name: String
    private let lobby = PCLobbyClient()
    private let socket: PCNetSocket
    private var peers: [Peer?] = Array(repeating: nil, count: maxPlayers)
    private var closed = false
    private var tickerStarted = false
    private var token: Int32 = 0
    private var hostLobbyID: String?
    private var stunURLs: [String] = []
    private var turnServers: [(url: String, user: String, password: String)] = []
    private let addressesReady = DispatchSemaphore(value: 0)
    private var addressesDone = false
    private let gameAttached = DispatchSemaphore(value: 0)
    private var attachedOnce = false
    private var helloSent = false
    /// The joiner: when its own lobby hello signal went out (+0.3 s); the 10 hello waits for it (as the PC does).
    private var helloSignalAt: Double = 0
    private var fps = 60.0
    private let gameKnown = GameKnown()
    /// The host's welcome version (2 lets a joiner without its build wait for a second welcome).
    private var welcomeVersion = 1
    /// Set while a joiner that lacked the host's build waits for a second welcome (online-cores.md section 1).
    private var awaitingWelcome = false
    /// The host's second welcome, on the main thread.
    var onSecondWelcome: ((PCNetplayGame) -> Void)?
    private var game: PCNetplayGame?
    private var localSlot = 0
    private var active = false

    // Lockstep (under `lock`). Per player and ring slot: [player * ring + slot]; axes four per entry.
    private var generation: Int32 = 0
    private var delay = 0, frame = 0, nextLocal = 0, confirmed = -1
    private var activeMask = 1
    private var buttons = [Int32](repeating: 0, count: maxPlayers * ring)
    private var axes = [Int16](repeating: 0, count: maxPlayers * ring * 4)
    private var frameOf = [Int](repeating: -1, count: maxPlayers * ring)
    private var maskOf = [Int](repeating: 0, count: ring)
    private var current = [Int32](repeating: 0, count: maxPlayers)
    private var currentAxes = [Int16](repeating: 0, count: maxPlayers * 4)
    private var names = [String?](repeating: nil, count: maxPlayers)
    /// The host's name, once its welcome has come.
    var hostName: String? { lock.withLock { names[0] } }

    // Syncing: the host wants its state taken; a joiner has a state to load; fingerprints to compare.
    private var wantState = false, syncing = false
    /// The memory check: the SHA-1 of each frame's piece of memory, 120 pieces to a check; the last frame taken.
    private var memoryHash = Insecure.SHA1()
    private var memoryTaken = -1
    private var checksMemory: Bool {
        game.map { (Self.memoryChecked.contains($0.system) || Self.largeSystems.contains($0.system)) && !Self.stateChecked.contains($0.system) } ?? false
    }
    /// Frames between two state checks: 600 for the consoles checked by state every 600, else 300.
    private var stateEvery: Int { game.map { Self.stateChecked.contains($0.system) } == true ? Self.stateCheckEvery : Self.checkEvery }
    private var isLarge: Bool { game.map { Self.largeSystems.contains($0.system) } ?? false }
    /// GameCube rooms carry each trigger's depth in bits 16 to 31 (online-cores.md section 3).
    private var triggersInButtons: Bool { game?.system == "gamecube" }
    /// The host of a large console: a match has begun; anyone arriving now waits in the lobby for the next one.
    private var matchStarted = false
    /// The lobby (section 7). The host: Start was pressed, and the build the room plays on. A joiner: its own status (the
    /// whole 23 message, sent after hello and on every change), the host's last player list, and whether the host has let
    /// it into the game (its first 12 begin or 20 start).
    private var roomStarted = false
    private var roomBuild: String?
    private var ownStatus: [UInt8]?
    private var ownStatusName = "checking"
    private var lobbyPlayers: [LobbyPlayer] = []
    private var lobbyEntered = false
    private var admittedLocal = false
    /// The lobby's player list changed; true when someone new took a seat. Main thread.
    var onLobbyChanged: ((Bool) -> Void)?
    /// A joiner in the lobby: the host started, and this device's game is wanted now. Main thread.
    var onAdmitted: (() -> Void)?
    /// The host of a large console: its own game has started again for this generation's match.
    private var selfReady = false
    /// The joiner: the console clock of the start whose pieces are arriving (nil for a state's).
    private var startClock: Int64?
    /// A large console's start to make before the next frame: its generation, the saves and the clock.
    private var restartFor: (generation: Int32, files: [(name: String, data: Data)], clock: Int64)?
    /// A large console's match starts: the game starts again from cold with these saves and this clock, then calls
    /// `matchRestarted`. Main thread.
    var onMatchStart: ((Int32, [(name: String, data: Data)], Int64) -> Void)?
    private var pendingState: [UInt8]?
    private var chunks: [Int: [UInt8]]?
    private var chunkCount = 0, stateLength = 0
    private var localChecks: [Int: [UInt8]] = [:], hostChecks: [Int: [UInt8]] = [:]
    private var lastResync: Double = -1000
    /// The joiner: a check has matched since the game was last asked for.
    private var matched = false
    private var patience = Patience()

    /// How often a game that differs is sent again. Some cores keep a counter in their states that loading doesn't put
    /// back, so every check differs though the games are the same. Each sending stops the game for a moment: when the
    /// last one didn't help, the next waits twice as long. One that did help starts this over.
    private struct Patience {
        private var wait: Double = 0
        private var asked: Double = -1000

        mutating func allows(helped: Bool, now: Double) -> Bool {
            if helped { wait = 0 }
            if now - asked < wait { return false }
            asked = now
            wait = wait == 0 ? 20 : wait * 2
            return true
        }
    }
    private var stalledSince: Double?
    private var stallNoticed = false

    private final class Peer {
        let slot: Int
        let lobbyID: String
        var name: String
        var candidates: [PCEndpoint] = []
        var path: PCEndpoint?
        var relay = false
        /// 0 until the other side's addresses arrive.
        var probingUntil: Double = 0
        var lastHeard = PCNetplaySession.now
        /// Milliseconds; -1 until measured.
        var rtt: Double = -1
        var lastPing: Double = 0
        var hello = false, ready = false, inGame = false
        /// The host: this player's hello signal (with "v") has come. Until then its 10 hello and 23 are held, so a hello
        /// that beat the signal over the direct path isn't taken for an app from before the lobby (as the PC does).
        var signalled = false
        var held: [[UInt8]] = []
        /// The lobby (section 7): let into the game at Start (or later, on a small console); its 23 status.
        var admitted = false
        /// An app from before the lobby (its hello signal had no "v" 3): played as before, its hello starts the game.
        var legacy = false
        var lobbyStatus = "checking"
        var builds: [String] = []
        var device = ""
        /// The host: the frame this player last said its game differs at, and how often it may ask for ours.
        var differed = 0
        var patience = Patience()
        // Reliable messages.
        var sendSeq = 0, receiveNext = 0
        var unacked: [Int: (packet: [UInt8], sent: Double)] = [:]
        var outbox: [[UInt8]] = []
        var early: [Int: [UInt8]] = [:]
        // Inputs. The host: the newest of their frames it holds (theyHave) and of its sets they hold (weHave). A joiner:
        // the newest of its own frames the host holds (theyHave).
        var theyHave = -1, weHave = -1

        init(slot: Int, lobbyID: String, name: String) {
            self.slot = slot
            self.lobbyID = lobbyID
            self.name = name
        }
    }

    /// The host's word on which game it is, or why there isn't one.
    private final class GameKnown {
        private let lock = NSLock()
        private let signal = DispatchSemaphore(value: 0)
        private var result: Result<PCNetplayGame, PCNetplayError>?

        func finish(_ value: Result<PCNetplayGame, PCNetplayError>) {
            let first: Bool = lock.withLock {
                guard result == nil else { return false }
                result = value
                return true
            }
            if first { signal.signal() }
        }

        func wait(seconds: Double) -> Result<PCNetplayGame, PCNetplayError>? {
            _ = signal.wait(timeout: .now() + seconds)
            return lock.withLock { result }
        }
    }

    static var now: Double { ProcessInfo.processInfo.systemUptime }

    private init(host: Bool, name: String, code: String) throws {
        isHost = host
        self.code = code
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.name = trimmed.isEmpty ? "iPhone" : String(trimmed.prefix(40))
        socket = try PCNetSocket()
        socket.received = { [weak self] from, relayed, data in self?.onPacket(from: from, relayed: relayed, data) }
        lobby.onMessage = { [weak self] message in self?.onLobby(message) }
        socket.start()
    }

    // MARK: Starting

    /// Hosts a game: a new room, with this phone as Player 1. The game's core options come with `attachHost`, once the game
    /// is running; a friend who arrives before that waits for them.
    static func host(game: PCNetplayGame, name: String) async throws -> PCNetplaySession {
        let code = try await PCLobbyClient.newRoom()
        let session = try PCNetplaySession(host: true, name: name, code: code)
        session.lock.withLock {
            session.game = game
            session.localSlot = 0
            session.token = Int32.random(in: 0..<Int32.max)
            session.names[0] = session.name
        }
        do { try await session.lobby.connect(code: code, name: session.name) } catch {
            session.dispose()
            throw error
        }
        session.startTicker()
        session.lock.withLock {
            session.active = true
            session.resetInputs(delay: 0, mask: 1)
        }
        return session
    }

    /// Joins a friend's room; finishes with the host's game once the host has said what it is.
    static func join(code: String, name: String) async throws -> (session: PCNetplaySession, game: PCNetplayGame) {
        let session = try PCNetplaySession(host: false, name: name, code: code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased())
        do {
            try await session.lobby.connect(code: session.code, name: session.name)
            session.startTicker()
            let known = session.gameKnown
            let result = await withCheckedContinuation { (continuation: CheckedContinuation<Result<PCNetplayGame, PCNetplayError>?, Never>) in
                DispatchQueue.global(qos: .userInitiated).async { continuation.resume(returning: known.wait(seconds: 20)) }
            }
            switch result {
            case .success(let game)?: return (session, game)
            case .failure(let error)?: throw error
            case nil: throw PCNetplayError("No one answered in that room. Check the code with your friend.".localized)
            }
        } catch {
            session.dispose()
            throw error
        }
    }

    private func startTicker() {
        let start: Bool = lock.withLock {
            defer { tickerStarted = true }
            return !tickerStarted
        }
        guard start else { return }
        let thread = Thread { [weak self] in self?.tickLoop() }
        thread.name = "kestrel.pcnetplay"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    /// The host's game is running: its core options go to whoever joins.
    func attachHost(options: [String: String], fps: Double) {
        let first: Bool = lock.withLock {
            game?.options = options
            if fps > 0 { self.fps = fps }
            defer { attachedOnce = true }
            return !attachedOnce
        }
        if first { gameAttached.signal() }
    }

    /// The joiner can't play the host's game (not in its library, another core): tells the host why, and stops. With
    /// `can`, it lacks the host's build and lists its own for that console (section 1: code "core").
    func decline(_ why: String, can: [String]? = nil) async {
        var message: [String: Any] = ["kind": "no", "why": why]
        if let can {
            message["code"] = "core"
            message["can"] = can
        }
        if let host = lock.withLock({ hostLobbyID }) { await lobby.signal(to: host, message) }
        dispose()
    }

    /// Like `decline` with `can`, but stays in the room for the host's second welcome when the host allows it (its
    /// welcome said version 2). False when it left instead.
    func declineAndWait(_ why: String, can: [String]) async -> Bool {
        let waits: Bool = lock.withLock {
            awaitingWelcome = welcomeVersion >= 2
            return awaitingWelcome
        }
        guard waits else {
            await decline(why, can: can)
            return false
        }
        let message: [String: Any] = ["kind": "no", "why": why, "code": "core", "can": can]
        if let host = lock.withLock({ hostLobbyID }) { await lobby.signal(to: host, message) }
        return true
    }

    /// The joiner has the game open: sends its addresses to the host and starts connecting.
    func accept() {
        // A lobby joiner connected already, and the host's 12 or 20 has set it going.
        if lock.withLock({ lobbyEntered }) { return }
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            waitForAddresses()
            guard let host = lock.withLock({ hostLobbyID }) else { return }
            let open: Bool = lock.withLock {
                guard !closed else { return false }
                active = true
                syncing = true
                return true
            }
            guard open else { return }
            let candidates = candidateList()
            Task {
                await self.lobby.signal(to: host, ["kind": "hello", "candidates": candidates])
                self.lock.withLock { self.helloSignalAt = Self.now + 0.3 }
            }
        }
    }

    // MARK: The room lobby (section 7)

    /// Whether the host runs the lobby (its welcome said version 3). The host itself always does.
    var lobbyMode: Bool { lock.withLock { isHost || welcomeVersion >= Self.lobbyVersion } }

    /// A joiner whose host runs the lobby: connects at once, before its game is open, to take a seat and say its status.
    func enterLobby() {
        let first: Bool = lock.withLock {
            defer { lobbyEntered = true }
            return !lobbyEntered
        }
        guard first else { return }
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            waitForAddresses()
            guard let host = lock.withLock({ closed ? nil : hostLobbyID }) else { return }
            let candidates = candidateList()
            Task {
                await self.lobby.signal(to: host, ["kind": "hello", "candidates": candidates, "v": Self.lobbyVersion])
                self.lock.withLock { self.helloSignalAt = Self.now + 0.3 }
            }
        }
    }

    /// A joiner's status (message 23): checking, ready, missing, file, bios or old; the builds it can run for the console,
    /// its own default first; the system file it lacks. Sent after hello and whenever it changes.
    func setLobbyStatus(_ status: String, builds: [String], need: String? = nil) {
        lock.withLock {
            var json: [String: Any] = ["status": status, "builds": builds, "device": "iphone"]
            if let need { json["need"] = need }
            guard let data = try? JSONSerialization.data(withJSONObject: json) else { return }
            let message = [Self.msgStatus] + [UInt8](data)
            ownStatus = message
            ownStatusName = status
            if helloSent, let host = peers[0] { host.outbox.append(message) }
        }
    }

    /// The host's Start (or Restart with everyone, on a large console that has begun): everyone waiting who is ready
    /// comes into the game. Nil once started; otherwise why not, in words.
    func startFromLobby() -> String? {
        lock.withLock {
            guard isHost, !closed else { return nil }
            let waiting = peers.compactMap { $0 }.filter { $0.hello && !$0.admitted }
            if waiting.isEmpty { return "No one is waiting to play yet.".localized }
            if let late = waiting.first(where: { $0.lobbyStatus != "ready" }) {
                return String(format: "%@ isn't ready yet.".localized, late.name)
            }
            // This phone has one build per console: the room plays on it, and everyone must list it.
            guard let own = game?.build else { return "This console can't be played from the lobby yet.".localized }
            let lacking = waiting.filter { peer in !peer.builds.contains { $0.caseInsensitiveCompare(own) == .orderedSame } }
            if !lacking.isEmpty {
                return String(format: "%@ and you have no emulator in common for this console.".localized,
                              lacking.map(\.name).joined(separator: ", "))
            }
            roomBuild = own
            roomStarted = true
            if isLarge { matchStarted = true }
            for peer in waiting { peer.admitted = true }
            roomLog("starting from the lobby on %@ with %@", own, waiting.map(\.name).joined(separator: ", "))
            broadcastLobby()
            notice(String(format: (isLarge ? "Starting the match with %@…" : "Sending the game to %@…").localized,
                          waiting.map(\.name).joined(separator: ", ")))
            resync()
            lobbyChanged(false)
            return nil
        }
    }

    /// The host takes a player out of the lobby (message 18). Not someone already in the game.
    func removeFromLobby(slot: Int) {
        lock.withLock {
            guard isHost, slot > 0, slot < Self.maxPlayers, let peer = peers[slot], !peer.inGame else { return }
            roomLog("%@ was taken out of the lobby", peer.name)
            // As the PC and Android: the lobby's "full" with why, then an 18 leave.
            let id = peer.lobbyID
            Task { await self.lobby.signal(to: id, ["kind": "full", "why": "The host removed you from the room."]) }
            goodbye(peer)
            peers[slot] = nil
            broadcastLobby()
            lobbyChanged(false)
        }
    }

    /// The host first, then everyone who said hello, by seat. Holding `lock`.
    private func hostLobbyPlayers() -> [LobbyPlayer] {
        [LobbyPlayer(seat: 1, name: name, device: "iphone", status: "ready", inGame: true)]
            + peers.compactMap { $0 }.filter(\.hello).sorted { $0.slot < $1.slot }.map {
                LobbyPlayer(seat: $0.slot + 1, name: $0.name, device: $0.device, status: $0.lobbyStatus, inGame: $0.inGame)
            }
    }

    /// Message 22 to everyone seated. Holding `lock`.
    private func broadcastLobby() {
        guard isHost else { return }
        let players: [[String: Any]] = hostLobbyPlayers().map {
            ["seat": $0.seat, "name": $0.name, "device": $0.device, "status": $0.status]
        }
        let json: [String: Any] = ["players": players, "build": roomBuild.map { $0 as Any } ?? NSNull()]
        guard let data = try? JSONSerialization.data(withJSONObject: json) else { return }
        let message = [Self.msgLobby] + [UInt8](data)
        for case let peer? in peers where peer.hello && !peer.legacy { peer.outbox.append(message) }
    }

    private func lobbyChanged(_ newcomer: Bool) {
        DispatchQueue.main.async { [weak self] in self?.onLobbyChanged?(newcomer) }
    }

    // MARK: What the player sees

    /// One seat of the lobby's player list (message 22).
    struct LobbyPlayer: Equatable {
        var seat: Int
        var name: String
        var device: String
        var status: String
        /// The host's own view: this player is in the game now.
        var inGame = false
    }

    struct Status: Equatable {
        var code: String
        var isHost: Bool
        var localSlot: Int
        /// The lobby: everyone seated, the room's build once started, and whether the host has pressed Start.
        var lobby: [LobbyPlayer] = []
        var roomBuild: String?
        var started = false
        var large = false
        /// A joiner: its own status as it last told the host.
        var ownStatus = "checking"
        /// The other players in the game now, by name.
        var others: [String]
        /// The worst round trip to another player, in milliseconds.
        var roundTrip: Double?
        var delay: Int
        var syncing: Bool
        var closed: Bool
    }

    func status() -> Status {
        lock.withLock {
            let inGame = peers.compactMap { $0 }.filter { isHost ? $0.inGame : $0.path != nil }
            let trips = inGame.map(\.rtt).filter { $0 >= 0 }
            var value = Status(code: code, isHost: isHost, localSlot: localSlot, others: inGame.map(\.name), roundTrip: trips.max(),
                               delay: delay, syncing: syncing, closed: closed)
            value.lobby = isHost ? hostLobbyPlayers() : lobbyPlayers
            value.roomBuild = roomBuild
            value.started = isHost ? roomStarted : admittedLocal
            value.large = isLarge
            value.ownStatus = ownStatusName
            return value
        }
    }

    var isClosed: Bool { lock.withLock { closed } }

    // MARK: Lobby

    private func onLobby(_ message: [String: Any]) {
        let type = message["t"] as? String ?? ""
        switch type {
        case "joined":
            lock.withLock {
                for server in message["iceServers"] as? [[String: Any]] ?? [] {
                    let urls: [String] = (server["urls"] as? [String]) ?? [(server["urls"] as? String) ?? ""]
                    for url in urls {
                        let lower = url.lowercased()
                        if lower.hasPrefix("stun:") { stunURLs.append(url) } else if lower.hasPrefix("turn:") {
                            turnServers.append((url, server["username"] as? String ?? "", server["credential"] as? String ?? ""))
                        }
                    }
                }
                if !isHost { hostLobbyID = message["host"] as? String }
            }
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in self?.gatherAddresses() }
        case "peer" where isHost:
            let id = message["id"] as? String ?? ""
            let name = message["name"] as? String ?? "Player"
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in self?.welcome(lobbyID: id, name: name) }
        case "left" where isHost:
            lock.withLock {
                // Gone before answering: the place is free again. Once connected, the game's own packets decide.
                if let id = message["id"] as? String,
                   let peer = peers.compactMap({ $0 }).first(where: { $0.lobbyID == id && $0.path == nil && $0.candidates.isEmpty }) {
                    peers[peer.slot] = nil
                }
            }
        case "left" where !isHost:
            lock.withLock {
                if message["id"] as? String == hostLobbyID && peers[0]?.path == nil { end("The host left".localized) }
            }
        case "full":
            gameKnown.finish(.failure(PCNetplayError("That room is full".localized)))
        case "signal":
            if let data = message["data"] as? [String: Any] { onSignal(from: message["from"] as? String ?? "", data) }
        default:
            break
        }
    }

    private func welcome(lobbyID: String, name: String) {
        // Everyone takes a seat in the lobby, even while a large console's match runs: they wait there for the next one.
        let slot: Int? = lock.withLock {
            guard !closed, let free = (1..<Self.maxPlayers).first(where: { peers[$0] == nil }) else { return nil }
            peers[free] = Peer(slot: free, lobbyID: lobbyID, name: name)
            return free
        }
        guard let slot else {
            Task { await self.lobby.signal(to: lobbyID, ["kind": "full"]) }
            return
        }
        notice(String(format: "%@ is joining…".localized, name))
        waitForAddresses()
        // The host's core options are known once its game runs.
        if !lock.withLock({ attachedOnce }), gameAttached.wait(timeout: .now() + 30) == .success { gameAttached.signal() }
        let welcome: [String: Any]? = lock.withLock {
            guard !closed, attachedOnce, let game, peers[slot]?.lobbyID == lobbyID else { return nil }
            return ["kind": "welcome", "v": Self.lobbyVersion, "slot": slot, "token": NSNumber(value: token), "game": game.json,
                    "candidates": candidateList(), "host": self.name]
        }
        guard let welcome else { return }
        Task { await self.lobby.signal(to: lobbyID, welcome) }
    }

    private func onSignal(from: String, _ data: [String: Any]) {
        var permit: [PCEndpoint]?
        lock.lock()
        let kind = data["kind"] as? String ?? ""
        switch kind {
        case "welcome" where !isHost:
            hostLobbyID = from
            let host = Peer(slot: 0, lobbyID: from, name: data["host"] as? String ?? "Host")
            host.candidates = Self.parseCandidates(data["candidates"])
            host.probingUntil = Self.now + 25
            let slot = (data["slot"] as? NSNumber)?.intValue ?? 1
            localSlot = slot >= 1 && slot < Self.maxPlayers ? slot : 1
            token = (data["token"] as? NSNumber)?.int32Value ?? 0
            welcomeVersion = (data["v"] as? NSNumber)?.intValue ?? 1
            peers[0] = host
            names[0] = host.name
            names[localSlot] = name
            permit = host.candidates
            if awaitingWelcome {
                // The host started again on a build this device has: the same slot, a new token.
                awaitingWelcome = false
                if let found = PCNetplayGame(json: data["game"]) {
                    game = found
                    let next = onSecondWelcome
                    DispatchQueue.main.async { next?(found) }
                }
            } else if let found = PCNetplayGame(json: data["game"]) {
                game = found
                gameKnown.finish(.success(found))
            } else {
                gameKnown.finish(.failure(PCNetplayError("The host's game couldn't be read".localized)))
            }
        case "full" where !isHost:
            // A host can say why: no emulator in common for this console, for one.
            let why = (data["why"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "That room is full".localized
            gameKnown.finish(.failure(PCNetplayError(why)))
        case "hello" where isHost:
            let legacy = ((data["v"] as? NSNumber)?.intValue ?? 1) < Self.lobbyVersion
            if legacy, isLarge, matchStarted, let peer = peers.compactMap({ $0 }).first(where: { $0.lobbyID == from }) {
                // An app from before the lobby, as before: a large console's match that has begun takes nobody in.
                peers[peer.slot] = nil
                let refusal: [String: Any] = ["kind": "full", "why": "The match has begun. Ask the host to start again to join."]
                Task { await self.lobby.signal(to: from, refusal) }
            } else if let peer = peers.compactMap({ $0 }).first(where: { $0.lobbyID == from }) {
                // An app from before the lobby plays as it did: its hello starts the game (or resyncs it) at once.
                peer.legacy = legacy
                peer.signalled = true
                roomLog("%@ said hello%@", peer.name, legacy ? " (an app from before the lobby)" : "")
                let held = peer.held
                peer.held = []
                for message in held { onReliable(peer, message) }
                peer.candidates = Self.parseCandidates(data["candidates"])
                peer.probingUntil = Self.now + 25
                permit = peer.candidates
            }
        case "no" where isHost:
            if let peer = peers.compactMap({ $0 }).first(where: { $0.lobbyID == from }) {
                roomLog("%@ declined: %@ (%@)", peer.name, data["why"] as? String ?? "", data["code"] as? String ?? "")
                peers[peer.slot] = nil
                if data["code"] as? String == "core" {
                    // This phone has one build per console, so it can't change to theirs.
                    notice(String(format: "%@'s device and yours have no emulator in common for this console.".localized, peer.name))
                } else {
                    notice(String(format: "%@ can't join: %@".localized, peer.name, data["why"] as? String ?? ""))
                }
            }
        default:
            break
        }
        lock.unlock()
        if let permit {
            let socket = socket
            DispatchQueue.global(qos: .userInitiated).async { socket.permit(permit.filter(\.isPublic)) }
        }
    }

    private func waitForAddresses() {
        if lock.withLock({ addressesDone }) { return }
        if addressesReady.wait(timeout: .now() + 8) == .success { addressesReady.signal() }
    }

    /// This phone's addresses: on its own networks, as the internet sees it (STUN), and its relay (TURN).
    private func gatherAddresses() {
        let (stuns, turns) = lock.withLock { (stunURLs, turnServers) }
        let group = DispatchGroup()
        let socket = socket
        for url in stuns.prefix(2) {
            group.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                if let server = PCNetSocket.resolve(url) { socket.map(server) }
                group.leave()
            }
        }
        for turn in turns {
            guard let server = PCNetSocket.resolve(turn.url) else { continue }
            group.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                let relay = socket.allocate(server, username: turn.user, password: turn.password)
                roomLog("%@", relay != nil ? "relay ready" : "the relay didn't answer")
                group.leave()
            }
            break
        }
        _ = group.wait(timeout: .now() + 6)
        let first: Bool = lock.withLock {
            defer { addressesDone = true }
            return !addressesDone
        }
        // Left signalled, so every later wait goes straight through.
        if first { addressesReady.signal() }
    }

    private func candidateList() -> [String] {
        var list = socket.localEndpoints().map(\.description)
        if let mapped = socket.mappedEndpoint { list.append(mapped.description) }
        if let relayed = socket.relayedEndpoint { list.append(relayed.description) }
        return list
    }

    private static func parseCandidates(_ value: Any?) -> [PCEndpoint] {
        var found: [PCEndpoint] = []
        for item in value as? [Any] ?? [] {
            guard let text = item as? String, let endpoint = PCEndpoint(parsing: text), !found.contains(endpoint) else { continue }
            found.append(endpoint)
        }
        return found
    }

    // MARK: Packets

    private func makePacket(_ kind: UInt8, extra: Int) -> [UInt8] {
        var packet = [UInt8](repeating: 0, count: 7 + extra)
        packet[0] = Self.mark
        packet[1] = kind
        packet[2] = UInt8(truncatingIfNeeded: localSlot)
        PCBytes.put(token, into: &packet, at: 3)
        return packet
    }

    private func send(_ peer: Peer, _ packet: [UInt8]) {
        if let path = peer.path { socket.send(to: path, viaRelay: peer.relay, packet) }
    }

    /// Ticks of 100 ns, as .NET counts them; only this side reads its own back from a pong.
    private static func ticks() -> Int64 { Int64(DispatchTime.now().uptimeNanoseconds / 100) }

    private func onPacket(from: PCEndpoint, relayed: Bool, _ data: [UInt8]) {
        guard data.count >= 7, data[0] == Self.mark else { return }
        lock.lock()
        defer { lock.unlock() }
        guard !closed else { return }
        let kind = data[1]
        let slot = Int(data[2])
        guard slot < Self.maxPlayers, PCBytes.int32(data, 3) == token else { return }
        guard let peer = isHost ? peers[slot] : peers[0], !(isHost && slot == 0), !(!isHost && slot != 0) else { return }
        peer.lastHeard = Self.now
        // A direct path beats the relay; otherwise the first path that answers is kept.
        if kind == Self.kindProbe || kind == Self.kindProbeAck, peer.path == nil || (peer.relay && !relayed) {
            let first = peer.path == nil
            peer.path = from
            peer.relay = relayed
            roomLog("%@ %@ %@", first ? "connected to" : "found a direct path to", peer.name, relayed ? "through the relay" : "directly")
        }
        let body = Array(data[7...])
        switch kind {
        case Self.kindProbe:
            socket.send(to: from, viaRelay: relayed, makePacket(Self.kindProbeAck, extra: 0))
            if !isHost && !helloSent && helloSignalReady { sendHello(peer) }
        case Self.kindProbeAck:
            if !isHost && !helloSent && helloSignalReady { sendHello(peer) }
        case Self.kindPing where body.count >= 8:
            var pong = makePacket(Self.kindPong, extra: 8)
            pong.replaceSubrange(7..<15, with: body[0..<8])
            send(peer, pong)
        case Self.kindPong where body.count >= 8:
            let rtt = Double(Self.ticks() - PCBytes.int64(body, 0)) / 10_000
            if rtt >= 0 && rtt < 5000 { peer.rtt = peer.rtt < 0 ? rtt : peer.rtt * 0.8 + rtt * 0.2 }
        case Self.kindAck where body.count >= 4:
            peer.unacked[Int(PCBytes.int32(body, 0))] = nil
        case Self.kindReliable where body.count >= 4:
            let seq = Int(PCBytes.int32(body, 0))
            var ack = makePacket(Self.kindAck, extra: 4)
            PCBytes.put(Int32(truncatingIfNeeded: seq), into: &ack, at: 7)
            send(peer, ack)
            if seq < peer.receiveNext || seq > peer.receiveNext + 4096 { break }
            peer.early[seq] = Array(body[4...])
            while let next = peer.early.removeValue(forKey: peer.receiveNext) {
                peer.receiveNext += 1
                onReliable(peer, next)
                if closed { return }
            }
        case Self.kindInputs:
            onInputs(peer, body)
        default:
            break
        }
    }

    /// Holding `lock`. The probes keep coming, so a hello put off here goes out with a later one.
    private var helloSignalReady: Bool { helloSignalAt > 0 && Self.now >= helloSignalAt }

    private func sendHello(_ host: Peer) {
        helloSent = true
        host.outbox.append([Self.msgHello] + Array(name.utf8))
        if lobbyEntered {
            // The lobby: a seat, then this device's status.
            if let ownStatus { host.outbox.append(ownStatus) }
            notice(String(format: "Connected to %@. Waiting in the lobby…".localized, host.name))
            return
        }
        notice(String(format: (host.relay ? "Connected to %@ through the relay. Receiving the game…" : "Connected to %@. Receiving the game…").localized, host.name))
    }

    private func onReliable(_ peer: Peer, _ message: [UInt8]) {
        guard let type = message.first else { return }
        if isHost && !peer.signalled && (type == Self.msgHello || type == Self.msgStatus) {
            peer.held.append(message)
            return
        }
        let body = Array(message.dropFirst())
        switch type {
        case Self.msgHello where isHost && peer.legacy:
            // An app from before the lobby, exactly as before: it comes into the game at once.
            peer.hello = true
            peer.admitted = true
            peer.lobbyStatus = "ready"
            peer.name = String(decoding: body, as: UTF8.self)
            names[peer.slot] = peer.name
            roomStarted = true
            if roomBuild == nil { roomBuild = game?.build }
            if isLarge {
                // Everyone starts the match together (online-cores.md section 4).
                matchStarted = true
                notice(String(format: "%@ joined. Starting the match…".localized, peer.name))
            } else {
                notice(String(format: "%@ joined. Sending the game…".localized, peer.name))
            }
            broadcastLobby()
            resync()
            lobbyChanged(false)
        case Self.msgHello where isHost:
            // Hello only takes a seat in the lobby (section 7): the host's Start lets everyone in together.
            peer.hello = true
            peer.name = String(decoding: body, as: UTF8.self)
            names[peer.slot] = peer.name
            notice(String(format: "%@ is in the lobby".localized, peer.name))
            broadcastLobby()
            lobbyChanged(true)
        case Self.msgStatus where isHost:
            guard let json = (try? JSONSerialization.jsonObject(with: Data(body))) as? [String: Any] else { break }
            peer.lobbyStatus = json["status"] as? String ?? "checking"
            // At most 16 labels, each a valid build (section 7, as the PC and Android read them).
            peer.builds = Array(((json["builds"] as? [Any])?.compactMap { $0 as? String } ?? [])
                .filter { $0.count > 2 && $0.count <= 128 && $0.contains("@") }.prefix(16))
            peer.device = json["device"] as? String ?? ""
            // A small console that has begun takes a late joiner as soon as it is ready on the room's build.
            if roomStarted, !isLarge, peer.hello, !peer.admitted, peer.lobbyStatus == "ready", let build = roomBuild,
               peer.builds.contains(where: { $0.caseInsensitiveCompare(build) == .orderedSame }) {
                peer.admitted = true
                notice(String(format: "%@ joined. Sending the game…".localized, peer.name))
                resync()
            }
            broadcastLobby()
            lobbyChanged(false)
        case Self.msgLobby where !isHost:
            guard let json = (try? JSONSerialization.jsonObject(with: Data(body))) as? [String: Any] else { break }
            lobbyPlayers = ((json["players"] as? [Any]) ?? []).compactMap { item in
                guard let entry = item as? [String: Any], let seat = (entry["seat"] as? NSNumber)?.intValue else { return nil }
                return LobbyPlayer(seat: seat, name: entry["name"] as? String ?? "Player", device: entry["device"] as? String ?? "",
                                   status: entry["status"] as? String ?? "checking")
            }
            roomBuild = json["build"] as? String
            lobbyChanged(false)
        case Self.msgBegin where !isHost && body.count >= 12:
            generation = PCBytes.int32(body, 0)
            stateLength = Int(PCBytes.int32(body, 4))
            chunkCount = Int(PCBytes.int32(body, 8))
            chunks = [:]
            startClock = nil
            restartFor = nil
            pendingState = nil
            syncing = true
            active = true
            admitIntoGame()
        case Self.msgStart where !isHost && body.count >= 20:
            // A large console's match (online-cores.md section 4): the host's saves follow as chunks, then this device
            // starts the game again from cold with them.
            generation = PCBytes.int32(body, 0)
            stateLength = Int(PCBytes.int32(body, 4))
            chunkCount = Int(PCBytes.int32(body, 8))
            let clock = PCBytes.int64(body, 12)
            guard (0...Self.maxPackage).contains(stateLength), (0...(Self.maxPackage / Self.chunkSize + 1024)).contains(chunkCount) else {
                end("The host's game can't be read".localized)
                return
            }
            pendingState = nil
            restartFor = nil
            syncing = true
            active = true
            admitIntoGame()
            if chunkCount == 0 {
                // An empty package: no saves to start from.
                guard stateLength == 0 else {
                    end("The host's game can't be read".localized)
                    return
                }
                chunks = nil
                startClock = nil
                restartFor = (generation, [], clock)
            } else {
                chunks = [:]
                startClock = clock
            }
        case Self.msgChunk where !isHost && body.count >= 8 && chunks != nil:
            guard PCBytes.int32(body, 0) == generation else { break }
            let index = Int(PCBytes.int32(body, 4))
            guard index >= 0, index < chunkCount else { break }
            chunks?[index] = Array(body[8...])
            guard let pieces = chunks, pieces.count == chunkCount else { break }
            var packed: [UInt8] = []
            for index in 0..<chunkCount { packed += pieces[index] ?? [] }
            chunks = nil
            guard let state = PCZlib.decompress(packed, length: stateLength) else {
                end("The host's game didn't arrive whole".localized)
                return
            }
            if let clock = startClock {
                startClock = nil
                guard let files = Self.unpack(state) else {
                    end("The host's saves can't be read".localized)
                    return
                }
                restartFor = (generation, files, clock)
            } else {
                pendingState = state
            }
        case Self.msgReady where isHost && body.count >= 4:
            if PCBytes.int32(body, 0) == generation {
                peer.ready = true
                maybeGo()
            }
        case Self.msgGo where !isHost && body.count >= 6:
            guard PCBytes.int32(body, 0) == generation else { break }
            let newDelay = Int(body[4])
            let mask = Int(body[5])
            var at = 6
            for slot in 0..<Self.maxPlayers {
                if mask & (1 << slot) == 0 || at >= body.count { continue }
                let length = min(Int(body[at]), body.count - at - 1)
                at += 1
                names[slot] = String(decoding: body[at..<(at + max(0, length))], as: UTF8.self)
                at += max(0, length)
            }
            resetInputs(delay: newDelay, mask: mask)
            syncing = false
            notice(String(format: "Playing with %@ · you're Player %d".localized, others().joined(separator: ", "), localSlot + 1))
        case Self.msgCheck where !isHost && body.count >= 16 && !checksMemory,
             Self.msgMemory where !isHost && body.count >= 16 && checksMemory:
            guard PCBytes.int32(body, 0) == generation else { break }
            let at = Int(PCBytes.int32(body, 4))
            hostChecks[at] = Array(body[8..<16])
            compare(at)
        case Self.msgResync where isHost:
            guard !syncing else { break }
            // Differing at one check after the other, from the first: sending it didn't help.
            let helped = frame - peer.differed > Self.checkEvery * 3 / 2
            peer.differed = frame
            if Self.now - lastResync > 3, peer.patience.allows(helped: helped, now: Self.now) {
                roomLog("%@'s game drifted; sending it again", peer.name)
                resync()
            }
        case Self.msgLeave where !isHost && lobbyEntered && !admittedLocal:
            end("The host removed you from the room.".localized)
        case Self.msgLeave:
            drop(peer, String(format: "%@ left".localized, peer.name))
        default:
            break
        }
    }

    /// A lobby joiner's first 12 begin or 20 start: its game opens now. Holding `lock`.
    private func admitIntoGame() {
        guard lobbyEntered, !admittedLocal else { return }
        admittedLocal = true
        DispatchQueue.main.async { [weak self] in self?.onAdmitted?() }
    }

    private func others() -> [String] {
        (0..<Self.maxPlayers).filter { activeMask & (1 << $0) != 0 && $0 != localSlot }.map { names[$0] ?? "Player" }
    }

    // MARK: Lockstep

    private func index(_ player: Int, _ slot: Int) -> Int { player * Self.ring + slot }

    /// Starts again from frame 0 with everyone's first `delay` frames empty.
    private func resetInputs(delay newDelay: Int, mask: Int) {
        delay = newDelay
        activeMask = mask
        frame = 0
        for at in frameOf.indices { frameOf[at] = -1 }
        for f in 0..<newDelay {
            let i = f % Self.ring
            maskOf[i] = mask
            for p in 0..<Self.maxPlayers where mask & (1 << p) != 0 {
                frameOf[index(p, i)] = f
                buttons[index(p, i)] = 0
                for a in 0..<4 { axes[index(p, i) * 4 + a] = 0 }
            }
        }
        confirmed = newDelay - 1
        nextLocal = newDelay
        for case let peer? in peers {
            peer.theyHave = newDelay - 1
            peer.weHave = newDelay - 1
            peer.differed = 0
        }
        localChecks.removeAll()
        hostChecks.removeAll()
        memoryHash = Insecure.SHA1()
        memoryTaken = -1
        // A long send isn't counted against the players once the game goes on.
        stalledSince = nil
        stallNoticed = false
    }

    /// The host: everyone's game is sent again (someone joined, left, or a game drifted). Its game waits until all have it.
    private func resync() {
        lastResync = Self.now
        generation &+= 1
        syncing = true
        wantState = true
        selfReady = false
        for case let peer? in peers where peer.hello && peer.admitted {
            peer.ready = false
            peer.inGame = true
        }
    }

    private func sendState(_ state: [UInt8]) {
        let packed = PCZlib.compress(state)
        let count = max(1, (packed.count + Self.chunkSize - 1) / Self.chunkSize)
        for case let peer? in peers where peer.inGame {
            var begin = [UInt8](repeating: 0, count: 13)
            begin[0] = Self.msgBegin
            PCBytes.put(generation, into: &begin, at: 1)
            PCBytes.put(Int32(truncatingIfNeeded: state.count), into: &begin, at: 5)
            PCBytes.put(Int32(truncatingIfNeeded: count), into: &begin, at: 9)
            peer.outbox.append(begin)
            for index in 0..<count {
                let start = index * Self.chunkSize
                let length = max(0, min(Self.chunkSize, packed.count - start))
                var chunk = [UInt8](repeating: 0, count: 9)
                chunk[0] = Self.msgChunk
                PCBytes.put(generation, into: &chunk, at: 1)
                PCBytes.put(Int32(truncatingIfNeeded: index), into: &chunk, at: 5)
                if length > 0 { chunk += packed[start..<(start + length)] }
                peer.outbox.append(chunk)
            }
        }
        roomLog("sending the game (%d KB, %d KB packed)", state.count / 1024, packed.count / 1024)
        maybeGo()
    }

    /// The host of a large console: its saves and the clock go to everyone as message 20 and its chunks, and its own game
    /// starts again from cold with them too (online-cores.md section 4, "20 start, exactly"). Emulation thread.
    private func startMatch(_ host: PCNetplayHost, taken: Int32) {
        let files = host.pcNetplaySavePackage()
        let whole = Self.pack(files)
        let clock = Int64(Date().timeIntervalSince1970)
        lock.lock()
        defer { lock.unlock() }
        guard !closed, taken == generation else { return }
        guard let whole, whole.count <= Self.maxPackage else {
            // Nobody can start this match: the others are let go, and the room is open again.
            for case let peer? in peers {
                goodbye(peer)
                peers[peer.slot] = nil
            }
            matchStarted = false
            roomStarted = false
            resetInputs(delay: 0, mask: 1)
            syncing = false
            notice("This game's saves are too large to start a match with".localized)
            return
        }
        let packed: [UInt8] = whole.isEmpty ? [] : PCZlib.compress(whole)
        let count = whole.isEmpty ? 0 : (packed.count + Self.chunkSize - 1) / Self.chunkSize
        for case let peer? in peers where peer.inGame {
            var start = [UInt8](repeating: 0, count: 21)
            start[0] = Self.msgStart
            PCBytes.put(generation, into: &start, at: 1)
            PCBytes.put(Int32(truncatingIfNeeded: whole.count), into: &start, at: 5)
            PCBytes.put(Int32(truncatingIfNeeded: count), into: &start, at: 9)
            PCBytes.put(clock, into: &start, at: 13)
            peer.outbox.append(start)
            for index in 0..<count {
                let from = index * Self.chunkSize
                let length = min(Self.chunkSize, packed.count - from)
                var chunk = [UInt8](repeating: 0, count: 9)
                chunk[0] = Self.msgChunk
                PCBytes.put(generation, into: &chunk, at: 1)
                PCBytes.put(Int32(truncatingIfNeeded: index), into: &chunk, at: 5)
                chunk += packed[from..<(from + length)]
                peer.outbox.append(chunk)
            }
        }
        roomLog("starting the match (%d files, %d KB, %d KB packed)", files.count, whole.count / 1024, packed.count / 1024)
        restartFor = (taken, files, clock)
    }

    /// The game has started again for a large console's match, and waits before its first frame: the host counts itself
    /// ready, a joiner tells the host. Any thread.
    func matchRestarted(_ at: Int32) {
        lock.withLock {
            guard !closed, at == generation else { return }
            if isHost {
                selfReady = true
                maybeGo()
            } else {
                var ready = [UInt8](repeating: 0, count: 5)
                ready[0] = Self.msgReady
                PCBytes.put(at, into: &ready, at: 1)
                peers[0]?.outbox.append(ready)
            }
        }
    }

    /// The game couldn't start again for a large console's match. Any thread.
    func matchFailed() {
        lock.withLock { end("This game can't be started again for a match".localized) }
    }

    /// A large console's save package: for each file, a name length (byte), the name (UTF-8), its size (UInt32,
    /// little-endian) and its bytes. Nil when a name doesn't fit.
    static func pack(_ files: [(name: String, data: Data)]) -> [UInt8]? {
        var out: [UInt8] = []
        for file in files {
            let label = Array(file.name.utf8)
            guard (1...255).contains(label.count), file.data.count <= Int(UInt32.max) else { return nil }
            out.append(UInt8(label.count))
            out += label
            let size = UInt32(file.data.count)
            out += [UInt8(size & 0xFF), UInt8(size >> 8 & 0xFF), UInt8(size >> 16 & 0xFF), UInt8(size >> 24 & 0xFF)]
            out += file.data
        }
        return out
    }

    /// The files of a save package, or nil when it isn't one: a name with a slash, a backslash or "..", or cut short.
    static func unpack(_ data: [UInt8]) -> [(name: String, data: Data)]? {
        var files: [(name: String, data: Data)] = []
        var at = 0
        while at < data.count {
            let length = Int(data[at])
            at += 1
            guard length > 0, data.count - at >= length + 4 else { return nil }
            let name = String(decoding: data[at..<(at + length)], as: UTF8.self)
            at += length
            guard !name.contains("/"), !name.contains("\\"), !name.contains("..") else { return nil }
            let size = Int(UInt32(bitPattern: PCBytes.int32(data, at)))
            at += 4
            guard size <= data.count - at else { return nil }
            // A name given twice keeps its first place and its last bytes, as Android's map does.
            let bytes = Data(data[at..<(at + size)])
            if let index = files.firstIndex(where: { $0.name == name }) { files[index].data = bytes } else { files.append((name, bytes)) }
            at += size
        }
        return files
    }

    /// A goodbye, sent three times without waiting for an answer.
    private func goodbye(_ peer: Peer) {
        guard peer.path != nil else { return }
        var packet = makePacket(Self.kindReliable, extra: 5)
        PCBytes.put(Int32(truncatingIfNeeded: peer.sendSeq + peer.outbox.count), into: &packet, at: 7)
        packet[11] = Self.msgLeave
        for _ in 0..<3 { send(peer, packet) }
    }

    private func maybeGo() {
        guard isHost, !wantState, syncing, !peers.contains(where: { $0 != nil && $0!.inGame && !$0!.ready }) else { return }
        // A large console's host goes too only once its own game has started again.
        if isLarge && !selfReady { return }
        var mask = 1
        for case let peer? in peers where peer.inGame { mask |= 1 << peer.slot }
        let frameMs = 1000 / max(1, fps)
        let worst = peers.compactMap { $0 }.filter(\.inGame).map { $0.rtt < 0 ? 60 : $0.rtt }.max() ?? 0
        let newDelay = mask == 1 ? 0 : min(8, max(2, Int((worst / 2 / frameMs).rounded(.up)) + 2))
        var list: [UInt8] = []
        for slot in 0..<Self.maxPlayers where mask & (1 << slot) != 0 {
            let bytes = Array(Array((names[slot] ?? "Player").utf8).prefix(60))
            list.append(UInt8(bytes.count))
            list += bytes
        }
        for case let peer? in peers where peer.inGame {
            var go = [UInt8](repeating: 0, count: 7)
            go[0] = Self.msgGo
            PCBytes.put(generation, into: &go, at: 1)
            go[5] = UInt8(newDelay)
            go[6] = UInt8(truncatingIfNeeded: mask)
            peer.outbox.append(go + list)
        }
        resetInputs(delay: newDelay, mask: mask)
        syncing = false
        if mask != 1 {
            let joined = others().joined(separator: ", ")
            notice(newDelay > 3 ? String(format: "Playing with %@ · %d frames of input delay".localized, joined, newDelay)
                                : String(format: "Playing with %@".localized, joined))
        }
    }

    /// Called by the emulation thread before each frame. Takes or loads the game's state when netplay asks, sends this
    /// phone's buttons, and says whether every player's buttons for the next frame are here (then `frameInputs` has
    /// them). True with nothing to do once the session has closed: the game then goes on alone.
    func beforeFrame(_ host: PCNetplayHost) -> Bool {
        var take = false
        var large = false
        var load: [UInt8]?
        var loading: Int32 = 0
        do {
            lock.lock()
            defer { lock.unlock() }
            if closed || !active { return true }
            fps = host.pcNetplayFps
            take = isHost && wantState
            large = isLarge
            wantState = false
            load = pendingState
            loading = generation
            pendingState = nil
        }
        if take && large {
            // A large console: the host's saves and clock for everyone, and its own game starts again too.
            startMatch(host, taken: loading)
        } else if take {
            let state = host.pcNetplayWithoutInput { host.pcNetplaySerialize() }
            // The host loads the very state it sends: a core keeps a little out of its states (sound timing), so a game
            // that only sent its state would start from a slightly different one than its friends'.
            if let state { _ = host.pcNetplayWithoutInput { host.pcNetplayUnserialize(state) } }
            lock.lock()
            if let state {
                sendState([UInt8](state))
            } else {
                notice("This game can't be played online: it has no save states".localized)
                for case let peer? in peers { drop(peer, "") }
                syncing = false
            }
            lock.unlock()
        }
        if let load {
            let loaded = host.pcNetplayWithoutInput { host.pcNetplayUnserialize(Data(load)) }
            lock.lock()
            defer { lock.unlock() }
            if !loaded {
                end("The host's game didn't load on this iPhone".localized)
                return true
            }
            var ready = [UInt8](repeating: 0, count: 5)
            ready[0] = Self.msgReady
            // The one that was loaded: a newer one may have begun to arrive meanwhile.
            PCBytes.put(loading, into: &ready, at: 1)
            peers[0]?.outbox.append(ready)
        }
        // A large console's match: this game starts again from cold (the app restarts it, then `matchRestarted`).
        let starting: (generation: Int32, files: [(name: String, data: Data)], clock: Int64)? = lock.withLock {
            defer { restartFor = nil }
            return closed ? nil : restartFor
        }
        if let starting {
            let start = onMatchStart
            DispatchQueue.main.async { start?(starting.generation, starting.files, starting.clock) }
        }
        var checkAt = -1
        do {
            lock.lock()
            defer { lock.unlock() }
            if !active { return true }
            if syncing { return stalled() }
            if frame > 0 && frame % stateEvery == 0 && activeMask != 1 && !checksMemory && localChecks[frame] == nil {
                checkAt = frame
            }
        }
        // A fingerprint of the game every few seconds, to find drift.
        let fingerprint = checkAt >= 0 ? host.pcNetplaySerialize() : nil
        lock.lock()
        defer { lock.unlock() }
        if !active { return true }
        if syncing { return stalled() }
        if checkAt == frame, let fingerprint {
            let hash = Array(Insecure.SHA1.hash(data: fingerprint).prefix(8))
            localChecks[frame] = hash
            if isHost { sendCheck(frame, hash, kind: Self.msgCheck) } else { compare(frame) }
        }
        // This phone's buttons for `delay` frames from now (once per frame).
        if nextLocal <= frame + delay {
            let input = host.pcNetplayLocalInput()
            // Buttons 0-15 and the shared keypad, 16-27, or the GameCube's triggers, 16-31 (kestrel-android
            // docs/online-cores.md, section 3).
            let pressed = triggersInButtons ? Self.withTriggers(input) : Int32(bitPattern: input.buttons & 0x0FFF_FFFF)
            while nextLocal <= frame + delay {
                let i = index(localSlot, nextLocal % Self.ring)
                frameOf[i] = nextLocal
                buttons[i] = pressed
                axes[i * 4] = input.leftX
                axes[i * 4 + 1] = input.leftY
                axes[i * 4 + 2] = input.rightX
                axes[i * 4 + 3] = input.rightY
                nextLocal += 1
            }
            if isHost { confirm() }
            sendInputs()
        }
        if frame > confirmed { return stalled() }
        let at = frame % Self.ring
        let mask = maskOf[at]
        for p in 0..<Self.maxPlayers {
            let present = mask & (1 << p) != 0 && frameOf[index(p, at)] == frame
            current[p] = present ? buttons[index(p, at)] : 0
            for a in 0..<4 { currentAxes[p * 4 + a] = present ? axes[index(p, at) * 4 + a] : 0 }
        }
        if stalledSince != nil {
            stalledSince = nil
            stallNoticed = false
        }
        if checksMemory && activeMask != 1 && memoryTaken != frame { takeMemory(host) }
        return true
    }

    /// The buttons and sticks the game sees on each port this frame (after `beforeFrame` said yes).
    func frameInputs() -> [NetInput] {
        lock.withLock {
            let triggers = triggersInButtons
            return (0..<Self.maxPlayers).map { p -> NetInput in
                var input = NetInput()
                input.buttons = UInt32(bitPattern: current[p])
                input.leftX = currentAxes[p * 4]
                input.leftY = currentAxes[p * 4 + 1]
                input.rightX = currentAxes[p * 4 + 2]
                input.rightY = currentAxes[p * 4 + 3]
                if triggers {
                    // Every port's core, the presser's too, gets the depth as it was sent: that times 128, 255 as 32767.
                    input.leftTrigger = Self.triggerValue(input.buttons >> 16)
                    input.rightTrigger = Self.triggerValue(input.buttons >> 24)
                }
                return input
            }
        }
    }

    /// The buttons a GameCube room sends: 0-15 as they are, then how far each trigger is pressed, 0 to 255 (the core's
    /// 0 to 32767 divided by 128, or all the way when L2 or R2 is pressed some other way): left in 16-23, right in 24-31.
    private static func withTriggers(_ input: NetInput) -> Int32 {
        func depth(_ value: Int16, pressed: Bool) -> UInt32 { pressed ? 255 : UInt32(min(255, max(0, Int(value)) / 128)) }
        let left = depth(input.leftTrigger, pressed: input.buttons & RetroPad.l2.bit != 0)
        let right = depth(input.rightTrigger, pressed: input.buttons & RetroPad.r2.bit != 0)
        return Int32(bitPattern: (input.buttons & 0xFFFF) | left << 16 | right << 24)
    }

    private static func triggerValue(_ bits: UInt32) -> Int16 {
        let depth = bits & 0xFF
        return depth == 255 ? 32767 : Int16(depth * 128)
    }

    /// Every player's buttons are already here for frames well past this one: the game is behind and may run one more.
    var isBehind: Bool { lock.withLock { active && !syncing && !closed && confirmed >= frame + delay + 2 } }

    private func stalled() -> Bool {
        let now = Self.now
        if stalledSince == nil { stalledSince = now }
        if !stallNoticed, let since = stalledSince, now - since > 1.5 {
            stallNoticed = true
            if syncing {
                notice((isHost ? "Sending the game…" : "Receiving the game…").localized)
            } else {
                notice(String(format: "Waiting for %@…".localized, waiting().map(\.name).joined(separator: ", ")))
            }
        }
        return false
    }

    private func waiting() -> [Peer] {
        if !isHost { return peers[0].map { [$0] } ?? [] }
        let next = confirmed + 1
        return peers.compactMap { $0 }.filter { $0.inGame && frameOf[index($0.slot, next % Self.ring)] != next }
    }

    /// After a frame ran.
    func afterFrame() {
        lock.withLock { if active && !syncing { frame += 1 } }
    }

    /// The host: frames with every player's buttons are final, and go to the others.
    private func confirm() {
        while true {
            let next = confirmed + 1
            let i = next % Self.ring
            for s in 0..<Self.maxPlayers where activeMask & (1 << s) != 0 && frameOf[index(s, i)] != next { return }
            maskOf[i] = activeMask
            confirmed = next
        }
    }

    /// Up to 24 frames each packet, from the first the other side doesn't have yet (sent every frame and on a timer, so a
    /// lost packet costs nothing).
    private func sendInputs() {
        for case let peer? in peers {
            guard peer.path != nil, !(isHost && !peer.inGame) else { continue }
            let to = isHost ? confirmed : nextLocal - 1
            var from = max((isHost ? peer.weHave : peer.theyHave) + 1, to - 23)
            // Nothing new: the newest frame again, so the other side still hears what this one has.
            if to < from { from = to }
            if to < 0 { continue }
            var packet = makePacket(Self.kindInputs, extra: 9 + (to - from + 1) * (1 + Self.maxPlayers * 12))
            packet[7] = UInt8(truncatingIfNeeded: generation)
            PCBytes.put(Int32(truncatingIfNeeded: isHost ? peer.theyHave : confirmed), into: &packet, at: 8)
            PCBytes.put(Int32(truncatingIfNeeded: from), into: &packet, at: 12)
            var at = 7 + 9
            for f in from...to {
                let i = f % Self.ring
                let mask = isHost ? maskOf[i] : 1 << localSlot
                packet[at] = UInt8(truncatingIfNeeded: mask)
                at += 1
                for s in 0..<Self.maxPlayers where mask & (1 << s) != 0 {
                    PCBytes.put(frameOf[index(s, i)] == f ? buttons[index(s, i)] : 0, into: &packet, at: at)
                    for a in 0..<4 { PCBytes.put(axes[index(s, i) * 4 + a], into: &packet, at: at + 4 + a * 2) }
                    at += 12
                }
            }
            send(peer, Array(packet[0..<at]))
        }
    }

    private func onInputs(_ peer: Peer, _ body: [UInt8]) {
        guard body.count >= 9, body[0] == UInt8(truncatingIfNeeded: generation), !syncing, active else { return }
        let theirAck = Int(PCBytes.int32(body, 1))
        if isHost { peer.weHave = max(peer.weHave, theirAck) } else { peer.theyHave = max(peer.theyHave, theirAck) }
        var frameAt = Int(PCBytes.int32(body, 5))
        var at = 9
        while at < body.count {
            let mask = Int(body[at])
            at += 1
            let i = ((frameAt % Self.ring) + Self.ring) % Self.ring
            let fresh = isHost ? frameAt == peer.theyHave + 1 && frameAt <= confirmed + Self.ring / 2 : frameAt == confirmed + 1
            for s in 0..<Self.maxPlayers where mask & (1 << s) != 0 {
                if at + 12 > body.count { return }
                // The host takes only that player's own buttons; a joiner takes the host's whole frame.
                if fresh && (!isHost || s == peer.slot) {
                    frameOf[index(s, i)] = frameAt
                    buttons[index(s, i)] = PCBytes.int32(body, at)
                    for a in 0..<4 { axes[index(s, i) * 4 + a] = PCBytes.int16(body, at + 4 + a * 2) }
                }
                at += 12
            }
            if fresh {
                if isHost {
                    peer.theyHave = frameAt
                } else {
                    maskOf[i] = mask
                    confirmed = frameAt
                }
            }
            frameAt += 1
        }
        if isHost { confirm() }
    }

    /// Just before frame f runs: piece f mod 120 of the console's memory (bytes size*p/120 up to size*(p+1)/120) goes
    /// into the running SHA-1 as its own SHA-1; after piece 119 the first 8 bytes are the check for frame f + 1.
    private func takeMemory(_ host: PCNetplayHost) {
        memoryTaken = frame
        let piece = frame % 120
        let memory = host.pcNetplayMemory()
        let size = Int64(memory.count)
        let start = Int(size * Int64(piece) / 120), end = Int(size * Int64(piece + 1) / 120)
        let digest = memory.isEmpty ? Insecure.SHA1.hash(data: Data())
                                    : Insecure.SHA1.hash(data: UnsafeRawBufferPointer(rebasing: memory[start..<end]))
        memoryHash.update(data: Data(digest))
        guard piece == 119 else { return }
        let hash = Array(memoryHash.finalize().prefix(8))
        memoryHash = Insecure.SHA1()
        let at = frame + 1
        localChecks[at] = hash
        if isHost { sendCheck(at, hash, kind: Self.msgMemory) } else { compare(at) }
    }

    private func sendCheck(_ at: Int, _ hash: [UInt8], kind: UInt8) {
        var message = [UInt8](repeating: 0, count: 9)
        message[0] = kind
        PCBytes.put(generation, into: &message, at: 1)
        PCBytes.put(Int32(truncatingIfNeeded: at), into: &message, at: 5)
        message += hash
        for case let peer? in peers where peer.inGame { peer.outbox.append(message) }
    }

    private func compare(_ at: Int) {
        guard let mine = localChecks[at], let theirs = hostChecks[at] else { return }
        localChecks[at] = nil
        hostChecks[at] = nil
        if mine == theirs {
            matched = true
            if at % (Self.checkEvery * 4) == 0 { roomLog("in step at frame %d", at) }
            return
        }
        // A large console's game is never sent again: the match is over.
        if isLarge {
            end("The two games no longer match. You're playing on alone.".localized)
            return
        }
        guard let host = peers[0], patience.allows(helped: matched, now: Self.now) else { return }
        matched = false
        roomLog("this phone's game drifted at frame %d; asking the host to send it again", at)
        host.outbox.append([Self.msgResync])
    }

    // MARK: The ticker thread: connecting, resends, pings, timeouts

    private func tickLoop() {
        var lastInputs = Self.now
        var lastProbe = 0.0
        while true {
            Thread.sleep(forTimeInterval: 0.015)
            lock.lock()
            let carryOn = tick(lastInputs: &lastInputs, lastProbe: &lastProbe)
            lock.unlock()
            if !carryOn { return }
        }
    }

    /// One pass, holding the lock. False once the session has closed.
    private func tick(lastInputs: inout Double, lastProbe: inout Double) -> Bool {
        if closed { return false }
        let now = Self.now
        let probeNow = now - lastProbe > 0.1
        if probeNow { lastProbe = now }
        for case let peer? in peers {
            if closed { break }
            // Connecting: knock on every address it has, directly and through this phone's relay.
            if !peer.candidates.isEmpty && now < peer.probingUntil && (peer.path == nil || peer.relay) && probeNow {
                let probe = makePacket(Self.kindProbe, extra: 0)
                let relayReady = socket.relayedEndpoint != nil
                for candidate in peer.candidates {
                    socket.send(to: candidate, viaRelay: false, probe)
                    if relayReady && candidate.isPublic { socket.send(to: candidate, viaRelay: true, probe) }
                }
            }
            if peer.path == nil {
                if peer.probingUntil != 0 && now >= peer.probingUntil {
                    if isHost {
                        peers[peer.slot] = nil
                        notice(String(format: "Couldn't connect to %@".localized, peer.name))
                    } else {
                        end("Couldn't connect to the host".localized)
                    }
                }
                continue
            }
            if now - peer.lastHeard > 10 {
                drop(peer, String(format: "Lost the connection to %@".localized, peer.name))
                continue
            }
            if now - peer.lastPing > 0.5 {
                peer.lastPing = now
                var ping = makePacket(Self.kindPing, extra: 8)
                PCBytes.put(Self.ticks(), into: &ping, at: 7)
                send(peer, ping)
            }
            // Reliable messages: resend the unanswered, then send more while fewer than 128 are out.
            let resend = min(1000, max(80, peer.rtt < 0 ? 200 : peer.rtt * 2)) / 1000
            for seq in peer.unacked.keys.sorted() {
                guard let entry = peer.unacked[seq], now - entry.sent > resend else { continue }
                send(peer, entry.packet)
                peer.unacked[seq] = (entry.packet, now)
            }
            while peer.unacked.count < 128 && !peer.outbox.isEmpty {
                let message = peer.outbox.removeFirst()
                var packet = makePacket(Self.kindReliable, extra: 4 + message.count)
                PCBytes.put(Int32(truncatingIfNeeded: peer.sendSeq), into: &packet, at: 7)
                packet.replaceSubrange(11..<(11 + message.count), with: message)
                peer.unacked[peer.sendSeq] = (packet, now)
                peer.sendSeq += 1
                send(peer, packet)
            }
        }
        if closed { return false }
        if now - lastInputs > 0.03 && active && !syncing {
            lastInputs = now
            sendInputs()
        }
        // A frame waiting 20 seconds on a player: that player is left behind.
        if isHost, let since = stalledSince, !syncing, now - since > 20 {
            stalledSince = now
            for peer in waiting() { drop(peer, String(format: "%@ stopped answering".localized, peer.name)) }
        }
        return !closed
    }

    private func drop(_ peer: Peer, _ why: String) {
        if !isHost {
            end(why)
            return
        }
        guard peers[peer.slot] === peer else { return }
        if isLarge && peer.inGame && !closed {
            // A large console's match can't be sent to anyone again: it is over, and the host plays on alone. The goodbye
            // (dispose) reaches this player too.
            let who = why.isEmpty ? String(format: "%@ left".localized, peer.name) : why
            end(String(format: "%@, so the match is over. You're playing on alone.".localized, who))
            return
        }
        peers[peer.slot] = nil
        if !why.isEmpty { notice(why) }
        if peer.hello {
            broadcastLobby()
            lobbyChanged(false)
        }
        if peer.inGame && !closed {
            // The others go on from the host's game as it is now.
            activeMask &= ~(1 << peer.slot)
            resync()
        }
    }

    private func end(_ why: String) {
        if closed { return }
        roomLog("%@", why)
        gameKnown.finish(.failure(PCNetplayError(why)))
        dispose()
        DispatchQueue.main.async { self.onEnded?(why) }
    }

    private func notice(_ text: String) {
        DispatchQueue.main.async { [weak self] in self?.onNotice?(text) }
    }

    func dispose() {
        lock.lock()
        if closed {
            lock.unlock()
            return
        }
        // A goodbye, sent three times without waiting for an answer.
        for case let peer? in peers where peer.path != nil {
            var packet = makePacket(Self.kindReliable, extra: 5)
            PCBytes.put(Int32(truncatingIfNeeded: peer.sendSeq + peer.outbox.count), into: &packet, at: 7)
            packet[11] = Self.msgLeave
            for _ in 0..<3 { send(peer, packet) }
        }
        closed = true
        active = false
        lock.unlock()
        // Anyone waiting on the addresses or the host's game goes on now.
        addressesReady.signal()
        gameAttached.signal()
        gameKnown.finish(.failure(PCNetplayError("Online play ended".localized)))
        lobby.close()
        socket.close()
    }
}
