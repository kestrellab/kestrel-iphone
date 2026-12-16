import CommonCrypto
import SwiftUI
import UniformTypeIdentifiers
import ZIPFoundation

/// A file a core can use that Texel can't ship: keys, BIOS and firmware, each dumped from the player's own console.
/// Every console runs most games without them (see `need`); these unlock encrypted games or a more compatible core.
enum SystemFile: String, CaseIterable, Identifiable {
    case switchKeys, switchTitleKeys, switchFirmware, wiiuKeys, ps2BIOS, n3dsKeys, n3dsSeeds, dsBIOS, ps1BIOS, saturnBIOS, gbaBIOS, vitaKeys
    case masterSystemBIOS, gameGearBIOS, pceSystemCard, lynxBIOS
    case arcadeBIOS
    case neoGeoBIOS, neoGeoCDBIOS
    /// The second batch of consoles.
    case intellivisionBIOS, colecoBIOS, atari5200BIOS, atari7800BIOS, pcfxBIOS, pokemonMiniBIOS
    // Home computers: both optional (C-BIOS and AROS start games without them).
    case msxBIOS, amigaKickstart
    /// The Commodore 64's KERNAL, BASIC, character and 1541 ROMs: needed, as VICE is built without Commodore's.
    case c64ROMs
    /// The second set of home computers: Commodore's ROMs for the VIC-20, C128, Plus/4 and PET, the Mac II ROM, the X1's
    /// IPL ROM and the Apple II's ROMs (needed); the PC-98's BIOS and font (recommended); the Pentagon's ROMs for
    /// Spectrum TR-DOS disks, the Atari 8-bit's OS and BASIC and the Atari ST's TOS (optional: free ones are built in).
    case vic20ROMs, c128ROMs, plus4ROMs, petROMs, spectrumROMs, atari8bitROMs, atariSTTOS, macROM, x1ROM, pc98BIOS, appleIIROMs
    /// The third batch: the consoles whose engine has no free BIOS, and the NAOMI and Atomiswave boards' BIOS sets and discs.
    case odyssey2BIOS, channelFBIOS, scvBIOS, cd32ROMs, naomiBIOS
    /// The Famicom Disk System's BIOS, for .fds games on Mesen.
    case fdsBIOS
    /// The fourth batch: the CD-i's BIOS (and the Digital Video Cartridge's ROM) and the CreatiVision's BIOS.
    case cdiBIOS, creatiVisionBIOS
    /// The extras batch: the computers' ROMs (Computers.extrasROMs), all needed, and the TI-83's.
    case fmTownsROMs, bbcMicroROMs, x16ROM, p2000tROMs, bkROMs, enterpriseROMs, ti83ROM
    /// BlastEm's: the 32X's three BIOS ROMs (the two SH-2s' are needed) and the Sega CD's, which BlastEm needs for discs.
    case sega32xBIOS, segaCDBIOS

    var id: String { rawValue }

    /// The computer of the second set whose ROMs these are (`Computers.roms(for:)`), or nil.
    var computerSystem: GameSystem? {
        switch self {
        case .vic20ROMs: .vic20
        case .c128ROMs: .c128
        case .plus4ROMs: .plus4
        case .petROMs: .pet
        case .spectrumROMs: .zxSpectrum
        case .atari8bitROMs: .atari8bit
        case .atariSTTOS: .atariST
        case .macROM: .mac
        case .x1ROM: .x1
        case .pc98BIOS: .pc98
        case .appleIIROMs: .appleII
        case .fmTownsROMs: .fmTowns
        case .bbcMicroROMs: .bbcMicro
        case .x16ROM: .commanderX16
        case .p2000tROMs: .p2000t
        case .bkROMs: .bk
        case .enterpriseROMs: .enterprise
        default: nil
        }
    }

    /// The file for a computer of the second set, if it takes any.
    static func computerROMs(for system: GameSystem) -> SystemFile? {
        allCases.first { $0.computerSystem == system }
    }

    var system: GameSystem {
        switch self {
        case .switchKeys, .switchTitleKeys, .switchFirmware: .nintendoSwitch
        case .wiiuKeys: .wiiu
        case .ps2BIOS: .ps2
        case .n3dsKeys, .n3dsSeeds: .n3ds
        case .dsBIOS: .nds
        case .ps1BIOS: .ps1
        case .saturnBIOS: .saturn
        case .gbaBIOS: .gba
        case .vitaKeys: .vita
        case .masterSystemBIOS: .masterSystem
        case .gameGearBIOS: .gameGear
        case .pceSystemCard: .pcEngine
        case .lynxBIOS: .lynx
        case .arcadeBIOS: .arcade
        case .neoGeoBIOS: .neoGeo
        case .neoGeoCDBIOS: .neoGeoCD
        case .intellivisionBIOS: .intellivision
        case .colecoBIOS: .colecoVision
        case .atari5200BIOS: .atari5200
        case .atari7800BIOS: .atari7800
        case .pcfxBIOS: .pcfx
        case .pokemonMiniBIOS: .pokemonMini
        case .msxBIOS: .msx
        case .amigaKickstart: .amiga
        case .c64ROMs: .c64
        case .vic20ROMs, .c128ROMs, .plus4ROMs, .petROMs, .spectrumROMs, .atari8bitROMs, .atariSTTOS, .macROM, .x1ROM, .pc98BIOS, .appleIIROMs, .fmTownsROMs, .bbcMicroROMs, .x16ROM, .p2000tROMs, .bkROMs, .enterpriseROMs:
            computerSystem ?? .c64
        case .odyssey2BIOS: .odyssey2
        case .channelFBIOS: .channelF
        case .scvBIOS: .superCassetteVision
        case .cd32ROMs: .cd32
        case .naomiBIOS: .naomi
        case .fdsBIOS: .nes
        case .cdiBIOS: .cdi
        case .creatiVisionBIOS: .creatiVision
        case .ti83ROM: .ti83
        case .sega32xBIOS: .sega32x
        case .segaCDBIOS: .segaCD
        }
    }

    var title: String {
        switch self {
        case .switchKeys: "Keys (prod.keys)"
        case .switchTitleKeys: "Title keys (title.keys)"
        case .switchFirmware: "Firmware"
        case .wiiuKeys: "Disc keys (keys.txt)"
        case .ps2BIOS: "BIOS"
        case .n3dsKeys: "Keys (aes_keys.txt)"
        case .n3dsSeeds: "Seeds (seeddb.bin or .dat)"
        case .dsBIOS: "BIOS and firmware"
        case .ps1BIOS: "BIOS"
        case .saturnBIOS: "BIOS"
        case .gbaBIOS: "BIOS (gba_bios.bin)"
        case .vitaKeys: "Keys (vita_keys.txt)"
        case .masterSystemBIOS: "BIOS (bios.sms)"
        case .gameGearBIOS: "BIOS (bios.gg)"
        case .pceSystemCard: "CD System Card (syscard3.pce)"
        case .lynxBIOS: "Boot ROM (lynxboot.img)"
        case .arcadeBIOS: "BIOS and device sets"
        case .neoGeoBIOS: "BIOS (aes.zip or neogeo.zip)"
        case .neoGeoCDBIOS: "BIOS (neocdz.zip)"
        case .intellivisionBIOS: "Executive and GROM (exec.bin, grom.bin)"
        case .colecoBIOS: "BIOS (colecovision.rom)"
        case .atari5200BIOS: "BIOS (5200.rom)"
        case .atari7800BIOS: "BIOS (7800 BIOS (U).rom)"
        case .pcfxBIOS: "BIOS (pcfx.rom)"
        case .pokemonMiniBIOS: "BIOS (bios.min)"
        case .msxBIOS: "MSX2+ BIOS"
        case .amigaKickstart: "Kickstart"
        case .c64ROMs: "C64 ROMs (KERNAL, BASIC, character, 1541)"
        case .vic20ROMs: "VIC-20 ROMs (KERNAL, BASIC, character, 1541)"
        case .c128ROMs: "C128 ROMs (KERNAL, BASIC, character, C64, 1571)"
        case .plus4ROMs: "Plus/4 ROMs (KERNAL, BASIC, 3-plus-1, 1541)"
        case .petROMs: "PET ROMs (KERNAL, BASIC, editor, character)"
        case .spectrumROMs: "Pentagon and TR-DOS ROMs"
        case .atari8bitROMs: "OS and BASIC ROMs"
        case .atariSTTOS: "TOS"
        case .macROM: "Mac II ROM (MacII.ROM)"
        case .x1ROM: "IPL ROM (IPLROM.X1)"
        case .pc98BIOS: "BIOS and font"
        case .appleIIROMs: "Apple II ROMs"
        case .odyssey2BIOS: "BIOS (o2rom.bin)"
        case .channelFBIOS: "BIOS (sl31253.bin, sl31254.bin)"
        case .scvBIOS: "BIOS (upd7801g.s01)"
        case .cd32ROMs: "Kickstart (kick40060.CD32, .ext)"
        case .naomiBIOS: "BIOS sets and GD-ROM discs"
        case .fdsBIOS: "Disk System BIOS (disksys.rom)"
        case .cdiBIOS: "BIOS (cdi200.rom, cdi220b.rom, vmpega.rom)"
        case .creatiVisionBIOS: "BIOS (bioscv.rom)"
        case .sega32xBIOS: "BIOS (32X_M_BIOS.bin, 32X_S_BIOS.bin, 32X_G_BIOS.bin)"
        case .segaCDBIOS: "BIOS (bios_CD_U.bin, bios_CD_E.bin, bios_CD_J.bin)"
        case .fmTownsROMs: "FM Towns ROMs (FMT_SYS, FMT_DOS, FMT_FNT, FMT_DIC)"
        case .bbcMicroROMs: "BBC Micro ROMs (MOS 1.20, BASIC II, DFS)"
        case .x16ROM: "KERNAL ROM (rom.bin)"
        case .p2000tROMs: "P2000T ROMs (P2000ROM.bin, BASIC.bin)"
        case .bkROMs: "BK ROMs (MONIT10, FOCAL10, BASIC10…)"
        case .enterpriseROMs: "Enterprise ROMs (EXOS, IS-BASIC, EXDOS)"
        case .ti83ROM: "ROM (ti83plus.rom or ti83.rom)"
        }
    }

