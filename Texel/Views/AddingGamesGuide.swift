import SwiftUI

/// Settings → Adding games: which files each console takes, and which need keys, a BIOS or firmware.
/// The facts here were checked on an iPhone 18 Pro (28 Nov 2026); keep them in step with `SystemFile` and `RomIdentifier`.
struct AddingGamesGuide: View {
    @Environment(AppModel.self) private var app

    private struct Console: Identifiable {
        let system: GameSystem
        let files: String
        let needs: String
        var id: GameSystem { system }
    }

    private let consoles: [Console] = [
        Console(system: .nintendoSwitch, files: "NSP, XCI, NRO; compressed NSZ, XCZ", needs: "Your prod.keys for NSP and XCI games. Firmware helps games that use the Switch's keyboard, Mii or system fonts; it has to be from a version your keys can open."),
        Console(system: .wiiu, files: "WUA, installed game folders, RPX, WUD, WUX", needs: "Nothing for WUA files and installed folders: they're already decrypted. WUD and WUX disc images need your keys.txt."),
        Console(system: .ps2, files: "ISO, CHD, CSO, CISO, ZSO, ISZ, BIN/CUE, MDF, NRG, IMG, ELF, M3U", needs: "A BIOS from your own PS2 (a 4 MB .bin file). ZSO, NRG, MDF and IMG open only with it; ISZ and BIN/CUE always use the engine that runs without one."),
        Console(system: .vita, files: "VPK, decrypted game folders (also in ZIP or 7z)", needs: "Nothing: Kestrel Lab has the Vita's system services built in. Encrypted store packages can't be installed yet."),
        Console(system: .wii, files: "RVZ, WBFS, ISO, WIA, GCZ, CISO, WAD, DOL, ELF", needs: "Nothing."),
        Console(system: .gamecube, files: "RVZ, ISO, GCM, GCZ, CISO, WIA, TGC, DOL, ELF. Multi-disc games: add every disc together", needs: "Nothing."),
        Console(system: .n3ds, files: "3DS, CCI, CIA, CXI, 3DSX, APP, ELF, AXF, BCCI, BCXI; compressed Z3DSX, ZCCI, ZCXI", needs: "Nothing for decrypted games. Encrypted ones need your aes_keys.txt."),
        Console(system: .psp, files: "ISO, CSO, PBP, CHD, ELF", needs: "Nothing."),
        Console(system: .ps1, files: "BIN/CUE, CHD, PBP, ISO, IMG, MDF/MDS, TOC, CBN, EXE, M3U for multi-disc", needs: "Nothing. A BIOS from your console helps a few games."),
        Console(system: .saturn, files: "BIN/CUE, CHD, ISO, CCD/IMG, MDS/MDF, TOC, M3U for multi-disc", needs: "Nothing. A BIOS from your own Saturn runs games on a more accurate engine and lets multi-disc games change discs. TOC files need it; ISO and MDS always use the other engine."),
        Console(system: .nds, files: "NDS, DSI, IDS", needs: "Nothing. The original BIOS and firmware help a few games."),
        Console(system: .n64, files: "Z64, N64, V64, BIN", needs: "Nothing."),
        Console(system: .gba, files: "GBA", needs: "Nothing."),
        Console(system: .gbc, files: "GBC", needs: "Nothing."),
        Console(system: .gb, files: "GB, SGB", needs: "Nothing."),
        Console(system: .snes, files: "SFC, SMC, FIG, SWC, BS (Satellaview)", needs: "Nothing."),
        Console(system: .nes, files: "NES, FDS, UNF, UNIF", needs: "Nothing."),
        Console(system: .genesis, files: "MD, GEN, SMD, BIN", needs: "Nothing."),
        Console(system: .ngp, files: "NGP, NGC, NGPC, NPC", needs: "Nothing."),
        Console(system: .wonderSwan, files: "WS, WSC, PC2", needs: "Nothing."),
        Console(system: .virtualBoy, files: "VB, VBOY, BIN", needs: "Nothing. Games show flat, one eye's picture, in the console's red."),
        Console(system: .lynx, files: "LNX, LYX, O (BLL homebrew)", needs: "Nothing. A boot ROM from your own Lynx (lynxboot.img) is used when you add it."),
        Console(system: .jaguar, files: "J64, JAG, ROM, ABS, COF, BIN, Jaguar CD as BIN/CUE or CHD",
                needs: "Nothing: the engine has its own stand-in BIOS. Cartridges only, not the Jaguar CD. The keypad is the keypad button at the top of the screen."),
        Console(system: .atari2600, files: "A26, BIN", needs: "Nothing."),
        Console(system: .pcEngine, files: "PCE; BIN/CUE, CHD, CCD/IMG, TOC for CD-ROM² games", needs: "Nothing for HuCards. CD-ROM² games need a System Card from your own console (syscard3.pce)."),
        Console(system: .segaCD, files: "BIN/CUE, CHD, ISO, M3U", needs: "Nothing: the engine has its own stand-in BIOS. Its Sega CD support is still incomplete, so some games may not work."),
        Console(system: .sega32x, files: "32X", needs: "The 32X BIOS from your own console: 32X_M_BIOS.bin and 32X_S_BIOS.bin (32X_G_BIOS.bin is optional). Add them in Settings › System files. Runs on BlastEm, which needs a recent iPhone for full speed."),
        Console(system: .masterSystem, files: "SMS, BIN, ROM", needs: "Nothing. A BIOS from your own Master System shows the Sega logo first."),
        Console(system: .gameGear, files: "GG, BIN, ROM", needs: "Nothing. A BIOS from your own Game Gear shows the Sega logo first."),
        Console(system: .sg1000, files: "SG, MV (Othello Multivision), BIN, ROM", needs: "Nothing."),
        Console(system: .neoGeo, files: "NEO (TerraOnion's format), or a MAME Neo Geo set (mslug.zip) moved here from Arcade with Change system",
                needs: "aes.zip (home console) or neogeo.zip (arcade) from your own system, MAME's BIOS sets. A MAME set is turned into a .neo the first time it starts; a clone also needs its parent set."),
        Console(system: .neoGeoCD, files: "BIN/CUE, CHD", needs: "neocdz.zip from your own Neo Geo CDZ (MAME's BIOS set)."),
        Console(system: .arcade, files: "MAME ROM sets: ZIP or 7z, kept zipped and named as MAME names them (sf2.zip). Sets must match MAME 0.289",
                needs: "A clone needs its parent set, and some games a BIOS or device set (neogeo.zip, qsound_hle.zip). Add those with the games; they are kept for every arcade game. A MAME set from a board this build doesn't include yet is named when you add it, not imported."),
        Console(system: .intellivision, files: "INT, ROM, BIN",
                needs: "exec.bin and grom.bin from your own console. The keypad is the keypad button at the top of the screen."),
        Console(system: .colecoVision, files: "COL, CV, ROM, BIN, DDP (ADAM data packs)",
                needs: "The BIOS from your own console (colecovision.rom, 8 KB). The keypad is the keypad button at the top of the screen."),
        Console(system: .atari5200, files: "A52, BIN",
                needs: "Nothing: the engine has a free stand-in BIOS. The BIOS from your own 5200 (5200.rom) runs every game. The keypad is the keypad button at the top of the screen."),
        Console(system: .atari7800, files: "A78, BIN, CDF", needs: "Nothing."),
        Console(system: .pcfx, files: "BIN/CUE, CCD/IMG, TOC, CHD (a CHD taken for the PC Engine can be moved here with Change system)",
                needs: "The BIOS from your own PC-FX (pcfx.rom, 1 MB)."),
        Console(system: .pokemonMini, files: "MIN", needs: "Nothing: the engine has a free BIOS."),
        // MARK: Home computers
        Console(system: .msx, files: "ROM, MX1, MX2, RI cartridges; DSK disks; CAS tapes; M3U for several disks",
                needs: "Nothing for cartridges: they run on C-BIOS, a free MSX BIOS. Disks and tapes need an MSX2+ BIOS from your own computer (MSX2P.rom, MSX2PEXT.rom, PANASONICDISK.rom). Type with the keyboard button at the top of the screen or a hardware keyboard."),
        Console(system: .c64, files: "D64, D71, D81, G64, G41, X64, NIB, D80, D82, D2M, D4M disks (also compressed: D6Z, D7Z, D8Z, G6Z, G4Z, X6Z, NBZ); T64, TAP tapes; PRG, P00 programs; CRT, BIN, TCRT cartridges; M3U for several disks",
                needs: "Your own C64 ROMs: the KERNAL, BASIC and character ROMs, and the 1541 drive ROM for disks (Kestrel Lab doesn't include them). The joystick is in port 2; a game that wants port 1 can switch it in the game's controller settings. Games save to their own copy of the disk."),
        Console(system: .amiga, files: "ADF, ADZ, DMS, FDI floppies; HDF, HDZ hard disks; LHA (WHDLoad); M3U for several disks",
                needs: "Nothing: games start on AROS, a free Kickstart. Some games need a real one: Kickstart 1.3 (kick34005.A500) or 3.1 (kick40068.A1200) from your own Amiga. Drag on the picture to move the mouse, tap to click."),
        Console(system: .dos, files: "ZIP of the game's folder (or the same renamed DOSZ); IMA, IMG floppy and VHD hard disk images; ISO, CUE, CHD discs; JRC PCjr cartridges",
                needs: "Nothing. Drag on the picture to move the mouse, tap to click. A ZIP taken for another console can be moved here with Change system."),
        // MARK: Game engines
        Console(system: .scummvm, files: "The game's folder, or a ZIP of it: the files from your own copy of the game (MONKEY.000 and MONKEY.001, RESOURCE.MAP and RESOURCE.00x, SKY.DSK and so on). Kestrel Lab knows most games by their files; for one it doesn't, add a text file named game.scummvm holding ScummVM's id for it (monkey, sky, queen)",
                needs: "Nothing. Tap the picture to click, tap with two fingers (or hold) to right-click, drag to drag. The keyboard button at the top of the screen types. Start opens ScummVM's menu, where games save and load. Beneath a Steel Sky, Flight of the Amazon Queen, Lure of the Temptress and Drascula are free to download from scummvm.org. Kestrel Lab carries ScummVM's classic adventure engines (LucasArts, Sierra, Revolution, Westwood, Adventure Soft, Coktel, Discworld and more), not its newer 3D ones."),
        Console(system: .doom, files: "WAD: DOOM.WAD, DOOM2.WAD, PLUTONIA.WAD, TNT.WAD, HERETIC.WAD, HEXEN.WAD from your own copy, or Freedoom's freedoom1.wad and freedoom2.wad (a free game from freedoom.github.io). Add-on WADs go in one folder or ZIP with the WAD of the game they need",
                needs: "Nothing: PrBoom's own data is included. The left stick moves, the right stick turns; R2 fires. Save from the game's menu, or with R (quick save) and L (quick load)."),
        Console(system: .quake, files: "The Quake folder, or a ZIP of it, with id1/pak0.pak (and pak1.pak from the full game), or pak0.pak on its own (the shareware episode)",
                needs: "Nothing. The left stick moves, the right stick looks; R2 fires and L2 jumps. Save from the game's menu."),
        Console(system: .wolf3d, files: "The game's folder, or a ZIP of it: the .WL6 files (Wolfenstein 3D; .WL1 shareware), .SOD (Spear of Destiny; .SDM demo) or .N3D (Super 3-D Noah's Ark)",
                needs: "Nothing. Save from the game's menu."),
        Console(system: .caveStory, files: "The game's folder, or a ZIP of it: Doukutsu.exe and its data folder (the freeware game, from your own download)",
                needs: "Nothing. The game saves on its own."),
        Console(system: .rpgMaker, files: "An RPG Maker 2000 or 2003 game's folder, or a ZIP of it, with RPG_RT.ldb inside",
                needs: "Nothing for games that bring all their files. A game made for the RPG Maker runtime package (RTP) shows missing pictures and sounds without it; Kestrel Lab doesn't include it. Games save in their own folder."),
        Console(system: .pet, files: "D64, D80, D82, G64 disks; T64, TAP tapes; PRG, P00 programs; M3U for several disks",
                needs: "Your own PET ROMs: BASIC 4, KERNAL 4, the 80-column editor and character ROMs (Kestrel Lab doesn't include them), and the 2031 drive ROM for disks. Games run on a PET 8032."),
        Console(system: .appleII, files: "DSK, DO, PO, NIB, WOZ floppies; 2MG, HDV hard disks; M3U for several disks",
                needs: "Your own Apple IIe Enhanced ROMs (Apple2e_Enhanced.rom and Apple2e_Enhanced_Video.rom) and the Disk II ROM (DISK2.rom). An Apple II Plus can be picked per game. Games save to their own copy of the disk."),
        Console(system: .atari8bit, files: "ATR, XFD, ATX, DCM disks; XEX programs; CAR cartridges; CAS tapes; M3U for several disks",
                needs: "Nothing: games start on Altirra's free OS and BASIC. Atari's own ROMs from your computer (ATARIXL.ROM, ATARIOSB.ROM, ATARIBAS.ROM) help the few games that need them. Start, Select and Option are on the pad and the keyboard."),
        Console(system: .vic20, files: "D64 disks; T64, TAP tapes; PRG programs; CRT cartridges; M3U for several disks",
                needs: "Your own VIC-20 ROMs: KERNAL, BASIC and character ROMs, and the 1541 drive ROM for disks (Kestrel Lab doesn't include them). Memory expansions are added for the programs that need them."),
        Console(system: .zx81, files: "P, T81 tapes; TZX",
                needs: "Nothing: the ZX81's ROM is included. Type on the ZX81's own keyboard at the top of the screen."),
        Console(system: .zxSpectrum, files: "TZX, TAP tapes; Z80, SNA, SZX snapshots; RZX recordings; DSK (+3), TRD, SCL (TR-DOS) disks; DCK cartridges",
                needs: "Nothing: the Spectrum's ROMs are included, and tapes load by themselves. TR-DOS disks need the Pentagon's ROMs and TR-DOS from your own (128p-0.rom, 128p-1.rom, trdos.rom). The joystick is a Kempston; pick Sinclair or Cursor per game."),
        Console(system: .x1, files: "2D, D88, DX1, TFD, 2HD, HDM, XDF, DUP floppies",
                needs: "The IPL ROM from your own Sharp X1 (IPLROM.X1)."),
        Console(system: .pc98, files: "FDI, D88, D98, HDM, XDF, NFD, FDD floppies; HDI, NHD, THD hard disks; M3U for several disks",
                needs: "Nothing: games can start on a simulated BIOS. The font from your own PC-98 (font.rom) is recommended for text, and bios.rom, itf.rom and sound.rom help more games run."),
        Console(system: .amstradCPC, files: "DSK disks; CDT tapes; SNA snapshots; CPR cartridges (CPC Plus); M3U for several disks",
                needs: "Nothing: the CPC's ROMs are included, and disks start by themselves. Pick a CPC 464, 664 or 6128 Plus per game."),
        Console(system: .plus4, files: "D64 disks; T64, TAP tapes; PRG programs; CRT cartridges; M3U for several disks",
                needs: "Your own Plus/4 ROMs: KERNAL, BASIC and the two 3-plus-1 ROMs, and the 1541 drive ROM for disks (Kestrel Lab doesn't include them)."),
        Console(system: .mac, files: "DSK, IMG, HVF disk images (with System 6 or 7 on one of them)",
                needs: "The ROM of a Macintosh II from your own Mac (MacII.ROM, 256 KB). Drag on the picture to move the mouse, tap to click. Command is ⌘ on the keyboard."),
        Console(system: .c128, files: "D64, D71, D81 disks; T64, TAP tapes; PRG programs; CRT cartridges; M3U for several disks",
                needs: "Your own C128 ROMs (KERNAL, BASIC low and high, character), the C64 BASIC and KERNAL (the ones added for the C64 are used) and the 1571 drive ROM for disks."),
        Console(system: .atariST, files: "ST, MSA, STX, DIM floppies (also in a ZIP); M3U for several disks",
                needs: "Nothing: games start on EmuTOS, a free TOS included with Kestrel Lab. A TOS from your own ST runs the few games EmuTOS doesn't. Pick an STE per game. Drag on the picture to move the mouse, tap to click. IPF disks can't be opened."),
        // MARK: The third batch
        Console(system: .channelF, files: "CHF, BIN", needs: "Both BIOS ROMs from your own Channel F (sl31253.bin and sl31254.bin). Start switches the controller to the console's own four buttons."),
        Console(system: .odyssey2, files: "BIN (recognised by its checksum; otherwise pick Odyssey² with Change system)",
                needs: "The BIOS from your own console (o2rom.bin, 1 KB). Select shows the console's keyboard on the picture."),
        Console(system: .gameAndWatch, files: "MGW (the packages made from MAME's artwork and simulations)", needs: "Nothing. Game A, Game B and Time are between the grips."),
        Console(system: .vectrex, files: "VEC, BIN", needs: "Nothing: the engine includes the Vectrex's own system ROM, which its owners allow to be shared freely."),
        Console(system: .superCassetteVision, files: "CART, BIN, ROM", needs: "The BIOS from your own console (upd7801g.s01, 4 KB)."),
        Console(system: .superGrafx, files: "SGX, and the SuperGrafx games kept as PCE (recognised by checksum)", needs: "Nothing. PC Engine games stay on the PC Engine."),
        Console(system: .supervision, files: "SV, BIN", needs: "Nothing."),
        Console(system: .megaDuck, files: "DUCK, BIN", needs: "Nothing."),
        Console(system: .cd32, files: "BIN/CUE, ISO, CHD, CCD, NRG, MDS (a CHD may be taken for the Neo Geo CD: move it here with Change system)",
                needs: "The CD32's Kickstart and extended ROM from your own CD32 (kick40060.CD32 and kick40060.CD32.ext)."),
        Console(system: .naomi, files: "MAME ROM sets (ZIP or 7z, named as MAME names them); GD-ROM games also need their CHD disc image (gdl-0001.chd)",
                needs: "naomi.zip from your own board (naomi2.zip for NAOMI 2 games), MAME's BIOS set. A clone needs its parent set. Light-gun games aim with a finger on the picture."),
        Console(system: .atomiswave, files: "MAME ROM sets (ZIP or 7z, named as MAME names them)", needs: "awbios.zip from your own board, MAME's BIOS set."),
        // Fantasy consoles
        Console(system: .pico8, files: "P8, P8.PNG carts", needs: "Nothing. Runs on fake-08, a free PICO-8 compatible engine, so a few carts may not work."),
        Console(system: .tic80, files: "TIC", needs: "Nothing."),
        Console(system: .wasm4, files: "WASM", needs: "Nothing."),
        Console(system: .lowResNX, files: "NX", needs: "Nothing."),
        Console(system: .arduboy, files: "HEX, ARDUBOY", needs: "Nothing."),
        Console(system: .uzebox, files: "UZE", needs: "Nothing."),
        Console(system: .vircon32, files: "V32", needs: "Nothing: the engine includes Vircon32's free BIOS."),
        Console(system: .lutro, files: "LUTRO, LOVE", needs: "Nothing."),
        Console(system: .chip8, files: "CH8, SC8 (SUPER-CHIP), XO8 (XO-CHIP)", needs: "Nothing. The hex keypad is spread over the pad: the d-pad is 5, 7, 8 and 9."),
        // The fourth batch.
        Console(system: .cdi, files: "CHD, BIN/CUE, ISO, M3U",
                needs: "The BIOS from your own CD-i player (cdi200.rom, or cdi220b.rom for PAL, 512 KB). Films and Digital Video games also need vmpega.rom. The d-pad moves the pointer."),
        Console(system: .creatiVision, files: "ROM, BIN (pick CreatiVision with Change system)", needs: "The BIOS from your own console (bioscv.rom, 2 KB)."),
        Console(system: .myVision, files: "MYV", needs: "Nothing."),
        Console(system: .vmu, files: "VMS, DCI", needs: "Nothing: VMU games run without the VMU's own BIOS."),
        Console(system: .hyperScan, files: "BIN/CUE, ZIP (pick HyperScan with Change system)", needs: "Nothing: the engine starts discs without the console's BIOS."),
        Console(system: .playdia, files: "BIN/CUE, ISO, ZIP (pick Playdia with Change system)", needs: "Nothing."),
        Console(system: .microW8, files: "UW8", needs: "Nothing."),
        Console(system: .gameTank, files: "GTR", needs: "Nothing."),
        Console(system: .uxn, files: "ROM (pick Uxn with Change system)", needs: "Nothing. Programs that need a mouse or keyboard won't be playable with the pad."),
        // The extras batch.
        Console(system: .fmTowns, files: "CUE, CHD, ISO discs; D77, D88, HDM, XDF, MFM floppies; M3U for several discs",
                needs: "Your own FM Towns ROMs: FMT_SYS.ROM, FMT_DOS.ROM, FMT_FNT.ROM and FMT_DIC.ROM (Kestrel Lab doesn't include them). Drag on the picture to move the mouse."),
        Console(system: .bbcMicro, files: "SSD, DSD discs", needs: "Your own BBC Micro ROMs: MOS 1.20, BASIC II and the 1770 DFS (os12.rom, basic2.rom, dfs226.rom). Discs start by themselves."),
        Console(system: .commanderX16, files: "PRG programs, IMG SD card images, CRT cartridges (pick Commander X16 with Change system)",
                needs: "rom.bin from an x16-rom release you downloaded yourself (it isn't all free software, so Kestrel Lab doesn't include it)."),
        Console(system: .pcXT, files: "IMG bootable floppy or hard disk images (pick IBM PC/XT with Change system)",
                needs: "Nothing: the engine has its own free BIOS. The disk has to boot by itself (a DOS of your own, or FreeDOS)."),
        Console(system: .p2000t, files: "CAS tapes (pick Philips P2000T with Change system)", needs: "Your own P2000T monitor ROM and BASIC cartridge (P2000ROM.bin, BASIC.bin)."),
        Console(system: .bk, files: "BIN programs, IMG, DSK, BKD disks (pick Elektronika BK with Change system)",
                needs: "Your own BK ROMs: MONIT10.ROM with FOCAL10.ROM (BK-0010) or BASIC10.ROM (BK-0010.01); the disk models need DISK_327.ROM. Pick the model per game."),
        Console(system: .enterprise, files: "TAP, DTF tapes; COM, TRN, 128 programs; IMG, DSK disks",
                needs: "Your own Enterprise ROMs: EXOS 2.1 and IS-BASIC 2.1 (exos21.rom, basic21.rom), and EXDOS (exdos13.rom) for disks."),
        Console(system: .cassetteVision, files: "BIN777 programs with their PTN777 pattern file beside them", needs: "Nothing."),
        Console(system: .ti83, files: "8XP, 8XK, 8XG programs, apps and groups",
                needs: "The ROM from your own TI-83 or TI-83 Plus. Tap the calculator's keys on the picture."),
        Console(system: .dice, files: "DMY launchers (the games with no ROM: Pong, Breakout and more, added with Add the free games); ZIP for the games that have ROMs",
                needs: "Nothing for the games with no ROM. The few with ROMs need MAME's ROM set from your own board."),
        Console(system: .doom3, files: "The Doom 3 folder, or a ZIP of it, with base/pak000.pk4 to pak004.pk4 (and d3xp for Resurrection of Evil)",
                needs: "Nothing. The left stick moves, the right stick looks; R2 fires. Save from the game's menu."),
        Console(system: .quake2, files: "The Quake II folder, or a ZIP of it, with baseq2/pak0.pak (xatrix, rogue or zaero beside it for the mission packs)",
                needs: "Nothing. Pick a mission pack per game in Game settings. The left stick moves, the right stick looks; R2 fires. Save from the game's menu."),
        Console(system: .freeGames, files: "Mr. Boom, Jump 'n Bump, Craft and 2048, built into Kestrel Lab: tap Add the free games", needs: "Nothing."),
        Console(system: .gameMusic, files: "NSF, NSFE, SPC, GBS, HES, KSS, AY, SAP, GYM, VGM, VGZ", needs: "Nothing. L and R change tracks."),
        Console(system: .iphoneOS, files: "Your own unencrypted IPA files of iPhone OS 2 to 4 apps and games (2008 to 2011)",
                needs: "Nothing. Play by touching the game; press the Home button on the screen to come back."),
    ]

