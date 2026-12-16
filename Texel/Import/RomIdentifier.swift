import Foundation

/// Decides which system a file belongs to, by extension first and by disc header when the extension is shared.
///
/// Every extension one of the app's engines opens is taken (the table is `coreExtensions`, checked against each core's
/// own list of files, see E:\kestrel-notes\formats-audit.md). When a shared extension's header doesn't say which console
/// the file is for, the game is filed under the likeliest console and marked as a guess, with the consoles whose
/// engines open that kind of file to choose from (`identify`).
enum RomIdentifier {
    /// Extensions that can be the main file of a game.
    static let romExtensions: Set<String> = Set<String>([
        "nes", "fds", "unf", "sfc", "smc", "n64", "z64", "v64", "gb", "gbc", "gba", "nds", "dsi",
        "md", "gen", "smd", "cue", "ccd", "pbp", "chd", "m3u", "cso", "cdi", "gdi", "gcm", "gcz", "wbfs", "wad",
        "rvz", "wia", "wud", "wux", "wua", "rpx", "iso", "ciso", "bin", "3ds", "cci", "cia", "cxi", "3dsx", "elf", "pkg", "nsp", "nro", "xci",
        "sms", "gg", "sg", "pce", "a26", "lnx", "lyx", "ngp", "ngc", "ngpc", "npc", "ws", "wsc", "pc2", "vb", "vboy", "neo", "j64", "jag",
        // The second batch: Atari 7800 and 5200, ColecoVision, Intellivision, Pokémon Mini. PC-FX discs come as .cue, .ccd
        // or .chd, recognised by their boot sector.
        "a78", "a52", "col", "cv", "int", "min",
        // The rest of what the engines open (the formats audit): UNIF boards, SNES copier dumps and Satellaview, Super Game
        // Boy and iQue DS files, Multivision cartridges, GameCube/Wii programs, compressed and other 3DS formats, Jaguar
        // programs, 7800 CDF, ColecoVision ADAM data packs, and more disc formats (cdrdao TOC, CDRWIN CBN, Alcohol MDS/MDF,
        // Nero NRG, raw IMG, PS2 ZSO and ISZ).
        "unif", "fig", "swc", "bs", "sgb", "ids", "mv", "tgc", "dol",
        "z3dsx", "zcci", "zcxi", "axf", "bcci", "bcxi", "abs", "cof", "cdf", "ddp",
        "toc", "cbn", "mdf", "mds", "nrg", "zso", "isz", "img",
        // Game engines taken as single files: Doom's WADs (by their header, `EngineGames.wadKind`) and Quake's packs. The
        // other engines' games are folders (`EngineGames`).
        "iwad", "pwad", "pak",
    ]).union(computerExtensions).union(thirdBatchExtensions).union(extrasExtensions)

    // MARK: The third batch
    /// Vectrex (.vec), Game & Watch (.mgw), SuperGrafx (.sgx), Channel F (.chf), Supervision (.sv), Mega Duck (.duck),
    /// Super Cassette Vision (.cart), PICO-8 carts (.p8; .p8.png is taken by `isRom`), TIC-80 (.tic), WASM-4 (.wasm),
    /// LowRes NX (.nx), Arduboy (.hex, .arduboy), Uzebox (.uze), Vircon32 (.v32), Lutro (.lutro, .love) and CHIP-8 (.ch8,
    /// .sc8, .xo8). The Odyssey², Vectrex, Supervision, Mega Duck and Super Cassette Vision also come as .bin, told apart by
    /// their No-Intro checksums when they are imported.
    static let thirdBatchExtensions: Set<String> = [
        "vec", "mgw", "sgx", "chf", "sv", "duck", "cart", "p8", "tic", "wasm", "nx", "hex", "arduboy", "uze", "v32", "lutro", "love",
        "ch8", "sc8", "xo8",
        // The fourth batch: My Vision (.myv), VMU (.vms, .dci), MicroW8 (.uw8) and GameTank (.gtr).
        "myv", "vms", "dci", "uw8", "gtr",
    ]

    /// Names other programs use too, taken only when the file's own header says it is a game: PlayStation executables
    /// (.exe, "PS-X EXE"), Lynx homebrew (.o, a BLL header) and 3DS programs (.app, "NCCH"). DOS .exe, .com and .bat files
    /// are not taken on their own: a DOS game needs its whole folder, as a ZIP or DOSZ.
    static let sniffedExtensions: Set<String> = ["exe", "o", "app"]

    // MARK: Home computers
    /// MSX (cartridges, disks, tapes), Commodore 64 (disks, tapes, cartridges, programs), Amiga (floppies, hard disks,
    /// WHDLoad archives) and DOS (a ZIP of the game's folder renamed .dosz; plain ZIPs are checked by `DOSGames`; floppy
    /// and hard disk images; PCjr cartridges). IPF floppies aren't taken: the library that reads them isn't free software.
    static let computerExtensions: Set<String> = Set<String>([
        "mx1", "mx2", "rom", "dsk", "cas", "ri",
        "d64", "d71", "d81", "g64", "x64", "t64", "tap", "prg", "crt",
        "d80", "d82", "g41", "p00", "d6z", "d7z", "d8z", "g6z", "g4z", "x6z", "nib", "nbz", "d2m", "d4m", "tcrt",
        "adf", "adz", "dms", "hdf", "hdz", "lha", "fdi",
        "dosz", "ima", "vhd", "jrc",
    ]).union(secondComputerExtensions)

    /// The second set of home computers: ZX Spectrum (tapes, snapshots, +3 and TR-DOS disks, cartridges), Amstrad CPC
    /// (tapes, cartridges; disks and snapshots share .dsk and .sna), Atari 8-bit (disks, programs, cartridges), Atari ST
    /// (floppies), ZX81 (tapes), Macintosh (disk images), Sharp X1 and PC-98 (floppies and hard disks), Apple II (floppies
    /// and hard disks). The VIC-20, C128, Plus/4 and PET share the C64's files; their headers tell them apart.
    static let secondComputerExtensions: Set<String> = [
        "tzx", "z80", "sna", "szx", "rzx", "trd", "scl", "dck",
        "cdt", "cpr",
        "atr", "xex", "xfd", "atx", "car", "dcm",
        "st", "msa", "stx", "dim",
        "p", "t81",
        "hvf",
        "2d", "dx1", "tfd", "d88", "88d", "2hd", "hdm", "xdf", "dup",
        "d98", "98d", "hdi", "nhd", "thd", "nfd", "fdd",
        "do", "po", "woz", "2mg", "2img", "hdv",
    ]

