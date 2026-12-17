import Foundation

// The parts of the libretro ABI Texel uses, declared in Swift so no bridging header is needed.

struct RetroSystemAVInfo {
    var baseWidth: UInt32 = 0
    var baseHeight: UInt32 = 0
    var maxWidth: UInt32 = 0
    var maxHeight: UInt32 = 0
    var aspectRatio: Float = 0
    var fps: Double = 0
    var sampleRate: Double = 0
}

struct RetroGameInfo {
    var path: UnsafePointer<CChar>?
    var data: UnsafeRawPointer?
    var size: Int
    var meta: UnsafePointer<CChar>?
}

struct RetroVariable {
    var key: UnsafePointer<CChar>?
    var value: UnsafePointer<CChar>?
}

typealias RetroEnvironment = @convention(c) (UInt32, UnsafeMutableRawPointer?) -> Bool
typealias RetroVideoRefresh = @convention(c) (UnsafeRawPointer?, UInt32, UInt32, Int) -> Void
typealias RetroAudioSample = @convention(c) (Int16, Int16) -> Void
typealias RetroAudioSampleBatch = @convention(c) (UnsafePointer<Int16>?, Int) -> Int
typealias RetroInputPoll = @convention(c) () -> Void
typealias RetroInputState = @convention(c) (UInt32, UInt32, UInt32, UInt32) -> Int16

enum RetroEnv {
    static let getCanDupe: UInt32 = 3
    static let getSystemDirectory: UInt32 = 9
    static let setPixelFormat: UInt32 = 10
    static let getVariable: UInt32 = 15
    static let getVariableUpdate: UInt32 = 17
    static let getSaveDirectory: UInt32 = 31
    static let setSystemAVInfo: UInt32 = 32
    static let setGeometry: UInt32 = 37
}

enum RetroPixelFormat: Int32 {
    case xrgb1555 = 0, xrgb8888 = 1, rgb565 = 2
}

/// Joypad button ids, in libretro's order. A mask bit is `1 << id`.
enum RetroPad: UInt32 {
    case b = 0, y, select, start, up, down, left, right, a, x, l, r, l2, r2, l3, r3

    var bit: UInt32 { 1 << rawValue }
}

enum LibretroError: LocalizedError {
    case missingCore(String)
    case missingSymbol(String)
    case loadFailed
    case guest(String)
    case hardwareContext(String)

    var errorDescription: String? {
        switch self {
        // Release builds leave out Play!, the PS2 core for players without a BIOS; ARMSX2 needs one.
        case .missingCore(let name) where name == LibretroCore.Kind.play.rawValue:
            String(localized: "PlayStation 2 games need a BIOS from your own PS2. Add it in Settings › System files.")
        case .missingCore(let name): String(format: "The %@ core isn't installed in this build.".localized, name)
        case .missingSymbol(let name): String(format: "The core is missing %@.".localized, name)
        case .loadFailed: "The core couldn't open this game.".localized
        case .guest(let message): message
        case .hardwareContext(let reason): String(format: "The graphics context couldn't be created. %@".localized, reason.localized)
        }
    }
}

