import SwiftUI

/// Every console Texel organises games for. Order is release order and drives tab order.
enum GameSystem: String, Codable, CaseIterable, Identifiable {
    case atari2600, nes, sg1000, masterSystem, snes, pcEngine, genesis, segaCD, gb, lynx, jaguar, gameGear, virtualBoy, gbc, ngp, wonderSwan, n64, saturn, ps1, gba, ps2, gamecube, nds, psp, wii, n3ds, vita,
         wiiu, dreamcast, nintendoSwitch
    /// Arcade boards (MAME). Not a console, so it comes after them.
    case arcade
    /// SNK's Neo Geo: the AES and MVS cartridges, and the Neo Geo CD, both on Geolith. After Arcade, whose Neo Geo games
    /// they share.
    case neoGeo, neoGeoCD
    /// The second batch of consoles: the Intellivision, ColecoVision, Atari 5200 and 7800, PC-FX and Pokémon Mini. Kept in
    /// a block of their own (so additions elsewhere merge cleanly); the library shows them in release order through
    /// `tabOrder`, and their colours are placed by hand in `hueIndex`.
    case intellivision, colecoVision, atari5200, atari7800, pcfx, pokemonMini

    // MARK: Home computers
    /// Kept in their own block after every console: keyboards, disks and mice rather than pads. MSX covers MSX, MSX2 and
    /// MSX2+ software (blueMSX); then the Commodore 64 (VICE), the Amiga (PUAE) and DOS (DOSBox Pure).
    case msx, c64, amiga, dos
    /// The second set of home computers, in release order: the Commodore PET (VICE xpet), Apple II (AppleWin), Atari 8-bit
    /// (Atari800), VIC-20 (VICE xvic), ZX81 (81), ZX Spectrum (Fuse), Sharp X1 (X Millennium), NEC PC-98 (Neko Project II
    /// Kai), Amstrad CPC (Caprice32), Commodore Plus/4 (VICE xplus4), the Macintosh (Mini vMac), the Commodore 128 (VICE
    /// x128) and the Atari ST (Hatari).
    case pet, appleII, atari8bit, vic20, zx81, zxSpectrum, x1, pc98, amstradCPC, plus4, mac, c128, atariST

    // MARK: The third batch (ThirdBatch.swift)
    /// Consoles and handhelds added together, kept in a block of their own so additions elsewhere merge cleanly: the
    /// Channel F, Odyssey², Game & Watch, Vectrex, Super Cassette Vision, SuperGrafx, Supervision, Mega Duck, Amiga CD32,
    /// and Sega's NAOMI and Atomiswave arcade boards. The library shows them in release order (`tabOrder`).
    case channelF, odyssey2, gameAndWatch, vectrex, superCassetteVision, superGrafx, supervision, megaDuck, cd32, naomi, atomiswave
    /// Fantasy consoles and homebrew systems: machines made for new games (PICO-8 carts, TIC-80, WASM-4, LowRes NX,
    /// Arduboy, Uzebox, Vircon32, Lutro and CHIP-8). After the computers, with colours of their own.
    case pico8, tic80, wasm4, lowResNX, arduboy, uzebox, vircon32, lutro, chip8
    // MARK: The fourth batch (ThirdBatch.swift)
    /// The Philips CD-i, VTech CreatiVision, Nichibutsu My Vision, the Dreamcast's VMU, Mattel's HyperScan and Bandai's
    /// Playdia, placed in the tabs by release like the third batch; then MicroW8, GameTank and Uxn with the fantasy consoles.
    case cdi, creatiVision, myVision, vmu, hyperScan, playdia
    case microW8, gameTank, uxn

    // MARK: Game engines
    /// Kept in their own block after the computers: games that run on a re-creation of their own engine rather than on an
    /// emulated machine. ScummVM (point-and-click adventures), Doom (PrBoom), Quake (TyrQuake), Wolfenstein 3D (ECWolf),
    /// Cave Story (NXEngine) and RPG Maker 2000/2003 (EasyRPG Player). The player brings the game's data files.
    case scummvm, doom, quake, wolf3d, caveStory, rpgMaker

