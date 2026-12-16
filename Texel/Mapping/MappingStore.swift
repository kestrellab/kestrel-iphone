import Foundation
import GameController
import Observation

/// A button on a modern controller that can be given a different job.
/// The d-pad and sticks keep their meaning; Menu belongs to Texel's own in-game menu.
enum PadSource: String, CaseIterable, Codable, Identifiable {
    case south, east, west, north, l1, r1, l2, r2, l3, r3, options

    var id: String { rawValue }

    var title: String {
        switch self {
        case .south: "A · bottom"
        case .east: "B · right"
        case .west: "X · left"
        case .north: "Y · top"
        case .l1: "L1 · left bumper"
        case .r1: "R1 · right bumper"
        case .l2: "L2 · left trigger"
        case .r2: "R2 · right trigger"
        case .l3: "L3 · left stick press"
        case .r3: "R3 · right stick press"
        case .options: "Options"
        }
    }

    /// The short glyph drawn on the controller.
    var glyph: String {
        switch self {
        case .south: "A"
        case .east: "B"
        case .west: "X"
        case .north: "Y"
        case .options: "≡"
        default: rawValue.uppercased()
        }
    }

    func isPressed(on pad: GCExtendedGamepad) -> Bool {
        switch self {
        case .south: pad.buttonA.isPressed
        case .east: pad.buttonB.isPressed
        case .west: pad.buttonX.isPressed
        case .north: pad.buttonY.isPressed
        case .l1: pad.leftShoulder.isPressed
        case .r1: pad.rightShoulder.isPressed
        case .l2: pad.leftTrigger.isPressed
        case .r2: pad.rightTrigger.isPressed
        case .l3: pad.leftThumbstickButton?.isPressed == true
        case .r3: pad.rightThumbstickButton?.isPressed == true
        case .options: pad.buttonOptions?.isPressed == true
        }
    }

    /// What the button does with no profile. Buttons map by position: south is libretro B, east is A.
    /// Consoles without a second pair of triggers fold L2 and R2 into L and R.
    func standardTarget(for system: GameSystem) -> RetroPad? {
        if system == .n64 {
            switch self {
            case .l1: return .select  // Mupen's independent C-button layout assigns L here.
            case .r1: return .r2
            case .options: return .start
            default: break
            }
        }
        let extended = system.keepsTriggersApart
        return switch self {
        case .south: .b
        case .east: .a
        case .west: .y
        case .north: .x
        case .l1: .l
        case .r1: .r
        case .l2: extended ? .l2 : .l
        case .r2: extended ? .r2 : .r
        case .l3: extended ? .l3 : nil
        case .r3: extended ? .r3 : nil
        case .options: .select
        }
    }
}

