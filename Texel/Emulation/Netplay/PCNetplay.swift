import CryptoKit
import Foundation
import Observation
import SwiftUI
import UIKit

/// Playing with Kestrel Lab for Windows: hosting a room the PC joins with its code, or joining the PC's room. The
/// session itself is `PCNetplaySession`; this is the part the screens and the game see. Main thread.
@Observable
final class PCNetplay {
    static let shared = PCNetplay()

    enum Stage: Equatable {
        case idle
        /// Asking the lobby for a room.
        case opening
        /// The room is open: its code is shown until the game starts.
        case hosting
        /// Waiting for the PC to say which game it plays.
        case joining
        /// Looking for that game in the library.
        case checking
        /// This device lacks the host's emulator build: waiting up to a minute for the host to change to one it has.
        case waitingForHost
        /// In the host's lobby (kestrel-android docs/online-cores.md, section 7): seated, waiting for the host's Start.
        case lobby
        /// The game is opening.
        case ready
        case playing
        case ended(String)
    }

    private(set) var stage = Stage.idle
    private(set) var code: String?
    private(set) var isHost = false
    /// The game this room is for.
    private(set) var gameID: UUID?
    private(set) var title: String?
    /// The session's latest news, and when.
    private(set) var notice: (text: String, at: Date)?
    private(set) var status: PCNetplaySession.Status?
    /// The host's lobby screen is up (over the game, PlayerView).
    var lobbyShown = false
    /// A joiner in the lobby: why it can't play yet, in words; nil once ready.
    private(set) var lobbyProblem: String?
    @ObservationIgnored private var lobbyShownOnce = false
    /// The game a joined room plays: its page opens it (RootView, GameDetailView), or the game on screen restarts into
    /// it (PlayerView).
    var gameToOpen: UUID?

    @ObservationIgnored weak var library: LibraryStore?
    @ObservationIgnored private var session: PCNetplaySession?
    /// The host's core options, which a joiner's game plays with.
    @ObservationIgnored private var hostOptions: [String: String] = [:]
    @ObservationIgnored private var statusTimer: Timer?
    /// The game on screen is restarting into the room (PlayerView): its stop isn't the end of the room.
    @ObservationIgnored private var restarting = false
    @ObservationIgnored private var attempt = 0
    /// A large console's match about to start: the game on screen starts again from cold with it (PlayerView watches
    /// `matchRestart`). Cleared once the game has started.
    @ObservationIgnored private var matchStart: MatchStart?
    /// Goes up each time a match asks the game on screen to start again.
    private(set) var matchRestart = 0
    /// The folder a match's memory card plays from, kept until that game closes: the host's saves go back to its card
    /// then, and a guest's are dropped.
    @ObservationIgnored private var matchSaves: (gameID: UUID, folder: URL, host: Bool)?

    private init() {}

    var isActive: Bool {
        switch stage {
        case .idle, .ended: false
        default: true
        }
    }

    // MARK: Which games

    /// Consoles whose core is built from the same source at the same revision, with the same patches, here
    /// (Tools/build_core_classic.sh, build_core_mgba.sh, and build_core_extra.sh on the cores branches) and on the PC
    /// (cores/build-core.sh, build-core-more.sh), and which the PC plays online (EmulatorSession.SupportsNetplay). A
    /// save state from one loads on the other and both run the same frames. The Atari 2600, ColecoVision, Intellivision and
    /// Atari 5200 were checked to run the same frames on all three apps (Tools/netplay-test). Left out: the
    /// DS (the PC runs its recompiler, the phone its interpreter) and Pokémon mini (its BIOS may differ). PlayStation rooms
    /// run the interpreter and the core's BIOS on every device (roomOptions), are checked by memory, and carry the memory card. MSX
    /// plays with joypads only (rooms carry no keyboard), on blueMSX with patches bluemsx-0001 to 0006, which make its
    /// states the same on every device (also checked with Tools/netplay-test).
    static let crossPlayCores: [GameSystem: LibretroCore.Kind] = [
        .nes: .mesen, .snes: .mesens, .genesis: .clownmdemu,
        .gb: .mgba, .gbc: .mgba, .gba: .mgba,
        .sg1000: .gearsystem, .masterSystem: .gearsystem, .gameGear: .gearsystem,
        .pcEngine: .pceFast, .ngp: .ngp, .wonderSwan: .wswan, .lynx: .handy, .virtualBoy: .vb, .atari7800: .prosystem,
        .atari2600: .stella, .colecoVision: .gearcoleco, .intellivision: .freeintv, .atari5200: .a5200,
        .msx: .blueMSX, .ps1: .pcsx, .neoGeo: .geolith, .segaCD: .clownmdemu,
        // GameCube: the large way (PCNetplaySession, message 20): every device starts the game again from the host's
        // memory card saves and clock, as its states are too large to send. Wii stays out.
        .gamecube: .dolphin,
        // Arcade (MAME): the large way too, every device starting cold from the host's NVRAM and clock; checked by its
        // state every 600 frames, as MAME's memory for libretro isn't safe to read.
        .arcade: .mame,
        // Nintendo 64 and Saturn: the small way, checked by memory, as on Android. N64 rooms load a copy of the core built
        // without fast-math or fused multiply-adds (roomLibraries); Saturn rooms run Beetle Saturn, never Yabause, with
        // the player's own BIOS, which must be the host's.
        .n64: .mupen, .saturn: .beetleSaturn,
    ]

    /// Rooms that load another build of their core than the one the game plays on alone: the same source, patches and
    /// options, built so its arithmetic comes out as the PC's and Android's (Tools/build_core_classic.sh). The usual copy
    /// keeps its speed for playing alone.
    static let roomLibraries: [GameSystem: String] = [.n64: "mupen64plus_next_online_libretro"]