/// One libretro core, loaded from its own embedded framework with dlopen.
/// Each core lives in a separate image, so several can ship side by side even though they export the same retro_* names.
final class LibretroCore {
    /// The cores this build ships. The raw value is the framework and binary name.
    enum Kind: String, CaseIterable {
        case mesen = "mesen_libretro"
        case mesens = "mesens_libretro"
        case clownmdemu = "clownmdemu_libretro"
        case pcsx = "pcsx_rearmed_libretro"
        case melonds = "melonds_libretro"
        /// Nintendo DS with Wi-Fi: melonDS DS, used only while Nintendo Wi-Fi is on for a DS game (NintendoWFC).
        case melondsDS = "melondsds_libretro"
        case mupen = "mupen64plus_next_libretro"
        case flycast = "flycast_libretro"
        case mgba = "mgba_libretro"
        case vita = "texel_vita_libretro"
        case armsx2 = "armsx2_libretro"
        case ppsspp = "ppsspp_libretro"
        case play = "play_libretro"
        /// GameCube and Wii.
        case dolphin = "dolphin_libretro"
        /// Nintendo 3DS.
        case azahar = "azahar_libretro"
        /// Sega Saturn: Beetle Saturn (Mednafen), which needs the player's own BIOS, and Yabause, which has a built-in one.
        case beetleSaturn = "mednafen_saturn_libretro"
        case yabause = "yabause_libretro"
        /// PC Engine / TurboGrafx-16 and its CD-ROM², which needs the player's System Card.
        case pceFast = "mednafen_pce_fast_libretro"
        /// Neo Geo Pocket and Color: Beetle NeoPop.
        case ngp = "mednafen_ngp_libretro"
        /// WonderSwan and Color: Beetle WonderSwan.
        case wswan = "mednafen_wswan_libretro"
        /// Atari Lynx: Handy.
        case handy = "handy_libretro"
        /// Atari 2600: Stella.
        case stella = "stella_libretro"
        /// Atari Jaguar cartridges: Virtual Jaguar, with its own HLE BIOS (no BIOS file needed).
        case virtualJaguar = "virtualjaguar_libretro"
        /// Virtual Boy: Beetle VB.
        case vb = "mednafen_vb_libretro"
        /// SG-1000, Master System and Game Gear.
        case gearsystem = "gearsystem_libretro"
        /// Arcade boards: MAME (libretro port), built with a chosen set of drivers (Tools/build_core_arcade.sh).
        case mame = "mame_libretro"
        /// Neo Geo AES/MVS cartridges (.neo) and the Neo Geo CD: Geolith, with the player's own BIOS zips.
        case geolith = "geolith_libretro"
        // The second batch of consoles.
        /// Atari 7800: ProSystem.
        case prosystem = "prosystem_libretro"
        /// Atari 5200: a5200 (the player's 5200.rom, else the built-in Altirra OS).
        case a5200 = "a5200_libretro"
        /// ColecoVision: Gearcoleco, with the player's own BIOS.
        case gearcoleco = "gearcoleco_libretro"
        /// Intellivision: FreeIntv, with the player's own Executive and GROM.
        case freeintv = "freeintv_libretro"
        /// PC-FX: Beetle PC-FX, with the player's own BIOS.
        case pcfx = "mednafen_pcfx_libretro"
        /// Pokémon Mini: PokeMini, with its own free BIOS (or the player's).
        case pokemini = "pokemini_libretro"

        // MARK: Home computers
        /// MSX, MSX2 and MSX2+: blueMSX, booting cartridges on the free C-BIOS when there is no BIOS of the player's own.
        case blueMSX = "bluemsx_libretro"
        /// Commodore 64: VICE's cycle-exact x64sc.
        case vice = "vice_x64sc_libretro"
        /// Amiga: PUAE, booting on its built-in AROS when there is no Kickstart of the player's own.
        case puae = "puae_libretro"
        /// DOS: DOSBox Pure.
        case dosboxPure = "dosbox_pure_libretro"
        // The second set of home computers (cores/computers-2).
        /// ZX Spectrum: Fuse, with Amstrad's ROMs built in (Amstrad allows them to be shared).
        case fuse = "fuse_libretro"
        /// Amstrad CPC: Caprice32, its ROMs built in.
        case cap32 = "cap32_libretro"
        /// Atari 400/800, XL and XE: Atari800, on Altirra's free OS and BASIC when there are no ROMs of the player's own.
        case atari800 = "atari800_libretro"
        /// Atari ST and STE: Hatari, booting EmuTOS (bundled) or the player's own TOS.
        case hatari = "hatari_libretro"
        /// VIC-20, Commodore 128, Plus/4 and PET: VICE's other machines, like x64sc built without Commodore's ROMs.
        case viceVIC20 = "vice_xvic_libretro"
        case viceC128 = "vice_x128_libretro"
        case vicePlus4 = "vice_xplus4_libretro"
        case vicePET = "vice_xpet_libretro"
        /// ZX81: 81 (EightyOne), its ROM built in.
        case zx81 = "81_libretro"
        /// Macintosh: Mini vMac (a Mac II), on the player's own ROM.
        case minivmac = "minivmac_libretro"
        /// Sharp X1: X Millennium, on the player's own IPL ROM.
        case xmil = "x1_libretro"
        /// NEC PC-9801: Neko Project II Kai, on the player's own BIOS.
        case np2kai = "np2kai_libretro"
        /// Apple II, II+ and IIe: AppleWin, on the player's own ROMs.
        case applewin = "applewin_libretro"

