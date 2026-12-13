import CryptoKit
import Foundation

/// Online play between two Kestrel Lab players, through Game Center (`NetplayLobby`).
///
/// Two engines share one connection layer:
/// - **Rollback** for the light consoles whose save states load back exactly (`GameSystem.supportsRunAhead`): each
///   player's own buttons count at once, the friend's are predicted, and a late input rewinds a few frames and plays
///   them again (GGPO's scheme, written here in Swift).
/// - **Delay-based lockstep** for heavier cores, the GameCube first: every frame waits for both players' buttons, a
///   few frames after they were pressed, and nothing is ever rewound.
///
/// Nothing here runs unless a match is on: the emulation loop only checks one optional per frame.
enum Netplay {
    /// Raised whenever the wire format or the engines change in a way an older build couldn't follow.
    static let protocolVersion = 1

    enum Mode: String, Codable {
        case rollback, lockstep

        var title: String {
            switch self {
            case .rollback: "Rollback"
            case .lockstep: "Delay-based"
            }
        }
    }

    /// The engine a game plays online with, or nil when it can't. Two-player consoles only: a handheld's link-cable or
    /// wireless games need two consoles, which one shared game can't be.
    static func mode(for system: GameSystem, kind: LibretroCore.Kind?) -> Mode? {
        guard system.controllerPortCount >= 2, let kind else { return nil }
        if system.supportsRunAhead && kind.supportsRunAhead && !kind.usesHardwareRender { return .rollback }
        return lockstepSystems.contains(system) && lockstepKinds.contains(kind) ? .lockstep : nil
    }

    static func mode(for game: Game, file: URL) -> Mode? {
        mode(for: game.system, kind: LibretroCore.Kind.forGame(game, file: file))
    }

    /// Consoles too heavy to save a state every frame, played with input delay instead. The GameCube is the one this
    /// was built for (its core has a determinism patch, dolphin-0010); the others are deterministic libretro cores
    /// RetroArch's own netplay is known to work with, and are marked experimental in the lobby.
    static let lockstepSystems: Set<GameSystem> = [.gamecube, .n64, .saturn, .segaCD, .neoGeo, .neoGeoCD, .arcade, .colecoVision, .intellivision]
    private static let lockstepKinds: Set<LibretroCore.Kind> = [.dolphin, .mupen, .beetleSaturn, .yabause, .clownmdemu, .geolith, .mame, .gearcoleco, .freeintv]

    /// Consoles left out on purpose, with the reason, for the lobby and the notes.
    static func exclusionReason(for system: GameSystem) -> String {
        switch system {
        case .gb, .gbc, .gba, .nds, .gameGear, .lynx, .ngp, .wonderSwan, .virtualBoy, .pokemonMini:
            "Handheld multiplayer needs two consoles linked together, which one shared game can't do."
        case .wii:
            "Wii netplay needs the Wii's system memory and Wii Remotes kept identical on both phones. Not in this version."
        case .psp, .ps2, .n3ds, .wiiu, .nintendoSwitch, .vita:
            "This console's engine doesn't run the same way twice, so two phones would drift apart. Its own online modes are in Settings › Online where available."
        case .dreamcast, .naomi, .atomiswave:
            "Flycast draws on a second thread, which can make two phones drift apart. Use DCNet in Settings › Online for online Dreamcast games."
        default:
            "This game's console isn't supported for online play with a friend yet."
        }
    }

    /// Frames of input delay for a round trip: half the trip, rounded up, plus one frame of slack.
    static func inputDelay(rtt: Double, mode: Mode, fps: Double = 60) -> Int {
        let oneWay = max(0, rtt) / 2
        let frames = Int((oneWay * fps).rounded(.up))
        switch mode {
        // Rollback hides most of the trip; a little delay keeps rollbacks short.
        case .rollback: return min(max(1, frames / 2 + 1), 3)
        case .lockstep: return min(max(2, frames + 1), 8)
        }
    }

    /// Core options that only change how the picture looks on this phone, so each player keeps their own. Everything
    /// else comes from the host, because it can change what the game does.
    static func isLocalOption(_ key: String) -> Bool {
        let key = key.lowercased()
        let local = ["efb_scale", "resolution", "anisotropy", "anti_alias", "texture_filter", "shader", "aspect", "overscan",
                     "crop", "osd", "widescreen_hack", "custom_textures", "hdr", "upscal", "msaa", "fxaa", "screen_layout",
                     "palette", "volume", "audio_filter", "lowpass"]
        return local.contains { key.contains($0) }
    }