    /// What each console's engine opens, from the cores' own lists (libretro `valid_extensions`, read from the builds in
    /// Cores/) and the native engines' loaders, plus what the app converts first (.nsz, .xcz, MAME Neo Geo sets). Used to
    /// offer only consoles that can open a file when the app has to ask. Formats deliberately left out are in the audit.
    static let coreExtensions: [GameSystem: Set<String>] = [
        .nes: ["nes", "fds", "unf", "unif"],
        .snes: ["sfc", "smc", "fig", "swc", "bs"],
        .genesis: ["bin", "md", "gen", "smd"],
        .sega32x: ["32x"],
        .segaCD: ["cue", "iso", "chd", "m3u"],
        .ps1: ["bin", "cue", "img", "mdf", "pbp", "toc", "cbn", "m3u", "chd", "iso", "exe"],
        .nds: ["nds", "dsi", "ids"],
        .dreamcast: ["chd", "cdi", "elf", "cue", "gdi", "m3u"],
        .n64: ["n64", "v64", "z64", "bin"],
        .gb: ["gb", "sgb"], .gbc: ["gbc"], .gba: ["gba"],
        .ps2: ["elf", "iso", "ciso", "chd", "cso", "zso", "bin", "mdf", "nrg", "img", "m3u", "isz", "cue"],
        .saturn: ["cue", "ccd", "chd", "toc", "m3u", "iso", "mds"],
        .pcEngine: ["pce", "cue", "ccd", "chd", "toc", "m3u"],
        .ngp: ["ngp", "ngc", "ngpc", "npc"],
        .wonderSwan: ["ws", "wsc", "pc2"],
        .lynx: ["lnx", "lyx", "o"],
        .atari2600: ["a26", "bin"],
        .jaguar: ["j64", "jag", "rom", "abs", "cof", "bin", "cue", "chd"],
        .virtualBoy: ["vb", "vboy", "bin"],
        .sg1000: ["sg", "mv", "bin", "rom"], .masterSystem: ["sms", "bin", "rom"], .gameGear: ["gg", "bin", "rom"],
        .psp: ["elf", "iso", "cso", "pbp", "chd"],
        .vita: ["vpk", "pkg"],
        .gamecube: ["gcm", "iso", "tgc", "ciso", "gcz", "rvz", "wia", "m3u", "elf", "dol"],
        .wii: ["wbfs", "iso", "ciso", "gcz", "wad", "rvz", "wia", "m3u", "elf", "dol"],
        .n3ds: ["3ds", "3dsx", "z3dsx", "elf", "axf", "cci", "zcci", "cxi", "zcxi", "app", "cia", "bcci", "bcxi"],
        .wiiu: ["wud", "wux", "wua", "rpx", "tmd"],
        .nintendoSwitch: ["nsp", "xci", "nro", "nsz", "xcz"],
        .arcade: ["zip", "7z"],
        .neoGeo: ["neo", "zip"], .neoGeoCD: ["chd", "cue"],
        .atari7800: ["a78", "bin", "cdf"], .atari5200: ["a52", "bin"],
        .colecoVision: ["col", "cv", "bin", "rom", "ddp"],
        .intellivision: ["int", "bin", "rom"],
        .pcfx: ["cue", "ccd", "toc", "chd"],
        .pokemonMini: ["min"],
        .msx: ["rom", "ri", "mx1", "mx2", "dsk", "cas", "m3u"],
        .c64: ["d64", "d71", "d80", "d81", "d82", "g64", "g41", "x64", "t64", "tap", "prg", "p00", "crt", "bin", "d6z", "d7z",
               "d8z", "g6z", "g4z", "x6z", "m3u", "nib", "nbz", "d2m", "d4m", "tcrt"],
        .amiga: ["adf", "adz", "dms", "fdi", "hdf", "hdz", "lha", "m3u"],
        .dos: ["zip", "dosz", "iso", "chd", "cue", "img", "ima", "vhd", "jrc", "m3u"],
        .scummvm: ["scummvm"],
        .doom: ["wad", "iwad", "pwad"],
        .quake: ["pak"],
        .wolf3d: ["wl6", "wl1", "sod", "sdm", "n3d"],
        .caveStory: ["exe"],
        .rpgMaker: ["ldb"],
        // The second set of home computers (each core's valid_extensions, less the archives the importer unpacks).
        .zxSpectrum: ["tzx", "tap", "z80", "rzx", "scl", "trd", "dsk", "dck", "sna", "szx", "m3u"],
        .amstradCPC: ["dsk", "sna", "tap", "cdt", "cpr", "m3u"],
        .atari8bit: ["xfd", "atr", "dcm", "cas", "bin", "atx", "car", "rom", "xex", "m3u"],
        .atariST: ["st", "msa", "dim", "stx", "m3u"],
        .vic20: ["d64", "d71", "d80", "d81", "d82", "g64", "x64", "t64", "tap", "prg", "p00", "crt", "bin", "m3u"],
        .c128: ["d64", "d71", "d80", "d81", "d82", "g64", "x64", "t64", "tap", "prg", "p00", "crt", "bin", "m3u"],
        .plus4: ["d64", "d71", "d80", "d81", "d82", "g64", "x64", "t64", "tap", "prg", "p00", "crt", "bin", "m3u"],
        .pet: ["d64", "d71", "d80", "d81", "d82", "g64", "x64", "t64", "tap", "prg", "p00", "m3u"],
        .zx81: ["p", "tzx", "t81"],
        .mac: ["dsk", "img", "hvf"],
        .x1: ["dx1", "2d", "2hd", "tfd", "d88", "88d", "hdm", "xdf", "dup"],
        .pc98: ["d88", "88d", "d98", "98d", "fdi", "xdf", "hdm", "dup", "2hd", "tfd", "nfd", "fdd", "img", "thd", "nhd", "hdi", "m3u"],
        .appleII: ["do", "dsk", "nib", "po", "woz", "2mg", "2img", "hdv", "m3u"],
        // The third batch (each core's valid_extensions).
        .channelF: ["chf", "bin"], .odyssey2: ["bin"], .gameAndWatch: ["mgw"], .vectrex: ["vec", "bin"],
        .superCassetteVision: ["cart", "bin", "rom"], .superGrafx: ["sgx", "pce", "cue", "ccd", "chd"], .supervision: ["sv", "bin"],
        .megaDuck: ["duck", "bin"], .cd32: ["cue", "chd", "iso", "ccd", "nrg", "mds", "m3u"], .naomi: ["zip", "7z"], .atomiswave: ["zip", "7z"],
        .pico8: ["p8", "png"], .tic80: ["tic"], .wasm4: ["wasm"], .lowResNX: ["nx"], .arduboy: ["hex", "arduboy"], .uzebox: ["uze"],
        .vircon32: ["v32"], .lutro: ["lutro", "love"], .chip8: ["ch8", "sc8", "xo8"],
        // The fourth batch.
        .cdi: ["chd", "cue", "bin", "iso", "m3u"], .creatiVision: ["rom", "bin"], .myVision: ["myv"], .vmu: ["vms", "dci", "bin"],
        .hyperScan: ["bin", "cue", "zip"], .playdia: ["cue", "iso", "bin", "zip"], .microW8: ["uw8"], .gameTank: ["gtr"], .uxn: ["rom"],
        // The extras batch (each core's valid_extensions, less archives and the hard disk files the importer can't tell apart).
        .fmTowns: ["cue", "chd", "iso", "d77", "d88", "hdm", "xdf", "img", "mfm", "m3u"], .bbcMicro: ["ssd", "dsd"],
        .commanderX16: ["img", "prg", "crt"], .pcXT: ["img"], .p2000t: ["cas"], .bk: ["bin", "img", "dsk", "bkd"],
        .enterprise: ["img", "dsk", "tap", "dtf", "trn", "128"], .cassetteVision: ["bin777", "ptn777"], .ti83: ["8xp", "8xk", "8xg"],
        .dice: ["dmy", "zip"], .doom3: ["pk4"], .quake2: ["pak"], .freeGames: ["mrboom", "jnb", "craft", "2048"],
        .gameMusic: ["ay", "gbs", "gym", "hes", "kss", "nsf", "nsfe", "sap", "spc", "vgm", "vgz"],
        .iphoneOS: ["ipa"],
    ]

    /// The consoles whose engines open this kind of file, in library order.
    static func systems(opening ext: String) -> [GameSystem] {
        let ext = ext.lowercased()
        return GameSystem.tabOrder.filter { coreExtensions[$0]?.contains(ext) == true }
    }

    /// What a file is. `isGuess` means no rule could decide: `system` is the likeliest console and `choices` (likeliest
    /// first) are every console whose engine opens this kind of file, for the player to pick from.
    struct Identification: Equatable {
        let system: GameSystem
        let isGuess: Bool
        let choices: [GameSystem]
    }

    private typealias Verdict = (system: GameSystem, sure: Bool)

    /// Files that are never filed by their extension alone when no rule recognises them: archives that aren't arcade or
    /// DOS games are unpacked instead, markdown isn't a Mega Drive game, a package or EBOOT.BIN that isn't a Vita game
    /// isn't anything the app runs.
    private static let neverGuessed: Set<String> = Set(["zip", "7z", "md", "pkg", "png", "pak"]).union(sniffedExtensions)

    static func identify(_ url: URL) -> Identification? {
        let ext = url.pathExtension.lowercased()
        let verdict = classify(url)
        if let verdict, verdict.sure { return Identification(system: verdict.system, isGuess: false, choices: []) }
        guard !neverGuessed.contains(ext), url.lastPathComponent.lowercased() != "eboot.bin" else { return nil }
        var choices = systems(opening: ext)
        if let verdict {
            choices.removeAll { $0 == verdict.system }
            choices.insert(verdict.system, at: 0)
        }
        guard let first = choices.first else { return nil }
        return Identification(system: first, isGuess: choices.count > 1, choices: choices.count > 1 ? choices : [])
    }

    static func system(for url: URL) -> GameSystem? { identify(url)?.system }

    private static func computer(for url: URL) -> Verdict? {
        if let second = secondComputer(for: url) { return second }
        switch url.pathExtension.lowercased() {
        case "mx1", "mx2", "dsk", "cas", "ri": return (.msx, true)
        // An MSX cartridge opens with "AB" at its start (or at 16 KB, for those that start at page 2).
        case "rom": return romVerdict(url)
        case "d64", "d71", "d81", "g64", "x64", "t64", "tap", "prg", "crt",
             "d80", "d82", "g41", "p00", "d6z", "d7z", "d8z", "g6z", "g4z", "x6z", "nib", "nbz", "d2m", "d4m", "tcrt": return (.c64, true)
        case "adf", "adz", "dms", "hdf", "hdz", "lha", "fdi": return (.amiga, true)
        case "dosz", "ima", "vhd", "jrc": return (.dos, true)
        default: return nil
        }
    }