    /// Each room core's build (kestrel-android docs/online-cores.md, section 1), the same text on Android and Windows:
    /// the revision of the framework's SOURCE and patch set k1 (that core's patches all three apps share). When a core's
    /// revision or a counted patch changes, its text must change here and in the other apps together.
    static let builds: [LibretroCore.Kind: String] = [
        .mesen: "mesen_libretro@0102910c+k1:interp",
        .mesens: "mesens_libretro@9e4fdeb9+k1:interp",
        .clownmdemu: "clownmdemu_libretro@004044c2+k1:interp",
        .mgba: "mgba_libretro@26b7884b+k1:interp",
        .gearsystem: "gearsystem_libretro@82c7ed23+k1:interp",
        .pceFast: "mednafen_pce_fast_libretro@2e08e70f+k1:interp",
        .ngp: "mednafen_ngp_libretro@a50d5ac2+k1:interp",
        .wswan: "mednafen_wswan_libretro@4b012958+k1:interp",
        .handy: "handy_libretro@bc55d462+k1:interp",
        .vb: "mednafen_vb_libretro@3d8052cf+k1:interp",
        .prosystem: "prosystem_libretro@8a880142+k1:interp",
        .stella: "stella_libretro@f8fa2f1f+k1:interp",
        .gearcoleco: "gearcoleco_libretro@cc4bea36+k1:interp",
        .freeintv: "freeintv_libretro@23fdc033+k1:interp",
        .a5200: "a5200_libretro@40c6f2f1+k1:interp",
        .blueMSX: "bluemsx_libretro@75de53a3+k1:interp",
        .pcsx: "pcsx_rearmed_libretro@7b0e8f8f+k1:interp",
        .geolith: "geolith_libretro@b165a0df+k1:interp",
        // Dolphin's k2: the determinism patch (dolphin-0010, with the room's NTSC-U fallback region), the interpreter's
        // (0003, 0005) and 0006, the same in all three apps, built with nothing fused (-ffp-contract=off).
        .dolphin: "dolphin_libretro@0863ee37+k2:interp",
        // MAME's k3: alg laserdisc, NVRAM flush, the room's clock (0003) and 0004 (disabled timers numbered before a save,
        // so states match byte for byte), the same in all three apps.
        .mame: "mame_libretro@cbcc8281+k3:interp",
        // Nintendo 64: the room copy, with mupen64plus_next-0003 (room clock and seed), no fast-math and nothing fused.
        .mupen: "mupen64plus_next_libretro@15bada85+k2:interp",
        // Saturn: beetle_saturn-0001 (the room's clock, kestrel_rtc), nothing fused.
        .beetleSaturn: "mednafen_saturn_libretro@673f3e5b+k2:interp",
    ]

    /// Options every player's game runs with in a room of this console, whatever each player chose: PlayStation on the
    /// interpreter and the core's own BIOS (kestrel-android docs/online-cores.md, section 6), so no BIOS file has to match.
    static let roomOptions: [GameSystem: [String: String]] = [
        .ps1: ["pcsx_rearmed_drc": "disabled", "pcsx_rearmed_bios": "HLE"],
        // Game Boy, Color and Advance: mGBA's own built-in start-up code on every device, never a player's BIOS file, which
        // rooms don't compare (agreed with Android and the PC, 2026-12-16).
        .gb: ["mgba_use_bios": "OFF", "mgba_skip_bios": "ON"],
        .gbc: ["mgba_use_bios": "OFF", "mgba_skip_bios": "ON"],
        .gba: ["mgba_use_bios": "OFF", "mgba_skip_bios": "ON"],
        // GameCube (section 6, Android's OnlinePlay.roomOptions): the cached interpreter on one thread, the sound chip's
        // program read rather than run, nothing the graphics chip draws read back by the game, and nothing that lets one
        // device run ahead of another.
        .gamecube: ["dolphin_cpu_core": "5", "dolphin_main_cpu_thread": "disabled", "dolphin_dsp_hle": "enabled",
                    "dolphin_dsp_jit": "disabled", "dolphin_fast_disc_speed": "disabled", "dolphin_vi_skip": "disabled",
                    "dolphin_cheats_enabled": "disabled", "dolphin_gc_sp1": "255", "dolphin_skip_gc_bios": "enabled",
                    "dolphin_emulation_speed": "1.0", "dolphin_efb_access_enable": "disabled", "dolphin_bbox_enabled": "disabled",
                    "dolphin_per_queries_enable": "disabled", "dolphin_efb_to_texture": "enabled", "dolphin_xfb_to_texture_enable": "enabled"],
        // Arcade (section 6, Android's ArcadeSets.mameOptions): no software lists, mouse or cheats, and MAME turning upright
        // games itself, as LibretroHost's defaults for MAME.
        .arcade: ["mame_rotation_mode": "internal", "mame_softlists_enable": "disabled", "mame_mouse_enable": "disabled",
                  "mame_buttons_profiles": "disabled", "mame_cheats_enable": "disabled", "mame_boot_to_osd": "disabled"],
        // Nintendo 64 (section 6, Android's OnlinePlay.roomOptions): the cached interpreter, the sound and graphics programs
        // read rather than run, one thread, and nothing the graphics chip draws copied back into the console's memory.
        .n64: ["mupen64plus-cpucore": "cached_interpreter", "mupen64plus-rsp-plugin": "hle",
               "mupen64plus-rdp-plugin": "gliden64", "mupen64plus-ThreadedRenderer": "False",
               "mupen64plus-EnableCopyColorToRDRAM": "Off", "mupen64plus-EnableCopyDepthToRDRAM": "Off",
               "mupen64plus-EnableCopyAuxToRDRAM": "False"],
    ]

    /// Consoles first played online in welcome version 2: a host that names no build is an older app, with other cores.
    private static let needsBuild: Set<GameSystem> = [.atari2600, .colecoVision, .intellivision, .atari5200, .msx, .ps1, .neoGeo, .segaCD, .gamecube, .arcade, .n64, .saturn]

    static func supports(_ game: Game, file: URL?) -> Bool {
        // The game's own core choice doesn't matter: the room plays on the shared core for that session only, and the
        // fastest core stays the game's default (EmulatorSession).
        !game.isDemo && crossPlayCores[game.system] != nil && !isDisc(game, file: file)
    }

