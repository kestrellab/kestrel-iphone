import Foundation

/// Which bundled core runs a console that has more than one: Settings › Emulator cores holds a default for each such
/// console, and each game can choose its own in Game settings › Core (`GamePreferences.core`). A game with no choice of
/// its own follows the console's default, so a game added later starts on that default too.
///
/// A choice a game file can't run on falls back to the console's automatic pick (`LibretroCore.Kind.forSystem`):
/// Beetle Saturn without the player's Saturn BIOS or for an .iso image, ARMSX2 without a PS2 BIOS or for a .cue or .isz,
/// and the alternative cores (AlternateCores.swift) for a file type they don't open or without a BIOS they need.
enum CoreChoice {
    struct Option: Identifiable, Equatable {
        let kind: LibretroCore.Kind
        let name: String
        /// One line: accuracy, speed and what it adds.
        let summary: String
        var id: String { kind.rawValue }
    }

    /// The consoles with a choice, in the order Settings lists them.
    static let consoles: [GameSystem] = [.nes, .snes, .genesis, .segaCD, .masterSystem, .gameGear, .sg1000, .gb, .gbc, .gba, .nds, .ps1,
                                         .pcEngine, .lynx, .colecoVision, .saturn, .ps2]

    /// Consoles with more than one core in this build.
    static var systems: [GameSystem] { consoles.filter { supports($0) } }

    static func supports(_ system: GameSystem) -> Bool { options(for: system).count > 1 }

    /// The cores this build carries for a console, the automatic pick's usual core first.
    static func options(for system: GameSystem) -> [Option] {
        allOptions(for: system).filter { isBundled($0.kind) }
    }