    /// Options the match always plays with, on both sides, whatever either player chose.
    static func forcedOptions(for kind: LibretroCore.Kind) -> [String: String] {
        switch kind {
        case .dolphin:
            // CPU and GPU on one thread (already Kestrel's default), no disc speed-up, no VI skipping, no cheats, nothing
            // in serial port 1: each of these can make two GameCubes run differently.
            return ["dolphin_main_cpu_thread": "disabled", "dolphin_fast_disc_speed": "disabled", "dolphin_vi_skip": "disabled",
                    "dolphin_cheats_enabled": "disabled", "dolphin_gc_sp1": "255", "dolphin_skip_gc_bios": "enabled",
                    "dolphin_emulation_speed": "1.0"]
        default:
            return [:]
        }
    }

    // MARK: Preset messages

    /// The only messages players can send each other: no free text.
    static let quickMessages = ["Good game!", "Nice!", "Oops!", "One moment", "Ready!", "Rematch?"]
}

// MARK: Inputs

/// One player's controls for one frame: what the core reads from that player's port.
struct NetInput: Equatable {
    var buttons: UInt32 = 0
    var leftX: Int16 = 0, leftY: Int16 = 0, rightX: Int16 = 0, rightY: Int16 = 0
    var leftTrigger: Int16 = 0, rightTrigger: Int16 = 0
    var pointerX: Int16 = 0, pointerY: Int16 = 0
    var pointerPressed = false

    static let size = 21

    init() {}

    init(_ input: GameInput) {
        buttons = input.current
        leftX = input.axis(stick: 0, axis: 0)
        leftY = input.axis(stick: 0, axis: 1)
        rightX = input.axis(stick: 1, axis: 0)
        rightY = input.axis(stick: 1, axis: 1)
        leftTrigger = input.axis(stick: 2, axis: RetroPad.l2.rawValue)
        rightTrigger = input.axis(stick: 2, axis: RetroPad.r2.rawValue)
        pointerX = input.pointerValue(id: 0)
        pointerY = input.pointerValue(id: 1)
        pointerPressed = input.pointerValue(id: 2) != 0
    }

    /// What `retro_input_state` answers for this player.
    func value(device: UInt32, index: UInt32, id: UInt32) -> Int16 {
        switch device {
        case RetroDevice.joypad:
            if id == RetroDevice.joypadMask { return Int16(truncatingIfNeeded: buttons) }
            return id < 32 && buttons & (1 << id) != 0 ? 1 : 0
        case RetroDevice.analog:
            switch (index, id) {
            case (0, 0): return leftX
            case (0, 1): return leftY
            case (1, 0): return rightX
            case (1, 1): return rightY
            case (2, RetroPad.l2.rawValue): return leftTrigger
            case (2, RetroPad.r2.rawValue): return rightTrigger
            default: return 0
            }
        case RetroDevice.pointer:
            switch id {
            case 0: return pointerX
            case 1: return pointerY
            case 2: return pointerPressed ? 1 : 0
            default: return 0
            }
        default:
            return 0
        }
    }

    func write(to writer: inout NetWriter) {
        writer.u32(buttons)
        for value in [leftX, leftY, rightX, rightY, leftTrigger, rightTrigger, pointerX, pointerY] { writer.i16(value) }
        writer.u8(pointerPressed ? 1 : 0)
    }

    init?(from reader: inout NetReader) {
        guard let buttons = reader.u32(), let lx = reader.i16(), let ly = reader.i16(), let rx = reader.i16(),
              let ry = reader.i16(), let l2 = reader.i16(), let r2 = reader.i16(), let px = reader.i16(),
              let py = reader.i16(), let pressed = reader.u8() else { return nil }
        self.buttons = buttons
        leftX = lx; leftY = ly; rightX = rx; rightY = ry
        leftTrigger = l2; rightTrigger = r2
        pointerX = px; pointerY = py
        pointerPressed = pressed != 0
    }
}

// MARK: Wire format

/// Little-endian bytes, appended.
struct NetWriter {
    private(set) var data = Data()

    mutating func u8(_ value: UInt8) { data.append(value) }
    mutating func u32(_ value: UInt32) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
    mutating func u64(_ value: UInt64) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
    mutating func i16(_ value: Int16) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
    mutating func f64(_ value: Double) { u64(value.bitPattern) }
    mutating func bytes(_ value: Data) { data.append(value) }
}

