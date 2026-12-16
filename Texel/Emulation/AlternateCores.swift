import Foundation

// The alternative cores (Tools/build_core_alternates.sh): a second or third engine for consoles that already have one,
// picked in Settings › Emulator cores or a game's own Game settings › Core (CoreChoice). Each runs an interpreter: iOS
// gives the app no JIT. None ships a BIOS; the ones that need one use the player's own from System files.

extension LibretroCore.Kind {
    /// The alternative cores, for the places that treat them together.
    static let alternates: Set<Self> = [.fceumm, .nestopia, .bsnes, .gpsp, .gambatte, .swanstation, .beetlePSX, .desmume,
                                        .geargrafx, .beetleLynx, .blastem, .pokedaisy]

    /// The ones that open the game file themselves (their `need_fullpath` is true). Nestopia, Gambatte and Beetle Lynx
    /// read the game from memory.
    static let alternatesFullPath: Set<Self> = [.fceumm, .bsnes, .gpsp, .swanstation, .beetlePSX, .desmume, .geargrafx, .blastem]

    /// Cores whose picture isn't square-pixelled and that say so (the NES, Super NES, PlayStation and PC Engine draw for a
    /// 4:3 TV). The handhelds' cores keep square pixels, like mGBA and melonDS.
    static let alternatesReportedAspect: Set<Self> = [.fceumm, .nestopia, .bsnes, .swanstation, .beetlePSX, .geargrafx, .blastem]

    /// Each game keeps the files these cores write to the save directory under the game's name (DeSmuME's .dsv saves,
    /// Beetle PSX's second memory card, the Famicom Disk System's disk writes...) in a folder of its own, like the third
    /// batch's (`thirdBatchSaveFolder`). Battery saves the core hands over in memory stay the app's own, as for every core.
    static let alternatesSaveFolder: Set<Self> = alternates

    /// Option values Kestrel Lab sets for the alternative cores unless the player has chosen otherwise.
    static func alternateOptionDefaults(for kind: Self) -> [String: String] {
        switch kind {
        case .swanstation:
            // No recompiler in this build (patches/swanstation-0001): the cached interpreter, no fastmem. The software
            // renderer, which needs no graphics context and is the most accurate; native resolution keeps it light.
            return ["swanstation_CPU_ExecutionMode": "CachedInterpreter", "swanstation_CPU_FastmemMode": "Disabled",
                    "swanstation_GPU_Renderer": "Software", "swanstation_GPU_ResolutionScale": "1"]
        case .beetlePSX:
            // Built with only its OpenGL ES 3 renderer and without Lightrec, its recompiler. Native resolution.
            return ["beetle_psx_hw_renderer": "hardware_gl", "beetle_psx_hw_internal_resolution": "1x(native)"]
        case .desmume:
            // The interpreter (the only CPU mode in an arm64 build), the screens stacked as melonDS draws them, and a
            // finger on the bottom screen as the stylus, with no cursor of the core's own. Two threads draw 3D.
            return ["desmume_cpu_mode": "interpreter", "desmume_screens_layout": "top/bottom", "desmume_screens_gap": "0",
                    "desmume_pointer_mouse": "enabled", "desmume_pointer_type": "touch", "desmume_num_cores": "2"]
        case .geargrafx:
            // A TV picture is 4:3 (the core's default is square pixels).
            return ["geargrafx_aspect_ratio": "4:3 DAR"]
        case .gpsp:
            // The player's gba_bios.bin when it is in System files, otherwise gpSP's own free BIOS.
            return ["gpsp_bios": "auto"]
        default:
            return [:]
        }
    }

    // MARK: What a choice needs

    private static var systemFolder: URL { URL.applicationSupportDirectory.appending(path: "System", directoryHint: .isDirectory) }

    private static func inSystem(_ names: [String]) -> Bool {
        names.contains { FileManager.default.fileExists(atPath: systemFolder.appending(path: $0).path) }
    }

    /// The PS1 BIOS names Beetle PSX opens (scph5500.bin for Japanese games, scph5501.bin American, scph5502.bin European).
    static let beetlePSXBIOSNames = ["scph5500.bin", "scph5501.bin", "scph5502.bin"]