    enum Need { case required, recommended, optional }

    var need: Need {
        switch self {
        case .switchKeys, .ps2BIOS, .neoGeoBIOS, .neoGeoCDBIOS: .required
        case .intellivisionBIOS, .colecoBIOS, .pcfxBIOS, .c64ROMs: .required
        case .vic20ROMs, .c128ROMs, .plus4ROMs, .petROMs, .macROM, .x1ROM, .appleIIROMs: .required
        case .pc98BIOS: .recommended
        case .odyssey2BIOS, .channelFBIOS, .scvBIOS, .cd32ROMs, .naomiBIOS: .required
        case .cdiBIOS, .creatiVisionBIOS: .required
        case .sega32xBIOS: .required
        case .fmTownsROMs, .bbcMicroROMs, .x16ROM, .p2000tROMs, .bkROMs, .enterpriseROMs, .ti83ROM: .required
        case .switchFirmware, .atari5200BIOS: .recommended
        default: .optional
        }
    }

    /// When the file matters, in one sentence.
    var detail: String {
        switch self {
        case .switchKeys: "Needed for Switch games (NSP and XCI). Homebrew NRO files run without it."
        case .switchTitleKeys: "Only for games whose ticket isn't inside the NSP."
        case .switchFirmware: "System fonts and applets some games need. A folder or ZIP of the firmware's .nca files."
        case .wiiuKeys: "Only for encrypted disc images (WUD, WUX). WUA files and installed game folders run without keys."
        case .ps2BIOS: "Needed for PS2 games. A 4 MB .bin file dumped from your own PS2."
        case .n3dsKeys: "Only for encrypted games. Kestrel Lab decrypts them once on your iPhone with these keys, dumped from your own 3DS. Decrypted games run without it."
        case .n3dsSeeds: "Only for encrypted games that use a seed (some downloaded games): a seeddb.bin, or a game's own seed file named after its title ID (00040000001BEF00.dat). Seeds you add are kept together."
        case .dsBIOS: "Not needed: Kestrel Lab includes a free replacement. The originals improve compatibility with a few games."
        case .ps1BIOS: "Not needed: Kestrel Lab includes a replacement. The original improves compatibility with a few games."
        case .saturnBIOS: "Not needed: Kestrel Lab includes a replacement. The original from your own Saturn runs games on a more accurate engine: sega_101.bin for Japanese games, mpr-17933.bin for the others."
        case .gbaBIOS: "Not needed: Kestrel Lab includes a replacement. The original shows the boot logo and helps a few games."
        case .vitaKeys: "Only for protected games (a folder with sce_pfs). Kestrel Lab decrypts them on your iPhone with these keys. Decrypted games run without it."
        case .masterSystemBIOS: "Not needed: games start without it. The boot ROM from your own Master System shows the Sega logo first, and a few consoles had a game built in."
        case .gameGearBIOS: "Not needed: games start without it. The boot ROM from your own Game Gear shows the Sega logo first."
        case .pceSystemCard: "Only for CD-ROM² games: HuCards run without it. A System Card dumped from your own console; version 3 (syscard3.pce) runs nearly every CD game."
        case .lynxBIOS: "Not needed: Kestrel Lab's engine starts games without it. The boot ROM from your own Lynx runs the console's own start-up first."
        case .arcadeBIOS: "Only for games that need one: neogeo.zip for Neo Geo games, qsound_hle.zip for CPS2, namco51.zip and others for some classics. MAME 0.289 sets, zipped. Disc images (.chd) for CPS3 and laserdisc games go here too, named as MAME names them (cap-33s-2.chd, maddog.chd). Adding them with your games works too."
        case .neoGeoBIOS: "Needed for Neo Geo games. MAME's BIOS sets, zipped, from your own system: aes.zip runs games as the home console, neogeo.zip as the arcade MVS (insert a coin with Select). The arcade's neogeo.zip is used when you added it for Arcade games. irrmaze.zip is only for The Irritating Maze."
        case .neoGeoCDBIOS: "Needed for Neo Geo CD games: neocdz.zip from your own Neo Geo CDZ (MAME's BIOS set). neocd.zip, the front and top loaders' BIOS, can be added too."
        case .intellivisionBIOS: "Needed for Intellivision games: the Executive ROM (exec.bin, 8 KB) and the Graphics ROM (grom.bin, 2 KB) from your own console. Add both."
        case .colecoBIOS: "Needed for ColecoVision games: the 8 KB OS-7 ROM from your own console."
        case .atari5200BIOS: "Recommended: without it Kestrel Lab uses a free replacement (Altirra's 5200 OS), which runs most games. The 2 KB original from your own 5200 runs every game."
        case .atari7800BIOS: "Not needed: games start without it. The original from your own 7800 (4 KB, or 16 KB for a PAL console) shows the Atari logo first, but it refuses to start homebrew that Atari's check doesn't accept."
        case .pcfxBIOS: "Needed for PC-FX games: the 1 MB BIOS from your own PC-FX."
        case .pokemonMiniBIOS: "Not needed: Kestrel Lab's engine includes a free replacement. The 4 KB original from your own Pokémon Mini shows the console's own start-up."
        case .msxBIOS: "Only for disks and tapes: cartridges run on C-BIOS, a free MSX BIOS included with Kestrel Lab. Three files from your own MSX2+, with blueMSX's names: MSX2P.rom, MSX2PEXT.rom and PANASONICDISK.rom."
        case .c64ROMs: "Needed for Commodore 64 games: the KERNAL (8 KB), BASIC (8 KB) and character (4 KB) ROMs from your own C64, and the 16 KB 1541 drive ROM for disks. Kestrel Lab doesn't include them. VICE's names (kernal-901227-03.bin and so on) or any name with kernal, basic or chargen in it work."
        case .vic20ROMs: "Needed for VIC-20 games: the KERNAL (8 KB, the PAL kernal.901486-07), BASIC (8 KB) and character (4 KB) ROMs from your own VIC-20, and the 16 KB 1541 drive ROM for disks. Kestrel Lab doesn't include them. VICE's names or names with the part number work."
        case .c128ROMs: "Needed for Commodore 128 games: the C128's KERNAL, BASIC low and high (16 KB each) and character ROM (8 KB), the C64 BASIC and KERNAL (8 KB each; the C64 ROMs you added are used), and the 32 KB 1571 drive ROM for disks. Use VICE's names (kernal-318020-05.bin and so on) or names with the part number."
        case .plus4ROMs: "Needed for Plus/4 games: the KERNAL and BASIC (16 KB each, kernal-318004-05.bin and basic-318006-01.bin) and the two 3-plus-1 ROMs (317053 and 317054), and the 1541 drive ROM for disks. Use VICE's names or names with the part number."
        case .petROMs: "Needed for PET games, which run on a PET 8032: the BASIC 4 (12 KB), KERNAL 4 (4 KB), 80-column editor and character ROMs (2 KB each), and the 2031 drive ROM for disks. Use VICE's names or names with the part number."
        case .spectrumROMs: "Only for TR-DOS disks (.trd, .scl), which run on a Pentagon 128: 128p-0.rom, 128p-1.rom and trdos.rom. Every other Spectrum game runs on the ROMs built in, which Amstrad lets anyone share."
        case .atari8bitROMs: "Not needed: games start on Altirra's free OS and BASIC, included. Atari's own from your computer (ATARIXL.ROM, 16 KB; ATARIOSB.ROM, 10 KB; ATARIBAS.ROM, 8 KB) help the few games that only run on them."
        case .atariSTTOS: "Not needed: games start on EmuTOS, a free TOS included with Kestrel Lab. A TOS from your own ST (192 KB for TOS 1, 256 KB for TOS 1.62 or 2.06) runs the few games EmuTOS doesn't."
        case .macROM: "Needed for Macintosh games: the 256 KB ROM of a Macintosh II from your own Mac (MacII.ROM). Kestrel Lab emulates a Mac II, which runs System 6 and 7 and black-and-white and color games."
        case .x1ROM: "Needed for Sharp X1 games: the IPL ROM from your own X1 (IPLROM.X1)."
        case .pc98BIOS: "Recommended: games can start without them on a simulated BIOS, but text needs the font. From your own PC-98, with Neko Project II's names: font.rom (or font.bmp), bios.rom, itf.rom and sound.rom."
        case .appleIIROMs: "Needed for Apple II games: Apple2e_Enhanced.rom (16 KB) and Apple2e_Enhanced_Video.rom (4 KB) from your own Apple IIe, and DISK2.rom (256 bytes, the Disk II controller) for disks. For an Apple II Plus, Apple2_Plus.rom and Apple2_Video.rom. AppleWin's names work."
        case .odyssey2BIOS: "Needed for Odyssey² and Videopac games: the 1 KB BIOS from your own console (o2rom.bin). c52.bin (Videopac+ G7000), g7400.bin and jopac.bin (G7400) can be added too."
        case .channelFBIOS: "Needed for Channel F games: the two 1 KB ROMs from your own console, sl31253.bin and sl31254.bin (sl90025.bin is the Channel F II's first ROM). Add both."
        case .scvBIOS: "Needed for Super Cassette Vision games: the 4 KB internal ROM of your own console's uPD7801G (upd7801g.s01)."
        case .cd32ROMs: "Needed for Amiga CD32 games: the CD32's Kickstart 3.1 (kick40060.CD32) and its extended ROM (kick40060.CD32.ext), each 512 KB, from your own CD32. AROS can't run CD32 games."
        case .naomiBIOS: "Needed for NAOMI and Atomiswave games: MAME's BIOS sets from your own board, zipped: naomi.zip (naomi2.zip for NAOMI 2 games, hod2bios.zip, f355bios.zip, airlbios.zip for those games) and awbios.zip for the Atomiswave. GD-ROM games also need their disc image, named as MAME names it (gdl-0001.chd)."
        case .fdsBIOS: "Needed for Famicom Disk System games (FDS): the 8 KB BIOS from your own Disk System. Cartridge games don't need it."
        case .cdiBIOS: "Needed for CD-i games: the 512 KB system ROM from your own CD-i player, cdi200.rom (a Mono-I NTSC player) or cdi220b.rom (PAL). Films and games that need the Digital Video Cartridge also need its 256 KB ROM (vmpega.rom)."
        case .sega32xBIOS: "Needed for 32X games: the Master and Slave SH-2 BIOS (32X_M_BIOS.bin, 2 KB, and 32X_S_BIOS.bin, 1 KB) from your own 32X. The 256-byte 68000 BIOS (32X_G_BIOS.bin) is optional and helps a few games."
        case .segaCDBIOS: "Not needed: the automatic engine (ClownMDEmu) has its own stand-in. BlastEm, the other choice in Settings › Emulator cores, needs the 128 KB BIOS from your own Sega CD for discs: bios_CD_U.bin (American), bios_CD_E.bin (European) or bios_CD_J.bin (Japanese)."
        case .creatiVisionBIOS: "Needed for CreatiVision games: the 2 KB BIOS from your own console (bioscv.rom). My Vision games need nothing."
        case .fmTownsROMs: "Needed for FM Towns games: FMT_SYS.ROM (256 KB), FMT_DOS.ROM (512 KB), FMT_FNT.ROM (256 KB) and FMT_DIC.ROM (512 KB) from your own FM Towns; FMT_F20.ROM (the 20-dot font) helps some games. Kestrel Lab doesn't include them."
        case .bbcMicroROMs: "Needed for BBC Micro games: MOS 1.20 (os12.rom), BASIC II (basic2.rom) and Acorn's 1770 DFS (dfs226.rom), 16 KB each, from your own Model B. Kestrel Lab's engine is built without Acorn's ROMs."
        case .x16ROM: "Needed for Commander X16 programs: rom.bin from an x16-rom release you downloaded yourself. It holds parts that aren't free software, so Kestrel Lab doesn't include it."
        case .p2000tROMs: "Needed for P2000T tapes: the 4 KB monitor ROM (P2000ROM.bin) and the 16 KB BASIC cartridge (BASIC.bin) from your own P2000T. Kestrel Lab's engine is built without them."
        case .bkROMs: "Needed for BK games: the 8 KB monitor (MONIT10.ROM) with FOCAL (FOCAL10.ROM) for a BK-0010, or BASIC (BASIC10.ROM) for a BK-0010.01. Disk models need DISK_327.ROM; the BK-0011M its own four ROMs. bk-emulator's names."
        case .enterpriseROMs: "Needed for Enterprise programs: EXOS 2.1 (exos21.rom, 32 KB) and IS-BASIC 2.1 (basic21.rom, 16 KB) from your own Enterprise 128, and EXDOS (exdos13.rom, 32 KB) for disks. Kestrel Lab's engine is built without them."
        case .ti83ROM: "Needed for TI-83 programs: the ROM from your own calculator. A TI-83 Plus (512 KB), TI-83 Plus Silver Edition (2 MB) or TI-83 (256 KB) ROM, named by its size."
        case .amigaKickstart: "Not needed: games start on AROS, a free replacement. Some games only run on the real one, from your own Amiga: Kickstart 1.3 (kick34005.A500) for floppy games, 3.1 (kick40068.A1200) for WHDLoad and hard disk games."
        }
    }