extension GameSystem {
    /// The console's own buttons that a controller button can be pointed at, with the names printed on the hardware.
    var padButtons: [(button: RetroPad, name: String)] {
        switch self {
        case .nes, .gb, .gbc:
            [(.a, "A"), (.b, "B"), (.select, "Select"), (.start, "Start")]
        case .gba:
            [(.a, "A"), (.b, "B"), (.l, "L"), (.r, "R"), (.select, "Select"), (.start, "Start")]
        case .snes, .nds:
            [(.a, "A"), (.b, "B"), (.x, "X"), (.y, "Y"), (.l, "L"), (.r, "R"), (.select, "Select"), (.start, "Start")]
        case .n3ds:
            [(.a, "A"), (.b, "B"), (.x, "X"), (.y, "Y"), (.l, "L"), (.r, "R"), (.l2, "ZL"), (.r2, "ZR"), (.select, "Select"), (.start, "Start")]
        case .genesis, .segaCD, .sega32x:
            [(.y, "A"), (.b, "B"), (.a, "C"), (.l, "X"), (.x, "Y"), (.r, "Z"), (.select, "Mode"), (.start, "Start")]
        // Gearsystem: button 1 is libretro B, 2 is A; Start is the console's Pause button and Select its Reset.
        case .sg1000:
            [(.b, "1"), (.a, "2"), (.start, "Pause")]
        case .masterSystem:
            [(.b, "1"), (.a, "2"), (.start, "Pause"), (.select, "Reset")]
        case .gameGear:
            [(.b, "1"), (.a, "2"), (.start, "Start")]
        // Beetle PCE Fast: button I is libretro A, II is B, and Start is RUN.
        case .pcEngine:
            [(.a, "I"), (.b, "II"), (.select, "Select"), (.start, "Run")]
        // Stella: the joystick's button, the console's switches (difficulty A and B for each player, colour and B&W).
        case .atari2600:
            [(.b, "Fire"), (.select, "Select"), (.start, "Reset"), (.l, "Left difficulty A"), (.l2, "Left difficulty B"),
             (.r, "Right difficulty A"), (.r2, "Right difficulty B"), (.l3, "Color"), (.r3, "Black and white")]
        // Beetle VB: A, B, L, R, Select, Start, and the right-hand d-pad on L2 (up), R3 (right), L3 (down) and R2 (left).
        case .virtualBoy:
            [(.a, "A"), (.b, "B"), (.l, "L"), (.r, "R"), (.select, "Select"), (.start, "Start"),
             (.l2, "Right pad up"), (.r3, "Right pad right"), (.l3, "Right pad down"), (.r2, "Right pad left")]
        // Handy: A, B, the two option buttons on L and R, Start is Pause.
        case .lynx:
            [(.a, "A"), (.b, "B"), (.l, "Option 1"), (.r, "Option 2"), (.start, "Pause")]
        // Virtual Jaguar (libretro.c): A, B and C on libretro A, B and Y; Select is Pause and Start is Option; X, L, R, L2, R2,
        // L3 and R3 are keypad 0 to 6. The whole keypad is also on screen (the keypad button while playing).
        case .jaguar:
            [(.a, "A"), (.b, "B"), (.y, "C"), (.select, "Pause"), (.start, "Option"), (.x, "Keypad 0"), (.l, "Keypad 1"),
             (.r, "Keypad 2"), (.l2, "Keypad 3"), (.r2, "Keypad 4"), (.l3, "Keypad 5"), (.r3, "Keypad 6")]
        // Beetle NeoPop: libretro B is the console's A, A its B, Start its Option.
        case .ngp:
            [(.b, "A"), (.a, "B"), (.start, "Option")]
        // Beetle WonderSwan: the d-pad is the X pad, the Y pad is on L (left), R2 (up), R (right) and L2 (down); Select
        // turns the picture for games played upright.
        case .wonderSwan:
            [(.a, "A"), (.b, "B"), (.start, "Start"), (.r2, "Y1 (up)"), (.r, "Y2 (right)"), (.l2, "Y3 (down)"), (.l, "Y4 (left)"),
             (.select, "Rotate")]
        case .n64:
            [(.b, "A"), (.y, "B"), (.l2, "Z"), (.select, "L"), (.r2, "R"), (.start, "Start"),
             (.x, "C up"), (.a, "C down"), (.l, "C left"), (.r, "C right")]
        case .dreamcast:
            [(.b, "A"), (.a, "B"), (.y, "X"), (.x, "Y"), (.l2, "L"), (.r2, "R"), (.start, "Start")]
        case .saturn:
            // Both Saturn cores read the pad the same way (Beetle's input.c, Yabause's libretro.c).
            [(.b, "A"), (.a, "B"), (.r, "C"), (.y, "X"), (.x, "Y"), (.l, "Z"), (.l2, "L"), (.r2, "R"), (.start, "Start")]
        case .ps1, .ps2:
            [(.b, "Cross"), (.a, "Circle"), (.y, "Square"), (.x, "Triangle"), (.l, "L1"), (.r, "R1"), (.l2, "L2"), (.r2, "R2"),
             (.l3, "L3"), (.r3, "R3"), (.select, "Select"), (.start, "Start")]
        case .psp, .vita:
            [(.b, "Cross"), (.a, "Circle"), (.y, "Square"), (.x, "Triangle"), (.l, "L"), (.r, "R"), (.select, "Select"), (.start, "Start")]
        case .gamecube:
            [(.a, "A"), (.b, "B"), (.x, "X"), (.y, "Y"), (.l2, "L"), (.r2, "R"), (.r, "Z"), (.start, "Start")]
        case .wii:
            [(.a, "A"), (.b, "B"), (.x, "C"), (.y, "Z"), (.l, "Minus"), (.r, "Plus"), (.start, "1"), (.select, "2"),
             (.r2, "Shake Remote"), (.l2, "Shake Nunchuk"), (.l3, "Hold for Nunchuk swing")]
        case .wiiu, .nintendoSwitch:
            [(.a, "A"), (.b, "B"), (.x, "X"), (.y, "Y"), (.l, "L"), (.r, "R"), (.l2, "ZL"), (.r2, "ZR"),
             (.l3, "Left stick button"), (.r3, "Right stick button"), (.select, "Minus"), (.start, "Plus")]
        case .arcade:
            // MAME's libretro input (input_retro.cpp): buttons 1 to 6 on B, A, Y, X, L, R; Select drops a coin.
            [(.b, "Button 1"), (.a, "Button 2"), (.y, "Button 3"), (.x, "Button 4"), (.l, "Button 5"), (.r, "Button 6"),
             (.select, "Coin"), (.start, "Start")]
        // Geolith (libretro.c): A to D on B, A, Y, X; Select is Select on the home console and drops a coin on the MVS; L
        // and R press C+D and A+B together.
        case .neoGeo, .neoGeoCD:
            [(.b, "A"), (.a, "B"), (.y, "C"), (.x, "D"), (.select, "Select / Coin"), (.start, "Start"), (.l, "C+D"), (.r, "A+B")]
        // FreeIntv (libretro.c): the three action buttons on A, B and Y; L2 and R2 are the keypad's Clear and Enter, L3 and
        // R3 its 0 and 5; X repeats the last keypad key. The whole keypad is on screen (the keypad button while playing).
        case .intellivision:
            [(.a, "Left action"), (.b, "Right action"), (.y, "Top action"), (.x, "Last keypad key"), (.l2, "Keypad Clear"),
             (.r2, "Keypad Enter"), (.l3, "Keypad 0"), (.r3, "Keypad 5"), (.start, "Pause"), (.select, "Swap controllers")]
        // Gearcoleco (libretro.cpp): libretro B is the left button, A the right; keypad 1 to 8 on Y, X, L, R, L2, R2, L3, R3,
        // * on Start and # on Select. The whole keypad is on screen.
        case .colecoVision:
            [(.b, "Left button"), (.a, "Right button"), (.y, "Keypad 1"), (.x, "Keypad 2"), (.l, "Keypad 3"), (.r, "Keypad 4"),
             (.l2, "Keypad 5"), (.r2, "Keypad 6"), (.l3, "Keypad 7"), (.r3, "Keypad 8"), (.start, "Keypad *"), (.select, "Keypad #")]
        // a5200 (libretro.c, RetroPad layout): the two fire buttons on A and B, keypad * and # on Y and X, 0, 1, 5, 3 and 7
        // on R, R2, R3, L2 and L3. The whole keypad is on screen.
        case .atari5200:
            [(.a, "Fire 1"), (.b, "Fire 2"), (.y, "Keypad *"), (.x, "Keypad #"), (.r, "Keypad 0"), (.r2, "Keypad 1"),
             (.r3, "Keypad 5"), (.l2, "Keypad 3"), (.l3, "Keypad 7"), (.select, "Pause"), (.start, "Start")]
        // ProSystem (libretro.c): button 1 is libretro B, 2 is A; the console's switches on X, Select, Start, L and R.
        case .atari7800:
            [(.b, "1"), (.a, "2"), (.x, "Reset"), (.select, "Select"), (.start, "Pause"), (.l, "Left difficulty"),
             (.r, "Right difficulty")]
        // Beetle PC-FX (libretro.cpp): I to VI on A, B, X, Y, L, R; the two mode switches on L2 and R2.
        case .pcfx:
            [(.a, "I"), (.b, "II"), (.x, "III"), (.y, "IV"), (.l, "V"), (.r, "VI"), (.l2, "Mode 1"), (.r2, "Mode 2"),
             (.select, "Select"), (.start, "Run")]
        // PokeMini (libretro.c): A, B, C on R, the shake sensor on L, the power button on Select.
        case .pokemonMini:
            [(.a, "A"), (.b, "B"), (.r, "C"), (.l, "Shake"), (.select, "Power")]
        // MARK: Home computers
        // blueMSX (libretro.c): the joystick's two triggers on A and B; the keyboard is on screen and on a hardware one.
        case .msx:
            [(.a, "Trigger A"), (.b, "Trigger B")]
        // VICE: B is the joystick's fire button, X Space, L2 RUN/STOP and R2 Return; Kestrel Lab puts F1 on Select and
        // Return on Start (Computers.optionDefaults).
        case .c64:
            [(.b, "Fire"), (.x, "Space"), (.select, "F1"), (.start, "Return"), (.l2, "RUN/STOP"), (.r2, "Return")]
        // PUAE: B fires, X is Space, L2 and R2 the mouse buttons; Select is Esc and Start Return (Computers).
        case .amiga:
            [(.b, "Fire"), (.a, "Fire 2"), (.x, "Space"), (.select, "Esc"), (.start, "Return"), (.l2, "Left mouse button"),
             (.r2, "Right mouse button")]
        // DOSBox Pure maps the pad per game from its own list of games; otherwise the pad is a joystick.
        case .dos:
            [(.b, "Button 1"), (.a, "Button 2"), (.y, "Button 3"), (.x, "Button 4")]
        // MARK: Game engines
        // Each core's own pad (Engines.optionDefaults for ScummVM's), named for what the buttons do.
        case .scummvm:
            [(.a, "Left click"), (.b, "Right click"), (.x, "Game menu (F5)"), (.y, "Escape"), (.l, "F1"), (.r, "Space"),
             (.select, "Skip line"), (.start, "ScummVM menu")]
        case .doom:
            [(.y, "Use"), (.a, "Next weapon"), (.x, "Previous weapon"), (.b, "Last message"), (.l2, "Run"), (.r2, "Fire"),
             (.l, "Quick load"), (.r, "Quick save"), (.select, "Map"), (.start, "Menu")]
        case .quake:
            [(.b, "Swim down"), (.a, "Strafe right"), (.x, "Strafe left"), (.y, "Swim up"), (.l, "Previous weapon"),
             (.r, "Next weapon"), (.l2, "Jump"), (.r2, "Fire"), (.select, "Scores"), (.start, "Menu")]
        case .wolf3d:
            [(.a, "Fire"), (.b, "Use"), (.x, "Run"), (.y, "Status"), (.l, "Strafe left"), (.r, "Strafe right"),
             (.l2, "Previous weapon"), (.r2, "Next weapon"), (.select, "Map"), (.start, "Menu")]
        case .caveStory:
            [(.b, "Jump"), (.a, "Fire"), (.l, "Previous weapon"), (.r, "Next weapon"), (.x, "Map"), (.select, "Options"),
             (.start, "Inventory")]
        case .rpgMaker:
            [(.a, "OK"), (.b, "Cancel"), (.x, "Menu"), (.y, "Shift"), (.start, "Settings")]
        // The second set of computers, each as its core reads the pad.
        // VICE's other machines: as the C64 (Computers.secondSetOptionDefaults).
        case .vic20, .c128, .plus4, .pet:
            [(.b, "Fire"), (.x, "Space"), (.select, "F1"), (.start, "Return"), (.l2, "RUN/STOP"), (.r2, "Return")]
        // Fuse (libretro.c): every face button fires; L is Enter and R Space.
        case .zxSpectrum:
            [(.b, "Fire"), (.a, "Fire"), (.y, "Fire"), (.l, "Enter"), (.r, "Space")]
        // 81 (libretro.cpp): the joystick keys 5 to 8, every button is 0.
        case .zx81:
            [(.b, "0 (fire)"), (.a, "0 (fire)")]
        // Caprice32: B and A the joystick's two fire buttons.
        case .amstradCPC:
            [(.b, "Fire 1"), (.a, "Fire 2")]
        // Atari800 (libretro-core.c): B and A fire, Y Space, X Return; the console keys on Select, Start and L.
        case .atari8bit:
            [(.b, "Fire"), (.a, "Fire 2"), (.y, "Space"), (.x, "Return"), (.select, "Select"), (.start, "Start"), (.l, "Option"),
             (.l2, "Esc"), (.r2, "Help")]
        // Hatari (main_retro.c): B fires, Y jumps (Up), A is the third button; the mouse is the picture.
        case .atariST:
            [(.b, "Fire"), (.y, "Jump"), (.a, "Fire 3")]
        // Mini vMac (retrostubs.c): the Mac has no joystick; Select switches the pad to moving the mouse, A clicks.
        case .mac:
            [(.select, "Pad moves the mouse"), (.a, "Click")]
        // X Millennium (joymng.c) and Neko Project II Kai: the joystick's buttons on A, B, X and Y.
        case .x1, .pc98:
            [(.a, "Button 1"), (.b, "Button 2"), (.x, "Button 3"), (.y, "Button 4")]
        // AppleWin (libretro.cpp): the joystick's two buttons (Open and Solid Apple).
        case .appleII:
            [(.a, "Button 0"), (.b, "Button 1")]
        // The third batch and the fantasy consoles (ThirdBatch.swift).
        case .channelF, .odyssey2, .gameAndWatch, .vectrex, .superCassetteVision, .superGrafx, .supervision, .megaDuck, .cd32, .naomi, .atomiswave, .pico8, .tic80, .wasm4, .lowResNX, .arduboy, .uzebox, .vircon32, .lutro, .chip8, .cdi, .creatiVision, .myVision, .vmu, .hyperScan, .playdia, .microW8, .gameTank, .uxn:
            thirdBatchPadButtons
        // The extras batch (ExtrasBatch.swift).
        case .fmTowns, .bbcMicro, .commanderX16, .pcXT, .p2000t, .bk, .enterprise, .cassetteVision, .ti83, .dice, .doom3, .quake2, .freeGames, .gameMusic, .iphoneOS:
            extrasPadButtons
        }
    }