    /// The games PokeDaisy's companion follows, by the same test as its own launcher (pokedaisy linux/main.c's
    /// pokemon_rom) so every Kestrel app offers it for the same games: a GBA game code of Ruby, Sapphire, Emerald, FireRed
    /// or LeafGreen (hacks keep theirs) or a hack's own (MONE, PUVV); a Game Boy title starting POKE, PM_ or PK, but not
    /// Pinball, the card games or Puzzle Challenge.
    static func isPokemonGame(_ file: URL) -> Bool {
        // A file that can't be read yet (still in iCloud) goes by its name, as Android does for cloud files.
        let byName = file.lastPathComponent.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).contains("pokemon")
        guard let handle = try? FileHandle(forReadingFrom: file) else { return byName }
        defer { try? handle.close() }
        guard let header = try? handle.read(upToCount: 0x150), header.count >= 0x150 || file.pathExtension.lowercased() != "gba" else { return byName }
        let bytes = [UInt8](header)
        func text(_ offset: Int, _ length: Int) -> String {
            guard bytes.count >= offset + length else { return "" }
            return String(decoding: bytes[offset..<offset + length], as: UTF8.self)
        }
        if file.pathExtension.lowercased() == "gba" {
            let code = text(0xAC, 4)
            return ["BPR", "BPG", "BPE", "AXV", "AXP"].contains(String(code.prefix(3))) || ["MONE", "PUVV"].contains(code)
        }
        let title = text(0x134, 16)
        if ["POKECARD", "POKEPINBALL", "POKEMON PC", "POKEMONPC", "POKEMON-CG", "POKEMON PINB"].contains(where: title.hasPrefix) {
            return false
        }
        return title.hasPrefix("POKE") || title.hasPrefix("PM_") || title.hasPrefix("PK")
    }

    /// The Sega CD BIOS names BlastEm opens (libblastem.c): American, European and Japanese, as Genesis Plus GX names them.
    static let blastemCDBIOSNames = ["bios_CD_U.bin", "bios_CD_E.bin", "bios_CD_J.bin"]

    /// The extensions each alternative core opens, where it opens fewer than the console's automatic pick. Nil where it
    /// opens them all.
    static func alternateExtensions(for kind: Self) -> Set<String>? {
        let extensions: [String]
        switch kind {
        case .swanstation: extensions = ["exe", "psexe", "cue", "bin", "img", "iso", "chd", "pbp", "ecm", "mds", "m3u"]
        case .beetlePSX: extensions = ["exe", "cue", "toc", "ccd", "m3u", "pbp", "chd", "bin", "img", "iso"]
        case .bsnes: extensions = ["sfc", "smc", "bs"]
        case .desmume: extensions = ["nds", "ids", "bin"]
        case .geargrafx: extensions = ["pce", "sgx", "cue", "chd"]
        case .beetleLynx: extensions = ["lnx", "lyx", "o"]
        // JollyCV as the ColecoVision's second core: not .ddp tapes (ADAM).
        case .jollycv: extensions = ["col", "cv", "rom", "bin"]
        // BlastEm opens no .zip, .7z or .cso (the Genesis's .zip games and .ccd/.mds discs stay on ClownMDEmu).
        case .blastem: extensions = ["md", "gen", "smd", "bin", "32x", "sms", "gg", "sg", "sg1", "sc", "rom", "mv",
                                     "cue", "toc", "iso", "chd", "m3u"]
        default: return nil
        }
        return Set(extensions)
    }

    /// The extensions of the files an .m3u playlist lists, lowercased.
    private static func playlistEntries(_ playlist: URL) -> [String] {
        guard let text = (try? String(contentsOf: playlist, encoding: .utf8)) ?? (try? String(contentsOf: playlist, encoding: .isoLatin1))
        else { return [] }
        return text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "\u{feff}"))) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
            .map { ($0 as NSString).pathExtension.lowercased() }
    }

    /// False when an alternative core can't open this file or is missing a BIOS it can't do without; the game then starts
    /// on the console's automatic pick (`CoreChoice.canRun`).
    static func alternateCanRun(_ kind: Self, file: URL?) -> Bool {
        if let extensions = alternateExtensions(for: kind), let file {
            let ext = file.pathExtension.lowercased()
            guard extensions.contains(ext) else { return false }
            // A playlist is checked by the discs it lists.
            if ext == "m3u", playlistEntries(file).contains(where: { !extensions.contains($0) }) { return false }
        }
        switch kind {
        // Beetle PSX has no BIOS of its own.
        case .beetlePSX: return inSystem(beetlePSXBIOSNames)
        // Beetle Lynx needs the Lynx boot ROM; Handy runs without it.
        case .beetleLynx: return inSystem(["lynxboot.img"])
        // JollyCV's ColecoVision needs the console's BIOS (patches/jollycv-0001 reads the app's colecovision.rom). Only
        // asked for the ColecoVision: JollyCV is the CreatiVision's and My Vision's only core, so there is no choice there.
        case .jollycv: return inSystem(["colecovision.rom", "coleco.rom"])
        // BlastEm has no stand-in Sega CD BIOS: discs need the player's own. Cartridges run without one.
        // PokeDaisy's companion follows Pokémon games only; everything else stays on mGBA.
        case .pokedaisy: return file.map(isPokemonGame) ?? false
        case .blastem:
            guard let ext = file?.pathExtension.lowercased(), ["cue", "toc", "iso", "chd", "m3u"].contains(ext) else { return true }
            return inSystem(blastemCDBIOSNames)
        default: return true
        }
    }
}