    var allowsMultiple: Bool { self == .ps2BIOS || self == .dsBIOS || self == .ps1BIOS || self == .saturnBIOS || self == .pceSystemCard || self == .n3dsSeeds || self == .arcadeBIOS
        || self == .neoGeoBIOS || self == .neoGeoCDBIOS || self == .intellivisionBIOS || self == .msxBIOS || self == .amigaKickstart || self == .c64ROMs
        || self == .odyssey2BIOS || self == .channelFBIOS || self == .cd32ROMs || self == .naomiBIOS || self == .cdiBIOS || takesSeveralComputerROMs }
    /// The second set's machines that need several ROM files (not the ST's TOS, the Mac's or the X1's one ROM).
    private var takesSeveralComputerROMs: Bool {
        switch self {
        case .vic20ROMs, .c128ROMs, .plus4ROMs, .petROMs, .spectrumROMs, .atari8bitROMs, .pc98BIOS, .appleIIROMs: true
        case .fmTownsROMs, .bbcMicroROMs, .p2000tROMs, .bkROMs, .enterpriseROMs: true
        default: false
        }
    }
    var contentTypes: [UTType] { self == .switchFirmware ? [.folder, .zip] : [.item] }

    // MARK: Where each file lives

    static var support: URL { URL.applicationSupportDirectory }
    static var system: URL { support.appending(path: "System", directoryHint: .isDirectory) }
    static var switchFirmwareFolder: URL {
        SwitchCore.dataDirectory.appending(path: "bis/system/Contents/registered", directoryHint: .isDirectory)
    }
    static var ps2BIOSFolder: URL { system.appending(path: "pcsx2/bios", directoryHint: .isDirectory) }
    /// The Wii U core adopts keys from this folder before each launch (MuffinEMU's IOSTitleLaunch_AdoptDroppedKeys);
    /// its own copy sits in its user data folder, `WiiU/mlc`.
    static var wiiuKeysFile: URL { support.appending(path: "WiiU/keys/keys.txt") }
    static var wiiuEngineKeys: URL { support.appending(path: "WiiU/mlc/keys.txt") }
    /// The player's 3DS keys: Azahar reads them, and Texel decrypts encrypted games with them (`N3DSDecryption`).
    static var n3dsKeysFile: URL { system.appending(path: "Azahar/sysdata/aes_keys.txt") }
    /// Seeds for games with seed crypto, read while decrypting them (`N3DSDecryption`).
    static var n3dsSeedsFile: URL { system.appending(path: "Azahar/sysdata/seeddb.bin") }
    /// The player's Vita keys, read when a protected Vita game is decrypted on the phone (`VitaDecryption`).
    static var vitaKeysFile: URL { system.appending(path: "vita/vita_keys.txt") }
    private static let dsFiles: [Int: String] = [16_384: "bios7.bin", 4_096: "bios9.bin",
                                                 131_072: "firmware.bin", 262_144: "firmware.bin", 524_288: "firmware.bin"]
    private static let ps1Names = ["scph5500.bin", "scph5501.bin", "scph5502.bin", "scph1001.bin", "scph7001.bin", "scph101.bin",
                                   "scph7003.bin", "scph7502.bin", "scph1000.bin", "scph3500.bin"]