    // MARK: The extras batch (ExtrasBatch.swift)
    /// Home computers (FM Towns, BBC Micro, Commander X16, IBM PC/XT, P2000T, Elektronika BK, Enterprise), Epoch's
    /// Cassette Vision, the TI-83 and DICE's discrete-logic arcade games, placed in the tabs by release; then Doom 3,
    /// Quake II, the free games and game music with the engines.
    case fmTowns, bbcMicro, commanderX16, pcXT, p2000t, bk, enterprise
    case cassetteVision, ti83, dice
    case doom3, quake2, freeGames, gameMusic
    /// Old iPhone apps and games (iPhone OS 2 to 4, 2008-2011) from the player's own unencrypted .ipa files, on touchHLE
    /// (TouchHLE.swift), which runs them itself rather than as a libretro core.
    case iphoneOS

    // MARK: Sega 32X (Sega32X.swift)
    /// The Genesis's 32X add-on (1994), on BlastEm with the player's own 32X BIOS. The tabs show it after the Sega CD.
    case sega32x

    /// Game engines: the game is its own data files, played on a re-creation of its engine.
    var isEngine: Bool { [.scummvm, .doom, .quake, .wolf3d, .caveStory, .rpgMaker].contains(self) || GameSystem.extrasEngines.contains(self) }
    /// Home computers: a keyboard (on screen or attached), disks to change, and for some a mouse.
    var isComputer: Bool { [.msx, .c64, .amiga, .dos].contains(self) || GameSystem.secondComputers.contains(self) }
    static let secondComputers: Set<GameSystem> = Set<GameSystem>([.pet, .appleII, .atari8bit, .vic20, .zx81, .zxSpectrum, .x1, .pc98, .amstradCPC, .plus4,
                                                   .mac, .c128, .atariST]).union(extrasComputers)
    /// Computers whose games are played with a mouse as often as a joystick: a drag on the picture moves it.
    var usesMouse: Bool { self == .amiga || self == .dos || self == .atariST || self == .mac || self == .pc98 || self == .fmTowns }
    /// Systems with a keyboard, on screen or attached: the computers, and ScummVM, whose games ask for names and save
    /// titles and take keys of their own.
    var hasKeyboard: Bool { isComputer || self == .scummvm }

    var id: String { rawValue }

    var supportsAutoSave: Bool { supportsRewind }

    var controllerPortCount: Int {
        switch self {
        case .wiiu: 5 // One Wii U GamePad and up to four Pro Controllers.
        case .dreamcast, .gamecube, .wii, .n64: 4
        case .atari2600, .nes, .sg1000, .masterSystem, .snes, .pcEngine, .genesis, .segaCD, .sega32x, .jaguar, .saturn, .ps1, .ps2, .arcade, .neoGeo, .neoGeoCD: 2
        case .intellivision, .colecoVision, .atari5200, .atari7800, .pcfx: 2
        // Two joystick ports; DOS games read one pad through DOSBox Pure's mapper.
        case .msx, .c64, .amiga: 2
        case .atari8bit, .zxSpectrum, .x1, .amstradCPC, .plus4, .c128, .atariST: 2
        case .channelF, .odyssey2, .vectrex, .superCassetteVision, .superGrafx, .cd32, .naomi, .atomiswave, .uzebox, .pico8, .lutro: 2
        case .tic80, .wasm4, .vircon32: 4
        case .cdi, .creatiVision, .hyperScan, .microW8, .gameTank: 2
        case .cassetteVision, .dice, .commanderX16, .enterprise, .bbcMicro, .fmTowns: 2
        case .freeGames: 4
        default: 1
        }
    }

    var supportsTouchMultiplayer: Bool { controllerPortCount > 1 }