        // MARK: The third batch (ThirdBatch.swift; Tools/build_core_consoles3.sh on cores/consoles-3)
        /// Fairchild Channel F: FreeChaF, with the player's own BIOS.
        case freechaf = "freechaf_libretro"
        /// Magnavox Odyssey² and Philips Videopac: O2EM, with the player's own BIOS.
        case o2em = "o2em_libretro"
        /// Game & Watch: gw-libretro, which plays the .mgw packages made from MAME's artwork and simulations.
        case gw = "gw_libretro"
        /// Vectrex: vecx.
        case vecx = "vecx_libretro"
        /// Epoch Super Cassette Vision: EmuSCV, with the player's own BIOS.
        case emuscv = "emuscv_libretro"
        /// PC Engine SuperGrafx: Beetle SuperGrafx (only SuperGrafx games: PC Engine games stay on Beetle PCE Fast).
        case supergrafx = "mednafen_supergrafx_libretro"
        /// Watara Supervision: Potator.
        case potator = "potator_libretro"
        /// Mega Duck / Cougar Boy: SameDuck.
        case sameduck = "sameduck_libretro"
        /// Game Boy and Game Boy Color, the second engine a game can choose (with Super Game Boy borders): SameBoy.
        case sameboy = "sameboy_libretro"
        /// PICO-8 carts: fake-08.
        case fake08 = "fake08_libretro"
        /// TIC-80.
        case tic80 = "tic80_libretro"
        /// WASM-4.
        case wasm4 = "wasm4_libretro"
        /// LowRes NX.
        case lowresnx = "lowresnx_libretro"
        /// Arduboy: Arduous.
        case arduous = "arduous_libretro"
        /// Uzebox: Uzem.
        case uzem = "uzem_libretro"
        /// Vircon32.
        case vircon32 = "vircon32_libretro"
        /// Lutro (LÖVE-style Lua games).
        case lutro = "lutro_libretro"
        /// CHIP-8, SUPER-CHIP and XO-CHIP: JAXE.
        case jaxe = "jaxe_libretro"