    /// What is installed now, by name. Empty when nothing is.
    var installed: [String] {
        let fm = FileManager.default
        func names(_ folder: URL, _ keep: (String) -> Bool) -> [String] {
            ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []).filter(keep).sorted()
        }
        func file(_ url: URL) -> [String] { fm.fileExists(atPath: url.path) ? [url.lastPathComponent] : [] }
        switch self {
        case .switchKeys: return file(SwitchCore.keysURL)
        case .switchTitleKeys: return file(SwitchCore.keysURL.deletingLastPathComponent().appending(path: "title.keys"))
        case .switchFirmware:
            let count = names(Self.switchFirmwareFolder) { $0.hasSuffix(".nca") }.count
            return count > 0 ? [String(format: "%lld system files".localized, count)] : []
        case .wiiuKeys: return file(Self.wiiuKeysFile) + (fm.fileExists(atPath: Self.wiiuKeysFile.path) ? [] : file(Self.wiiuEngineKeys))
        case .ps2BIOS: return names(Self.ps2BIOSFolder) { $0.lowercased().hasSuffix(".bin") }
        case .n3dsKeys: return file(Self.n3dsKeysFile)
        case .n3dsSeeds: return file(Self.n3dsSeedsFile)
        case .dsBIOS: return names(Self.system) { ["bios7.bin", "bios9.bin", "firmware.bin"].contains($0) }
        case .ps1BIOS: return names(Self.system) { Self.ps1Names.contains($0) }
        case .saturnBIOS: return names(Self.system) { LibretroCore.Kind.saturnBIOSNames.contains($0) }
        case .gbaBIOS: return file(Self.system.appending(path: "gba_bios.bin"))
        case .vitaKeys: return file(Self.vitaKeysFile)
        case .masterSystemBIOS: return file(Self.system.appending(path: "bios.sms"))
        case .gameGearBIOS: return file(Self.system.appending(path: "bios.gg"))
        case .pceSystemCard: return names(Self.system) { name in LibretroCore.Kind.pceSystemCards.contains { $0.file == name } }
        case .lynxBIOS: return file(Self.system.appending(path: "lynxboot.img"))
        case .arcadeBIOS: return ArcadeSets.installedSupportFiles + ArcadeSets.installedDisks.map(\.lastPathComponent)
        case .neoGeoBIOS: return NeoGeo.installedBIOS(cd: false)
        case .neoGeoCDBIOS: return NeoGeo.installedBIOS(cd: true)
        case .intellivisionBIOS: return names(Self.system) { ["exec.bin", "grom.bin"].contains($0) }
        case .colecoBIOS: return file(Self.system.appending(path: "colecovision.rom"))
        case .atari5200BIOS: return file(Self.system.appending(path: "5200.rom"))
        case .atari7800BIOS: return names(Self.system) { ["7800 BIOS (U).rom", "7800 BIOS (E).rom"].contains($0) }
        case .pcfxBIOS: return file(Self.system.appending(path: "pcfx.rom"))
        case .pokemonMiniBIOS: return file(Self.system.appending(path: "bios.min"))
        case .msxBIOS: return Computers.installedMSXBIOS
        case .amigaKickstart: return Computers.installedKickstarts
        case .c64ROMs: return Computers.installedC64ROMs
        case .vic20ROMs, .c128ROMs, .plus4ROMs, .petROMs, .spectrumROMs, .atari8bitROMs, .atariSTTOS, .macROM, .x1ROM, .pc98BIOS, .appleIIROMs, .fmTownsROMs, .bbcMicroROMs, .x16ROM, .p2000tROMs, .bkROMs, .enterpriseROMs:
            return computerSystem.map(Computers.installedROMs(for:)) ?? []
        case .odyssey2BIOS: return ThirdBatchBIOS.installed(ThirdBatchBIOS.odyssey2.map(\.file))
        case .channelFBIOS: return ThirdBatchBIOS.installed(ThirdBatchBIOS.channelF.map(\.file))
        case .scvBIOS: return ThirdBatchBIOS.installed([ThirdBatchBIOS.superCassetteVision])
        case .cd32ROMs: return ThirdBatchBIOS.installed(ThirdBatchBIOS.cd32.map(\.file))
        case .naomiBIOS: return NaomiSets.installedBIOS + NaomiSets.installedDisks.map(\.lastPathComponent)
        case .fdsBIOS: return file(Self.system.appending(path: "disksys.rom"))
        case .cdiBIOS: return ThirdBatchBIOS.installed(ThirdBatchBIOS.cdi)
        case .creatiVisionBIOS: return ThirdBatchBIOS.installed([ThirdBatchBIOS.creatiVision])
        case .sega32xBIOS: return names(Self.system) { Self.sega32xBIOSNames.values.contains($0) }
        case .segaCDBIOS: return names(Self.system) { LibretroCore.Kind.blastemCDBIOSNames.contains($0) }
        case .ti83ROM: return TI83ROM.installed
        }
    }

    enum ImportError: LocalizedError {
        case wrongFile(String)
        var errorDescription: String? { if case .wrongFile(let text) = self { text } else { nil } }
    }

    // MARK: Install and remove

    /// Checks and copies the chosen files. Throws with a sentence for the player when a file isn't the right kind.
    /// Returns a note for the player when the file went in but something is still missing (the Vita keys).
    @discardableResult
    func install(_ urls: [URL]) throws -> String? {
        var note: String?
        for url in urls {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            switch self {
            case .switchKeys:
                do { try SwitchCore.importKeys(url) } catch {
                    throw ImportError.wrongFile("That isn't a prod.keys file. It's a text file with a header_key line, dumped from your Switch.".localized)
                }
            case .switchTitleKeys:
                let text = try Self.text(url, limit: 4 << 20)
                guard Self.lines(text).contains(where: { Self.isKeyPair($0, nameLength: 32, valueLength: 32) }) else {
                    throw ImportError.wrongFile("That isn't a title.keys file. Each line is a 32-character rights ID, =, and a 32-character key.".localized)
                }
                try Self.publish(Data(text.utf8), to: SwitchCore.keysURL.deletingLastPathComponent().appending(path: "title.keys"))
            case .switchFirmware:
                try Self.installSwitchFirmware(from: url)
            case .wiiuKeys:
                let text = try Self.text(url, limit: 1 << 20)
                guard Self.lines(text).contains(where: { Self.isHex($0, length: 32) }) else {
                    throw ImportError.wrongFile("That isn't a keys.txt. Each key is 32 hexadecimal characters on its own line.".localized)
                }
                try Self.publish(Data(text.utf8), to: Self.wiiuKeysFile)
            case .ps2BIOS:
                guard Self.size(url) == 4 << 20 else {
                    throw ImportError.wrongFile(String(format: "%@ isn't a PS2 BIOS. A PS2 BIOS dump is exactly 4 MB.".localized, url.lastPathComponent))
                }
                let name = url.pathExtension.lowercased() == "bin" ? url.lastPathComponent : url.lastPathComponent + ".bin"
                try Self.publish(Data(contentsOf: url), to: Self.ps2BIOSFolder.appending(path: name))
            case .n3dsKeys:
                let text = try Self.text(url, limit: 1 << 20)
                guard Self.lines(text).contains(where: { $0.lowercased().hasPrefix("slot0x") && $0.contains("=") }) else {
                    throw ImportError.wrongFile("That isn't an aes_keys.txt. Its lines start with slot0x, such as slot0x25KeyX=.".localized)
                }
                try Self.publish(Data(text.utf8), to: Self.n3dsKeysFile)
                // The decryption library's own parser: say which keys encrypted games would still need.
                if let missing = try? N3DSDecryption.missingKeys(inKeysText: text), !missing.isEmpty {
                    note = String(format: "3DS keys added, but some encrypted games also need these keys, which the file doesn't have: %@. Add them to aes_keys.txt and import it again.".localized,
                                  missing.joined(separator: ", "))
                }
            case .n3dsSeeds:
                // A seeddb.bin or a single game's seed ("<title ID>.dat"); added to the seeds Texel already has.
                do {
                    try N3DSSeeds.add(from: url, to: Self.n3dsSeedsFile)
                } catch {
                    throw ImportError.wrongFile(String(format: "%@ isn't a seeddb.bin or a game's seed file (<title ID>.dat).".localized, url.lastPathComponent))
                }
            case .dsBIOS:
                guard let name = Self.size(url).flatMap({ Self.dsFiles[$0] }) else {
                    throw ImportError.wrongFile(String(format: "%@ isn't a DS BIOS or firmware dump (bios7.bin is 16 KB, bios9.bin 4 KB, firmware.bin 128–512 KB).".localized, url.lastPathComponent))
                }
                try Self.publish(Data(contentsOf: url), to: Self.system.appending(path: name))
            case .ps1BIOS:
                guard Self.size(url) == 512 << 10 else {
                    throw ImportError.wrongFile(String(format: "%@ isn't a PlayStation BIOS. Those dumps are exactly 512 KB.".localized, url.lastPathComponent))
                }
                let lower = url.lastPathComponent.lowercased()
                try Self.publish(Data(contentsOf: url), to: Self.system.appending(path: Self.ps1Names.contains(lower) ? lower : "scph5501.bin"))
            case .saturnBIOS:
                guard Self.size(url) == 512 << 10 else {
                    throw ImportError.wrongFile(String(format: "%@ isn't a Saturn BIOS. Those dumps are exactly 512 KB.".localized, url.lastPathComponent))
                }
                guard let name = Self.saturnName(for: url.lastPathComponent) else {
                    throw ImportError.wrongFile(String(format: "Kestrel Lab can't tell which Saturn BIOS %@ is. Rename it sega_101.bin (Japan) or mpr-17933.bin (USA and Europe), then add it again.".localized, url.lastPathComponent))
                }
                try Self.publish(Data(contentsOf: url), to: Self.system.appending(path: name))
            case .masterSystemBIOS:
                // Master System boot ROMs are 8 KB to 256 KB (the larger ones carry a built-in game).
                guard let size = Self.size(url), (8 << 10...256 << 10).contains(size), size.isMultiple(of: 8 << 10) else {
                    throw ImportError.wrongFile(String(format: "%@ isn't a Master System BIOS. Those dumps are 8 KB to 256 KB.".localized, url.lastPathComponent))
                }
                try Self.publish(Data(contentsOf: url), to: Self.system.appending(path: "bios.sms"))
            case .gameGearBIOS:
                guard Self.size(url) == 1 << 10 else {
                    throw ImportError.wrongFile(String(format: "%@ isn't a Game Gear BIOS. That dump is exactly 1 KB.".localized, url.lastPathComponent))
                }
                try Self.publish(Data(contentsOf: url), to: Self.system.appending(path: "bios.gg"))
            case .pceSystemCard:
                // System Cards are HuCard dumps: whole multiples of 8 KB up to 1 MB, some with a 512-byte copier header.
                guard let size = Self.size(url), (8 << 10...(1 << 20) + 512).contains(size), (size % (8 << 10)) == 0 || (size % (8 << 10)) == 512 else {
                    throw ImportError.wrongFile(String(format: "%@ isn't a PC Engine System Card. Those dumps are HuCard images of 8 KB to 1 MB.".localized, url.lastPathComponent))
                }
                // Its own name when it is one the core opens, otherwise the card nearly every CD game runs on.
                let lower = url.lastPathComponent.lowercased()
                let name = LibretroCore.Kind.pceSystemCards.contains { $0.file == lower } ? lower : "syscard3.pce"
                try Self.publish(Data(contentsOf: url), to: Self.system.appending(path: name))
            case .lynxBIOS:
                guard Self.size(url) == 512 else {
                    throw ImportError.wrongFile(String(format: "%@ isn't a Lynx boot ROM. That dump is exactly 512 bytes.".localized, url.lastPathComponent))
                }
                try Self.publish(Data(contentsOf: url), to: Self.system.appending(path: "lynxboot.img"))
            case .gbaBIOS:
                guard Self.size(url) == 16 << 10 else {
                    throw ImportError.wrongFile(String(format: "%@ isn't a GBA BIOS. That dump is exactly 16 KB.".localized, url.lastPathComponent))
                }
                try Self.publish(Data(contentsOf: url), to: Self.system.appending(path: "gba_bios.bin"))
            case .vitaKeys:
                let text = try Self.text(url, limit: 1 << 20)
                // The decryption library's own parser, so a file that imports is one it can use.
                let missing: [String]
                do { missing = try VitaDecryption.missingGameKeys(inKeysText: text) } catch let failure as VitaDecryption.Failure {
                    throw ImportError.wrongFile(failure.status == VITA_ERR_KEYS_FILE && failure.message.contains("line")
                        ? String(format: "That Vita keys file has a problem: %@".localized, failure.message)
                        : "That isn't a Vita keys file. Each line is a key name, =, and the key in hexadecimal.".localized)
                }
                try Self.publish(Data(text.utf8), to: Self.vitaKeysFile)
                if !missing.isEmpty {
                    note = String(format: "Vita keys added, but protected games also need these keys, which the file doesn't have: %@. Add them to vita_keys.txt and import it again.".localized,
                                  missing.joined(separator: ", "))
                }
            case .arcadeBIOS:
                // A disc image an arcade game needs (CPS3 CD, laserdisc) is kept beside its set (ArcadeDisks).
                if ArcadeSets.isArcadeDisk(url) {
                    try ArcadeSets.installDisk(url)
                    continue
                }
                guard ArcadeSets.isSupportFile(url) else {
                    throw ImportError.wrongFile(String(format: "%@ isn't an arcade BIOS or device set Kestrel Lab knows. Use MAME %@ sets with MAME's names, such as neogeo.zip.".localized,
                                                       url.lastPathComponent, ArcadeSets.mameVersion))
                }
                try ArcadeSets.installSupportFile(url)
            case .neoGeoBIOS, .neoGeoCDBIOS:
                do { try NeoGeo.installBIOS(url, cd: self == .neoGeoCDBIOS) } catch {
                    throw ImportError.wrongFile(error.localizedDescription)
                }
            case .intellivisionBIOS:
                // Told apart by size: the Executive is 4K 16-bit words (8 KB), the GROM 2 KB.
                guard let name = Self.size(url).flatMap({ [8 << 10: "exec.bin", 2 << 10: "grom.bin"][$0] }) else {
                    throw ImportError.wrongFile(String(format: "%@ isn't an Intellivision Executive or GROM dump (exec.bin is 8 KB, grom.bin 2 KB).".localized, url.lastPathComponent))
                }
                try Self.publish(Data(contentsOf: url), to: Self.system.appending(path: name))
            case .cdiBIOS:
                // The system ROM is 512 KB, the Digital Video Cartridge's 256 KB. A system ROM is the PAL one when its
                // name says so (cdi220b.rom, "pal"), otherwise the NTSC one.
                let lower = url.lastPathComponent.lowercased()
                let name: String
                switch Self.size(url) ?? 0 {
                case 512 << 10: name = lower.contains("220") || lower.contains("pal") ? "cdi220b.rom" : "cdi200.rom"
                case 256 << 10: name = "vmpega.rom"
                default:
                    throw ImportError.wrongFile(String(format: "%@ isn't a CD-i BIOS. The system ROM is 512 KB, the Digital Video Cartridge's 256 KB.".localized, url.lastPathComponent))
                }
                try Self.publish(Data(contentsOf: url), to: Self.system.appending(path: name))
            case .creatiVisionBIOS:
                guard Self.size(url) == 2 << 10 else {
                    throw ImportError.wrongFile(String(format: "%@ isn't a CreatiVision BIOS. That dump is exactly 2 KB.".localized, url.lastPathComponent))
                }
                try Self.publish(Data(contentsOf: url), to: Self.system.appending(path: ThirdBatchBIOS.creatiVision))
            case .ti83ROM:
                guard let name = TI83ROM.name(for: url) else {
                    throw ImportError.wrongFile(String(format: "%@ isn't a TI-83 ROM. A TI-83 Plus ROM is 512 KB, a Silver Edition's 2 MB and a TI-83's 256 KB.".localized, url.lastPathComponent))
                }
                try Self.publish(Data(contentsOf: url), to: TI83ROM.folder.appending(path: name))
            case .sega32xBIOS:
                // Told apart by size: the 68000's is 256 bytes, the Master SH-2's 2 KB and the Slave's 1 KB.
                guard let name = Self.size(url).flatMap({ Self.sega32xBIOSNames[$0] }) else {
                    throw ImportError.wrongFile(String(format: "%@ isn't a 32X BIOS. Those dumps are 2 KB (Master SH-2), 1 KB (Slave SH-2) or 256 bytes (68000).".localized, url.lastPathComponent))
                }
                try Self.publish(Data(contentsOf: url), to: Self.system.appending(path: name))
            case .segaCDBIOS:
                guard Self.size(url) == 128 << 10 else {
                    throw ImportError.wrongFile(String(format: "%@ isn't a Sega CD BIOS. Those dumps are exactly 128 KB.".localized, url.lastPathComponent))
                }
                guard let name = Self.segaCDBIOSName(for: url.lastPathComponent) else {
                    throw ImportError.wrongFile(String(format: "Kestrel Lab can't tell which region %@ is for. Name it bios_CD_U.bin (American), bios_CD_E.bin (European) or bios_CD_J.bin (Japanese), then add it again.".localized, url.lastPathComponent))
                }
                try Self.publish(Data(contentsOf: url), to: Self.system.appending(path: name))
            case .fdsBIOS:
                guard Self.size(url) == 8 << 10 else {
                    throw ImportError.wrongFile(String(format: "%@ isn't the Disk System BIOS. That dump is exactly 8 KB.".localized, url.lastPathComponent))
                }
                try Self.publish(Data(contentsOf: url), to: Self.system.appending(path: "disksys.rom"))
            case .colecoBIOS:
                guard Self.size(url) == 8 << 10 else {
                    throw ImportError.wrongFile(String(format: "%@ isn't a ColecoVision BIOS. That dump is exactly 8 KB.".localized, url.lastPathComponent))
                }
                try Self.publish(Data(contentsOf: url), to: Self.system.appending(path: "colecovision.rom"))
            case .atari5200BIOS:
                guard Self.size(url) == 2 << 10 else {
                    throw ImportError.wrongFile(String(format: "%@ isn't an Atari 5200 BIOS. That dump is exactly 2 KB.".localized, url.lastPathComponent))
                }
                try Self.publish(Data(contentsOf: url), to: Self.system.appending(path: "5200.rom"))
            case .atari7800BIOS:
                // ProSystem opens the PAL BIOS for PAL games and the NTSC one for the rest; they differ in size.
                guard let name = Self.size(url).flatMap({ [4 << 10: "7800 BIOS (U).rom", 16 << 10: "7800 BIOS (E).rom"][$0] }) else {
                    throw ImportError.wrongFile(String(format: "%@ isn't an Atari 7800 BIOS. Those dumps are 4 KB (NTSC) or 16 KB (PAL).".localized, url.lastPathComponent))
                }
                try Self.publish(Data(contentsOf: url), to: Self.system.appending(path: name))
            case .pcfxBIOS:
                guard Self.size(url) == 1 << 20 else {
                    throw ImportError.wrongFile(String(format: "%@ isn't a PC-FX BIOS. That dump is exactly 1 MB.".localized, url.lastPathComponent))
                }
                try Self.publish(Data(contentsOf: url), to: Self.system.appending(path: "pcfx.rom"))
            case .pokemonMiniBIOS:
                guard Self.size(url) == 4 << 10 else {
                    throw ImportError.wrongFile(String(format: "%@ isn't a Pokémon Mini BIOS. That dump is exactly 4 KB.".localized, url.lastPathComponent))
                }
                try Self.publish(Data(contentsOf: url), to: Self.system.appending(path: "bios.min"))
            case .msxBIOS:
                // By blueMSX's name, any case; a 32 KB file can only be the MSX2+ BIOS itself.
                let lower = url.lastPathComponent.lowercased()
                let size = Self.size(url)
                guard let index = Computers.msxBIOSNames.firstIndex(where: { $0.lowercased() == lower }) ?? (size == 32 << 10 ? 0 : nil) else {
                    throw ImportError.wrongFile(String(format: "Kestrel Lab can't tell which MSX2+ ROM %@ is. Name it MSX2P.rom (32 KB), MSX2PEXT.rom (16 KB) or PANASONICDISK.rom (16 KB), then add it again.".localized, url.lastPathComponent))
                }
                guard size == Computers.msxBIOSSizes[index] else {
                    throw ImportError.wrongFile(String(format: "%@ isn't the right size for %@.".localized, url.lastPathComponent, Computers.msxBIOSNames[index]))
                }
                try Self.publish(Data(contentsOf: url), to: Computers.msxROMFolder.appending(path: Computers.msxBIOSNames[index]))
            case .amigaKickstart:
                // By its name or checksum; otherwise by size, as the 1.3 (256 KB) or 3.1 A1200 (512 KB) Kickstart.
                let size = Self.size(url)
                guard let name = Computers.kickstartName(for: url) ?? (size == 256 << 10 ? "kick34005.A500" : size == 512 << 10 ? "kick40068.A1200" : nil) else {
                    throw ImportError.wrongFile(String(format: "%@ isn't a Kickstart ROM. Those dumps are 256 KB or 512 KB; encrypted Amiga Forever ROMs can't be used.".localized, url.lastPathComponent))
                }
                try Self.publish(Data(contentsOf: url), to: Self.system.appending(path: name))
            case .c64ROMs:
                // By name, then by size and contents (Computers.c64ROMName). VICE emulates a 1541-II for disks; a plain
                // 1541 ROM stands in for it when that one isn't there.
                guard let name = Computers.c64ROMName(for: url) else {
                    throw ImportError.wrongFile(String(format: "%@ isn't a Commodore 64 ROM. The KERNAL and BASIC are 8 KB, the character ROM 4 KB and the 1541 drive ROM 16 KB.".localized, url.lastPathComponent))
                }
                let data = try Data(contentsOf: url)
                try Self.publish(data, to: Computers.c64ROMURL(name))
                if name != Computers.drive1541II, Computers.c64ROMs.last?.file == name,
                   !FileManager.default.fileExists(atPath: Computers.c64ROMURL(Computers.drive1541II).path) {
                    try Self.publish(data, to: Computers.c64ROMURL(Computers.drive1541II))
                }
            case .vic20ROMs, .c128ROMs, .plus4ROMs, .petROMs, .spectrumROMs, .atari8bitROMs, .atariSTTOS, .macROM, .x1ROM, .pc98BIOS, .appleIIROMs, .fmTownsROMs, .bbcMicroROMs, .x16ROM, .p2000tROMs, .bkROMs, .enterpriseROMs:
                // By the core's own name, then the part number or a word in the name, then the size (Computers.romName).
                guard let system = computerSystem, let rom = Computers.romName(for: url, system: system) else {
                    throw ImportError.wrongFile(String(format: "Kestrel Lab can't tell which %@ ROM %@ is. Name it as in the list (%@), then add it again.".localized,
                                                       self.system.name, url.lastPathComponent,
                                                       Computers.roms(for: self.system).map(\.file).joined(separator: ", ")))
                }
                let data = try Data(contentsOf: url)
                guard rom.sizes.isEmpty || rom.sizes.contains(data.count) else {
                    throw ImportError.wrongFile(String(format: "%@ isn't the right size for %@.".localized, url.lastPathComponent, rom.file))
                }
                try Computers.installROM(data, as: rom)
            case .odyssey2BIOS, .channelFBIOS:
                // By name; a 1 KB file with another name is the first one the console needs (o2rom.bin, sl31253.bin).
                let names = self == .odyssey2BIOS ? ThirdBatchBIOS.odyssey2 : ThirdBatchBIOS.channelF
                guard Self.size(url) == 1 << 10 else {
                    throw ImportError.wrongFile(String(format: "%@ isn't a %@ BIOS. Those dumps are exactly 1 KB.".localized, url.lastPathComponent, system.name))
                }
                let lower = url.lastPathComponent.lowercased()
                let name = names.first { $0.file == lower }?.file ?? names[0].file
                try Self.publish(Data(contentsOf: url), to: Self.system.appending(path: name))
            case .scvBIOS:
                guard Self.size(url) == 4 << 10 else {
                    throw ImportError.wrongFile(String(format: "%@ isn't a Super Cassette Vision BIOS. That dump is exactly 4 KB.".localized, url.lastPathComponent))
                }
                try Self.publish(Data(contentsOf: url), to: Self.system.appending(path: ThirdBatchBIOS.superCassetteVision))
            case .cd32ROMs:
                // Both are 512 KB: told apart by name ("ext" in the extended ROM's), as PUAE names them.
                guard Self.size(url) == 512 << 10 else {
                    throw ImportError.wrongFile(String(format: "%@ isn't a CD32 ROM. The CD32's Kickstart and extended ROM are 512 KB each.".localized, url.lastPathComponent))
                }
                let lower = url.lastPathComponent.lowercased()
                let name = lower.contains("ext") ? ThirdBatchBIOS.cd32[1].file : ThirdBatchBIOS.cd32[0].file
                try Self.publish(Data(contentsOf: url), to: Self.system.appending(path: name))
            case .naomiBIOS:
                guard NaomiSets.isBIOS(url) || NaomiSets.isDisk(url) else {
                    throw ImportError.wrongFile(String(format: "%@ isn't a NAOMI or Atomiswave BIOS set or GD-ROM disc. Use MAME's names: naomi.zip, awbios.zip, gdl-0001.chd.".localized, url.lastPathComponent))
                }
                try NaomiSets.install(url)
            }
        }
        BIOSFolder.changed()
        return note
    }

    func remove() {
        defer { BIOSFolder.changed() }
        let fm = FileManager.default
        switch self {
        case .switchKeys: try? fm.removeItem(at: SwitchCore.keysURL)
        case .switchTitleKeys: try? fm.removeItem(at: SwitchCore.keysURL.deletingLastPathComponent().appending(path: "title.keys"))
        case .switchFirmware:
            for name in (try? fm.contentsOfDirectory(atPath: Self.switchFirmwareFolder.path)) ?? [] where name.hasSuffix(".nca") {
                try? fm.removeItem(at: Self.switchFirmwareFolder.appending(path: name))
            }
        case .wiiuKeys:
            // The core would copy its own file back on the next launch, so both go.
            try? fm.removeItem(at: Self.wiiuKeysFile)
            try? fm.removeItem(at: Self.wiiuEngineKeys)
        case .ps2BIOS:
            for name in installed { try? fm.removeItem(at: Self.ps2BIOSFolder.appending(path: name)) }
        case .n3dsKeys: try? fm.removeItem(at: Self.n3dsKeysFile)
        case .n3dsSeeds: try? fm.removeItem(at: Self.n3dsSeedsFile)
        case .dsBIOS, .ps1BIOS, .saturnBIOS, .pceSystemCard, .intellivisionBIOS, .atari7800BIOS:
            for name in installed { try? fm.removeItem(at: Self.system.appending(path: name)) }
        case .gbaBIOS: try? fm.removeItem(at: Self.system.appending(path: "gba_bios.bin"))
        case .vitaKeys: try? fm.removeItem(at: Self.vitaKeysFile)
        case .masterSystemBIOS: try? fm.removeItem(at: Self.system.appending(path: "bios.sms"))
        case .gameGearBIOS: try? fm.removeItem(at: Self.system.appending(path: "bios.gg"))
        case .lynxBIOS: try? fm.removeItem(at: Self.system.appending(path: "lynxboot.img"))
        case .arcadeBIOS:
            ArcadeSets.removeSupportFiles()
            ArcadeSets.removeDisks()
        case .neoGeoBIOS: NeoGeo.removeBIOS(cd: false)
        case .neoGeoCDBIOS: NeoGeo.removeBIOS(cd: true)
        case .colecoBIOS: try? fm.removeItem(at: Self.system.appending(path: "colecovision.rom"))
        case .atari5200BIOS: try? fm.removeItem(at: Self.system.appending(path: "5200.rom"))
        case .pcfxBIOS: try? fm.removeItem(at: Self.system.appending(path: "pcfx.rom"))
        case .pokemonMiniBIOS: try? fm.removeItem(at: Self.system.appending(path: "bios.min"))
        case .msxBIOS: for name in installed { try? fm.removeItem(at: Computers.msxROMFolder.appending(path: name)) }
        case .amigaKickstart: for name in installed { try? fm.removeItem(at: Self.system.appending(path: name)) }
        case .c64ROMs: for name in installed { try? fm.removeItem(at: Computers.c64ROMURL(name)) }
        case .vic20ROMs, .c128ROMs, .plus4ROMs, .petROMs, .spectrumROMs, .atari8bitROMs, .atariSTTOS, .macROM, .x1ROM, .pc98BIOS, .appleIIROMs, .fmTownsROMs, .bbcMicroROMs, .x16ROM, .p2000tROMs, .bkROMs, .enterpriseROMs:
            if let system = computerSystem { Computers.removeROMs(for: system) }
        case .odyssey2BIOS, .channelFBIOS, .scvBIOS, .cd32ROMs, .cdiBIOS, .creatiVisionBIOS, .ti83ROM, .sega32xBIOS, .segaCDBIOS:
            for name in installed { try? fm.removeItem(at: Self.system.appending(path: name)) }
        case .naomiBIOS: NaomiSets.removeAll()
        case .fdsBIOS: try? fm.removeItem(at: Self.system.appending(path: "disksys.rom"))
        }
    }

    // MARK: Helpers

    /// The name the Saturn core opens for this BIOS: its own name when it already is one, otherwise the region its name
    /// gives ("Sega Saturn BIOS v1.01 (JAP).bin"). Nil when the name says neither.
    private static func saturnName(for fileName: String) -> String? {
        let lower = fileName.lowercased()
        if LibretroCore.Kind.saturnBIOSNames.contains(lower) { return lower }
        let words = Set(lower.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init))
        let japan = !words.isDisjoint(with: ["j", "jp", "jap", "jpn", "japan"])
        let west = !words.isDisjoint(with: ["u", "us", "usa", "e", "eu", "eur", "europe", "pal"])
        guard japan != west else { return nil }
        return japan ? "sega_101.bin" : "mpr-17933.bin"
    }

    /// The 32X's BIOS files by size, under the names BlastEm opens (libblastem.c).
    static let sega32xBIOSNames: [Int: String] = [2_048: "32X_M_BIOS.bin", 1_024: "32X_S_BIOS.bin", 256: "32X_G_BIOS.bin"]

    /// The name BlastEm opens for a Sega CD BIOS, from the region its file name gives (bios_CD_U.bin, "us_scd2_9306.bin",
    /// "[BIOS] Mega-CD 2 (Japan)..."). Nil when the name says no region.
    private static func segaCDBIOSName(for fileName: String) -> String? {
        let lower = fileName.lowercased()
        if let name = LibretroCore.Kind.blastemCDBIOSNames.first(where: { $0.lowercased() == lower }) { return name }
        let words = Set(lower.split(whereSeparator: { !$0.isLetter }).map(String.init))
        if !words.isDisjoint(with: ["us", "usa", "u", "america", "na"]) { return "bios_CD_U.bin" }
        if !words.isDisjoint(with: ["eu", "europe", "e", "pal"]) { return "bios_CD_E.bin" }
        if !words.isDisjoint(with: ["jp", "japan", "j", "jap"]) { return "bios_CD_J.bin" }
        return nil
    }

    private static func size(_ url: URL) -> Int? { (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize }

    private static func text(_ url: URL, limit: Int) throws -> String {
        guard let size = size(url), size <= limit, let text = String(data: try Data(contentsOf: url), encoding: .utf8) else {
            throw ImportError.wrongFile(String(format: "%@ isn't a text key file.".localized, url.lastPathComponent))
        }
        return text
    }

    private static func lines(_ text: String) -> [String] {
        text.split(whereSeparator: \.isNewline).map { line in
            String(line.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first ?? "").trimmingCharacters(in: .whitespaces)
        }
    }

    private static func isHex(_ text: some StringProtocol, length: Int) -> Bool {
        text.utf8.count == length && text.allSatisfy(\.isHexDigit)
    }

    private static func isKeyPair(_ line: String, nameLength: Int, valueLength: Int) -> Bool {
        let pair = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        return pair.count == 2 && isHex(pair[0], length: nameLength) && isHex(pair[1], length: valueLength)
    }

    /// Writes beside the destination and then swaps it in, kept out of backups (these are the player's own dumps and
    /// can be imported again).
    private static func publish(_ data: Data, to destination: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        var staged = destination.deletingLastPathComponent().appending(path: ".\(UUID().uuidString)")
        try data.write(to: staged)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try staged.setResourceValues(values)
        if fm.fileExists(atPath: destination.path) { _ = try fm.replaceItemAt(destination, withItemAt: staged) }
        else { try fm.moveItem(at: staged, to: destination) }
    }

    /// Installs the way MeloNX's ContentManager.InstallFirmware does: every .nca of the firmware (".cnmt" dropped from
    /// its name) becomes `registered/<id>.nca/00`. Unpacked into a fresh folder first, so a bad source leaves the
    /// installed firmware as it was.
    private static func installSwitchFirmware(from source: URL) throws {
        let fm = FileManager.default
        let staging = SwitchCore.dataDirectory.appending(path: "bis/system/Contents/texel-firmware-staging", directoryHint: .isDirectory)
        try? fm.removeItem(at: staging)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }
        func target(for path: String) -> URL? {
            var parts = path.replacingOccurrences(of: ".cnmt", with: "").split(separator: "/").map(String.init)
            if parts.last == "00" { parts.removeLast() }
            guard let name = parts.last, name.hasSuffix(".nca"), !name.hasPrefix("."), !parts.contains("__MACOSX") else { return nil }
            return staging.appending(path: name, directoryHint: .isDirectory).appending(path: "00")
        }
        var count = 0
        if (try? source.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
            let items = fm.enumerator(at: source, includingPropertiesForKeys: [.isRegularFileKey])
            while let item = items?.nextObject() as? URL {
                guard (try? item.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true,
                      let out = target(for: item.path.replacingOccurrences(of: source.path, with: "")) else { continue }
                try fm.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.copyItem(at: item, to: out)
                count += 1
            }
        } else {
            let archive = try Archive(url: source, accessMode: .read)
            for entry in archive where entry.type == .file {
                guard !entry.path.contains(".."), let out = target(for: entry.path) else { continue }
                _ = try archive.extract(entry, to: out)
                count += 1
            }
        }
        // A full system update has a couple of hundred files; anything this small isn't firmware.
        guard count >= 50 else {
            throw ImportError.wrongFile(String(format: "That doesn't look like Switch firmware: it has %lld .nca files, and firmware has over a hundred.".localized, count))
        }
        // Firmware newer than the player's keys can't be read, and installing it stops every Switch game (the core
        // opens the firmware's time zone archive at boot). Compare the newest key the firmware uses with the keys.
        guard let keys = SwitchKeyInfo(url: SwitchCore.keysURL) else {
            throw ImportError.wrongFile("Add your prod.keys first. Kestrel Lab needs them to read the firmware.".localized)
        }
        var needed = 0
        for case let file as URL in fm.enumerator(at: staging, includingPropertiesForKeys: nil)?.allObjects ?? [] where file.lastPathComponent == "00" {
            guard let generation = keys.keyGeneration(ofNCA: file) else {
                throw ImportError.wrongFile("Your prod.keys can't read this firmware. Dump the keys and the firmware from the same Switch.".localized)
            }
            needed = max(needed, generation)
        }
        guard needed <= keys.newestMasterKey else {
            throw ImportError.wrongFile(String(format: "This firmware is newer than your keys: it needs master key %02x, and your prod.keys go up to %02x. Dump prod.keys again from a Switch on this firmware version or later, add them, then add the firmware.".localized, needed, keys.newestMasterKey))
        }
        let registered = switchFirmwareFolder
        try? fm.removeItem(at: registered)
        try fm.createDirectory(at: registered.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.moveItem(at: staging, to: registered)
        var folder = registered
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
    }
}

/// Settings → System files: keys, BIOS and firmware from the player's own consoles, in one place.
struct SystemFilesView: View {
    @State private var importing: SystemFile?
    /// What the open picker is for. Kept apart from `importing`, which the picker clears as it closes, before its result arrives.
    @State private var target: SystemFile?
    @State private var working: SystemFile?
    @State private var message: String?
    @State private var revision = 0

    private let leftSystems: [GameSystem] = [.nintendoSwitch, .wiiu, .ps2]
    private let rightSystems: [GameSystem] = [.n3ds, .nds, .ps1, .saturn, .segaCD, .sega32x, .gba, .masterSystem, .gameGear, .pcEngine, .lynx, .arcade, .neoGeo, .neoGeoCD,
                                              .intellivision, .colecoVision, .atari5200, .atari7800, .pcfx, .pokemonMini, .msx, .c64, .amiga,
                                              .pet, .appleII, .atari8bit, .vic20, .zxSpectrum, .x1, .pc98, .plus4, .mac, .c128, .atariST,
                                              .channelF, .odyssey2, .superCassetteVision, .cd32, .naomi, .nes, .cdi, .creatiVision,
                                              .fmTowns, .bbcMicro, .commanderX16, .p2000t, .bk, .enterprise, .ti83]

    var body: some View {
        AdaptiveForm {
            Section {
                Text("Kestrel Lab never includes or downloads these files. Dump them from consoles you own, then add them here. Most games run without any of them.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(leftSystems, id: \.self) { section($0) }
            // The player's own Wii's NAND backup (Miis, saves, the Mii Channel): WiiSystemBackupView.
            WiiSystemSection()
            Section {
                ForEach(SystemFile.allCases.filter { $0.system == .vita }) { row($0) }
                NavigationLink { VitaSystemSettings() } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Firmware (optional)")
                        Text("Not needed: Kestrel Lab runs Vita games with built-in system services.").font(.caption).foregroundStyle(.secondary)
                    }
                }
            } header: { Text("PlayStation Vita") }
        } trailing: {
            ForEach(rightSystems, id: \.self) { section($0) }
        }
        .id(revision)
        .navigationTitle("System files")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: Binding(get: { importing != nil }, set: { if !$0 { importing = nil } }),
                      allowedContentTypes: target?.contentTypes ?? [.item],
                      allowsMultipleSelection: target?.allowsMultiple ?? false) { result in
            guard let file = target else { return }
            importing = nil
            guard case .success(let urls) = result, !urls.isEmpty else { return }
            working = file
            Task.detached(priority: .userInitiated) {
                let outcome: String?
                do { outcome = try file.install(urls) } catch { outcome = error.localizedDescription }
                await MainActor.run {
                    working = nil
                    message = outcome ?? String(format: "%@ %@ added.".localized, file.system.name, file.title.localized.lowercased())
                    revision += 1
                }
            }
        }
        .alert((message ?? "").localized, isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }

    private func section(_ system: GameSystem) -> some View {
        Section(system.name) {
            ForEach(SystemFile.allCases.filter { $0.system == system }) { row($0) }
            if system == .nintendoSwitch { SwitchGraphicsCacheButton(titleID: nil) }
        }
    }

    private func row(_ file: SystemFile) -> some View {
        let installed = file.installed
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(file.title.localized).font(.body.weight(.semibold))
                Spacer(minLength: 6)
                if working == file {
                    ProgressView().controlSize(.small)
                } else if !installed.isEmpty {
                    Label("Added", systemImage: "checkmark.circle.fill").labelStyle(.titleAndIcon)
                        .font(.caption.weight(.semibold)).foregroundStyle(Theme.v)
                } else {
                    Text(file.need == .required ? "Needed" : file.need == .recommended ? "Recommended" : "Optional")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(file.need == .required ? Theme.rose : .secondary)
                }
            }
            Text(file.detail.localized).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if !installed.isEmpty {
                Text(installed.joined(separator: ", ")).font(Theme.mono(11)).foregroundStyle(.secondary).lineLimit(2)
            }
            HStack(spacing: 10) {
                Button(installed.isEmpty ? "Add…" : "Replace…") { target = file; importing = file }
                    .buttonStyle(.bordered)
                if !installed.isEmpty {
                    Button("Remove", role: .destructive) { file.remove(); revision += 1 }
                        .buttonStyle(.bordered)
                }
            }
            .disabled(working != nil)
            .font(.subheadline)
        }
        .padding(.vertical, 4)
        .accessibilityIdentifier("systemFiles." + file.rawValue)
    }
}