/// Reads what `NetWriter` wrote; every read returns nil past the end, so a short packet is dropped, never trusted.
struct NetReader {
    private let data: Data
    private var offset: Int

    init(_ data: Data) {
        self.data = data
        offset = data.startIndex
    }

    var remaining: Int { data.endIndex - offset }

    mutating func bytes(_ count: Int) -> Data? {
        guard count >= 0, remaining >= count else { return nil }
        defer { offset += count }
        return data[offset..<(offset + count)]
    }

    mutating func u8() -> UInt8? { bytes(1)?.first }

    mutating func u32() -> UInt32? {
        bytes(4).map { bytes in bytes.reversed().reduce(UInt32(0)) { $0 << 8 | UInt32($1) } }
    }

    mutating func u64() -> UInt64? {
        bytes(8).map { bytes in bytes.reversed().reduce(UInt64(0)) { $0 << 8 | UInt64($1) } }
    }

    mutating func i16() -> Int16? {
        bytes(2).map { bytes in Int16(bitPattern: UInt16(bytes[bytes.startIndex]) | UInt16(bytes[bytes.startIndex + 1]) << 8) }
    }

    mutating func f64() -> Double? { u64().map(Double.init(bitPattern:)) }

    mutating func rest() -> Data { bytes(remaining) ?? Data() }
}

/// Everything two Kestrel Lab apps say to each other during a match.
enum NetMessage {
    /// Sent once each way when the connection opens (JSON).
    case hello(NetHello)
    /// One piece of a larger reliable payload (`NetBlob`).
    case blob(kind: NetBlob.Kind, id: UInt32, index: UInt32, count: UInt32, bytes: Data)
    /// The sender's newest inputs, sent every frame, unreliably, with the last few repeated.
    case inputs(NetInputs)
    /// A hash of the game's memory at a frame, for spotting a desync.
    case checksum(frame: UInt32, value: UInt64)
    case ping(id: UInt32, sent: Double)
    case pong(id: UInt32, sent: Double)
    case control(NetControl, argument: UInt32)

    private enum Tag: UInt8 { case hello = 1, blob, inputs, checksum, ping, pong, control }

    var isReliable: Bool {
        switch self {
        case .inputs, .ping, .pong: false
        default: true
        }
    }

    func encoded() -> Data {
        var writer = NetWriter()
        switch self {
        case .hello(let hello):
            writer.u8(Tag.hello.rawValue)
            writer.bytes((try? JSONEncoder().encode(hello)) ?? Data())
        case .blob(let kind, let id, let index, let count, let bytes):
            writer.u8(Tag.blob.rawValue)
            writer.u8(kind.rawValue)
            writer.u32(id)
            writer.u32(index)
            writer.u32(count)
            writer.bytes(bytes)
        case .inputs(let inputs):
            writer.u8(Tag.inputs.rawValue)
            inputs.write(to: &writer)
        case .checksum(let frame, let value):
            writer.u8(Tag.checksum.rawValue)
            writer.u32(frame)
            writer.u64(value)
        case .ping(let id, let sent):
            writer.u8(Tag.ping.rawValue)
            writer.u32(id)
            writer.f64(sent)
        case .pong(let id, let sent):
            writer.u8(Tag.pong.rawValue)
            writer.u32(id)
            writer.f64(sent)
        case .control(let control, let argument):
            writer.u8(Tag.control.rawValue)
            writer.u8(control.rawValue)
            writer.u32(argument)
        }
        return writer.data
    }

    init?(_ data: Data) {
        var reader = NetReader(data)
        guard let raw = reader.u8(), let tag = Tag(rawValue: raw) else { return nil }
        switch tag {
        case .hello:
            guard let hello = try? JSONDecoder().decode(NetHello.self, from: reader.rest()) else { return nil }
            self = .hello(hello)
        case .blob:
            guard let rawKind = reader.u8(), let kind = NetBlob.Kind(rawValue: rawKind), let id = reader.u32(),
                  let index = reader.u32(), let count = reader.u32(), count > 0, index < count, count <= NetBlob.maxChunks else { return nil }
            self = .blob(kind: kind, id: id, index: index, count: count, bytes: reader.rest())
        case .inputs:
            guard let inputs = NetInputs(from: &reader) else { return nil }
            self = .inputs(inputs)
        case .checksum:
            guard let frame = reader.u32(), let value = reader.u64() else { return nil }
            self = .checksum(frame: frame, value: value)
        case .ping, .pong:
            guard let id = reader.u32(), let sent = reader.f64() else { return nil }
            self = tag == .ping ? .ping(id: id, sent: sent) : .pong(id: id, sent: sent)
        case .control:
            guard let raw = reader.u8(), let control = NetControl(rawValue: raw), let argument = reader.u32() else { return nil }
            self = .control(control, argument: argument)
        }
    }
}