    /// PC Engine CDs: the PC knows them by their .cue sheet alone, and they need a System Card, so only HuCards are played.
    /// A PlayStation game of several discs (.m3u) has no shared key yet.
    private static func isDisc(_ game: Game, file: URL?) -> Bool {
        guard let file else { return false }
        let ext = file.pathExtension.lowercased()
        if game.system == .ps1 { return ext == "m3u" }
        // Neo Geo: .neo cartridges only (a MAME set is converted on this phone, not on the others); Sega CD: a .cue with its
        // tracks, or one image, never .chd (which the others key differently) or a list of discs.
        if game.system == .neoGeo { return ext != "neo" }
        if game.system == .segaCD { return ext == "chd" || ext == "m3u" }
        // GameCube: one disc image in a format Android reads as it is (its whole file is the key on both), and whose
        // header names the game's memory card saves. Not a list of discs (.m3u), nor .tgc, .elf or .dol.
        if game.system == .gamecube { return !["iso", "gcm", "ciso", "gcz", "rvz", "wia"].contains(ext) }
        // Saturn: a .cue with its tracks (keyed as the Sega CD's), never .chd, .iso or a list of discs.
        if game.system == .saturn { return ext != "cue" }
        guard game.system == .pcEngine else { return false }
        return ["cue", "chd", "ccd", "iso", "m3u", "toc"].contains(ext)
    }

    static func unsupportedReason(_ game: Game, file: URL?) -> String {
        guard let wanted = crossPlayCores[game.system], !isDisc(game, file: file) else {
            return "This game can't be played with Kestrel Lab on a PC or Android yet.".localized
        }
        _ = wanted
        return ""
    }

    private static var playerName: String { UIDevice.current.name }

    // MARK: Hosting

    func host(game: Game, file: URL) {
        guard !isActive || isEnded else { return }
        reset()
        guard Self.supports(game, file: file), let kind = Self.crossPlayCores[game.system] else {
            stage = .ended(Self.unsupportedReason(game, file: file))
            return
        }
        // The room checks an arcade game by its state, so a set MAME can't save states for (no "v" in its list) can't host.
        if game.system == .arcade, let set = ArcadeSets.set(for: file), !set.supportsSaveStates {
            stage = .ended("MAME can't keep this game's place, so it can't be played online.".localized)
            return
        }
        // Saturn rooms run Beetle Saturn, which needs the player's own BIOS.
        if game.system == .saturn, !LibretroCore.Kind.saturnBIOSNames.contains(where: {
            FileManager.default.fileExists(atPath: Self.systemFolder.appending(path: $0).path) }) {
            stage = .ended("Online Saturn games need your own Saturn BIOS. Add it in Settings › System files, then try again.".localized)
            return
        }
        isHost = true
        gameID = game.id
        title = game.displayTitle
        stage = .opening
        attempt += 1
        let current = attempt
        let name = Self.playerName
        let key = game.id.uuidString
        let system = game.system.rawValue
        let gameTitle = game.title
        let arcade = game.system == .arcade
        // The options this phone will run the game with (EmulatorSession), so a guest runs the same ones.
        let own = kind.optionDefaults(for: game.system, file: file)
            .merging(GamePreferences.read(game.id).launchOptions(for: game.system, kind: kind)) { _, chosen in chosen }
        Task.detached(priority: .userInitiated) {
            do {
                let identity = try (arcade ? Self.arcadeIdentity(of: file) : Self.identity(of: file, cacheKey: key))
                let info = PCNetplayGame(title: gameTitle, system: system, sha256: identity.sha256, contentKey: identity.contentKey,
                                         size: identity.size, core: kind.rawValue,
                                         options: Self.announcedOptions(GameSystem(rawValue: system), own: own))
                var offer = info
                offer.build = Self.builds[kind]
                offer.bios = Self.biosFingerprints(GameSystem(rawValue: system), options: offer.options)
                let session = try await PCNetplaySession.host(game: offer, name: name)
                await MainActor.run {
                    guard current == self.attempt, self.stage == .opening else { session.dispose(); return }
                    self.adopt(session)
                    self.code = session.code
                    self.stage = .hosting
                    // The game starts at once, so its options are ready before a friend has typed the code; the code
                    // stays on screen over the game until someone joins.
                    self.startHostedGame()
                }
            } catch {
                await MainActor.run {
                    guard current == self.attempt else { return }
                    self.stage = .ended(String(format: "Couldn't open a room: %@".localized, error.localizedDescription))
                }
            }
        }
    }

    /// The host starts its game (or the game on screen restarts into the room).
    func startHostedGame() {
        guard isHost, stage == .hosting, let gameID else { return }
        stage = .ready
        gameToOpen = gameID
    }

    // MARK: Joining

    func join(code raw: String) {
        let code = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard code.count == 6, !isActive || isEnded else {
            if code.count != 6 { stage = .ended("A room code has six letters and numbers.".localized) }
            return
        }
        reset()
        isHost = false
        stage = .joining
        attempt += 1
        let current = attempt
        let name = Self.playerName
        Task.detached(priority: .userInitiated) {
            do {
                let joined = try await PCNetplaySession.join(code: code, name: name)
                await MainActor.run {
                    guard current == self.attempt, self.stage == .joining else { joined.session.dispose(); return }
                    self.adopt(joined.session)
                    self.code = joined.session.code
                    self.joined(joined.game)
                }
            } catch {
                await MainActor.run {
                    guard current == self.attempt else { return }
                    self.stage = .ended(String(format: "Couldn't join: %@".localized, error.localizedDescription))
                }
            }
        }
    }

    /// The host said which game it plays: find the same game here, on the same core, or say why not.
    private func joined(_ wanted: PCNetplayGame) {
        title = wanted.title
        if session?.lobbyMode == true {
            lobbyJoined(wanted)
            return
        }
        guard let system = GameSystem(rawValue: wanted.system), let kind = Self.crossPlayCores[system],
              kind.rawValue.caseInsensitiveCompare(wanted.core) == .orderedSame else {
            decline("their iPhone can't play this console or core with a PC yet",
                    message: String(format: "%@ (%@) can't be played with this iPhone yet.".localized, wanted.title, wanted.core))
            return
        }
        // The same build: the same revision and patches, so both run the same frames (section 1).
        let own = Self.builds[kind]
        if let build = wanted.build, let own, build.caseInsensitiveCompare(own) != .orderedSame {
            decline("they have another build of the emulator", can: [own],
                    message: String(format: "Your device and %@'s have no emulator in common for this console. Updating both apps may help.".localized, session?.hostName ?? "the host".localized))
            return
        }
        if wanted.build == nil, Self.needsBuild.contains(system) {
            decline("their app is newer than the host's",
                    message: "The host's app is older. Update it to play this console together.".localized)
            return
        }
        if let problem = Self.biosProblem(system, wanted: wanted) {
            decline("they don't have the same system file", message: problem)
            return
        }
        guard let library else {
            decline("they don't have the game", message: String(format: "To join, add your own copy of %@ to your library.".localized, wanted.title))
            return
        }
        stage = .checking
        // The same size first: usually the right file, found without reading the others.
        let all = library.games.filter { $0.system == system && !$0.isDemo }
        let ordered = all.filter { $0.sizeBytes == wanted.size } + all.filter { $0.sizeBytes != wanted.size }
        let candidates = ordered.map { (game: $0, file: library.fileURL(for: $0)) }
        let current = attempt
        let arcade = system == .arcade
        Task.detached(priority: .userInitiated) {
            var found: (game: Game, file: URL)?
            for candidate in candidates {
                guard let identity = try? (arcade ? Self.arcadeIdentity(of: candidate.file)
                                                  : Self.identity(of: candidate.file, cacheKey: candidate.game.id.uuidString)) else { continue }
                if (identity.sha256 != nil && identity.sha256 == wanted.sha256) || (identity.contentKey != nil && identity.contentKey == wanted.contentKey) {
                    found = candidate
                    break
                }
            }
            let result = found
            await MainActor.run {
                guard current == self.attempt, self.stage == .checking else { return }
                self.checked(result, wanted: wanted, kind: kind)
            }
        }
    }