    var supportsMapping: Bool { !padButtons.isEmpty }

    /// A pair of triggers can open rewind when the console and the player's custom bindings leave it available.
    func allowsTriggerRewind(using profile: MappingProfile?) -> Bool {
        guard rewindAvailable, !padButtons.contains(where: { $0.button == .l2 || $0.button == .r2 }) else { return false }
        return [PadSource.l2, .r2].allSatisfy { source in
            guard let target = profile?.target(for: source) else { return true }
            return target == source.standardTarget(for: self)
        }
    }

    /// Systems whose core takes the full twin-stick pad.
    var hasExtendedPad: Bool {
        switch self {
        case .dreamcast, .saturn, .ps1, .n64, .ps2, .psp, .gamecube, .wii, .wiiu, .nintendoSwitch, .n3ds: true
        default: false
        }
    }

    /// Consoles without sticks whose cores still need L2, R2, L3 and R3 apart from L and R (the 2600's switches, the
    /// WonderSwan's Y pad, the Virtual Boy's right-hand d-pad). The left stick keeps working as the d-pad on them.
    var keepsTriggersApart: Bool {
        hasExtendedPad || [.atari2600, .wonderSwan, .virtualBoy, .jaguar, .intellivision, .colecoVision, .atari5200, .pcfx].contains(self)
    }