enum NetControl: UInt8 {
    /// The lobby: the guest accepts the host's settings (argument 1) or can't play with them (0).
    case accept = 1
    /// The game is loaded and waiting for the start.
    case loaded
    /// Lockstep: the host starts at frame 0 (rollback starts with the host's state, a blob).
    case start
    case paused, resumed
    /// A checksum didn't match at this frame.
    case desync
    /// One of `Netplay.quickMessages`.
    case quickMessage
    /// The sender is leaving; the argument is a `NetLeaveReason`.
    case bye
}

enum NetLeaveReason: UInt32 {
    case left = 0, differentGame, differentBuild, unsupported, cancelled, desync, failed
}

/// The sender's inputs for a run of frames, plus where it is.
struct NetInputs {
    /// The frame the sender will run next.
    var frame: UInt32
    /// The newest of the receiver's frames the sender has, with every one before it.
    var acknowledged: UInt32
    var first: UInt32
    var inputs: [NetInput]

    static let maxCount = 32

    func write(to writer: inout NetWriter) {
        writer.u32(frame)
        writer.u32(acknowledged)
        writer.u32(first)
        writer.u8(UInt8(min(inputs.count, Self.maxCount)))
        for input in inputs.prefix(Self.maxCount) { input.write(to: &writer) }
    }

    init(frame: UInt32, acknowledged: UInt32, first: UInt32, inputs: [NetInput]) {
        self.frame = frame
        self.acknowledged = acknowledged
        self.first = first
        self.inputs = inputs
    }

    init?(from reader: inout NetReader) {
        guard let frame = reader.u32(), let acknowledged = reader.u32(), let first = reader.u32(),
              let count = reader.u8(), Int(count) <= Self.maxCount else { return nil }
        var inputs: [NetInput] = []
        inputs.reserveCapacity(Int(count))
        for _ in 0..<count {
            guard let input = NetInput(from: &reader) else { return nil }
            inputs.append(input)
        }
        self.init(frame: frame, acknowledged: acknowledged, first: first, inputs: inputs)
    }
}

/// The first thing each side says: who it is and which game it has.
struct NetHello: Codable, Equatable {
    var protocolVersion: Int
    var build: String
    var system: String
    var core: String
    var title: String
    var contentHash: String
    var size: Int64
}

/// What the host decides for the match, sent once before either side starts the game.
struct NetSettings: Codable, Equatable {
    var mode: Netplay.Mode
    var inputDelay: Int
    /// The core options the game plays with (the host's, minus each player's own picture settings).
    var options: [String: String]
    /// The host's clock in seconds since 1970, for consoles with a clock of their own (the GameCube).
    var clock: UInt64
    var title: String
}

/// A reliable payload too large for one message, sent in pieces.
enum NetBlob {
    enum Kind: UInt8 {
        /// `NetSettings` as JSON.
        case settings = 1
        /// The host's save files the guest plays with (GameCube GCI files), `NetBlob.pack`.
        case saveFiles
        /// The match's first state: flags, frame, then the (compressed) save state or battery save.
        case start
        /// A state to resync from after a desync.
        case resync
    }

    static let chunkSize = 48 * 1024
    static let maxChunks: UInt32 = 2048

    /// Named files in one payload: an 8-bit name length, the name, a 32-bit size, the bytes; repeated.
    static func pack(_ files: [(name: String, data: Data)]) -> Data {
        var writer = NetWriter()
        for file in files {
            let name = Data(file.name.utf8.prefix(255))
            writer.u8(UInt8(name.count))
            writer.bytes(name)
            writer.u32(UInt32(file.data.count))
            writer.bytes(file.data)
        }
        return writer.data
    }