    /// The second set of home computers, and the files they share with the MSX, C64, Amiga and each other, told apart by
    /// their headers. Nil leaves the file to the first set's rules.
    private static func secondComputer(for url: URL) -> Verdict? {
        let ext = url.pathExtension.lowercased()
        func starts(_ text: String, at offset: UInt64 = 0) -> Bool {
            let bytes = Array(text.utf8)
            return read(url, at: offset, count: bytes.count) == bytes
        }
        switch ext {
        case "tzx", "z80", "szx", "rzx", "trd", "scl", "dck": return (.zxSpectrum, true)
        case "cdt", "cpr": return (.amstradCPC, true)
        case "atr", "xex", "xfd", "atx", "car", "dcm": return (.atari8bit, true)
        case "st", "msa", "stx", "dim": return (.atariST, true)
        case "p", "t81": return (.zx81, true)
        case "hvf": return (.mac, true)
        case "do", "po", "woz", "2mg", "2img", "hdv": return (.appleII, true)
        case "2d", "dx1": return (.x1, true)
        case "d98", "98d", "hdi", "nhd", "thd", "nfd", "fdd": return (.pc98, true)
        // Disks both Japanese cores open: an X1 disk is most often a 2D one.
        case "tfd", "2hd", "hdm", "xdf", "dup": return (.pc98, false)
        case "d88", "88d":
            // The D88 header's media byte: 00 is a 2D disk (the X1's), 10 2DD and 20 2HD (the PC-98's).
            return read(url, at: 0x1B, count: 1) == [0] ? (GameSystem.x1, true) : (GameSystem.pc98, true)
        case "sna":
            return starts("MV - SNA") ? (GameSystem.amstradCPC, true) : (GameSystem.zxSpectrum, true)
        case "tap":
            if starts("C64-TAPE-RAW") { return (.c64, true) }
            if starts("C16-TAPE-RAW") { return (.plus4, true) }
            // A Spectrum tape opens with a 19-byte header block: 13 00, then the header flag 00.
            if read(url, at: 0, count: 3) == [0x13, 0x00, 0x00] { return (.zxSpectrum, true) }
            return (.c64, false)
        case "cas":
            // Atari 8-bit tapes open with "FUJI"; the rest are MSX tapes.
            return starts("FUJI") ? (GameSystem.atari8bit, true) : nil
        case "nib":
            // A C64 nibbler image says so; the rest are Apple II nibble images.
            return starts("MNIB-1541-RAW") ? (GameSystem.c64, true) : (GameSystem.appleII, true)
        case "fdi":
            // Disk2FDI's Amiga images say so; the rest are the PC-98's FDI.
            return starts("Formatted Disk Image") ? (GameSystem.amiga, true) : (GameSystem.pc98, true)
        case "crt":
            if starts("C128 CARTRIDGE") { return (.c128, true) }
            if starts("VIC20 CARTRIDGE") { return (.vic20, true) }
            if starts("PLUS4 CARTRIDGE") || starts("C16 CARTRIDGE") { return (.plus4, true) }
            return nil
        case "prg":
            // The load address in the first two bytes: $1C01 the C128's BASIC, $1201 an expanded VIC-20's, $0401 the
            // PET's, $1001 an unexpanded VIC-20's or the Plus/4's (asked). The C64's $0801 and the rest stay the C64's.
            guard let address = read(url, at: 0, count: 2), address.count == 2 else { return nil }
            switch (address[0], address[1]) {
            case (0x01, 0x1C): return (.c128, true)
            case (0x01, 0x12): return (.vic20, true)
            case (0x01, 0x04): return (.pet, true)
            case (0x01, 0x10): return (.vic20, false)
            default: return nil
            }
        case "dsk":
            // Amstrad's disk format, used by the CPC and the Spectrum +3: the CPC's sectors are numbered from C1 (data)
            // or 41 (system), the +3's from 01.
            if starts("MV - CPC") || starts("EXTENDED CPC DSK") {
                guard let sector = read(url, at: 0x100 + 0x18 + 2, count: 1)?.first else { return (.amstradCPC, false) }
                return sector & 0xC0 != 0 ? (GameSystem.amstradCPC, true) : (GameSystem.zxSpectrum, true)
            }
            // A 140 KB DOS 3.3 or ProDOS order floppy is the Apple II's.
            if fileSize(url) == 143_360 { return (.appleII, true) }
            if isMacDiskImage(url) { return (.mac, true) }
            return nil
        default:
            return nil
        }
    }

    /// A Macintosh floppy or hard disk image: an HFS ("BD") or MFS (D2 D7) volume at 1 KB, or at 1 KB past a DiskCopy 4.2
    /// header (84 bytes).
    private static func isMacDiskImage(_ url: URL) -> Bool {
        let signatures: [[UInt8]] = [[0x42, 0x44], [0xD2, 0xD7], [0x48, 0x2B]]
        for offset: UInt64 in [1024, 1024 + 84] {
            if let bytes = read(url, at: offset, count: 2), signatures.contains(bytes) { return true }
        }
        return false
    }

    /// .rom is used by several consoles; the file's own header tells most of them apart.
    private static func romVerdict(_ url: URL) -> Verdict {
        if isMSXCartridge(url) { return (.msx, true) }
        let size = fileSize(url)
        // Jaguar cartridges carry the boot ROM's memory-width word, 04 04 04 04, at 0x400 (0x2400 with a copier header).
        let width: [UInt8] = [4, 4, 4, 4]
        if read(url, at: 0x400, count: 4) == width || read(url, at: 0x2400, count: 4) == width { return (.jaguar, true) }
        if let head = read(url, at: 0, count: 2), head.count == 2 {
            // ColecoVision cartridges open with AA 55 (or 55 AA for the test cartridge), and are at most 32 KB.
            if (head == [0xAA, 0x55] || head == [0x55, 0xAA]) && size <= 32 * 1024 { return (.colecoVision, true) }
            // Intellicart .rom images open with A8.
            if head[0] == 0xA8 && size <= 256 * 1024 { return (.intellivision, true) }
        }
        if let sega = segaCartridge(url) { return (sega, true) }
        // Anything else this large is a Jaguar dump without the usual header; smaller ones are most often MSX cartridges.
        return size >= 1 << 20 ? (GameSystem.jaguar, false) : (GameSystem.msx, false)
    }

    private static func isMSXCartridge(_ url: URL) -> Bool {
        let magic = Array("AB".utf8)
        return read(url, at: 0, count: 2) == magic || read(url, at: 0x4000, count: 2) == magic
    }

    static func isRom(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        // An arcade ROM set (a ZIP named and filled the way MAME expects) is opened by the core as it is, never unpacked.
        // A ZIP that isn't an arcade set can still be a DOS game, opened by DOSBox Pure as it is.
        if ArcadeSets.extensions.contains(ext) {
            return ArcadeSets.isArcadeFile(url) || DOSGames.isGame(url) || ArcadeSets.otherSet(for: url)?.isNeoGeo == true
                || NaomiSets.isGame(url)
        }
        if isSystemFile(url) { return false }
        switch ext {
        case "md": return isMegaDriveImage(url)
        case "exe": return isPSXExecutable(url)
        case "o": return isLynxHomebrew(url)
        case "app": return isNCCH(url)
        case "pak": return EngineGames.isQuakePak(url)
        // Raw disc and disk images; small .img files are boot ROMs and the like (lynxboot.img).
        case "img": return fileSize(url) >= 160 * 1024
        // PICO-8 carts are PNG pictures named .p8.png; other pictures aren't games.
        case "png": return url.lastPathComponent.lowercased().hasSuffix(".p8.png")
        default: return romExtensions.contains(ext)
        }
    }

    /// BIOS, boot ROM and firmware files that sit beside games and share their extensions. They belong in System files,
    /// not in the library.
    private static let systemFileNames: Set<String> = [
        "colecovision.rom", "coleco.rom", "5200.rom", "pcfx.rom", "exec.bin", "grom.bin", "lynxboot.img", "bios.sms", "bios.gg",
        "msx2p.rom", "msx2pext.rom", "panasonicdisk.rom", "msx.rom", "msx2.rom", "msx2ext.rom", "disk.rom", "kanji.rom",
        "jagboot.rom", "sega_101.bin", "mpr-17933.bin", "bios_cd_u.bin", "bios_cd_e.bin", "bios_cd_j.bin", "dc_boot.bin",
        "dc_flash.bin", "gba_bios.bin", "gb_bios.bin", "gbc_bios.bin", "sgb_bios.bin", "bios7.bin", "bios9.bin", "firmware.bin",
        "dsi_bios7.bin", "dsi_bios9.bin", "dsi_firmware.bin", "bios.min", "syscard1.pce", "syscard2.pce", "syscard3.pce",
        "amiga-os-130.rom", "amiga-os-204.rom", "amiga-os-310-a1200.rom", "amiga-os-310-a600.rom",
        "kernal-901227-03.bin", "basic-901226-01.bin", "chargen-901225-01.bin", "dos1541ii-251968-03.bin",
        "dos1541-325302-01+901229-05.bin", "7800 bios (u).rom", "7800 bios (e).rom",
        // The second set of home computers (Computers.roms(for:)).
        "kernal.901486-07.bin", "basic-901486-01.bin", "chargen-901460-03.bin", "kernal-318020-05.bin", "basiclo-318018-04.bin",
        "basichi-318019-04.bin", "chargen-390059-01.bin", "dos1571-310654-05.bin", "kernal-318004-05.bin", "basic-318006-01.bin",
        "3plus1-317053-01.bin", "3plus1-317054-01.bin", "kernal-4.901465-22.bin", "basic-4.901465-23-20-21.bin",
        "edit-4-80-b-50hz.901474-04_.bin", "characters-2.901447-10.bin", "dos2031-901484-03+05.bin",
        "128p-0.rom", "128p-1.rom", "trdos.rom", "atarixl.rom", "atariosb.rom", "ataribas.rom", "tos.img", "macii.rom",
        "iplrom.x1", "font.rom", "itf.rom", "sound.rom", "apple2e_enhanced.rom", "apple2e_enhanced_video.rom", "disk2.rom",
        "apple2e.rom", "apple2_plus.rom", "apple2_video.rom",
        // The third batch.
        "o2rom.bin", "c52.bin", "g7400.bin", "jopac.bin", "sl31253.bin", "sl31254.bin", "sl90025.bin", "upd7801g.s01",
        "kick40060.cd32", "kick40060.cd32.ext", "dmg_boot.bin", "cgb_boot.bin", "sgb_boot.bin", "disksys.rom",
        // The fourth batch.
        "cdi200.rom", "cdi220b.rom", "vmpega.rom", "bioscv.rom",
        // The extras batch (Computers.extrasROMs, TI83ROM).
        "fmt_sys.rom", "fmt_dos.rom", "fmt_fnt.rom", "fmt_dic.rom", "fmt_f20.rom", "os12.rom", "basic2.rom", "dfs226.rom", "bpmos.rom",
        "mos320.rom", "p2000rom.bin", "monit10.rom", "focal10.rom", "basic10.rom", "disk_327.rom", "b11m_bos.rom", "b11m_ext.rom",
        "bas11m_0.rom", "bas11m_1.rom", "exos21.rom", "basic21.rom", "exdos13.rom", "ti83.rom", "ti83plus.rom", "ti83se.rom",
    ]