        // MARK: The fourth batch (Tools/build_core_consoles4.sh on cores/consoles-4)
        /// Philips CD-i: zcdi, with the player's own CD-i BIOS.
        case zcdi = "zcdi_libretro"
        /// VTech CreatiVision (with the player's own BIOS) and Nichibutsu My Vision: JollyCV.
        case jollycv = "jollycv_libretro"
        /// The Dreamcast's Visual Memory Unit: VeMUlator.
        case vemulator = "vemulator_libretro"
        /// Mattel HyperScan: HyperScanEmu.
        case hyperscanemu = "hyperscanemu_libretro"
        /// Bandai Playdia: PlaydiaEmu.
        case playdiaemu = "playdiaemu_libretro"
        /// MicroW8.
        case uw8 = "uw8_libretro"
        /// GameTank.
        case gametank = "gametank_libretro"
        /// Uxn / Varvara.
        case uxn = "uxn_libretro"
        // MARK: The extras batch (ExtrasBatch.swift)
        /// FM Towns.
        case geartowns = "geartowns_libretro"
        /// BBC Micro (built without Acorn's ROMs).
        case b2 = "b2_libretro"
        /// Commander X16.
        case x16emu = "x16emu_libretro"
        /// IBM PC/XT (built without its FreeDOS disk).
        case virtualxt = "virtualxt_libretro"
        /// Philips P2000T (built without its ROMs).
        case m2000 = "m2000_libretro"
        /// Elektronika BK-0010 and BK-0011M.
        case bk = "bk_libretro"
        /// Enterprise 64 and 128 (built without its ROMs).
        case ep128emu = "ep128emu_core_libretro"
        /// Epoch Cassette Vision.
        case pd777 = "pd777_libretro"
        /// TI-83.
        case numero = "numero_libretro"
        /// DICE: discrete-logic arcade games.
        case dice = "dice_libretro"
        /// Doom 3 and Resurrection of Evil.
        case boom3 = "boom3_libretro"
        /// Quake II and its mission packs, one build each.
        case vitaquake2 = "vitaquake2_libretro"
        case vitaquake2Rogue = "vitaquake2_rogue_libretro"
        case vitaquake2Xatrix = "vitaquake2_xatrix_libretro"
        case vitaquake2Zaero = "vitaquake2_zaero_libretro"
        /// The free games: Mr. Boom, Jump 'n Bump, Craft and 2048.
        case mrboom = "mrboom_libretro"
        case jumpnbump = "jumpnbump_libretro"
        case craft = "craft_libretro"
        case game2048 = "2048_libretro"
        /// Game Music Emu.
        case gme = "gme_libretro"

        /// The computer cores: a keyboard device, disk control and, for some, a mouse.
        var isComputer: Bool { self == .blueMSX || self == .vice || self == .puae || self == .dosboxPure || isSecondComputer }
        var isSecondComputer: Bool {
            [.fuse, .cap32, .atari800, .hatari, .viceVIC20, .viceC128, .vicePlus4, .vicePET, .zx81, .minivmac, .xmil, .np2kai, .applewin].contains(self)
                || Self.extrasComputers.contains(self)
        }
        /// VICE, any machine: the same options, ROM folder and disk handling.
        var isVICE: Bool { [.vice, .viceVIC20, .viceC128, .vicePlus4, .vicePET].contains(self) }

        // MARK: Game engines
        /// Point-and-click adventures and more: ScummVM (built without its cloud, network and OpenGL parts).
        case scummvm = "scummvm_libretro"
        /// Doom, Doom II, Final Doom, Heretic, Hexen and Freedoom: PrBoom.
        case prboom = "prboom_libretro"
        /// Quake and its mission packs: TyrQuake.
        case tyrquake = "tyrquake_libretro"
        /// Wolfenstein 3D and Spear of Destiny: ECWolf (libretro's port, without the non-commercial MAME sound chip).
        case ecwolf = "ecwolf_libretro"
        /// Cave Story: NXEngine.
        case nxengine = "nxengine_libretro"
        /// RPG Maker 2000 and 2003 games: EasyRPG Player.
        case easyrpg = "easyrpg_libretro"