    // MARK: The lobby

    /// A host with the lobby: take a seat at once, then say whether this device can play, instead of leaving.
    private func lobbyJoined(_ wanted: PCNetplayGame) {
        guard let session else { return }
        stage = .lobby
        session.enterLobby()
        guard let system = GameSystem(rawValue: wanted.system), let kind = Self.crossPlayCores[system],
              kind.rawValue.caseInsensitiveCompare(wanted.core) == .orderedSame, let own = Self.builds[kind] else {
            session.setLobbyStatus("old", builds: [])
            lobbyProblem = String(format: "%@ (%@) can't be played with this iPhone yet.".localized, wanted.title, wanted.core)
            refreshStatus()
            return
        }
        if let problem = Self.biosProblem(system, wanted: wanted) {
            session.setLobbyStatus("bios", builds: [own], need: wanted.bios.first?.name)
            lobbyProblem = problem
            refreshStatus()
            return
        }
        session.setLobbyStatus("checking", builds: [own])
        lobbyProblem = nil
        let current = attempt
        findGame(wanted, system: system) { [weak self] found in
            guard let self, current == self.attempt, self.stage == .lobby, let session = self.session else { return }
            if let found {
                self.hostOptions = wanted.options
                self.gameID = found.game.id
                self.title = found.game.displayTitle
                self.lobbyProblem = nil
                session.setLobbyStatus("ready", builds: [own])
            } else {
                // Another copy of the same game ("file"), or none at all ("missing").
                let sameTitle = self.library?.games.contains {
                    $0.system == system && !$0.isDemo && $0.title.caseInsensitiveCompare(wanted.title) == .orderedSame } ?? false
                session.setLobbyStatus(sameTitle ? "file" : "missing", builds: [own])
                self.lobbyProblem = sameTitle
                    ? String(format: "Your copy of %@ isn't the same file as the host's.".localized, wanted.title)
                    : String(format: "To join, add your own copy of %@ to your library.".localized, wanted.title)
            }
            self.refreshStatus()
        }
    }

    /// The same game in this library: the same size first, then the rest, by the PC's keys. Main thread.
    private func findGame(_ wanted: PCNetplayGame, system: GameSystem, then done: @escaping ((game: Game, file: URL)?) -> Void) {
        guard let library else { return done(nil) }
        let all = library.games.filter { $0.system == system && !$0.isDemo }
        let ordered = all.filter { $0.sizeBytes == wanted.size } + all.filter { $0.sizeBytes != wanted.size }
        let candidates = ordered.map { (game: $0, file: library.fileURL(for: $0)) }
        let arcade = system == .arcade
        Task.detached(priority: .userInitiated) {
            var found: (game: Game, file: URL)?
            for candidate in candidates {
                guard let identity = try? (arcade ? Self.arcadeIdentity(of: candidate.file)
                                                  : Self.identity(of: candidate.file, cacheKey: candidate.game.id.uuidString)) else { continue }
                if (identity.sha256 != nil && identity.sha256 == wanted.sha256) || (identity.contentKey != nil && identity.contentKey == wanted.contentKey) {
                    found = candidate
                    break
                }
            }
            let result = found
            await MainActor.run { done(result) }
        }
    }

    /// The host started with this device: its game opens and takes the host's state or match.
    private func admitted() {
        guard stage == .lobby else { return }
        guard let gameID else {
            leave()
            stage = .ended("The host started, but this iPhone wasn't ready.".localized)
            return
        }
        stage = .ready
        gameToOpen = gameID
    }

    /// The host's Start (or Restart with everyone).
    func startRoom() {
        guard isHost, let session else { return }
        if let why = session.startFromLobby() {
            notice = (why, Date())
        } else {
            lobbyShown = false
        }
        refreshStatus()
    }

    /// The host takes a player out of the lobby.
    func removeFromRoom(seat: Int) {
        session?.removeFromLobby(slot: seat - 1)
        refreshStatus()
    }

    private func checked(_ found: (game: Game, file: URL)?, wanted: PCNetplayGame, kind: LibretroCore.Kind) {
        guard let found else {
            decline("they don't have the game", message: String(format: "To join, add your own copy of %@ to your library.".localized, wanted.title))
            return
        }
        if let running = NetplayLobby.shared.runningGame, running != found.game.id {
            decline("they're playing another game", message: "Close the game you're playing, then join again.".localized)
            return
        }
        hostOptions = wanted.options
        gameID = found.game.id
        title = found.game.displayTitle
        stage = .ready
        gameToOpen = found.game.id
    }

    private func decline(_ why: String, can: [String]? = nil, message: String) {
        if let can, let waiting = session {
            stage = .waitingForHost
            let current = attempt
            waiting.onSecondWelcome = { [weak self] game in
                guard let self, current == self.attempt, self.stage == .waitingForHost else { return }
                self.joined(game)
            }
            Task {
                guard await waiting.declineAndWait(why, can: can) else {
                    await MainActor.run { self.leaveWaiting(current, message: message) }
                    return
                }
                try? await Task.sleep(for: .seconds(60))
                await MainActor.run { self.leaveWaiting(current, message: message) }
            }
            return
        }
        let old = session
        session = nil
        stopStatus()
        stage = .ended(message)
        Task.detached { await old?.decline(why, can: can) }
    }