    private static func isSystemFile(_ url: URL) -> Bool {
        let name = url.lastPathComponent.lowercased()
        if systemFileNames.contains(name) { return true }
        // PlayStation and PS2 BIOS dumps are named after the console's model (SCPH-1001.bin, scph70012.bin).
        return name.hasPrefix("scph") && url.pathExtension.lowercased() == "bin" && fileSize(url) <= 16 << 20
    }

    private static func classify(_ url: URL) -> Verdict? {
        switch url.pathExtension.lowercased() {
        case "nes", "fds", "unf", "unif": return (.nes, true)
        case "sfc", "smc", "fig", "swc", "bs": return (.snes, true)
        case "n64", "z64", "v64": return (.n64, true)
        case "gb", "sgb": return (.gb, true)
        case "gbc": return (.gbc, true)
        case "gba": return (.gba, true)
        case "nds", "dsi", "ids": return (.nds, true)
        case "md": return isMegaDriveImage(url) ? (GameSystem.genesis, true) : nil
        case "gen", "smd": return (.genesis, true)
        case "32x": return (.sega32x, true)
        case "sms": return (.masterSystem, true)
        case "gg": return (.gameGear, true)
        // Sega's Othello Multivision ran SG-1000 cartridges.
        case "sg", "mv": return (.sg1000, true)
        // The six SuperGrafx games come as .pce too; Beetle SuperGrafx's own list of their checksums tells them apart.
        case "pce": return isSuperGrafxCard(url) ? (GameSystem.superGrafx, true) : (GameSystem.pcEngine, true)
        case "sgx": return (.superGrafx, true)
        // The rest of the third batch.
        case "vec": return (.vectrex, true)
        case "mgw": return (.gameAndWatch, true)
        case "chf": return (.channelF, true)
        case "sv": return (.supervision, true)
        case "duck": return (.megaDuck, true)
        case "cart": return (.superCassetteVision, true)
        case "p8": return (.pico8, true)
        case "png": return url.lastPathComponent.lowercased().hasSuffix(".p8.png") ? (GameSystem.pico8, true) : nil
        case "tic": return (.tic80, true)
        case "wasm": return (.wasm4, true)
        case "nx": return (.lowResNX, true)
        case "hex", "arduboy": return (.arduboy, true)
        case "uze": return (.uzebox, true)
        case "v32": return (.vircon32, true)
        case "lutro", "love": return (.lutro, true)
        case "ch8", "sc8", "xo8": return (.chip8, true)
        // The fourth batch's own extensions. Their .bin, .rom and disc images are shared with other systems.
        case "myv": return (.myVision, true)
        case "vms", "dci": return (.vmu, true)
        case "uw8": return (.microW8, true)
        case "gtr": return (.gameTank, true)
        case "a26": return (.atari2600, true)
        case "lnx", "lyx": return (.lynx, true)
        case "o": return isLynxHomebrew(url) ? (GameSystem.lynx, true) : nil
        case "ngp", "ngc", "ngpc", "npc": return (.ngp, true)
        case "ws", "wsc", "pc2": return (.wonderSwan, true)
        case "vb", "vboy": return (.virtualBoy, true)
        // Jaguar cartridges and programs. Virtual Jaguar also opens .rom, .bin and .prg, which other systems share.
        case "j64", "jag", "abs", "cof": return (.jaguar, true)
        // TerraOnion's Neo Geo cartridge format. A MAME Neo Geo zip stays an Arcade game unless the player moves it.
        case "neo": return (.neoGeo, true)
        // The second batch. Their cores also open .bin and .rom, which other consoles share.
        case "a78", "cdf": return (.atari7800, true)
        case "a52": return (.atari5200, true)
        // ADAM data packs (.ddp) run on Gearcoleco's ColecoVision with the ADAM.
        case "col", "cv", "ddp": return (.colecoVision, true)
        case "int": return (.intellivision, true)
        case "min": return (.pokemonMini, true)
        // The extras batch's own extensions (ExtrasBatch.swift), before the computers' shared ones.
        case let ext where extrasExtensions.contains(ext):
            guard let system = extrasSystem(forExtension: ext) else { return nil }
            return (system, true)
        case let ext where computerExtensions.contains(ext): return computer(for: url)
        case "zip", "7z":
            if ArcadeSets.isArcadeFile(url) { return ArcadeSets.set(for: url)?.isGame == true ? (GameSystem.arcade, true) : nil }
            // A MAME Neo Geo set the arcade core doesn't list still runs on Geolith, converted to .neo.
            if let other = ArcadeSets.otherSet(for: url), other.isNeoGeo { return (.neoGeo, true) }
            // A NAOMI or Atomiswave set, which Flycast runs (NaomiSets).
            if let board = NaomiSets.system(for: url) { return (board, true) }
            return DOSGames.isGame(url) ? (GameSystem.dos, true) : nil
        case "m3u":
            guard let discs = try? DiscFiles.companions(of: url), let first = discs.first else { return nil }
            // A list of a computer's floppies (or tapes).
            if let computer = computer(for: first) { return (computer.system, true) }
            // Only follow disc images here. A playlist can name itself or another playlist.
            if ["gcm", "gcz", "rvz", "wia", "iso", "ciso", "gdi", "cdi", "chd", "cue", "ccd"].contains(first.pathExtension.lowercased()),
               let console = classify(first)?.system, [.gamecube, .dreamcast, .saturn, .segaCD, .pcEngine, .neoGeoCD, .pcfx, .ps2, .wii, .cd32, .cdi].contains(console) { return (console, true) }
            return (.ps1, true)
        case "chd":
            if isGDROM(url) { return (.dreamcast, true) }
            // A DVD (PS2 or PSP UMD): no CD track list. The PS2 is likelier; the player can pick the PSP.
            if chdHasMetadata(url, tags: ["DVD "]) { return (.ps2, false) }
            let tracks = chdTrackTypes(url)
            // A Jaguar CD is all audio tracks (see the cue rule).
            if isJaguarCD(tracks) { return (.jaguar, true) }
            // PC-FX discs open, like PC Engine CDs, with an audio track; their first data track carries the PC-FX mark.
            if startsWithAudioThenData(tracks) { return (isPCFXCHD(url) ? GameSystem.pcfx : GameSystem.pcEngine, true) }
            guard tracks.first?.hasPrefix("MODE1") == true else { return (.ps1, true) }
            // Saturn and Sega CD discs both open with a Mode 1 track; the boot header in the first sector tells them
            // apart. When that sector can't be read (an unusual codec) the game goes to the Saturn, and the player can
            // move it with Change system. A Mode 1 disc whose first sector reads but carries no Sega header is a Neo Geo
            // CD, the other Mode 1 console the app runs (its first sectors are the empty ISO 9660 system area).
            guard let head = CHDFirstSector.bytes(of: url) else { return (.saturn, true) }
            return (segaDiscSystem(head) ?? .neoGeoCD, true)
        case "cue":
            if let tracks = try? DiscFiles.companions(of: url),
               tracks.contains(where: { track in
                   guard let header = read(track, at: 0, count: 48) else { return false }
                   let magic = "SEGA SEGAKATANA".utf8
                   return header.starts(with: magic) || header.dropFirst(16).starts(with: magic)
               }) { return (.dreamcast, true) }
            if let tracks = try? DiscFiles.companions(of: url), let first = tracks.first,
               let console = read(first, at: 0, count: 48).flatMap(segaDiscSystem) { return (console, true) }
            if let tracks = try? DiscFiles.companions(of: url), tracks.contains(where: isSaturnDisc) { return (.saturn, true) }
            // PC-FX discs open, like PC Engine CDs, with an audio track; their first data track carries the PC-FX mark.
            if isPCFXCue(url) { return (.pcfx, true) }
            // Jaguar CD discs are written as audio tracks only (the game data sits in the second session's audio
            // tracks), which no other disc console here does.
            if isJaguarCD(cueTrackTypes(url)) { return (.jaguar, true) }
            if startsWithAudioThenData(cueTrackTypes(url)) { return (.pcEngine, true) }
            if let type = cueTrackTypes(url).first, type.hasPrefix("MODE1"), let first = (try? DiscFiles.companions(of: url))?.first,
               hasNeoGeoBootFile(first, sectorBytes: type.hasSuffix("2048") ? 2048 : 2352) { return (.neoGeoCD, true) }
            // An Amiga CD32 (or CDTV) disc names its system in the ISO volume descriptor.
            if let type = cueTrackTypes(url).first, type.hasPrefix("MODE1"), let first = (try? DiscFiles.companions(of: url))?.first,
               isAmigaCD(first, sectorBytes: type.hasSuffix("2048") ? 2048 : 2352) { return (.cd32, true) }
            // A CD-i disc names its standard ("CD-I ") in the disc label at sector 16.
            if let type = cueTrackTypes(url).first, let first = (try? DiscFiles.companions(of: url))?.first,
               isCDiDisc(first, mode2: type.hasPrefix("MODE2"), sectorBytes: type.hasSuffix("2048") || type.hasSuffix("2336") ? 2048 : 2352) {
                return (.cdi, true)
            }
            // PlayStation discs name their boot program in SYSTEM.CNF: BOOT2 on the PS2 (its CD games), BOOT on the PS1.
            // A disc with neither is still most likely a PS1 one, marked for the player to check.
            switch (try? DiscFiles.companions(of: url))?.first.flatMap(GameIdentifier.playStationSystem) {
            case .ps2: return (.ps2, true)
            case .ps1: return (.ps1, true)
            default: return (.ps1, false)
            }
        case "ccd":
            // CloneCD images are only taken for the Saturn, the PC Engine CD and the PC-FX, whose cores open them.
            if let image = (try? DiscFiles.companions(of: url))?.first, isSaturnDisc(image) { return (.saturn, true) }
            if isPCFXCloneCD(url) { return (.pcfx, true) }
            if let text = try? String(contentsOf: url, encoding: .ascii),
               text.range(of: #"(?i)\[TRACK 1\]\s*MODE=0"#, options: .regularExpression) != nil { return (.pcEngine, true) }
            return nil
        case "toc":
            // A cdrdao table of contents, opened by the PS1, PC Engine CD, PC-FX and (Beetle) Saturn engines.
            let first = (try? DiscFiles.companions(of: url))?.first
            if let first, isSaturnDisc(first) { return (.saturn, true) }
            if startsWithAudioThenData(tocTrackTypes(url)) { return (.pcEngine, false) }
            if first.flatMap(GameIdentifier.playStationSystem) == .ps1 { return (.ps1, true) }
            return (.ps1, false)
        case "pbp":
            // PSP games and PS1 Classics both come as EBOOT.PBP; a PS1 one keeps its disc image under "PSISOIMG" or
            // "PSTITLEIMG" in the package's DATA.PSAR.
            return (pbpIsPSP(url) ? .psp : .ps1, true)
        case "cso": return (sniffDisc(url) ?? GameIdentifier.playStationSystem(in: url) ?? .psp, true)
        case "gcm", "gcz", "tgc": return (.gamecube, true)
        case "wbfs": return (.wii, true)
        // Doom's WADs open with "IWAD" or "PWAD"; the Wii's WAD packages don't.
        case "wad": return EngineGames.wadKind(url) == nil ? (GameSystem.wii, true) : (GameSystem.doom, true)
        case "iwad", "pwad": return (.doom, true)
        case "pak":
            guard EngineGames.isQuakePak(url) else { return nil }
            return Quake2.isQuake2Pak(url) ? (GameSystem.quake2, true) : (GameSystem.quake, true)
        // A GameCube or Wii program; homebrew is mostly for the Wii.
        case "dol": return (.wii, false)
        case "rvz", "wia": return (sniffWIA(url) ?? .wii, true)
        case "nsp", "nro", "xci": return (.nintendoSwitch, true)
        case "wud", "wux", "wua", "rpx", "tmd": return (.wiiu, true)
        case "3ds", "cci", "cia", "cxi", "3dsx", "z3dsx", "zcci", "zcxi", "axf", "bcci", "bcxi": return (.n3ds, true)
        case "app": return isNCCH(url) ? (GameSystem.n3ds, true) : nil
        case "iso", "ciso":
            if let console = sniffDisc(url) { return (console, true) }
            return (.ps2, false)
        case "cdi", "gdi": return (.dreamcast, true)
        case "elf": return elfVerdict(url)
        case "pkg": return VitaContent.inPackage(url) == nil ? nil : (GameSystem.vita, true)
        case "exe": return isPSXExecutable(url) ? (GameSystem.ps1, true) : nil
        case "cbn": return (.ps1, true)
        // Formats only the PS2 engines open: ZSO (ARMSX2), ISZ (Play!), Nero images (ARMSX2).
        case "zso", "isz", "nrg": return (.ps2, true)
        // Alcohol 120%: the importer makes the .mds the main file only for a Saturn disc (Yabause opens it).
        case "mds": return (.saturn, true)
        case "mdf":
            if let console = discConsole(url), [.ps1, .ps2].contains(console) { return (console, true) }
            return (.ps1, false)
        case "img":
            if let console = discConsole(url), [.ps1, .ps2].contains(console) { return (console, true) }
            if isMacDiskImage(url) { return (.mac, true) }
            // A floppy or hard disk image: a PC boot sector (55 AA at its end) and no CD file system.
            if isPCDiskImage(url) { return (.dos, true) }
            return (.ps1, false)
        case "bin":
            if url.lastPathComponent.lowercased() == "eboot.bin" {
                return VitaContent.inFolder(url.deletingLastPathComponent()) == nil ? nil : (GameSystem.vita, true)
            }
            if let console = read(url, at: 0, count: 48).flatMap(segaDiscSystem) { return (console, true) }
            // Cartridge headers: Mega Drive ("SEGA" in its header at 0x100, or a Super Magic Drive copier header),
            // Master System and Game Gear ("TMR SEGA"), Nintendo 64 (its boot word in any byte order), Atari 7800
            // ("ATARI7800"), Jaguar (the width word), ColecoVision (AA 55). The Genesis is only ever chosen on this
            // evidence; the DAT lookup at import (GameIdentifier.consoles) can still overrule a header.
            if isMegaDriveCartridge(url) { return (.genesis, true) }
            if let sega = segaCartridge(url) { return (sega, true) }
            if let boot = read(url, at: 0, count: 4), [[0x80, 0x37, 0x12, 0x40], [0x37, 0x80, 0x40, 0x12], [0x40, 0x12, 0x37, 0x80]].contains(boot) {
                return (.n64, true)
            }
            if read(url, at: 1, count: 9) == Array("ATARI7800".utf8) { return (.atari7800, true) }
            let size = fileSize(url)
            let width: [UInt8] = [4, 4, 4, 4]
            if size >= 128 * 1024, read(url, at: 0x400, count: 4) == width || read(url, at: 0x2400, count: 4) == width { return (.jaguar, true) }
            if let head = read(url, at: 0, count: 2), head == [0xAA, 0x55] || head == [0x55, 0xAA], size <= 32 * 1024 { return (.colecoVision, true) }
            // A lone .bin is a disc track when large: PS1 or PS2 by SYSTEM.CNF.
            if size > 8 * 1024 * 1024 {
                switch GameIdentifier.playStationSystem(in: url) {
                case .ps2: return (.ps2, true)
                case .ps1: return (.ps1, true)
                default: return (.ps1, false)
                }
            }
            // Headerless Atari cartridges, by size and the 6502's vectors at the end (likeliest console, still asked).
            return atariCartridge(url, size: size)
        default: return nil
        }
    }

    /// Recognizes installed Vita titles, both Wii U directory layouts and the game engines' folders (`EngineGames`) before
    /// collecting individual files.
    static func launchFile(inGameFolder folder: URL) -> URL? {
        consoleLaunchFile(inGameFolder: folder) ?? EngineGames.game(inFolder: folder)?.launch
    }

    private static func consoleLaunchFile(inGameFolder folder: URL) -> URL? {
        let fm = FileManager.default
        let items = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        if items.contains(where: { $0.lastPathComponent == "eboot.bin" }), VitaContent.inFolder(folder) != nil {
            return folder.appendingPathComponent("eboot.bin")
        }
        if let tmd = items.first(where: { $0.lastPathComponent.lowercased() == "title.tmd" }) { return tmd }
        guard let code = items.first(where: { $0.lastPathComponent.lowercased() == "code" }),
              items.contains(where: { ["content", "meta"].contains($0.lastPathComponent.lowercased()) }) else { return nil }
        let programs = (try? fm.contentsOfDirectory(at: code, includingPropertiesForKeys: nil)) ?? []
        return programs.first { $0.pathExtension.lowercased() == "rpx" }
    }

    /// A game folder's name as a title. Names in capitals ("SOME GAME 3D") become "Some Game 3D".
    static func cleanTitle(fromFolder folder: URL) -> String {
        let name = cleanTitle(from: folder.appendingPathExtension("x"))
        guard name == name.uppercased() else { return name }
        return name.split(separator: " ").map { word -> String in
            guard let first = word.first, first.isLetter, word.count > 3 || word.allSatisfy(\.isLetter) else { return String(word) }
            return first.uppercased() + word.dropFirst().lowercased()
        }.joined(separator: " ")
    }

    /// Turns "Some_Game (USA) [!].iso" into "Some Game".
    static func cleanTitle(from url: URL) -> String {
        var name = url.deletingPathExtension().lastPathComponent
        // NKit images keep their format in a second extension ("Mario Kart Wii.nkit.iso").
        if name.lowercased().hasSuffix(".nkit") { name = String(name.dropLast(5)) }
        name = name.replacingOccurrences(of: #"\s*[\(\[][^\)\]]*[\)\]]"#, with: "", options: .regularExpression)
        name = name.replacingOccurrences(of: "_", with: " ")
        name = name.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
        name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? url.deletingPathExtension().lastPathComponent : name
    }

    // MARK: Header sniffing

    /// Markdown documents commonly accompany games in archives. A binary reset vector also
    /// identifies headerless Mega Drive homebrew, so the SEGA header need not be present.
    private static func isMegaDriveImage(_ url: URL) -> Bool {
        guard let file = try? FileHandle(forReadingFrom: url) else { return true }
        defer { try? file.close() }
        guard let prefix = try? file.read(upToCount: 512), !prefix.isEmpty else { return false }
        if prefix.dropFirst(0x100).starts(with: "SEGA".utf8) { return true }
        if prefix.starts(with: [0xff, 0xfe]) || prefix.starts(with: [0xfe, 0xff]) { return false }
        return prefix.contains { byte in
            byte == 0x7f || (byte < 0x20 && byte != 0x09 && byte != 0x0a && byte != 0x0d)
        }
    }

    private static func read(_ url: URL, at offset: UInt64, count: Int) -> [UInt8]? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard (try? handle.seek(toOffset: offset)) != nil,
              let data = try? handle.read(upToCount: count), data.count == count else { return nil }
        return [UInt8](data)
    }

    /// A Saturn disc's first data sector opens with "SEGA SEGASATURN ": at the start of a 2048-byte-sector image, or after
    /// the 16-byte header of a raw 2352-byte sector.
    static func isSaturnDisc(_ url: URL) -> Bool {
        guard let header = read(url, at: 0, count: 32) else { return false }
        let magic = "SEGA SEGASATURN ".utf8
        return header.starts(with: magic) || header.dropFirst(16).starts(with: magic)
    }

    /// Sega's two CD consoles open their first data sector with a boot header: "SEGADISCSYSTEM" (or "SEGABOOTDISC") on
    /// the Sega CD, "SEGA SEGASATURN " on the Saturn. It sits at the start of a 2048-byte sector, or after the 16-byte
    /// sync and header of a raw 2352-byte one.
    static func segaDiscSystem(_ header: [UInt8]) -> GameSystem? {
        for start in [0, 16] where header.count >= start + 16 {
            let text = header[start..<(start + 16)]
            if text.starts(with: "SEGA SEGASATURN ".utf8) { return .saturn }
            if text.starts(with: "SEGADISCSYSTEM".utf8) || text.starts(with: "SEGABOOTDISC".utf8) { return .segaCD }
        }
        return nil
    }

    /// A Neo Geo CD keeps its boot list, IPL.TXT, in the root directory of the ISO 9660 data track that opens the disc
    /// (as rcheevos finds it to identify these discs). `sectorBytes` is 2048 for a cooked track and 2352 for a raw one,
    /// whose sectors open with 16 bytes of sync and header.
    /// An Amiga CD32 or CDTV disc: "CDTV" or "AMIGA" as the ISO 9660 system identifier.
    private static func isAmigaCD(_ track: URL, sectorBytes: Int) -> Bool {
        let skip = sectorBytes == 2352 ? 16 : 0
        guard let volume = read(track, at: UInt64(16 * sectorBytes + skip), count: 40), volume.count == 40, volume[0] == 1,
              Array(volume[1..<6]) == Array("CD001".utf8) else { return false }
        let systemID = String(decoding: volume[8..<40], as: UTF8.self).uppercased()
        return systemID.contains("CDTV") || systemID.contains("AMIGA")
    }

    /// A Philips CD-i disc: its disc label (sector 16) holds record type 1 and the standard identifier "CD-I ".
    private static func isCDiDisc(_ track: URL, mode2: Bool, sectorBytes: Int) -> Bool {
        let skip = sectorBytes == 2352 ? (mode2 ? 24 : 16) : 0
        guard let label = read(track, at: UInt64(16 * sectorBytes + skip), count: 8), label.count == 8 else { return false }
        return label[0] == 1 && Array(label[1..<6]) == Array("CD-I ".utf8)
    }

    /// The six SuperGrafx games, by the CRC-32 Beetle SuperGrafx knows them by (mednafen's pce_fast/pce.cpp, sgx_table).
    private static let superGrafxCRCs: Set<String> = ["BEBFE042", "4C2126B0", "8C4588E2", "1F041166", "B486A8ED", "3B13AF61"]

    private static func isSuperGrafxCard(_ url: URL) -> Bool {
        // SuperGrafx cards are 512 KB to 1 MB; reading anything else would be for nothing.
        let size = fileSize(url)
        guard (256 << 10...(1 << 20) + 512).contains(size) else { return false }
        return !superGrafxCRCs.isDisjoint(with: GameIdentifier.checksums(of: url, system: .pcEngine))
    }

    private static func hasNeoGeoBootFile(_ track: URL, sectorBytes: Int) -> Bool {
        let skip = sectorBytes == 2352 ? 16 : 0
        func sector(_ index: Int) -> [UInt8]? { read(track, at: UInt64(index * sectorBytes + skip), count: 2048) }
        func word(_ bytes: [UInt8], _ at: Int) -> Int { (0..<4).reduce(0) { $0 | Int(bytes[at + $1]) << (8 * $1) } }
        guard let volume = sector(16), volume[0] == 1, Array(volume[1..<6]) == Array("CD001".utf8) else { return false }
        let root = word(volume, 158), size = word(volume, 166)
        for index in 0..<min(max(size / 2048, 1), 8) {
            guard let records = sector(root + index) else { return false }
            var offset = 0
            while offset + 33 < 2048 {
                let length = Int(records[offset])
                guard length >= 33, offset + length <= 2048 else { break }
                let nameLength = Int(records[offset + 32])
                if offset + 33 + nameLength <= 2048 {
                    let name = String(decoding: records[(offset + 33)..<(offset + 33 + nameLength)], as: UTF8.self).uppercased()
                    if name == "IPL.TXT" || name.hasPrefix("IPL.TXT;") { return true }
                }
                offset += length
            }
        }
        return false
    }

    /// A PC Engine CD opens with an audio track (the warning that plays in a CD player) and keeps its program on a Mode 1
    /// data track after it. Sega's CD consoles and the PlayStation open with their data track.
    /// A PC-FX disc's first data sector opens with "PC-FX:Hu_CD-ROM" (mednafen's pcfx.cpp looks for the same mark).
    private static let pcfxMark = Array("PC-FX:Hu_CD-ROM".utf8)

    /// Reads the first sector of a cue sheet's first Mode 1 track (FILE, TRACK and INDEX 01 lines) and looks for the PC-FX
    /// mark. The track's offset in its file is its INDEX 01 time, in sectors of the track's own size.
    private static func isPCFXCue(_ url: URL) -> Bool {
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 1 << 20,
              let text = try? String(contentsOf: url, encoding: .isoLatin1) else { return false }
        var file: String?, sectorBytes: Int?
        for line in text.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let words = trimmed.split(separator: " ", omittingEmptySubsequences: true)
            guard let keyword = words.first?.uppercased() else { continue }
            if keyword == "FILE" {
                // FILE "name with spaces.bin" BINARY
                if let quote = trimmed.firstIndex(of: "\""), let close = trimmed[trimmed.index(after: quote)...].firstIndex(of: "\"") {
                    file = String(trimmed[trimmed.index(after: quote)..<close])
                } else if words.count >= 2 { file = String(words[1]) }
                sectorBytes = nil
            } else if keyword == "TRACK", words.count >= 3 {
                let type = words[2].uppercased()
                sectorBytes = type.hasPrefix("MODE1") ? (type.hasSuffix("2048") ? 2048 : 2352) : nil
            } else if keyword == "INDEX", words.count >= 3, words[1] == "01", let bytes = sectorBytes, let name = file {
                let parts = words[2].split(separator: ":").compactMap { Int($0) }
                guard parts.count == 3, !name.contains("/"), !name.contains("\\") else { return false }
                let sector = (parts[0] * 60 + parts[1]) * 75 + parts[2]
                let track = url.deletingLastPathComponent().appendingPathComponent(name)
                let skip = bytes == 2352 ? 16 : 0
                return read(track, at: UInt64(sector * bytes + skip), count: pcfxMark.count) == pcfxMark
            }
        }
        return false
    }