    func padButtonName(_ button: RetroPad?) -> String {
        guard let button else { return "Nothing" }
        return padButtons.first { $0.button == button }?.name ?? "Nothing"
    }
}

/// A named set of button assignments for one console.
struct MappingProfile: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var system: GameSystem
    /// Controller button to the console button's libretro id. -1 means the button does nothing.
    /// A button that isn't listed keeps its standard job.
    var assignments: [String: Int] = [:]

    func target(for source: PadSource) -> RetroPad? {
        guard let raw = assignments[source.rawValue] else { return source.standardTarget(for: system) }
        return raw < 0 ? nil : RetroPad(rawValue: UInt32(raw))
    }

    mutating func set(_ button: RetroPad?, for source: PadSource) {
        assignments[source.rawValue] = button.map { Int($0.rawValue) } ?? -1
    }

    var isStandard: Bool {
        PadSource.allCases.allSatisfy { target(for: $0) == $0.standardTarget(for: system) }
    }

    /// Makes `source` press `target`. A button that pressed `target` before takes over `source`'s old job, so a swap
    /// never leaves a console button without a controller button.
    mutating func capture(_ source: PadSource, for target: RetroPad) {
        let previous = self.target(for: source)
        guard previous != target else { return }
        for other in PadSource.allCases where other != source && self.target(for: other) == target {
            set(previous, for: other)
        }
        set(target, for: source)
    }

    /// The controller buttons that press `target`.
    func sources(for target: RetroPad) -> [PadSource] {
        PadSource.allCases.filter { self.target(for: $0) == target }
    }
}