    var name: String {
        switch self {
        case .dreamcast: "Dreamcast"
        case .nes: "NES"
        case .sg1000: "SG-1000"
        case .masterSystem: "Master System"
        case .gameGear: "Game Gear"
        case .atari2600: "Atari 2600"
        case .lynx: "Lynx"
        case .jaguar: "Jaguar"
        case .virtualBoy: "Virtual Boy"
        case .ngp: "Neo Geo Pocket"
        case .wonderSwan: "WonderSwan"
        case .snes: "Super NES"
        case .pcEngine: "PC Engine"
        case .genesis: "Genesis"
        case .segaCD: "Sega CD"
        case .sega32x: "Sega 32X"
        case .gb: "Game Boy"
        case .gbc: "Game Boy Color"
        case .n64: "Nintendo 64"
        case .saturn: "Sega Saturn"
        case .ps1: "PlayStation"
        case .gba: "Game Boy Advance"
        case .ps2: "PlayStation 2"
        case .gamecube: "GameCube"
        case .nds: "Nintendo DS"
        case .psp: "PSP"
        case .wii: "Wii"
        case .n3ds: "Nintendo 3DS"
        case .vita: "PlayStation Vita"
        case .wiiu: "Wii U"
        case .nintendoSwitch: "Nintendo Switch"
        case .arcade: "Arcade"
        case .neoGeo: "Neo Geo"
        case .neoGeoCD: "Neo Geo CD"
        case .intellivision: "Intellivision"
        case .colecoVision: "ColecoVision"
        case .atari5200: "Atari 5200"
        case .atari7800: "Atari 7800"
        case .pcfx: "PC-FX"
        case .pokemonMini: "Pokémon Mini"
        case .msx: "MSX"
        case .c64: "Commodore 64"
        case .amiga: "Amiga"
        case .dos: "DOS"
        case .scummvm: "ScummVM"
        case .doom: "Doom"
        case .quake: "Quake"
        case .wolf3d: "Wolfenstein 3D"
        case .caveStory: "Cave Story"
        case .rpgMaker: "RPG Maker"
        case .pet: "Commodore PET"
        case .appleII: "Apple II"
        case .atari8bit: "Atari 8-bit"
        case .vic20: "VIC-20"
        case .zx81: "ZX81"
        case .zxSpectrum: "ZX Spectrum"
        case .x1: "Sharp X1"
        case .pc98: "PC-98"
        case .amstradCPC: "Amstrad CPC"
        case .plus4: "Commodore Plus/4"
        case .mac: "Macintosh"
        case .c128: "Commodore 128"
        case .atariST: "Atari ST"
        case .channelF, .odyssey2, .gameAndWatch, .vectrex, .superCassetteVision, .superGrafx, .supervision, .megaDuck, .cd32, .naomi, .atomiswave, .pico8, .tic80, .wasm4, .lowResNX, .arduboy, .uzebox, .vircon32, .lutro, .chip8, .cdi, .creatiVision, .myVision, .vmu, .hyperScan, .playdia, .microW8, .gameTank, .uxn: thirdBatchName
        case .fmTowns, .bbcMicro, .commanderX16, .pcXT, .p2000t, .bk, .enterprise, .cassetteVision, .ti83, .dice, .doom3, .quake2, .freeGames, .gameMusic, .iphoneOS: extrasName
        }
    }