    static func unpack(_ data: Data) -> [(name: String, data: Data)]? {
        var reader = NetReader(data)
        var files: [(name: String, data: Data)] = []
        while reader.remaining > 0 {
            guard let length = reader.u8(), let nameBytes = reader.bytes(Int(length)),
                  let name = String(data: nameBytes, encoding: .utf8),
                  let size = reader.u32(), let body = reader.bytes(Int(size)) else { return nil }
            files.append((name, Data(body)))
        }
        return files
    }

    /// Splits a payload into messages.
    static func messages(kind: Kind, id: UInt32, payload: Data) -> [NetMessage] {
        let count = max(1, (payload.count + chunkSize - 1) / chunkSize)
        return (0..<count).map { index in
            let start = payload.startIndex + index * chunkSize
            let end = min(payload.endIndex, start + chunkSize)
            return .blob(kind: kind, id: id, index: UInt32(index), count: UInt32(count), bytes: Data(payload[start..<end]))
        }
    }
}

/// Puts the pieces of each blob back together.
struct NetBlobAssembler {
    private var parts: [UInt32: [UInt32: Data]] = [:]

    /// The whole payload once its last piece is in.
    mutating func add(id: UInt32, index: UInt32, count: UInt32, bytes: Data) -> Data? {
        var pieces = parts[id] ?? [:]
        pieces[index] = bytes
        guard pieces.count == Int(count) else { parts[id] = pieces; return nil }
        parts[id] = nil
        var whole = Data()
        for piece in 0..<count { whole.append(pieces[piece] ?? Data()) }
        return whole
    }
}

// MARK: Hashing

enum NetHash {
    /// A fast 64-bit hash of memory, for comparing the two machines (not for security).
    static func memory(_ buffer: UnsafeRawBufferPointer, seed: UInt64 = 0x9E37_79B9_7F4A_7C15) -> UInt64 {
        var hash = seed ^ UInt64(buffer.count)
        let words = buffer.count / 8
        var index = 0
        while index < words {
            let word = buffer.loadUnaligned(fromByteOffset: index * 8, as: UInt64.self)
            hash = (hash ^ word) &* 0x0000_0100_0000_01B3
            hash ^= hash >> 29
            index += 1
        }
        var tail: UInt64 = 0
        for byte in buffer[(words * 8)...] { tail = tail << 8 | UInt64(byte) }
        hash = (hash ^ tail) &* 0x0000_0100_0000_01B3
        return hash ^ (hash >> 32)
    }

    static func data(_ data: Data) -> UInt64 {
        data.withUnsafeBytes { memory($0) }
    }

    /// SHA-256 of the game's content, cached per file size and date: a GameCube disc takes a few seconds to read.
    static func content(of files: [URL], cacheKey: String) throws -> String {
        let fm = FileManager.default
        var stamp = ""
        for file in files {
            let values = try file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            stamp += "\(file.lastPathComponent):\(values.fileSize ?? 0):\(Int(values.contentModificationDate?.timeIntervalSince1970 ?? 0));"
        }
        let key = "netplay.hash." + cacheKey
        if let cached = UserDefaults.standard.string(forKey: key), cached.hasPrefix(stamp + "=") {
            return String(cached.dropFirst(stamp.count + 1))
        }
        var hasher = SHA256()
        for file in files where fm.fileExists(atPath: file.path) {
            let handle = try FileHandle(forReadingFrom: file)
            defer { try? handle.close() }
            while true {
                let chunk = try autoreleasepool { try handle.read(upToCount: 4 << 20) } ?? Data()
                if chunk.isEmpty { break }
                hasher.update(data: chunk)
            }
        }
        let hex = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        UserDefaults.standard.set(stamp + "=" + hex, forKey: key)
        return hex
    }

    /// The files that make up the game: the data files a cue sheet or playlist names, or the file itself.
    static func contentFiles(for launch: URL) -> [URL] {
        guard DiscFiles.isDescriptor(launch), let companions = try? DiscFiles.companions(of: launch) else { return [launch] }
        let data = companions.filter { !DiscFiles.isDescriptor($0) }
        return data.isEmpty ? [launch] : data.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// A number for Game Center's automatic matching, so it only pairs players with the same game on the same build.
    static func playerGroup(contentHash: String, build: String) -> Int {
        let digest = SHA256.hash(data: Data((contentHash + "|" + build).utf8))
        let value = digest.prefix(4).reduce(0) { $0 << 8 | Int($1) }
        return max(1, value & 0x7FFF_FFFF)
    }
}