    /// The same for a CHD: the first sector of its first Mode 1 track. chdman stores every track padded to a multiple of
    /// four frames, and a track's pregap ahead of it when the pregap's type starts with V (libchdr's cdrom.c), so both
    /// the start of the stored track and the point after its pregap are tried.
    private static func isPCFXCHD(_ url: URL) -> Bool {
        var frame = 0
        for track in chdTracks(url) {
            guard track.type.hasPrefix("MODE1") else {
                frame += (track.frames + 3) / 4 * 4
                continue
            }
            let skip = track.type == "MODE1" ? 0 : 16
            var starts = [frame]
            if track.pregapStored, track.pregap > 0 { starts.insert(frame + track.pregap, at: 0) }
            return starts.contains { start in
                CHDFirstSector.sector(of: url, frame: start, count: skip + pcfxMark.count).map { Array($0.dropFirst(skip)) } == pcfxMark
            }
        }
        return false
    }

    /// The same for a CloneCD sheet: its first Mode 1 track's INDEX 1 is a sector number in the raw (2352-byte) .img.
    private static func isPCFXCloneCD(_ url: URL) -> Bool {
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 1 << 20,
              let text = try? String(contentsOf: url, encoding: .isoLatin1),
              let image = (try? DiscFiles.companions(of: url))?.first else { return false }
        var inDataTrack = false
        for line in text.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces).uppercased()
            if trimmed.hasPrefix("[") { inDataTrack = false; continue }
            if trimmed == "MODE=1" { inDataTrack = true; continue }
            if inDataTrack, trimmed.hasPrefix("INDEX 1="), let sector = Int(trimmed.dropFirst(8).trimmingCharacters(in: .whitespaces)) {
                return read(image, at: UInt64(sector * 2352 + 16), count: pcfxMark.count) == pcfxMark
            }
        }
        return false
    }

    /// Every track audio, and more than one: a Jaguar CD (a music CD has nothing else either, but isn't a game).
    private static func isJaguarCD(_ types: [String]) -> Bool {
        types.count > 1 && types.allSatisfy { $0 == "AUDIO" }
    }

    private static func startsWithAudioThenData(_ types: [String]) -> Bool {
        types.first == "AUDIO" && types.dropFirst().contains { $0.hasPrefix("MODE1") }
    }

    /// The track types of a cue sheet, in order ("MODE1/2352", "AUDIO", ...).
    private static func cueTrackTypes(_ url: URL) -> [String] {
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 1 << 20,
              let text = try? String(contentsOf: url, encoding: .isoLatin1) else { return [] }
        return text.split(whereSeparator: \.isNewline).compactMap { line in
            let words = line.split(separator: " ", omittingEmptySubsequences: true)
            return words.count >= 3 && words[0].uppercased() == "TRACK" ? words[2].uppercased() : nil
        }
    }

    /// The sectors of a CHD are compressed, but its track list is plain text in the metadata chain ("TRACK:1 TYPE:MODE1_RAW
    /// ..."), one record per track. Every Saturn and Sega CD disc starts with a Mode 1 data track; PlayStation discs
    /// start with a Mode 2 one. Returns the types in track order ("MODE1_RAW", "AUDIO", ...).
    private static func chdTrackTypes(_ url: URL) -> [String] { chdTracks(url).map(\.type) }

    /// A CHD track record: its type, its length in frames and its pregap, and whether the pregap's sectors are stored
    /// in the CHD (PGTYPE starting with V).
    private struct CHDTrack {
        var type: String
        var frames = 0, pregap = 0
        var pregapStored = false
    }

    private static func chdTracks(_ url: URL) -> [CHDTrack] {
        guard let file = try? FileHandle(forReadingFrom: url) else { return [] }
        defer { try? file.close() }
        guard let header = try? file.read(upToCount: 56), header.count == 56,
              header.starts(with: "MComprHD".utf8) else { return [] }
        let version = header[12..<16].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        guard (3...5).contains(version) else { return [] }
        let field = version == 5 ? 48 : 36
        var offset = header[field..<(field + 8)].reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
        var visited = Set<UInt64>()
        var tracks: [Int: CHDTrack] = [:]
        while offset != 0, visited.count < 128, visited.insert(offset).inserted {
            guard (try? file.seek(toOffset: offset)) != nil,
                  let record = try? file.read(upToCount: 16), record.count == 16 else { break }
            if record.starts(with: "CHT2".utf8) || record.starts(with: "CHTR".utf8) {
                let length = record[5..<8].reduce(0) { ($0 << 8) | Int($1) }
                guard let data = try? file.read(upToCount: min(length, 256)) else { break }
                let text = String(decoding: data.prefix { $0 != 0 }, as: UTF8.self)
                var number: Int?, type: String?, frames = 0, pregap = 0, pregapStored = false
                for word in text.split(separator: " ") {
                    if word.hasPrefix("TRACK:") { number = Int(word.dropFirst(6)) }
                    if word.hasPrefix("TYPE:") { type = String(word.dropFirst(5)) }
                    if word.hasPrefix("FRAMES:") { frames = max(0, Int(word.dropFirst(7)) ?? 0) }
                    if word.hasPrefix("PREGAP:") { pregap = max(0, Int(word.dropFirst(7)) ?? 0) }
                    if word.hasPrefix("PGTYPE:") { pregapStored = word.dropFirst(7).hasPrefix("V") }
                }
                if let number, let type { tracks[number] = CHDTrack(type: type, frames: frames, pregap: pregap, pregapStored: pregapStored) }
            }
            offset = record[8..<16].reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
        }
        // Track 1 must be there, or the list says nothing.
        guard tracks[1] != nil else { return [] }
        return tracks.keys.sorted().compactMap { tracks[$0] }
    }

    /// libchdr identifies Dreamcast discs by a GD-ROM track record in the metadata chain.
    private static func isGDROM(_ url: URL) -> Bool { chdHasMetadata(url, tags: ["CHGD", "CHGT"]) }

    /// Whether a CHD's metadata chain holds a record with one of these tags ("DVD " for a DVD image).
    private static func chdHasMetadata(_ url: URL, tags: [String]) -> Bool {
        guard let file = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? file.close() }
        guard let header = try? file.read(upToCount: 56), header.count == 56,
              header.starts(with: "MComprHD".utf8) else { return false }
        let version = header[12..<16].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        guard (3...5).contains(version) else { return false }
        let field = version == 5 ? 48 : 36
        var offset = header[field..<(field + 8)].reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
        var visited = Set<UInt64>()
        while offset != 0, visited.count < 128, visited.insert(offset).inserted {
            guard (try? file.seek(toOffset: offset)) != nil,
                  let record = try? file.read(upToCount: 16), record.count == 16 else { break }
            if tags.contains(where: { record.starts(with: $0.utf8) }) { return true }
            offset = record[8..<16].reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
        }
        return false
    }

    /// .iso is shared by five systems. GameCube and Wii discs carry magic words; PSP and PS2 name themselves in the ISO 9660 volume descriptor.
    private static func sniffDisc(_ url: URL) -> GameSystem? {
        guard let image = DiscImageReader(url: url) else { return nil }
        if let head = image.read(at: 0, count: 0x20) {
            if Array(head[0x1C..<0x20]) == [0xC2, 0x33, 0x9F, 0x3D] { return .gamecube }
            if Array(head[0x18..<0x1C]) == [0x5D, 0x1C, 0x9E, 0xA3] { return .wii }
        }
        if let descriptor = image.read(at: 0x8008, count: 32) {
            let systemID = String(decoding: descriptor, as: UTF8.self)
            if systemID.contains("PSP GAME") { return .psp }
            // PS1 discs say PLAYSTATION too; their SYSTEM.CNF names the program with BOOT rather than BOOT2.
            if systemID.contains("PLAYSTATION") { return GameIdentifier.playStationSystem(in: url) == .ps1 ? GameSystem.ps1 : GameSystem.ps2 }
            // Amiga CD32 and CDTV discs.
            if systemID.contains("CDTV") || systemID.contains("AMIGA") { return .cd32 }
        }
        // A CD-i disc label: record type 1, then "CD-I ".
        if let label = image.read(at: 0x8000, count: 6).map([UInt8].init), label.count == 6, label[0] == 1,
           Array(label[1..<6]) == Array("CD-I ".utf8) { return .cdi }
        // The Saturn's and the Sega CD's boot headers open sector zero.
        if let head = image.read(at: 0, count: 32) { return segaDiscSystem([UInt8](head)) }
        return nil
    }

    /// RVZ and WIA store the disc type as a big-endian word at 0x48: 1 is GameCube, 2 is Wii.
    private static func sniffWIA(_ url: URL) -> GameSystem? {
        guard let word = read(url, at: 0x48, count: 4) else { return nil }
        switch word {
        case [0, 0, 0, 1]: return .gamecube
        case [0, 0, 0, 2]: return .wii
        default: return nil
        }
    }

    /// A Mega Drive cartridge: "SEGA" in the system name field at 0x100 (" SEGA" on a few), or a Super Magic Drive
    /// copier dump (512-byte header, AA BB at 8) whose first interleaved block holds it.
    static func isMegaDriveCartridge(_ url: URL) -> Bool {
        if let name = read(url, at: 0x100, count: 16), name.starts(with: "SEGA".utf8) || name.dropFirst().starts(with: "SEGA".utf8) { return true }
        if let copier = read(url, at: 8, count: 2), copier == [0xAA, 0xBB], fileSize(url) % 16384 == 512 { return true }
        return false
    }

    /// Headerless Atari 7800 and 2600 dumps (No-Intro keeps both without headers). The 7800's carts end at $FFFF with the
    /// BIOS's signature check byte at $FFF9, whose low nibble is 3 or 7; 7800 carts are 16, 32, 48, 64, 128 or 144 KB.
    /// 2600 carts are 2-32 KB with the reset vector at the end pointing into $F000-$FFFF. Sizes both use (16, 32 KB)
    /// go to the 7800 only with its check byte. A guess either way: the importer asks, and the DATs can settle it.
    private static func atariCartridge(_ url: URL, size: Int) -> Verdict? {
        guard size >= 2048, size % 1024 == 0, let tail = read(url, at: UInt64(size - 8), count: 8) else { return nil }
        let kb = size / 1024
        let check7800 = [3, 7].contains(tail[1] & 0x0F)
        let resetHigh = tail[5]
        if [48, 64, 128, 144].contains(kb) && check7800 { return (.atari7800, false) }
        if [2, 4, 8, 12, 16, 32].contains(kb), resetHigh >= 0xF0 {
            return [16, 32].contains(kb) && check7800 ? (.atari7800, false) : (.atari2600, false)
        }
        if [16, 32].contains(kb) && check7800 { return (.atari7800, false) }
        return nil
    }

    // MARK: Arcade ROM chips

    /// A file named like one ROM chip of an arcade board rather than a game: no extension, a chip-style extension (.u1,
    /// .ic12, .2a, .03 1), or a short .bin/.rom name ending in a chip or part number ("lbh 101 u1", "bounty 01"). Such a
    /// file is never filed under a console by guesswork.
    static func looksLikeROMChip(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        if ext.isEmpty { return true }
        if ext.range(of: #"^(u|ic|ic_)?\d+[a-z]?$|^[a-z]\d{1,2}[a-z]?$|^(prom|pal|gal|epr|mpr|snd|chr|spr|gfx\d*|obj|bg|fg|pcm|eprom)$|\s"#,
                     options: .regularExpression) != nil, !romExtensions.contains(ext) { return true }
        guard ["bin", "rom"].contains(ext) else { return false }
        let stem = url.deletingPathExtension().lastPathComponent.lowercased()
        return stem.count <= 14 && stem.range(of: #"(^|[\s_.-])(u|ic)\d+[a-z]?$|[\s_.-]\d{2,3}[a-z]?$|^[a-z]{0,4}\d+[a-z]?$"#,
                                               options: .regularExpression) != nil
    }

    /// Files unpacked from one archive that look like an arcade board's ROM chips rather than console games: two or more
    /// files (leaving out text and pictures), most of them chip-named, none a disc sheet or a console-only format. Such an
    /// archive is not split into one game per chip.
    static func looksLikeArcadeROMSet(_ files: [URL]) -> Bool {
        let extras: Set<String> = ["txt", "nfo", "diz", "md", "pdf", "jpg", "jpeg", "png", "gif", "htm", "html", "xml", "dat", "url", "ini", "cfg"]
        let roms = files.filter { !extras.contains($0.pathExtension.lowercased()) }
        guard roms.count >= 2 else { return false }
        let consoleOnly = romExtensions.subtracting(["bin", "rom", "img"])
        if roms.contains(where: { consoleOnly.contains($0.pathExtension.lowercased()) || DiscFiles.isDescriptor($0) }) { return false }
        // Arcade ROM chips are small: a few megabytes at most.
        guard roms.allSatisfy({ fileSize($0) <= 16 << 20 }) else { return false }
        return roms.filter(looksLikeROMChip).count * 2 >= roms.count
    }

    // MARK: Headers of the newer formats

    private static func fileSize(_ url: URL) -> Int {
        (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    }

    /// The console a raw or cooked disc image is for, by its boot header or volume descriptor: Saturn, Sega CD, PSP, PS2
    /// or PS1 (by SYSTEM.CNF), GameCube or Wii.
    private static func discConsole(_ url: URL) -> GameSystem? {
        if let console = read(url, at: 0, count: 48).flatMap(segaDiscSystem) { return console }
        return sniffDisc(url) ?? GameIdentifier.playStationSystem(in: url)
    }

    /// The Master System's and Game Gear's "TMR SEGA" header, at 0x7FF0 (or 0x3FF0, 0x1FF0 in smaller cartridges). The
    /// high half of its last byte is the region: 5, 6 and 7 are Game Gear regions.
    private static func segaCartridge(_ url: URL) -> GameSystem? {
        for offset: UInt64 in [0x7FF0, 0x3FF0, 0x1FF0] {
            guard let header = read(url, at: offset, count: 16), header.starts(with: "TMR SEGA".utf8) else { continue }
            return (5...7).contains(header[15] >> 4) ? .gameGear : .masterSystem
        }
        return nil
    }

    /// A PlayStation program: "PS-X EXE" opens it.
    private static func isPSXExecutable(_ url: URL) -> Bool {
        read(url, at: 0, count: 8) == Array("PS-X EXE".utf8)
    }

    /// Lynx homebrew built with BLL opens with 80 08.
    private static func isLynxHomebrew(_ url: URL) -> Bool {
        read(url, at: 0, count: 2) == [0x80, 0x08]
    }

    /// A 3DS program (NCCH) carries "NCCH" at 0x100. Wii U .app files (encrypted content) don't.
    private static func isNCCH(_ url: URL) -> Bool {
        read(url, at: 0x100, count: 4) == Array("NCCH".utf8)
    }

    /// A PC floppy or hard disk image: the boot sector ends with 55 AA, and there's no CD file system at sector 16.
    private static func isPCDiskImage(_ url: URL) -> Bool {
        guard read(url, at: 510, count: 2) == [0x55, 0xAA] else { return false }
        let cd = Array("CD001".utf8)
        return read(url, at: 0x8001, count: 5) != cd && read(url, at: 16 * 2352 + 16 + 1, count: 5) != cd
            && read(url, at: 16 * 2352 + 24 + 1, count: 5) != cd
    }

    /// EBOOT.PBP: a zero byte and "PBP", then eight offsets; the last one is DATA.PSAR, which in a PS1 Classic opens with
    /// "PSISOIMG" (one disc) or "PSTITLEIMG" (several).
    private static func pbpIsPSP(_ url: URL) -> Bool {
        guard let header = read(url, at: 0, count: 40), header.starts(with: [0, 0x50, 0x42, 0x50]) else { return false }
        let psar = (0..<4).reduce(UInt64(0)) { $0 | UInt64(header[36 + $1]) << (8 * UInt64($1)) }
        guard let data = read(url, at: psar, count: 10) else { return true }
        return !(data.starts(with: "PSISOIMG".utf8) || data.starts(with: "PSTITLEIMG".utf8))
    }

    /// ELF programs by their machine: SuperH (42) is the Dreamcast, ARM (40) the 3DS, PowerPC (20) the GameCube or Wii,
    /// MIPS (8) the PS2, or the PSP when its flags say Allegrex (0x10A23001).
    private static func elfVerdict(_ url: URL) -> Verdict {
        guard let header = read(url, at: 0, count: 40), header.starts(with: [127, 69, 76, 70]) else { return (.ps2, false) }
        let big = header[5] == 2
        let machine = big ? Int(header[18]) << 8 | Int(header[19]) : Int(header[18]) | Int(header[19]) << 8
        switch machine {
        case 42 where header[4] == 1 && !big: return (.dreamcast, true)
        case 40: return (.n3ds, true)
        case 20: return (.wii, false)
        case 8:
            let flags = (0..<4).reduce(UInt32(0)) { $0 | UInt32(header[36 + $1]) << (8 * UInt32($1)) }
            return (flags == 0x10A2_3001 ? .psp : .ps2, true)
        default: return (.ps2, false)
        }
    }

    /// The track types of a cdrdao table of contents, in order ("MODE1_RAW", "AUDIO", ...).
    private static func tocTrackTypes(_ url: URL) -> [String] {
        guard fileSize(url) < 1 << 20, let text = try? String(contentsOf: url, encoding: .isoLatin1) else { return [] }
        return text.split(whereSeparator: \.isNewline).compactMap { line in
            let words = line.split(separator: " ", omittingEmptySubsequences: true)
            return words.count >= 2 && words[0].uppercased() == "TRACK" ? words[1].uppercased() : nil
        }
    }
}