    /// Short tag for chips, tiles and the overlay.
    var tag: String {
        switch self {
        case .dreamcast: "DC"
        case .nes: "NES"
        case .sg1000: "SG"
        case .masterSystem: "SMS"
        case .gameGear: "GG"
        case .atari2600: "2600"
        case .lynx: "LYNX"
        case .jaguar: "JAG"
        case .virtualBoy: "VB"
        case .ngp: "NGP"
        case .wonderSwan: "WS"
        case .snes: "SNES"
        case .pcEngine: "PCE"
        case .genesis: "GEN"
        case .segaCD: "SCD"
        case .sega32x: "32X"
        case .gb: "GB"
        case .gbc: "GBC"
        case .n64: "N64"
        case .saturn: "SAT"
        case .ps1: "PS1"
        case .gba: "GBA"
        case .ps2: "PS2"
        case .gamecube: "GC"
        case .nds: "DS"
        case .psp: "PSP"
        case .wii: "WII"
        case .n3ds: "3DS"
        case .vita: "VITA"
        case .wiiu: "WII U"
        case .nintendoSwitch: "SWITCH"
        case .arcade: "ARCADE"
        case .neoGeo: "NEO GEO"
        case .neoGeoCD: "NGCD"
        case .intellivision: "INTV"
        case .colecoVision: "CV"
        case .atari5200: "5200"
        case .atari7800: "7800"
        case .pcfx: "PC-FX"
        case .pokemonMini: "PM"
        case .msx: "MSX"
        case .c64: "C64"
        case .amiga: "AMIGA"
        case .dos: "DOS"
        case .scummvm: "SCUMM"
        case .doom: "DOOM"
        case .quake: "QUAKE"
        case .wolf3d: "WOLF3D"
        case .caveStory: "CAVE"
        case .rpgMaker: "RPGM"
        case .pet: "PET"
        case .appleII: "APPLE II"
        case .atari8bit: "A8"
        case .vic20: "VIC-20"
        case .zx81: "ZX81"
        case .zxSpectrum: "ZX"
        case .x1: "X1"
        case .pc98: "PC-98"
        case .amstradCPC: "CPC"
        case .plus4: "+4"
        case .mac: "MAC"
        case .c128: "C128"
        case .atariST: "ST"
        case .channelF, .odyssey2, .gameAndWatch, .vectrex, .superCassetteVision, .superGrafx, .supervision, .megaDuck, .cd32, .naomi, .atomiswave, .pico8, .tic80, .wasm4, .lowResNX, .arduboy, .uzebox, .vircon32, .lutro, .chip8, .cdi, .creatiVision, .myVision, .vmu, .hyperScan, .playdia, .microW8, .gameTank, .uxn: thirdBatchTag
        case .fmTowns, .bbcMicro, .commanderX16, .pcXT, .p2000t, .bk, .enterprise, .cassetteVision, .ti83, .dice, .doom3, .quake2, .freeGames, .gameMusic, .iphoneOS: extrasTag
        }
    }

    /// Two-stop gradient. Systems are spread across the brand's own arc of the hue wheel (teal through blue and
    /// violet to rose), so covers sit together and no system borrows its maker's colours.
    var colors: [Color] {
        // The game engines: one muted family of their own (the vivid hues all belong to consoles, computers and fantasy
        // consoles).
        if let hue = GameSystem.engineHues[self] ?? GameSystem.extrasEngineHues[self] {
            return [Color(hue: hue, saturation: 0.30, brightness: 0.92), Color(hue: min(hue + 0.05, 1), saturation: 0.50, brightness: 0.42)]
        }
        let familyHue: Double? = GameSystem.computerHues[self] ?? GameSystem.extrasComputerHues[self] ?? GameSystem.fantasyHues[self]
        let arcHue: Double = 0.47 + 0.48 * (GameSystem.hueIndex[self] ?? 0) / Double(GameSystem.firstConsoles.count - 1)
        let hue = familyHue ?? arcHue
        return [
            Color(hue: hue, saturation: 0.62, brightness: 1.0),
            Color(hue: min(hue + 0.07, 1), saturation: 0.86, brightness: 0.50),
        ]
    }

    /// The consoles the hue arc was first laid out for, in their order. Consoles added later (the Saturn, then the
    /// 8-bit, CD and handheld systems) take hues spread evenly between the two first consoles around them in tab
    /// order, so none of these ever changes colour.
    private static let firstConsoles: [GameSystem] = [
        .nes, .snes, .genesis, .gb, .gbc, .n64, .ps1, .gba, .ps2, .gamecube, .nds, .psp, .wii, .n3ds, .vita, .wiiu, .dreamcast, .nintendoSwitch,
    ]