    /// Consoles Kestrel Lab can't run yet, and why, so players know they aren't missing a setting.
    private static let notYet: [(String, String)] = [
        ("3DO", "The only 3DO emulator includes code whose licence doesn't allow commercial use, so it can't ship in Kestrel Lab."),
    ]

    var body: some View {
        AdaptiveForm {
            Section {
                step(1, "Make a copy of a game you own", "Dump your own discs and cartridges. Kestrel Lab doesn't include or download games.")
                step(2, "Put it in Files", String(format: "On this %@, in iCloud Drive, or another Files location. ZIP and 7z files work too.".localized, UIDevice.current.model))
                step(3, "Tap + in the library", "Choose Add games, BIOS & manuals, pick one or more files, and Kestrel Lab files each one under its console with its artwork. When a file type is shared by several consoles and the file doesn't say which it is for, the game shows Check the console: pick the right one from its console menu.")
            } header: {
                Text("Adding a game")
            }
            Section {
                Button {
                    // Add games opens from the library, so Settings closes first.
                    let launchers = FreeGames.launchers()
                    app.showSettings = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { app.importGames(launchers) }
                } label: {
                    Label("Add the free games", systemImage: "gift")
                }
            } footer: {
                Text("Mr. Boom, Jump 'n Bump, Craft, 2048 and DICE's discrete-logic games (Pong, Breakout and more) are free software built into Kestrel Lab. This adds them to the library.")
            }
            Section {
                NavigationLink { SystemFilesView() } label: { Label("System files", systemImage: "key") }
            } footer: {
                Text("Keys, BIOS and firmware come from your own consoles. Only Switch games and PS2 games always need them.")
            }
            Section {
                Label("HD texture packs", systemImage: "photo.stack")
            } footer: {
                Text("N64, GameCube, Wii, PS2, PSP and 3DS games can use HD texture packs you supply. Put them in Files › Kestrel Lab › Texture Packs, in the console's folder (its Read me says how to name them), or use Add HD texture pack in a game's Game settings. Then turn on HD textures there.")
            }
        } trailing: {
            Section("What each console takes") {
                ForEach(consoles) { console in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(console.system.name).font(.body.weight(.semibold))
                            Spacer()
                            Text(console.files.localized).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
                        }
                        Text(console.needs.localized)
                            .font(.caption)
                            .foregroundStyle(console.needs == "Nothing." ? .secondary : .primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 2)
                }
            }
            Section {
                ForEach(Self.notYet, id: \.0) { name, reason in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(name.localized).font(.body.weight(.semibold))
                        Text(reason.localized).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 2)
                }
            } header: {
                Text("Not available yet")
            } footer: {
                Text("Each can be added once an emulator with a suitable licence exists.")
            }
        }
        .navigationTitle("Adding games")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func step(_ number: Int, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(.headline)
                .foregroundStyle(Theme.graphite)
                .frame(width: 26, height: 26)
                .background(Theme.v, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title.localized).font(.body.weight(.semibold))
                Text(detail.localized).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}