    private static func allOptions(for system: GameSystem) -> [Option] {
        switch system {
        case .nes:
            return [Option(kind: .mesen, name: "Mesen",
                           summary: "The most accurate. Run-ahead, cheats and online play."),
                    Option(kind: .fceumm, name: "FCEUmm",
                           summary: "Light and fast, with the most unusual and unlicensed cartridge boards. No run-ahead or online play."),
                    Option(kind: .nestopia, name: "Nestopia UE",
                           summary: "Accurate and light. No run-ahead or online play.")]
        case .snes:
            return [Option(kind: .mesens, name: "Mesen-S",
                           summary: "Accurate, with every add-on chip. Run-ahead, cheats and online play."),
                    Option(kind: .bsnes, name: "bsnes",
                           summary: "Near's accurate engine, with HD Mode 7 for sharper 3D-style maps. Heavier. No run-ahead or online play.")]
        case .genesis:
            return [Option(kind: .clownmdemu, name: "ClownMDEmu",
                           summary: "Accurate and light. Run-ahead, cheats and online play."),
                    Option(kind: .blastem, name: "BlastEm",
                           summary: "Very accurate, down to the console's timing quirks. Heavier. No run-ahead or online play.")]
        case .segaCD:
            return [Option(kind: .clownmdemu, name: "ClownMDEmu",
                           summary: "Runs without a BIOS (built-in stand-in). Online play. Its Sega CD support is still incomplete."),
                    Option(kind: .blastem, name: "BlastEm",
                           summary: "Accurate, with 32X CD games too. Needs your Sega CD BIOS in System files. Heavier. No online play.")]
        case .masterSystem, .gameGear, .sg1000:
            return [Option(kind: .gearsystem, name: "Gearsystem",
                           summary: "Accurate and light. Run-ahead and cheats."),
                    Option(kind: .blastem, name: "BlastEm",
                           summary: "Accurate; a second engine for games Gearsystem gets wrong. No run-ahead or cheats.")]
        case .gb, .gbc:
            return [Option(kind: .mgba, name: "mGBA",
                           summary: "Fast and accurate. Run-ahead and cheats."),
                    Option(kind: .sameboy, name: "SameBoy",
                           summary: "The most accurate Game Boy engine, with Super Game Boy borders and colours. A little heavier."),
                    Option(kind: .gambatte, name: "Gambatte",
                           summary: "Accurate and very light. No run-ahead."),
                    Option(kind: .pokedaisy, name: "PokeDaisy",
                           summary: "For Pokémon games only: mGBA with PokeDaisy's companion (party, Pokédex, map, battle hints). X opens the companion, Y its quick menu. Other games stay on mGBA.")]
        case .gba:
            return [Option(kind: .mgba, name: "mGBA",
                           summary: "Accurate. Run-ahead and cheats."),
                    Option(kind: .gpsp, name: "gpSP",
                           summary: "Lighter, for long play on battery; less accurate. Uses its own BIOS unless yours is in System files. No run-ahead."),
                    Option(kind: .pokedaisy, name: "PokeDaisy",
                           summary: "For Pokémon games only: mGBA with PokeDaisy's companion (party, Pokédex, map, battle hints, widescreen). X opens the companion, Y its quick menu. Other games stay on mGBA.")]
        case .nds:
            return [Option(kind: .melonds, name: "melonDS",
                           summary: "Accurate and the faster of the two. Run-ahead and cheats."),
                    Option(kind: .desmume, name: "DeSmuME",
                           summary: "The other DS engine, for games melonDS gets wrong. Much slower without a JIT: 2D games are fine, 3D games may slow down.")]
        case .ps1:
            return [Option(kind: .pcsx, name: "PCSX ReARMed",
                           summary: "Fast. Run-ahead, cheats and online play."),
                    Option(kind: .swanstation, name: "SwanStation",
                           summary: "Accurate; runs without a BIOS (built-in OpenBIOS) if yours isn't in System files. Heavier. No run-ahead or online play."),
                    Option(kind: .beetlePSX, name: "Beetle PSX HW",
                           summary: "Mednafen's accurate engine, drawn with the GPU. Needs scph5500/5501/5502.bin in System files. The heaviest.")]
        case .pcEngine:
            return [Option(kind: .pceFast, name: "Beetle PCE Fast",
                           summary: "Mednafen tuned for speed; HuCards and CDs. Run-ahead and online play."),
                    Option(kind: .supergrafx, name: "Beetle SuperGrafx",
                           summary: "Mednafen with the SuperGrafx chips as well; HuCards and CDs. No run-ahead or online play."),
                    Option(kind: .geargrafx, name: "Geargrafx",
                           summary: "Accurate, for HuCards and CDs (.cue and .chd). CDs need syscard1–3.pce. No run-ahead or online play.")]
        case .lynx:
            return [Option(kind: .handy, name: "Handy",
                           summary: "Runs without a boot ROM. Run-ahead."),
                    Option(kind: .beetleLynx, name: "Beetle Lynx",
                           summary: "Mednafen's version of Handy. Needs your lynxboot.img in System files. No run-ahead.")]
        case .colecoVision:
            return [Option(kind: .gearcoleco, name: "Gearcoleco",
                           summary: "Accurate, with the Super Game Module. Online play."),
                    Option(kind: .jollycv, name: "JollyCV",
                           summary: "Accurate and light, with the Super Game Module. No online play.")]
        case .saturn:
            return [Option(kind: .beetleSaturn, name: "Beetle Saturn",
                           summary: "The most accurate. Needs your Saturn BIOS in System files and a recent iPhone; doesn't open .iso images."),
                    Option(kind: .yabause, name: "Yabause",
                           summary: "Lighter, and runs without a BIOS (built-in stand-in). Fewer games run correctly.")]
        case .ps2:
            return [Option(kind: .armsx2, name: "ARMSX2",
                           summary: "The most compatible and fastest. Needs your PS2 BIOS in System files; doesn't open .cue or .isz."),
                    Option(kind: .play, name: "Play!",
                           summary: "Also opens .cue and .isz images. Slower than ARMSX2, and fewer games are playable.")]
        default:
            return []
        }
    }

    /// The automatic pick, for consoles where it depends on the BIOS or the file; nil where the first core is the default.
    static func automaticSummary(for system: GameSystem) -> String? {
        switch system {
        case .saturn: "Beetle Saturn when your Saturn BIOS is in System files, otherwise Yabause. .iso images always use Yabause."
        case .ps2: "ARMSX2 when your PS2 BIOS is in System files, otherwise Play!. .cue and .isz images always use Play!."
        default: nil
        }
    }