/// Kestrel Lab: "Clear Switch graphics cache", for one game (Game settings) or every game (Settings › System files).
/// Shows the size first and asks before deleting; refused while a Switch game runs.
struct SwitchGraphicsCacheButton: View {
    /// The game's title id, or nil for every game.
    let titleID: UInt64?
    @State private var size: Int64?
    @State private var confirming = false
    @State private var message: String?

    private var sizeText: String { ByteCountFormatter.string(fromByteCount: size ?? 0, countStyle: .file) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("Graphics cache").font(.body.weight(.semibold))
                Spacer(minLength: 6)
                if let size { Text(ByteCountFormatter.string(fromByteCount: size, countStyle: .file)).font(.caption).foregroundStyle(.secondary) }
            }
            Text(titleID == nil
                 ? "Saved graphics pipelines, kept per game so games start without stutter. Clear them if a game stutters every time it starts; each game rebuilds its own once."
                 : "Saved graphics pipelines for this game. Clear them if it stutters every time it starts; it stutters once more while it rebuilds them.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button(titleID == nil ? "Clear Switch graphics cache" : "Clear this game’s graphics cache", role: .destructive) {
                if SwitchSession.engineRunning {
                    message = "Close the Switch game first. Its graphics cache is in use while it runs."
                } else {
                    confirming = true
                }
            }
            .buttonStyle(.bordered)
            .font(.subheadline)
            .disabled((size ?? 0) == 0)
        }
        .padding(.vertical, 4)
        .accessibilityIdentifier(titleID == nil ? "systemFiles.switchGraphicsCache" : "gamePreferences.switchGraphicsCache")
        .task { await refresh() }
        .confirmationDialog(String(format: (titleID == nil ? "Delete the Switch graphics cache of every game (%@)?" : "Delete this game’s graphics cache (%@)?").localized, sizeText),
                            isPresented: $confirming, titleVisibility: .visible) {
            Button("Clear", role: .destructive) {
                guard !SwitchSession.engineRunning else {
                    message = "Close the Switch game first. Its graphics cache is in use while it runs."
                    return
                }
                do {
                    try SwitchGraphicsCache.clear(titleID: titleID)
                    size = 0
                } catch {
                    message = error.localizedDescription
                }
            }
        } message: {
            Text("The next start stutters while the cache is rebuilt.")
        }
        .alert((message ?? "").localized, isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }

    private func refresh() async {
        let titleID = titleID
        size = await Task.detached(priority: .utility) { SwitchGraphicsCache.size(titleID: titleID) }.value
    }
}