    /// Leaves after a wait for the host's second welcome that didn't come (or wasn't allowed).
    private func leaveWaiting(_ current: Int, message: String) {
        guard current == attempt, stage == .waitingForHost else { return }
        let old = session
        session = nil
        stopStatus()
        stage = .ended(message)
        old?.dispose()
    }

    // MARK: The game

    /// What a game starting now plays with, when it is this room's game.
    struct Attachment {
        let session: PCNetplaySession
        let isHost: Bool
        /// A joiner's game plays with exactly these core options (the host's).
        let hostOptions: [String: String]
        /// A large console's match: this start is from cold, with the match's saves and clock.
        var matchStart: MatchStart? = nil
    }

    /// What a large console's match starts every device with (kestrel-android docs/online-cores.md, section 4).
    struct MatchStart {
        let generation: Int32
        /// Slot A's folder for the match, holding only the host's saves.
        let folder: URL
        /// The console's clock: the host's, in seconds since 1970.
        let clock: Int64
        /// The core's save memory, when the host's had any.
        let battery: Data?
    }

    func attachment(for gameID: UUID) -> Attachment? {
        guard let session, !session.isClosed, self.gameID == gameID else { return nil }
        switch stage {
        case .hosting, .ready, .playing: break
        default: return nil
        }
        return Attachment(session: session, isHost: isHost, hostOptions: hostOptions, matchStart: matchStart)
    }

    /// The game started with the room's session attached.
    func gameStarted(_ gameID: UUID) {
        guard self.gameID == gameID, session != nil else { return }
        restarting = false
        matchStart = nil
        stage = .playing
        // The host's lobby comes up over its game once, when the room opens; it comes back when someone takes a seat.
        if isHost, !lobbyShownOnce {
            lobbyShownOnce = true
            lobbyShown = true
        }
    }