    /// Each console's place on the arc: whole numbers for the first consoles, fractions for the ones between them
    /// (the Saturn, alone between the N64 and the PlayStation, sits at 5.5, where it was before this was general).
    private static let hueIndex: [GameSystem: Double] = {
        var result: [GameSystem: Double] = [:]
        var waiting: [GameSystem] = []
        var previous = -1.0
        func spread(upTo next: Double) {
            for (offset, system) in waiting.enumerated() {
                result[system] = previous + (next - previous) * Double(offset + 1) / Double(waiting.count + 1)
            }
            waiting = []
        }
        for system in GameSystem.allCases {
            // Placed by hand below, so adding it moved no other console's colour.
            if system == .jaguar || system == .sega32x || GameSystem.secondBatch.contains(system) || GameSystem.thirdBatch.contains(system) || GameSystem.extrasBatch.contains(system) { continue }
            // The computers have their own warm hues (below), off the consoles' arc, and so do the fantasy consoles.
            if system.isComputer || system.isFantasy { continue }
            // So do the game engines (below).
            if system.isEngine { continue }
            guard let index = GameSystem.firstConsoles.firstIndex(of: system) else { waiting.append(system); continue }
            spread(upTo: Double(index))
            result[system] = Double(index)
            previous = Double(index)
        }
        // Systems after the last first console (Arcade, then the Neo Geo) step on by half a place each, so adding one
        // there never moves the ones before it.
        for (offset, system) in waiting.enumerated() { result[system] = previous + 0.5 * Double(offset + 1) }
        // The Jaguar sits in its tab place, between the Lynx and the Game Gear (between the Game Boy and Game Boy Color).
        if let lynx = result[.lynx], let gameGear = result[.gameGear] { result[.jaguar] = (lynx + gameGear) / 2 }
        // The 32X sits in its tab place too, between the Sega CD and the Game Boy.
        if let segaCD = result[.segaCD], let gb = result[.gb] { result[.sega32x] = (segaCD + gb) / 2 }
        // The second batch, each between the two consoles it sits between in the tabs, so no other colour moves.
        for (system, after, before, place) in GameSystem.secondBatchPlaces {
            if let low = result[after], let high = result[before] { result[system] = low + (high - low) * place }
        }
        GameSystem.placeThirdBatchHues(&result)
        GameSystem.placeExtrasHues(&result)
        return result
    }()

    /// The home computers sit together off the consoles' teal-to-rose arc, from orange to amber, so they read as one
    /// family and adding them moved no console's colour.
    private static let computerHues: [GameSystem: Double] = [.msx: 0.075, .c64: 0.11, .amiga: 0.145, .dos: 0.18,
        // The second set, from red through the free stretch beyond amber, between and after the first four.
        .pet: 0.0, .appleII: 0.02, .atari8bit: 0.04, .vic20: 0.058, .zx81: 0.093, .zxSpectrum: 0.128, .x1: 0.163, .pc98: 0.198,
        .amstradCPC: 0.215, .plus4: 0.232, .mac: 0.249, .c128: 0.266, .atariST: 0.283]

    /// The game engines: muted (low-saturation) tiles spread round the wheel, so they read as one family apart from the
    /// vivid consoles, computers and fantasy consoles.
    private static let engineHues: [GameSystem: Double] = [.scummvm: 0.08, .doom: 0.0, .quake: 0.14, .wolf3d: 0.6, .caveStory: 0.5, .rpgMaker: 0.75]