    /// What switching cores does to a game's saves.
    static func switchNote(for system: GameSystem) -> String {
        switch system {
        case .nds:
            "Save states from the other core won't load. DeSmuME keeps a game's saves in a file of its own, so in-game saves made on one core don't show on the other; switching back finds them again."
        case .saturn:
            "Save states from the other core won't load. Each core keeps the Saturn's save memory in its own file, so in-game saves made on one core don't show on the other; switching back finds them again."
        case .ps2:
            "Save states from the other core won't load. Each core keeps its own memory cards, so in-game saves made on one core may not show on the other; switching back finds them again."
        case .segaCD:
            "Save states from the other core won't load. Each core keeps the Sega CD's save memory in its own file, so in-game saves made on one core don't show on the other; switching back finds them again."
        default:
            "Save states from the other core won't load. Battery saves (the game's own saves) carry over."
        }
    }

    static func name(of kind: LibretroCore.Kind, for system: GameSystem) -> String {
        allOptions(for: system).first { $0.kind == kind }?.name ?? kind.rawValue
    }

    // MARK: Defaults

    static func defaultKey(for system: GameSystem) -> String { "core.default." + system.rawValue }

    /// Settings' default for the console; nil is Automatic (or the first core where there is no automatic pick).
    static func systemDefault(for system: GameSystem, _ defaults: UserDefaults = .standard) -> LibretroCore.Kind? {
        guard let raw = defaults.string(forKey: defaultKey(for: system)), let kind = LibretroCore.Kind(rawValue: raw),
              options(for: system).contains(where: { $0.kind == kind }) else { return nil }
        return kind
    }

    /// The title of Settings' default, for "Use default (...)".
    static func defaultTitle(for system: GameSystem, _ defaults: UserDefaults = .standard) -> String {
        if let kind = systemDefault(for: system, defaults) { return name(of: kind, for: system) }
        if automaticSummary(for: system) != nil { return "Automatic".localized }
        return options(for: system).first?.name ?? ""
    }

    /// The core this game asked for: its own choice, then the older Game Boy switch, then Settings' default.
    static func requested(for game: Game, preferences: GamePreferences, _ defaults: UserDefaults = .standard) -> LibretroCore.Kind? {
        guard supports(game.system) else { return nil }
        let own = preferences.core.flatMap { LibretroCore.Kind(rawValue: $0) }
        if let own, options(for: game.system).contains(where: { $0.kind == own }) { return own }
        if [.gb, .gbc].contains(game.system), preferences.gameBoySameBoy == true { return .sameboy }
        return systemDefault(for: game.system, defaults)
    }

    /// The core a game starts on.
    static func kind(for game: Game, file: URL?, preferences: GamePreferences? = nil,
                     defaults: UserDefaults = .standard) -> LibretroCore.Kind? {
        let automatic = LibretroCore.Kind.forSystem(game.system, file: file)
        guard supports(game.system) else { return automatic }
        let chosen = requested(for: game, preferences: preferences ?? GamePreferences.read(game.id), defaults)
        guard let chosen, canRun(chosen, file: file) else { return automatic }
        return chosen
    }

    /// False for a core that can't open this file or is missing what it needs.
    static func canRun(_ kind: LibretroCore.Kind, file: URL?) -> Bool {
        switch kind {
        case .beetleSaturn: LibretroCore.Kind.saturn(for: file) == .beetleSaturn
        case .armsx2: LibretroCore.Kind.ps2Engine(for: file) == .armsx2
        default: LibretroCore.Kind.alternateCanRun(kind, file: file)
        }
    }

    private static func isBundled(_ kind: LibretroCore.Kind) -> Bool {
        guard let folder = Bundle.main.privateFrameworksPath else { return true }
        let path = folder + "/\(kind.rawValue).framework/\(kind.rawValue)"
        return FileManager.default.fileExists(atPath: path)
    }
}

extension LibretroCore.Kind {
    /// The core a game starts on, with its choice in Game settings or Settings › Emulator cores (`CoreChoice`).
    static func forGame(_ game: Game, file: URL?) -> Self? {
        CoreChoice.kind(for: game, file: file)
    }
}