    /// A large console's match begins (PCNetplaySession, message 20): a folder of the match's own holds only the host's
    /// saves, and the game on screen starts again from cold with it and the host's clock. The player's own card isn't
    /// touched; a host's match saves go back to it when the game closes.
    private func startMatch(_ session: PCNetplaySession, generation: Int32, files: [(name: String, data: Data)], clock: Int64) {
        guard self.session === session, let gameID else { return }
        // A room has one match (it closes once it begins), so an older folder is a leftover.
        if let old = matchSaves {
            try? FileManager.default.removeItem(at: old.folder)
            matchSaves = nil
        }
        // An arcade game's saves are MAME's NVRAM files for its set, which it reads from <save folder>/mame/nvram/<set>.
        guard let folder = NetplaySaves.writeMatchFolder(files.filter { $0.name != "battery" }, inside: arcadeNVRAMPath(gameID)) else {
            session.matchFailed()
            return
        }
        matchSaves = (gameID, folder, isHost)
        matchStart = MatchStart(generation: generation, folder: folder, clock: clock, battery: files.first { $0.name == "battery" }?.data)
        matchRestart += 1
        // The game on screen starts again (PlayerView). If nothing does, the match can't begin.
        let current = attempt
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self, weak session] in
            guard let self, let session, current == self.attempt, self.matchStart?.generation == generation else { return }
            self.matchStart = nil
            session.matchFailed()
        }
    }

    /// Where MAME keeps this arcade game's NVRAM inside a save folder ("mame/nvram/<set>"); nil for any other game.
    private func arcadeNVRAMPath(_ gameID: UUID) -> String? {
        guard let library, let game = library.games.first(where: { $0.id == gameID }), game.system == .arcade else { return nil }
        return ArcadeSets.nvramPath(of: library.fileURL(for: game))
    }

    /// The game of a match closed for good: a host keeps what the match saved on its card, a guest keeps nothing.
    private func finishMatchSaves(_ gameID: UUID) {
        guard let saves = matchSaves, saves.gameID == gameID else { return }
        matchSaves = nil
        if saves.host, let library, let game = library.games.first(where: { $0.id == gameID }) {
            NetplaySaves.copyBack(from: saves.folder, game: game, file: library.fileURL(for: game))
        }
        try? FileManager.default.removeItem(at: saves.folder)
    }

    /// The game on screen is about to restart into the room (PlayerView).
    func keepForRestart() { restarting = true }

    /// The game closed: the room closes with it.
    func gameStopped(_ gameID: UUID) {
        if !restarting { finishMatchSaves(gameID) }
        guard self.gameID == gameID, !restarting, session != nil else { return }
        leave()
    }

    /// The game couldn't start: a joiner tells the host.
    func gameFailed(_ gameID: UUID) {
        guard self.gameID == gameID, session != nil else { return }
        restarting = false
        matchStart = nil
        if isHost {
            leave()
        } else {
            decline("the game didn't start on their iPhone", message: "The game didn't start, so you left the room.".localized)
        }
    }

    // MARK: Leaving

    func leave() {
        attempt += 1
        let old = session
        session = nil
        stopStatus()
        old?.dispose()
        stage = .idle
        code = nil
        status = nil
        gameID = nil
        restarting = false
        matchStart = nil
        lobbyShown = false
        lobbyShownOnce = false
        lobbyProblem = nil
    }

    func dismissEnded() {
        if case .ended = stage { stage = .idle }
    }

    private var isEnded: Bool {
        if case .ended = stage { return true }
        return false
    }

    private func reset() {
        leave()
        isHost = false
        title = nil
        notice = nil
        hostOptions = [:]
        gameToOpen = nil
    }

    private func adopt(_ session: PCNetplaySession) {
        self.session = session
        session.onNotice = { [weak self, weak session] text in
            guard let self, let session, self.session === session else { return }
            self.notice = (text, Date())
            self.refreshStatus()
        }
        session.onMatchStart = { [weak self, weak session] generation, files, clock in
            guard let self, let session else { return }
            self.startMatch(session, generation: generation, files: files, clock: clock)
        }
        session.onLobbyChanged = { [weak self, weak session] newcomer in
            guard let self, let session, self.session === session else { return }
            self.refreshStatus()
            // Someone took a seat: the host sees the lobby, unless a small console's game has begun (it takes them itself).
            if newcomer, self.isHost, self.stage == .playing, !(self.status?.started ?? false) || (self.status?.large ?? false) {
                self.lobbyShown = true
            }
        }
        session.onAdmitted = { [weak self, weak session] in
            guard let self, let session, self.session === session else { return }
            self.admitted()
        }
        session.onEnded = { [weak self, weak session] why in
            guard let self, let session, self.session === session else { return }
            self.session = nil
            self.stopStatus()
            self.status = nil
            self.stage = .ended(why)
        }
        statusTimer?.invalidate()
        statusTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.refreshStatus() }
        refreshStatus()
    }

    private func refreshStatus() {
        let now = session?.status()
        if now != status { status = now }
    }

    private func stopStatus() {
        statusTimer?.invalidate()
        statusTimer = nil
    }

    // MARK: Which game it is

    /// How the PC tells games apart (LibraryStore.ContentKey and HashMissingAsync on the PC): the SHA-256 of files up to
    /// 64 MB, and a content key, "crc:<CRC-32>:<size>" for files up to 512 MB or "ends:<SHA-256 of the first and last
    /// megabyte>:<size>" for larger ones. The phone's library keeps unpacked files, which is what the PC's key for a
    /// zipped game describes too (the CRC of the game inside).
    struct Identity {
        var sha256: String?
        var contentKey: String?
        var size: Int64
    }

    /// Cached per game, file size and date.
    static func identity(of file: URL, cacheKey: String) throws -> Identity {
        if file.pathExtension.lowercased() == "cue" { return try discIdentity(cue: file, cacheKey: cacheKey) }
        let values = try file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        let size = Int64(values.fileSize ?? 0)
        let stamp = "\(size):\(Int(values.contentModificationDate?.timeIntervalSince1970 ?? 0))"
        let key = "pcNetplay.identity." + cacheKey
        if let cached = UserDefaults.standard.string(forKey: key), cached.hasPrefix(stamp + "=") {
            let parts = cached.dropFirst(stamp.count + 1).split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            if parts.count == 2 {
                return Identity(sha256: parts[0].isEmpty ? nil : parts[0], contentKey: parts[1].isEmpty ? nil : parts[1], size: size)
            }
        }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var identity = Identity(sha256: nil, contentKey: nil, size: size)
        if size <= 512 << 20 {
            var crc = PCCrc32()
            var sha = SHA256()
            let hashes = size <= 64 << 20
            while true {
                let chunk = try autoreleasepool { try handle.read(upToCount: 4 << 20) } ?? Data()
                if chunk.isEmpty { break }
                chunk.withUnsafeBytes { crc.update($0) }
                if hashes { sha.update(data: chunk) }
            }
            identity.contentKey = String(format: "crc:%08x:", crc.value) + String(size)
            if hashes { identity.sha256 = sha.finalize().map { String(format: "%02x", $0) }.joined() }
        } else {
            let part = 1 << 20
            var both = try handle.read(upToCount: part) ?? Data()
            try handle.seek(toOffset: UInt64(size) - UInt64(part))
            both.append(try handle.read(upToCount: part) ?? Data())
            let digest = SHA256.hash(data: both).map { String(format: "%02x", $0) }.joined()
            identity.contentKey = "ends:" + digest + ":" + String(size)
        }
        UserDefaults.standard.set(stamp + "=" + (identity.sha256 ?? "") + "|" + (identity.contentKey ?? ""), forKey: key)
        return identity
    }

    /// An arcade game (kestrel-android docs/online-cores.md, "arcade"): its set's key, "mame:<set>:<SHA-256>"
    /// (ArcadeSets.onlineKey), and no SHA-256 of the file. Not cached: the key counts the parent, BIOS and device sets
    /// found beside it, which can come and go.
    static func arcadeIdentity(of file: URL) throws -> Identity {
        // Library games are found as MAME finds them, by their set's name in System/mame/roms.
        ArcadeSets.linkLibrary(gamesFolder: file.deletingLastPathComponent().deletingLastPathComponent())
        guard let key = ArcadeSets.onlineKey(of: file) else { throw CocoaError(.fileReadCorruptFile) }
        let values = try file.resourceValues(forKeys: [.fileSizeKey])
        return Identity(sha256: nil, contentKey: key, size: Int64(values.fileSize ?? 0))
    }

    // MARK: System files (online-cores.md section 2)

    /// The system files each console's core reads with these options (kestrel-android docs/online-cores.md, section 2), the
    /// same lists as Android's OnlinePlay.biosNames: one list of names for each file it needs, in the order the core tries
    /// them; the first one present counts. Neo Geo: aes.zip on the home console, else neogeo.zip. Atari 5200: the player's
    /// 5200.rom only when the room runs it, else the core's built-in Altirra OS, which every device has.
    static func biosNames(_ system: GameSystem, options: [String: String]) -> [[String]] {
        switch system {
        case .colecoVision: return [["colecovision.rom", "coleco.rom"]]
        case .intellivision: return [["exec.bin"], ["grom.bin"]]
        case .neoGeo: return [[options["geolith_system_type"] == "aes" ? "aes.zip" : "neogeo.zip"]]
        case .atari5200: return options["a5200_bios"] == "official" ? [["5200.rom"]] : []
        // Which of the two Beetle Saturn reads depends on the disc's region, so each one the host has must be the same.
        case .saturn: return LibretroCore.Kind.saturnBIOSNames.map { [$0] }
        default: return []
        }
    }

    /// The host's options that pick which system file its core reads, sent in the offer so every joiner's core reads the
    /// same one (a joiner runs exactly the host's options). The same choices as NeoGeo.coreOptions and LibretroHost's a5200.
    static func biosOptions(_ system: GameSystem?) -> [String: String] {
        switch system {
        case .neoGeo:
            NeoGeo.linkSharedBIOS()
            return ["geolith_system_type": NeoGeo.hasBIOS("aes.zip") ? "aes" : "mvs"]
        case .atari5200:
            return ["a5200_bios": FileManager.default.fileExists(atPath: systemFolder.appending(path: "5200.rom").path) ? "official" : "internal"]
        default: return [:]
        }
    }

    /// What a host announces in game.options, as Android and the PC announce theirs (kestrel-android
    /// docs/online-cores.md, section 1): every option it sets except the ones that only change its own picture or sound,
    /// the options that pick its system file, and the room's forced options on top. A guest runs exactly these, so a
    /// setting this player changed for the game (a GameCube's clock rate or language, say) is the guest's too.
    static func announcedOptions(_ system: GameSystem?, own: [String: String] = [:]) -> [String: String] {
        var options = own.filter { !Netplay.isLocalOption($0.key) }
        options.merge(biosOptions(system)) { _, bios in bios }
        if let system, let forced = roomOptions[system] { options.merge(forced) { _, room in room } }
        return options
    }

    private static var systemFolder: URL { URL.applicationSupportDirectory.appending(path: "System", directoryHint: .isDirectory) }

    /// The system files the host's core reads, by name and fingerprint.
    static func biosFingerprints(_ system: GameSystem?, options: [String: String]) -> [(name: String, sha256: String)] {
        guard let system else { return [] }
        if system == .neoGeo { NeoGeo.linkSharedBIOS() }
        return biosNames(system, options: options).compactMap { names in
            names.lazy.compactMap { name in sha256(of: systemFolder.appending(path: name)).map { (name: name, sha256: $0) } }.first
        }
    }

    /// Why this phone can't join with the host's system files, or nil. Only a file under the name the core reads first
    /// counts: the player's files are never renamed.
    static func biosProblem(_ system: GameSystem, wanted: PCNetplayGame) -> String? {
        if system == .neoGeo { NeoGeo.linkSharedBIOS() }
        let hosts = Dictionary(wanted.bios.map { ($0.name.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
        for names in biosNames(system, options: wanted.options) {
            guard let theirs = names.lazy.compactMap({ hosts[$0] }).first else { continue }
            guard let mine = names.first(where: { FileManager.default.fileExists(atPath: systemFolder.appending(path: $0).path) }) else {
                return String(format: "Your friend's %@ uses the system file %@. Add your own copy in Settings › System files, then join again.".localized, system.name, theirs.name)
            }
            if mine.caseInsensitiveCompare(theirs.name) != .orderedSame || sha256(of: systemFolder.appending(path: mine)) != theirs.sha256 {
                return String(format: "Your %@ isn't the same as your friend's, so your games would drift apart. Both of you need the same system file.".localized, mine)
            }
        }
        return nil
    }

    private static func sha256(of file: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: file.resolvingSymlinksInPath()) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try? handle.read(upToCount: 1 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// A disc of several files (kestrel-android docs/online-cores.md, "A disc of several files"): "disc:<SHA-256>:<total
    /// size>", the lower-case hex SHA-256 of each track file's own key and a line feed, in the order of the .cue, a file
    /// named twice counted once; the sizes added up. File names don't count.
    static func discIdentity(cue: URL, cacheKey: String) throws -> Identity {
        let data = try Data(contentsOf: cue)
        let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        var names: [String] = []
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard line.count > 5, line.prefix(5).uppercased() == "FILE " else { continue }
            let rest = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            let name: String
            if rest.hasPrefix("\""), let close = rest.dropFirst().firstIndex(of: "\"") {
                name = String(rest[rest.index(after: rest.startIndex)..<close])
            } else {
                name = String(rest.split(separator: " ", maxSplits: 1).first ?? "")
            }
            if !name.isEmpty && !names.contains(name) { names.append(name) }
        }
        guard !names.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        var keys = ""
        var total: Int64 = 0
        for name in names {
            let track = cue.deletingLastPathComponent().appendingPathComponent(name)
            let part = try identity(of: track, cacheKey: cacheKey + "/" + name)
            guard let key = part.contentKey else { throw CocoaError(.fileReadCorruptFile) }
            keys += key + "\n"
            total += part.size
        }
        let digest = SHA256.hash(data: Data(keys.utf8)).map { String(format: "%02x", $0) }.joined()
        return Identity(sha256: nil, contentKey: "disc:" + digest + ":" + String(total), size: total)
    }
}

// MARK: The sheet's section

/// "Play with a PC" in the Play online sheet: host a room and give the PC its code, or join the PC's room.
struct PCNetplaySection: View {
    let game: Game
    let file: URL
    @State private var joinCode = ""
    private var pc: PCNetplay { PCNetplay.shared }

    var body: some View {
        Section {
            if !PCNetplay.supports(game, file: file) {
                Label(PCNetplay.unsupportedReason(game, file: file), systemImage: "desktopcomputer")
            } else {
                rows
            }
        } header: {
            Text("Play with a PC or Android")
        } footer: {
            Text("With Kestrel Lab for Windows or Android. One player hosts and gives the other the room code. Both need their own copy of exactly the same game, on the same emulator core. The host's game, settings and saves are used; the joiner's own saves aren't changed. Rewind, fast-forward, cheats and loading save states are off while you play.")
        }
    }

    @ViewBuilder
    private var rows: some View {
        switch pc.stage {
        case .opening, .joining, .checking, .waitingForHost:
            HStack(spacing: 10) {
                ProgressView()
                Text(progressText)
            }
            Button("Cancel", role: .destructive) { pc.leave() }
        case .lobby:
            // A joiner in the host's lobby: who is there, and what this device still needs.
            PCLobbyRows()
            if let problem = pc.lobbyProblem {
                Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
            HStack(spacing: 10) {
                ProgressView()
                Text(String(format: "Waiting for %@ to start".localized, pc.status?.lobby.first?.name ?? "the host".localized))
            }
            Button("Leave the room", role: .destructive) { pc.leave() }
        case .hosting, .ready, .playing:
            if pc.isHost, let code = pc.code {
                PCRoomCode(code: code)
            }
            statusRow
            Button(pc.isHost ? "Close the room".localized : "Leave the room".localized, role: .destructive) { pc.leave() }
        case .idle, .ended:
            if case .ended(let message) = pc.stage {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
            Button { pc.host(game: game, file: file) } label: { Label("Host, and give the others a code", systemImage: "desktopcomputer") }
            HStack {
                TextField("Room code", text: $joinCode)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .font(.body.monospaced())
                    .submitLabel(.join)
                    .onSubmit { pc.join(code: joinCode) }
                Button("Join") { pc.join(code: joinCode) }
                    .disabled(joinCode.trimmingCharacters(in: .whitespaces).count != 6)
            }
        }
    }

    @ViewBuilder
    private var statusRow: some View {
        if let status = pc.status {
            HStack(spacing: 10) {
                Image(systemName: status.others.isEmpty ? "hourglass" : "checkmark.circle.fill")
                    .foregroundStyle(status.others.isEmpty ? Color.secondary : Color.green)
                Text(PCNetplayBadge.statusText(status, title: pc.title))
                Spacer(minLength: 0)
                if let trip = status.roundTrip { NetplayPing(seconds: trip / 1000) }
            }
            .font(.callout)
        }
        if let notice = pc.notice {
            Text(notice.text).font(.caption).foregroundStyle(.secondary)
        }
    }

    private var progressText: String {
        switch pc.stage {
        case .opening: "Opening a room…".localized
        case .joining: "Joining the room…".localized
        case .checking: "Looking for the game in your library…".localized
        case .waitingForHost: "Your device doesn't have the host's emulator for this game. Waiting up to a minute for the host to change to one you share…".localized
        default: ""
        }
    }
}

// MARK: The lobby

/// The room code, large, with Copy and Share.
struct PCRoomCode: View {
    let code: String

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Room code").font(.caption).foregroundStyle(.secondary)
                Text(code).font(.title.monospaced().weight(.semibold)).textSelection(.enabled)
            }
            Spacer()
            Button {
                UIPasteboard.general.string = code
            } label: { Image(systemName: "doc.on.doc") }
                .buttonStyle(.borderless)
                .accessibilityLabel("Copy the room code")
            ShareLink(item: code) { Image(systemName: "square.and.arrow.up") }
                .buttonStyle(.borderless)
        }
    }
}

/// Everyone in the room's lobby, one row each: seat, name, device and status. The host can take a player out.
struct PCLobbyRows: View {
    private var pc: PCNetplay { PCNetplay.shared }

    var body: some View {
        ForEach(pc.status?.lobby ?? [], id: \.seat) { player in
            HStack(spacing: 12) {
                Text("P\(player.seat)").font(.callout.monospacedDigit().weight(.semibold)).foregroundStyle(.secondary)
                Image(systemName: Self.icon(player.device)).frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(player.name).lineLimit(1)
                    Text(Self.statusText(player)).font(.caption).foregroundStyle(player.status == "ready" ? Color.green : Color.orange)
                }
                Spacer(minLength: 0)
                if pc.isHost, player.seat > 1, !player.inGame {
                    Button(role: .destructive) { pc.removeFromRoom(seat: player.seat) } label: { Image(systemName: "person.fill.xmark") }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(String(format: "Remove %@".localized, player.name))
                }
            }
        }
    }

    static func icon(_ device: String) -> String {
        switch device {
        case "iphone": "iphone"
        case "android": "candybarphone"
        case "pc": "desktopcomputer"
        default: "person.crop.circle"
        }
    }

    static func statusText(_ player: PCNetplaySession.LobbyPlayer) -> String {
        if player.inGame && player.seat > 1 { return "Playing".localized }
        switch player.status {
        case "ready": return "Ready".localized
        case "checking": return "Checking their game…".localized
        case "missing": return "Doesn't have this game".localized
        case "file": return "Has a different copy of this game".localized
        case "bios": return "Needs a system file".localized
        case "old": return "Needs to update Kestrel Lab".localized
        default: return player.status
        }
    }
}