/// Mapping profiles, the profile each console uses, and the profile a single game uses instead.
@Observable
final class MappingStore {
    private(set) var profiles: [MappingProfile] = []
    /// System raw value to profile id.
    private(set) var systemDefaults: [String: UUID] = [:]
    /// Game id to profile id.
    private(set) var gameChoices: [String: UUID] = [:]

    private struct Saved: Codable {
        var profiles: [MappingProfile]
        var systemDefaults: [String: UUID]
        var gameChoices: [String: UUID]
    }

    @ObservationIgnored private let file: URL = {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("mappings.json")
    }()

    init() {
        guard let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode(Saved.self, from: data) else { return }
        profiles = saved.profiles
        systemDefaults = saved.systemDefaults
        gameChoices = saved.gameChoices
    }

    private func save() {
        let saved = Saved(profiles: profiles, systemDefaults: systemDefaults, gameChoices: gameChoices)
        if let data = try? JSONEncoder().encode(saved) { try? data.write(to: file, options: .atomic) }
    }

    func profiles(for system: GameSystem) -> [MappingProfile] {
        profiles.filter { $0.system == system }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func profile(_ id: UUID?) -> MappingProfile? {
        guard let id else { return nil }
        return profiles.first { $0.id == id }
    }

    func defaultProfile(for system: GameSystem) -> MappingProfile? { profile(systemDefaults[system.rawValue]) }

    /// The profile chosen for this game alone, if any.
    func choice(for game: Game) -> MappingProfile? {
        profile(gameChoices[game.id.uuidString]).flatMap { $0.system == game.system ? $0 : nil }
    }

    /// The profile in force when this game starts: its own if it has one, otherwise the console's.
    func active(for game: Game) -> MappingProfile? {
        choice(for: game) ?? defaultProfile(for: game.system)
    }

    @discardableResult
    func add(name: String, system: GameSystem, copying source: MappingProfile? = nil) -> MappingProfile {
        var profile = MappingProfile(name: name, system: system)
        profile.assignments = source?.assignments ?? [:]
        profiles.append(profile)
        // The first profile for a console becomes the one it uses.
        if systemDefaults[system.rawValue] == nil { systemDefaults[system.rawValue] = profile.id }
        save()
        return profile
    }

    func update(_ profile: MappingProfile) {
        guard let index = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        profiles[index] = profile
        save()
    }

    func delete(_ profile: MappingProfile) {
        profiles.removeAll { $0.id == profile.id }
        systemDefaults = systemDefaults.filter { $0.value != profile.id }
        gameChoices = gameChoices.filter { $0.value != profile.id }
        save()
    }

    func setDefault(_ profile: MappingProfile?, for system: GameSystem) {
        systemDefaults[system.rawValue] = profile?.id
        save()
    }

    func setChoice(_ profile: MappingProfile?, for game: Game) {
        gameChoices[game.id.uuidString] = profile?.id
        save()
    }
}