/// What a prod.keys file can open: the NCA header key and the newest master key.
struct SwitchKeyInfo {
    let headerKey: [UInt8]
    let newestMasterKey: Int

    init?(url: URL) {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        var header: [UInt8]?
        var newest = -1
        for line in text.split(whereSeparator: \.isNewline) {
            let pair = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard pair.count == 2 else { continue }
            if pair[0] == "header_key", pair[1].count == 64 { header = Self.bytes(pair[1]) }
            if pair[0].hasPrefix("master_key_"), pair[1].count == 32, Self.bytes(pair[1]) != nil,
               let index = Int(pair[0].dropFirst("master_key_".count), radix: 16) {
                newest = max(newest, index)
            }
        }
        guard let header, header.count == 32, newest >= 0 else { return nil }
        headerKey = header
        newestMasterKey = newest
    }

    private static func bytes(_ hex: String) -> [UInt8]? {
        var out: [UInt8] = []
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2, limitedBy: hex.endIndex) ?? hex.endIndex
            guard let byte = UInt8(hex[index..<next], radix: 16) else { return nil }
            out.append(byte)
            index = next
        }
        return out
    }

    /// The master key an NCA is encrypted with, from its header (AES-128-XTS with the header key, 0x200-byte sectors,
    /// big-endian sector tweak). Nil when the header doesn't decrypt to "NCA3", that is, the keys don't fit.
    func keyGeneration(ofNCA url: URL) -> Int? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 0x400), data.count == 0x400 else { return nil }
        let sector = decryptSector(Array(data[0x200..<0x400]), index: 1)
        guard sector.count == 0x200, Array(sector[0..<4]) == Array("NCA3".utf8) else { return nil }
        let generation = max(Int(sector[0x06]), Int(sector[0x20]))
        return max(0, generation - 1)
    }

    private func decryptSector(_ cipher: [UInt8], index: UInt64) -> [UInt8] {
        let dataKey = Array(headerKey[0..<16]), tweakKey = Array(headerKey[16..<32])
        var tweak = [UInt8](repeating: 0, count: 16)
        for i in 0..<8 { tweak[15 - i] = UInt8((index >> (8 * UInt64(i))) & 0xff) }
        tweak = Self.aes(tweak, key: tweakKey, operation: CCOperation(kCCEncrypt))
        var plain: [UInt8] = []
        for block in stride(from: 0, to: cipher.count, by: 16) {
            var chunk = Array(cipher[block..<block + 16])
            for i in 0..<16 { chunk[i] ^= tweak[i] }
            chunk = Self.aes(chunk, key: dataKey, operation: CCOperation(kCCDecrypt))
            for i in 0..<16 { chunk[i] ^= tweak[i] }
            plain += chunk
            // Multiply the tweak by x in GF(2^128), little-endian.
            var carry: UInt8 = 0
            for i in 0..<16 {
                let next = tweak[i] >> 7
                tweak[i] = (tweak[i] << 1) | carry
                carry = next
            }
            if carry != 0 { tweak[0] ^= 0x87 }
        }
        return plain
    }

    private static func aes(_ input: [UInt8], key: [UInt8], operation: CCOperation) -> [UInt8] {
        var output = [UInt8](repeating: 0, count: 16)
        var moved = 0
        CCCrypt(operation, CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionECBMode), key, 16, nil, input, 16, &output, 16, &moved)
        return output
    }
}