/// The host's lobby, over its game: who has joined, and Start once everyone is ready.
struct PCLobbyView: View {
    @Environment(\.dismiss) private var dismiss
    private var pc: PCNetplay { PCNetplay.shared }

    private var waiting: [PCNetplaySession.LobbyPlayer] { (pc.status?.lobby ?? []).filter { $0.seat > 1 && !$0.inGame } }
    private var started: Bool { pc.status?.started ?? false }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if let code = pc.code { PCRoomCode(code: code) }
                } header: {
                    Text(pc.title ?? "")
                } footer: {
                    Text("Friends join with this code from Kestrel Lab on a PC, Android or iPhone. Start when everyone is ready.")
                }
                Section("Players") {
                    PCLobbyRows()
                }
                Section {
                    if !started || (pc.status?.large ?? false) {
                        Button {
                            pc.startRoom()
                        } label: {
                            Label(started ? "Restart with everyone".localized : "Start".localized, systemImage: "play.fill")
                                .font(.headline)
                        }
                        .disabled(waiting.isEmpty || waiting.contains { $0.status != "ready" })
                    }
                    if let notice = pc.notice {
                        Text(notice.text).font(.caption).foregroundStyle(.secondary)
                    }
                } footer: {
                    if started && (pc.status?.large ?? false) {
                        Text("This console's match can't take anyone mid-game: restarting brings everyone waiting in, from the start.")
                    } else if started {
                        Text("The game has begun: anyone who joins now comes in as soon as they're ready.")
                    }
                }
                Section {
                    Button("Close the room", role: .destructive) {
                        pc.leave()
                        dismiss()
                    }
                }
            }
            .navigationTitle("Lobby")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .tint(Theme.v)
    }
}