        // MARK: Alternative cores (Tools/build_core_alternates.sh), chosen in Settings › Emulator cores (CoreChoice)
        /// NES and Famicom Disk System: FCEUmm and Nestopia UE (Mesen is the automatic pick).
        case fceumm = "fceumm_libretro"
        case nestopia = "nestopia_libretro"
        /// Super NES: bsnes (Mesen-S is the automatic pick).
        case bsnes = "bsnes_libretro"
        /// Game Boy Advance: gpSP, built without its recompiler (mGBA is the automatic pick).
        case gpsp = "gpsp_libretro"
        /// Game Boy and Game Boy Color: Gambatte (mGBA is the automatic pick, SameBoy the other choice).
        case gambatte = "gambatte_libretro"
        /// PlayStation: SwanStation (cached interpreter, software renderer) and Beetle PSX HW (interpreter, OpenGL ES
        /// renderer, needs the player's BIOS). PCSX ReARMed is the automatic pick.
        case swanstation = "swanstation_libretro"
        case beetlePSX = "mednafen_psx_hw_libretro"
        /// Nintendo DS: DeSmuME, interpreter only (melonDS is the automatic pick).
        case desmume = "desmume_libretro"
        /// PC Engine and its CD-ROM²: Geargrafx (Beetle PCE Fast is the automatic pick).
        case geargrafx = "geargrafx_libretro"
        /// Atari Lynx: Beetle Lynx, with the player's own lynxboot.img (Handy is the automatic pick).
        case beetleLynx = "mednafen_lynx_libretro"
        /// BlastEm: the 32X's only core (with the player's own 32X BIOS), and a choice for the Genesis, Sega CD (with the
        /// player's own Sega CD BIOS), Master System, Game Gear and SG-1000.
        case blastem = "blastem_libretro"
        /// PokeDaisy: mGBA 0.10.5 with the PokeDaisy companion (party, Pokédex, map, battle hints, a widescreen overworld)
        /// drawn into the picture. A choice for Game Boy, Color and Advance Pokémon games only (mGBA is the automatic pick).
        /// Based on PokeDaisy by Lidor Itzhari - https://pokedaisy.com
        case pokedaisy = "pokedaisy_gbc_libretro"

        /// The game-engine cores: each opens its game's own data files from the game's folder.
        var isEngine: Bool { [.scummvm, .prboom, .tyrquake, .ecwolf, .nxengine, .easyrpg].contains(self) || Self.extrasEngines.contains(self) }