    /// Width over height of this system's retail box, so a row of its box scans needs almost no cropping.
    var boxAspect: CGFloat {
        switch self {
        case .snes, .n64: 1.4
        case .gb, .gbc, .gba, .ps1, .dreamcast, .segaCD, .pcEngine: 1.0
        case .nds, .n3ds: 1.1
        case .lynx, .ngp, .wonderSwan: 0.78
        case .psp, .nintendoSwitch: 0.58
        case .atari2600, .nes, .sg1000, .masterSystem, .gameGear, .virtualBoy, .jaguar, .genesis, .sega32x, .saturn, .ps2, .gamecube, .wii, .vita, .wiiu: 0.71
        // Arcade art is the game's flyer, upright like a box.
        case .arcade: 0.71
        // AES cartridge boxes are upright; Neo Geo CD games came in CD cases.
        case .neoGeo: 0.71
        case .neoGeoCD: 1.0
        case .intellivision, .colecoVision, .atari5200, .atari7800: 0.71
        // PC-FX games came in CD cases; Pokémon Mini cartridges in small upright boxes.
        case .pcfx: 1.0
        case .pokemonMini: 0.78
        // Computer games came in upright boxes (or big-box PC boxes, about as tall).
        case .msx, .c64, .amiga, .dos: 0.71
        case .pet, .appleII, .atari8bit, .vic20, .zx81, .zxSpectrum, .x1, .pc98, .amstradCPC, .plus4, .mac, .c128, .atariST: 0.71
        case .channelF, .odyssey2, .gameAndWatch, .vectrex, .superCassetteVision, .superGrafx, .supervision, .megaDuck, .cd32, .naomi, .atomiswave, .pico8, .tic80, .wasm4, .lowResNX, .arduboy, .uzebox, .vircon32, .lutro, .chip8, .cdi, .creatiVision, .myVision, .vmu, .hyperScan, .playdia, .microW8, .gameTank, .uxn: thirdBatchBoxAspect
        case .fmTowns, .bbcMicro, .commanderX16, .pcXT, .p2000t, .bk, .enterprise, .cassetteVision, .ti83, .dice, .doom3, .quake2, .freeGames, .gameMusic, .iphoneOS: extrasBoxAspect
        // Big-box PC games, upright.
        case .scummvm, .doom, .quake, .wolf3d, .caveStory, .rpgMaker: 0.71
        }
    }

    /// Mini vMac (the Macintosh) can't save states. Nor can ScummVM, TyrQuake, NXEngine or EasyRPG Player: their games
    /// save in their own menus.
    var supportsSaveStates: Bool { self != .wiiu && self != .vita && self != .nintendoSwitch && self != .mac && !GameSystem.withoutStates.contains(self)
        && !GameSystem.extrasWithoutStates.contains(self) && ![.scummvm, .quake, .caveStory, .rpgMaker].contains(self) }