// MARK: The in-game badge

/// Over the game while it is in a room with a PC: the room code until someone joins, then who is playing, the
/// connection and the latest news.
struct PCNetplayBadge: View {
    var onLeave: () -> Void
    private var pc: PCNetplay { PCNetplay.shared }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Image(systemName: "desktopcomputer")
                    if let status = pc.status {
                        Text(Self.statusText(status, title: nil)).lineLimit(1)
                        if let trip = status.roundTrip { NetplayPing(seconds: trip / 1000) }
                    }
                    Menu {
                        if pc.isHost {
                            Button { pc.lobbyShown = true } label: { Label("Show the lobby", systemImage: "person.3") }
                        }
                        Button(pc.isHost ? "Close the room".localized : "Leave the room".localized, role: .destructive, action: onLeave)
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
                .font(.caption.weight(.semibold))
                if let notice = pc.notice, context.date.timeIntervalSince(notice.at) < 5 {
                    Text(notice.text).font(.caption)
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    static func statusText(_ status: PCNetplaySession.Status, title: String?) -> String {
        if status.others.isEmpty {
            return status.isHost ? String(format: "Room %@ · waiting for players".localized, status.code) : "Connecting to the host…".localized
        }
        let names = status.others.joined(separator: ", ")
        if status.syncing { return String(format: "%@ · sending the game".localized, names) }
        return String(format: "Playing with %@ · Player %d".localized, names, status.localSlot + 1)
    }
}