        /// PlayStation 2 has two cores. ARMSX2 is the more compatible one but needs a BIOS file from the
        /// player's own console in System/pcsx2/bios; Play! needs none, so it runs when there is no BIOS.
        static var playStation2: Kind {
            let fm = FileManager.default
            let bios = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("System/pcsx2/bios", isDirectory: true)
            let files = (try? fm.contentsOfDirectory(at: bios, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
            return files.isEmpty ? .play : .armsx2
        }

        /// The BIOS files Beetle Saturn opens from the system folder: sega_101.bin for Japanese games and mpr-17933.bin
        /// for American and European ones (mednafen/ss/ss.c).
        static let saturnBIOSNames = ["sega_101.bin", "mpr-17933.bin"]

        /// The PS2 engine for a game file: Play! opens cue sheets and ISZ images, which ARMSX2 doesn't, so those always
        /// go to Play!. Everything else follows `playStation2`.
        static func ps2Engine(for file: URL?) -> Kind {
            if let ext = file?.pathExtension.lowercased(), ["cue", "isz"].contains(ext) { return .play }
            return playStation2
        }

        /// Sega Saturn has two cores. Beetle Saturn is the more accurate one but needs a BIOS file from the player's own
        /// console in System; Yabause runs with its built-in stand-in BIOS when there is none. Beetle doesn't open .iso
        /// images, so those always go to Yabause.
        static func saturn(for file: URL?) -> Kind {
            let fm = FileManager.default
            let system = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("System", isDirectory: true)
            let hasBIOS = saturnBIOSNames.contains { fm.fileExists(atPath: system.appendingPathComponent($0).path) }
            guard hasBIOS else { return .yabause }
            if let file {
                let discs = file.pathExtension.lowercased() == "m3u" ? ((try? DiscFiles.companions(of: file)) ?? []) : [file]
                if discs.contains(where: { ["iso", "mds"].contains($0.pathExtension.lowercased()) }) { return .yabause }
            }
            return .beetleSaturn
        }

        /// `file` is the game about to start, for consoles whose core depends on the image format (the Saturn's).
        static func forSystem(_ system: GameSystem, file: URL? = nil) -> Kind? {
            switch system {
            case .nes: .mesen
            case .snes: .mesens
            case .genesis: .clownmdemu
            case .ps1: .pcsx
            case .nds: .melonds
            // Dreamcast: held back in Texel 1.0, included in Kestrel Lab (see project.yml).
            case .dreamcast: .flycast
            case .n64: .mupen
            case .gba, .gb, .gbc: .mgba
            case .ps2: ps2Engine(for: file)
            case .saturn: saturn(for: file)
            // clownmdemu runs Mega CD games with its own stand-in BIOS.
            case .segaCD: .clownmdemu
            case .sega32x: .blastem
            case .pcEngine: .pceFast
            case .ngp: .ngp
            case .wonderSwan: .wswan
            case .lynx: .handy
            case .atari2600: .stella
            case .jaguar: .virtualJaguar
            case .virtualBoy: .vb
            case .sg1000, .masterSystem, .gameGear: .gearsystem
            case .psp: .ppsspp
            case .vita: .vita
            case .gamecube, .wii: .dolphin
            case .n3ds: .azahar
            case .arcade: .mame
            case .neoGeo, .neoGeoCD: .geolith
            case .atari7800: .prosystem
            case .atari5200: .a5200
            case .colecoVision: .gearcoleco
            case .intellivision: .freeintv
            case .pcfx: .pcfx
            case .pokemonMini: .pokemini
            case .msx: .blueMSX
            case .c64: .vice
            case .amiga: .puae
            case .dos: .dosboxPure
            case .scummvm: .scummvm
            case .doom: .prboom
            case .quake: .tyrquake
            case .wolf3d: .ecwolf
            case .caveStory: .nxengine
            case .rpgMaker: .easyrpg
            case .zxSpectrum: .fuse
            case .amstradCPC: .cap32
            case .atari8bit: .atari800
            case .atariST: .hatari
            case .vic20: .viceVIC20
            case .c128: .viceC128
            case .plus4: .vicePlus4
            case .pet: .vicePET
            case .zx81: .zx81
            case .mac: .minivmac
            case .x1: .xmil
            case .pc98: .np2kai
            case .appleII: .applewin
            // The third batch and the fantasy consoles (ThirdBatch.swift).
            default: thirdBatch(system) ?? extras(system, file: file)
            }
        }
    }

    let kind: Kind
    private let handle: UnsafeMutableRawPointer

    let setEnvironment: @convention(c) (RetroEnvironment) -> Void
    let setVideoRefresh: @convention(c) (RetroVideoRefresh) -> Void
    let setAudioSample: @convention(c) (RetroAudioSample) -> Void
    let setAudioSampleBatch: @convention(c) (RetroAudioSampleBatch) -> Void
    let setInputPoll: @convention(c) (RetroInputPoll) -> Void
    let setInputState: @convention(c) (RetroInputState) -> Void
    let initialize: @convention(c) () -> Void
    let deinitialize: @convention(c) () -> Void
    /// Takes a pointer to a `RetroGameInfo`.
    let loadGame: @convention(c) (UnsafeRawPointer?) -> Bool
    let unloadGame: @convention(c) () -> Void
    let pspSetDirectCheats: (@convention(c) (UnsafePointer<UInt32>?, Int) -> Bool)?
    let dolphinSetDirectCheats: (@convention(c) (UnsafePointer<UInt32>?, Int) -> Bool)?
    let threeDSGetScreenRects: (@convention(c) (UnsafeMutablePointer<Float>?, UInt32) -> UInt32)?
    let threeDSGetTitleID: (@convention(c) () -> UInt64)?
    let dolphinGetDiscID: (@convention(c) (UnsafeMutablePointer<CChar>, UnsafeMutablePointer<UInt16>) -> Bool)?
    let cheatReset: @convention(c) () -> Void
    let cheatSet: @convention(c) (UInt32, Bool, UnsafePointer<CChar>) -> Void
    let run: @convention(c) () -> Void
    let reset: @convention(c) () -> Void
    /// Takes a pointer to a `RetroSystemAVInfo`.
    let getSystemAVInfo: @convention(c) (UnsafeMutableRawPointer?) -> Void
    let serializeSize: @convention(c) () -> Int
    let serialize: @convention(c) (UnsafeMutableRawPointer?, Int) -> Bool
    let unserialize: @convention(c) (UnsafeRawPointer?, Int) -> Bool
    let getMemoryData: @convention(c) (UInt32) -> UnsafeMutableRawPointer?
    let getMemorySize: @convention(c) (UInt32) -> Int
    // Play! only (Tools/play-interp/play.patch). Nil for every other core.
    /// Emulated vertical blanks since the core started. The core emulates on its own thread, so this is its speed.
    let setDreamcastRAMCheats: (@convention(c) (UnsafePointer<UInt32>?, UInt32) -> Void)?
    let vblankCount: (@convention(c) () -> UInt32)?
    let setPS2MetalLayer: (@convention(c) (UnsafeMutableRawPointer?) -> Void)?
    let pausePS2Metal: (@convention(c) (Bool) -> Void)?
    let capturePS2Metal: (@convention(c) (UnsafeMutableRawPointer?, Int, UnsafeMutablePointer<UInt32>?, UnsafeMutablePointer<UInt32>?) -> Bool)?
    /// Port, then a device id from the core's own list. Only some cores need it called.
    let setControllerPortDevice: (@convention(c) (UInt32, UInt32) -> Void)?
    /// Why the game could not be booted, or nil.
    let bootError: (@convention(c) () -> UnsafePointer<CChar>?)?
    /// Azahar's reason for its last load failure (core patch azahar-0014); nil for other cores and older builds.
    let azaharLoadError: ThreeDSLoadProblem.CoreFunction?
    let setVitaSystemRoot: (@convention(c) (UnsafePointer<CChar>?) -> Void)?
    let setVitaSKUFlag: (@convention(c) (UInt32) -> Void)?
    /// The real length of the state the last `serialize` wrote.
    let stateSize: (@convention(c) () -> UInt64)?
    /// MAME only (Tools/patches/mame-nvram-flush.patch): writes the running game's NVRAM files that changed.
    let flushNVRAM: (@convention(c) () -> Bool)?

    /// `library`: another build of the same core to load (an online room's, PCNetplay.roomLibraries); nil for the usual one.
    init(kind: Kind, library: String? = nil) throws {
        self.kind = kind
        let name = library ?? kind.rawValue
        let path = (Bundle.main.privateFrameworksPath ?? "") + "/\(name).framework/\(name)"
        guard let handle = dlopen(path, RTLD_NOW | RTLD_LOCAL) else { throw LibretroError.missingCore(name) }
        self.handle = handle

        func symbol<T>(_ symbolName: String) throws -> T {
            guard let pointer = dlsym(handle, symbolName) else { throw LibretroError.missingSymbol(symbolName) }
            return unsafeBitCast(pointer, to: T.self)
        }
        setEnvironment = try symbol("retro_set_environment")
        setVideoRefresh = try symbol("retro_set_video_refresh")
        setAudioSample = try symbol("retro_set_audio_sample")
        setAudioSampleBatch = try symbol("retro_set_audio_sample_batch")
        setInputPoll = try symbol("retro_set_input_poll")
        setInputState = try symbol("retro_set_input_state")
        initialize = try symbol("retro_init")
        deinitialize = try symbol("retro_deinit")
        loadGame = try symbol("retro_load_game")
        unloadGame = try symbol("retro_unload_game")
        cheatReset = try symbol("retro_cheat_reset")
        cheatSet = try symbol("retro_cheat_set")
        run = try symbol("retro_run")
        reset = try symbol("retro_reset")
        getSystemAVInfo = try symbol("retro_get_system_av_info")
        serializeSize = try symbol("retro_serialize_size")
        serialize = try symbol("retro_serialize")
        unserialize = try symbol("retro_unserialize")
        getMemoryData = try symbol("retro_get_memory_data")
        getMemorySize = try symbol("retro_get_memory_size")
        func optional<T>(_ symbolName: String) -> T? {
            dlsym(handle, symbolName).map { unsafeBitCast($0, to: T.self) }
        }
        pspSetDirectCheats = optional("retro_texel_set_psp_cheats")
        dolphinSetDirectCheats = optional("texel_dolphin_set_direct_cheats")
        threeDSGetScreenRects = optional("retro_texel_get_3ds_screen_rects")
        threeDSGetTitleID = optional("retro_texel_get_3ds_title_id")
        dolphinGetDiscID = optional("texel_dolphin_get_disc_id")
        setDreamcastRAMCheats = optional("retro_texel_set_dreamcast_ram_cheats")
        vblankCount = optional("texel_play_vblank_count")
        setPS2MetalLayer = optional("texel_ps2_set_direct_layer")
        pausePS2Metal = optional("texel_ps2_pause_direct")
        capturePS2Metal = optional("texel_ps2_direct_thumbnail")
        setControllerPortDevice = dlsym(handle, "retro_set_controller_port_device").map {
            unsafeBitCast($0, to: (@convention(c) (UInt32, UInt32) -> Void).self)
        }
        bootError = optional(kind == .vita ? "texel_vita_boot_error" : "texel_play_boot_error")
        azaharLoadError = kind == .azahar ? optional("texel_azahar_load_error") : nil
        setVitaSystemRoot = optional("texel_vita_set_system_root")
        setVitaSKUFlag = optional("texel_vita_set_sku_flag")
        stateSize = optional("texel_play_state_size")
        flushNVRAM = optional("retro_kestrel_nvram_flush")
    }

    #if DEBUG
    /// Screenshot mode: the still-picture player (`StillCore`) behind the interface of a real core.
    init(stillPictureAs kind: Kind) throws {
        self.kind = kind
        guard let handle = dlopen(nil, RTLD_NOW) else { throw LibretroError.loadFailed }
        self.handle = handle
        setEnvironment = StillCore.setEnvironment
        setVideoRefresh = StillCore.setVideoRefresh
        setAudioSample = StillCore.setAudioSample
        setAudioSampleBatch = StillCore.setAudioSampleBatch
        setInputPoll = StillCore.setInputPoll
        setInputState = StillCore.setInputState
        initialize = StillCore.nothing
        deinitialize = StillCore.nothing
        loadGame = StillCore.loadGame
        unloadGame = StillCore.unloadGame
        cheatReset = StillCore.nothing
        cheatSet = StillCore.cheatSet
        run = StillCore.run
        reset = StillCore.reset
        getSystemAVInfo = StillCore.getSystemAVInfo
        serializeSize = StillCore.serializeSize
        serialize = StillCore.serialize
        unserialize = StillCore.unserialize
        getMemoryData = StillCore.getMemoryData
        getMemorySize = StillCore.getMemorySize
        pspSetDirectCheats = nil
        dolphinSetDirectCheats = nil
        threeDSGetScreenRects = nil
        threeDSGetTitleID = nil
        dolphinGetDiscID = nil
        setDreamcastRAMCheats = nil
        vblankCount = nil
        setPS2MetalLayer = nil
        pausePS2Metal = nil
        capturePS2Metal = nil
        setControllerPortDevice = nil
        bootError = nil
        azaharLoadError = nil
        setVitaSystemRoot = nil
        setVitaSKUFlag = nil
        stateSize = nil
        flushNVRAM = nil
    }
    #endif

    deinit {
        dlclose(handle)
    }
}