    /// Continuous capture is enabled only on lightweight cores. New cores start with it off.
    var supportsRewind: Bool {
        switch self {
        case .nes, .snes, .genesis, .gb, .gbc, .gba, .ps1, .nds: true
        // Gearsystem's states are a few tens of kilobytes (8 KB of RAM, 16 KB of video memory, the cartridge's RAM).
        case .sg1000, .masterSystem, .gameGear: true
        // Beetle PCE Fast's states are about 100 KB for a HuCard and about 400 KB with a CD (its 64 KB of RAM plus the
        // CD's 256 KB and the ADPCM's 64 KB), still well under the PlayStation's, which rewinds.
        case .pcEngine: true
        // Stella, Handy, Beetle NeoPop and Beetle WonderSwan keep states of a few to a few hundred kilobytes.
        case .atari2600, .lynx, .ngp, .wonderSwan: true
        // Beetle VB's state is about 200 KB (64 KB of RAM, 128 KB of video memory).
        case .virtualBoy: true
        // Geolith's cartridge states are a few hundred KB (64 KB of RAM, video and palette memory, backup and cartridge
        // RAM). Not here the Neo Geo CD: its states also carry the CD's 7 MB of program, sprite and sound RAM, so it rewinds
        // with the large-state checks instead (`rewindAvailable`).
        case .neoGeo: true
        // ProSystem, a5200, Gearcoleco, FreeIntv and PokeMini keep states of a few to a few hundred kilobytes. Not the
        // PC-FX: Beetle PC-FX's states carry its 2 MB of RAM and the video chips' memory (Kestrel Labs can rewind it).
        case .atari7800, .atari5200, .colecoVision, .intellivision, .pokemonMini: true
        // blueMSX's states are a few hundred KB (up to 512 KB of mapped RAM on an MSX2+, video memory and the chips);
        // VICE x64sc's are about 100 KB for a C64 with its 1541.
        case .msx, .c64: true
        // The 8-bit machines of the second set: Fuse, Caprice32, Atari800, 81 and VICE keep states of tens to a few hundred
        // KB. Not the ST, PC-98, X1 or Apple II (megabytes of RAM, or states the boot tests haven't checked).
        case .pet, .vic20, .zx81, .zxSpectrum, .amstradCPC, .atari8bit, .plus4, .c128: true
        // The third batch's 8-bit consoles and handhelds: states of a few to a few tens of kilobytes. Beetle SuperGrafx's
        // are about the PC Engine's (32 KB of RAM instead of 8).
        case .channelF, .odyssey2, .vectrex, .supervision, .megaDuck, .superGrafx, .chip8: true
        case .creatiVision, .myVision, .gameTank: true
        // Not the Sega CD: it runs on the Genesis core, whose states then also carry the Mega CD's 768 KB of RAM and its
        // second 68000, so continuous capture would cost far more there than on the cartridge consoles.
        default: false
        }
    }

    var gradient: LinearGradient {
        LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

// MARK: The second batch of consoles

extension GameSystem {
    static let secondBatch: Set<GameSystem> = [.intellivision, .colecoVision, .atari5200, .atari7800, .pcfx, .pokemonMini]

    /// Where each console of the second batch sits on the colour arc: a fraction of the way from the console before it in
    /// the tabs to the one after it.
    fileprivate static let secondBatchPlaces: [(GameSystem, after: GameSystem, before: GameSystem, place: Double)] = [
        (.intellivision, .atari2600, .nes, 0.25), (.colecoVision, .atari2600, .nes, 0.5), (.atari5200, .atari2600, .nes, 0.75),
        (.atari7800, .masterSystem, .snes, 0.5), (.pcfx, .saturn, .ps1, 0.5), (.pokemonMini, .gba, .ps2, 0.5),
    ]

    /// The console each one of the second batch follows in the tabs, by release: the Intellivision (1979), ColecoVision
    /// and Atari 5200 (1982) after the Atari 2600, the Atari 7800 (1986) after the Master System, the PC-FX (1994) after
    /// the Saturn and the Pokémon Mini (2001) after the Game Boy Advance.
    private static let secondBatchFollows: [(GameSystem, follows: GameSystem)] = [
        (.intellivision, .atari2600), (.colecoVision, .intellivision), (.atari5200, .colecoVision),
        (.atari7800, .masterSystem), (.pcfx, .saturn), (.pokemonMini, .gba),
    ]

    /// Every system in tab order: `allCases` with each later addition moved to its place in release order.
    static let tabOrder: [GameSystem] = {
        var order = allCases.filter { !secondBatch.contains($0) && !thirdBatch.contains($0) && !extrasPlaced.contains($0) }
        for (system, follows) in secondBatchFollows {
            let index = order.firstIndex(of: follows).map { $0 + 1 } ?? order.count
            order.insert(system, at: index)
        }
        placeThirdBatch(in: &order)
        placeExtras(in: &order)
        // The 32X, last in `allCases`, goes after the Sega CD.
        order.removeAll { $0 == .sega32x }
        order.insert(.sega32x, at: order.firstIndex(of: .segaCD).map { $0 + 1 } ?? order.count)
        return order
    }()
}
