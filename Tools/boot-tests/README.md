# Core boot tests

`.github/workflows/boot-tests.yml` boots a small, freely licensed test program on each libretro core and fails when a
core stops working. It runs on pushes to `app` and on pull requests that touch `Cores/`, the core build scripts and
patches, or these files, and by hand (Actions > Core boot tests > Run workflow, optionally with a list of test ids).
It is a separate workflow from `app.yml`, so it never holds up a TestFlight build.

## How it works

- Every `Cores/*_libretro.xcframework` holds an `ios-arm64-simulator` slice next to the device slice, built by the same
  script from the same pinned sources and patches. The test runs that slice: nothing is rebuilt, and what is tested
  is what was committed.
- `boot_runner.m` is a small headless libretro frontend built for the iOS Simulator (`build_runner.sh`). `run.py`
  boots a simulator and starts the runner once per test with `xcrun simctl spawn`, so a crash fails one test only.
- The runner answers the core the way the app does (`EmulatorSession.swift`, `LibretroHost.swift`,
  `OpenGLRender.swift`): core options v2 with the app's presets (from `tests.json`), OpenGL ES 3 in an offscreen
  framebuffer for cores that ask for it, and for tests marked `vulkan` the app's own Vulkan half
  (`Texel/Emulation/HardwareRender/TexelHardwareRender.c`, compiled in unchanged) on the MoltenVK simulator slice,
  presenting into an off-screen Metal layer whose captured pictures are checked.
- Per test it loads the program, runs 300 frames (more for CD systems), then saves a state, runs 60 frames, loads the
  state and runs the same 60 frames again.

Checks (see `tests.json`; `require` lists the ones that fail the job for a test):

| Check | Meaning |
|---|---|
| loaded | `retro_load_game` returned true (and the GL context, if asked for, was made) |
| frames | the core delivered pictures |
| picture | the last picture has at least two colours (not a blank screen) |
| audio | the core delivered audio samples |
| tone | some audio was not silence (only for programs known to play sound at once) |
| state | `retro_serialize` and `retro_unserialize` both succeeded |
| state_same | after loading the state, the next 60 pictures repeat exactly |

The job summary shows a table of every check, the emulated speed, and any app option preset the core no longer
offers (that usually means an option was renamed). The `boot-results` artifact has each test's last picture
(`last-frame.png`), its log, and `results.json`.

## Running it on a Mac

```sh
Tools/boot-tests/build_runner.sh build/boot_runner
udid=$(xcrun simctl create boot-tests "iPhone 16" ) && xcrun simctl boot "$udid"
python3 Tools/boot-tests/run.py --runner build/boot_runner --udid "$udid" --only nes,gb
```

## Adding a test

1. Put the program in `content/` (gzip it with `gzip -9n` if it compresses well; `run.py` unpacks `.gz`). Only
   programs whose licence allows committing them: public domain, CC0, MIT/BSD/zlib, GPL. Never commercial games, BIOS
   or firmware. Record it in the table below.
2. Add an entry to `tests.json`: the core's framework name, `fullpath` if the core is in
   `LibretroCore.Kind.needsFullPath`, the option presets from `optionDefaults`, and the checks to require. A new test
   can start with `"allow_fail": true` until it has passed once.

## Test programs

| File | System | Program | Source | Licence |
|---|---|---|---|---|
| `nes-240pee.nes.gz` | NES | 240p Test Suite (NES port) v0.23 by Damian Yerrick | https://github.com/pinobatch/240p-test-mini/releases/tag/v0.23 (`240pee.nes`) | GPL-2.0-or-later |
| `gb-240p.gb.gz` | Game Boy | 144p Test Suite v0.23 by Damian Yerrick | same release (`gb240p.gb`) | GPL-2.0-or-later |
| `gba-240pee_mb.gba.gz` | GBA | 160p Test Suite v0.23 by Damian Yerrick | same release (`240pee_mb.gba`) | GPL-2.0-or-later |
| `snes-240psuite.sfc.gz` | SNES | 240p Test Suite 1.03 by Artemio Urbina | https://sourceforge.net/projects/testsuite240p/files/OldFiles/SNES_SFC/240pSuite-SNES-1.03.zip (source: https://github.com/ArtemioUrbina/240pTestSuite) | GPL-2.0-or-later |
| `md-240psuite.bin.gz` | Genesis | 240p Test Suite 1.21 by Artemio Urbina | https://sourceforge.net/projects/testsuite240p/files/OldFiles/Sega_Genesis-MegaDrive-SegaCD_MegaCD/240pSuite-GenesisMD-1.21.zip | GPL-2.0-or-later |
| `segacd-240psuite.iso.gz`, `segacd-240psuite.cue` | Sega CD | 240p Test Suite 1.21 (Sega CD, USA data track; the cue is ours and leaves out the two audio tracks) | https://sourceforge.net/projects/testsuite240p/files/OldFiles/Sega_Genesis-MegaDrive-SegaCD_MegaCD/240pSuite-SegaCD-1.21.zip | GPL-2.0-or-later |
| `pce-240psuite.pce.gz` | PC Engine | 240p Test Suite 1.10 (HuCard) by Artemio Urbina | https://sourceforge.net/projects/testsuite240p/files/OldFiles/PCE-TG16-SCD/240pSuite_1.10_HuCard.zip | GPL-2.0-or-later |
| `dc-240psuite.cdi.gz` | Dreamcast | 240p Test Suite 1.25 (PVR) by Artemio Urbina | https://sourceforge.net/projects/testsuite240p/files/OldFiles/Dreamcast/240p-DC-PVR-1.25.zip | GPL-2.0-or-later |
| `n64-libdragon-rdpqdemo.z64.gz` | N64 | libdragon example `rdpqdemo` (with libdragon's own open IPL3 boot code) | `roms` artifact of libdragon's CI for commit 881a157c61aed6418dd28e0b03880dcdb9a7eb55 (https://github.com/DragonMinded/libdragon) | Unlicense (public domain) |
| `n3ds-yahtzee3ds.3dsx.gz` | 3DS | Yahtzee3DS v1.0.1 by LiquidFenrir | https://github.com/LiquidFenrir/Yahtzee3DS/releases/tag/v1.0.1 (`Yahtzee3DS.3dsx`) | GPL-3.0 |
| `ws-144p-test.wsc.gz` | WonderSwan Color | 144p Test Suite for WS v0.2.4 by asie | https://github.com/asiekierka/240p-test-ws/releases/tag/v0.2.4 (`144p-test-ws.wsc`) | GPL-3.0 |
| `gc-240psuite.dol.gz` | GameCube | 240p Test Suite 1.10b (GameCube) by Artemio Urbina | https://sourceforge.net/projects/testsuite240p/files/OldFiles/Gamecube/GameCube-240pSuite-1.10b.zip | GPL-2.0-or-later |
| `ps1-animated-triangle.exe.gz` | PS1 | `gpu/animated-triangle` from ps1-tests build-158 by Jakub Czekański | https://github.com/JaCzekanski/ps1-tests/releases/tag/build-158 (`tests.zip`) | MIT |
| `jaguar-jag_ball.j64.gz` | Atari Jaguar | `jag_ball` from JaguarDemos by Bastian Schick (42Bastian), the demo Virtual Jaguar's own CI boots under its HLE BIOS | https://codeberg.org/42Bastian/JaguarDemos at commit 36afa5572757471470b7a12ff1d856648d47591f (`jag_ball/jag_ball.j64`, source `jag_ball_68k.S` beside it) | Unlicense (public domain; asks for credit), in `content/LICENSE-JaguarDemos-Unlicense.txt` |
| `stripes.a26`, `stripes.sms`, `stripes.nds.gz` | Atari 2600, Master System, DS | colour stripes (and a tone on 2600 and Master System), written for these tests | `content/make_homebrew.py` (the source) | CC0-1.0 |
| `stripes.a78.gz`, `stripes.a52.gz`, `blank.min.gz` | Atari 7800, Atari 5200, Pokémon Mini | colour stripes and a tone (7800, 5200); an empty cartridge on which PokeMini's free BIOS shows its logo (Pokémon Mini), written for these tests | `content/make_homebrew.py` (the source) | CC0-1.0 |
| `stripes-msx.rom`, `stripes-c64.prg`, `stripes-amiga.adf.gz`, `stripes-dos.zip` | MSX (on C-BIOS), Commodore 64, Amiga (on AROS), DOS | colour stripes and text (and a SID tone on the C64), written for these tests | `content/make_computers.py` (the source; the ADF is committed gzipped) | CC0-1.0 |
| `scummvm-launcher.scummvm` | ScummVM | a ScummVM hook file naming no installed game, so the core opens its own launcher | written for these tests | CC0-1.0 |
| `stripes-vic20.prg`, `stripes-c128.prg`, `stripes-plus4.prg`, `stripes-pet.prg`, `stripes-spectrum.z80.gz`, `stripes-cpc.sna.gz`, `stripes-atari8bit.xex`, `stripes-atarist.st.gz`, `blank-pc98.d88`, `blank-apple2.dsk.gz` | VIC-20, C128, Plus/4, PET (the player's ROMs, so allowed to fail), ZX Spectrum, Amstrad CPC, Atari 8-bit (Altirra OS), Atari ST (EmuTOS, copied in as `tos.img` with `system_files`), PC-98 (an empty floppy on the simulated BIOS), Apple II (an empty disk on zero-filled stand-ins for the player's ROMs, `blank_system_files`: it checks the core starts) | stripes and tones written for these tests | `content/make_computers.py` | CC0-1.0 |

The GPL programs are unchanged binaries from their authors' releases; their complete source is at the linked
repositories (240p-test-mini at tag v0.23; 240pTestSuite on GitHub), and the GPL text is in
`content/LICENSE-240p-GPL-2.0.txt`. The ps1-tests licence is in `content/LICENSE-ps1-tests-MIT.txt`.

## Not covered yet, and how to extend

- **Game engines**: ScummVM is tested on its launcher (no game). PrBoom, TyrQuake, ECWolf, NXEngine and EasyRPG Player
  have no test: each needs a whole game's data (an IWAD with maps, textures and sprites; Quake's compiled progs.dat
  and pak; Wolfenstein's VSWAP and maps; Cave Story's Doukutsu.exe; an RPG Maker database and maps), which can't be
  generated small, and the free games that exist (Freedoom, the Cave Story freeware) aren't committed here.
- **N64 (Mupen64Plus-Next)**: the test is `allow_fail`. With the libdragon ROM the core asks for OpenGL ES 3, gets it,
  and then never returns from its first `retro_run` (also with the LLE RSP, so it is not libdragon's own RSP
  microcode). Not yet known whether it is the harness, libdragon's boot code (mupen reports an unknown CIC and
  falls back to 6102 seeds) or GLideN64 on the simulator. If N64 games start on the phone, look at the harness first.
- **Commodore 64 (VICE x64sc)**: the test is `allow_fail`. VICE is built without Commodore's KERNAL, BASIC, character
  and 1541 ROMs (patch `Tools/patches/vice-0002-no-embedded-roms.patch` on the `cores/c64-norom` branch), which may not be committed, so in CI the core
  finds no ROMs and the machine doesn't start. To make it a real test, use free replacement ROMs whose licence allows
  committing them (for example the MEGA65 Open ROMs, GPL-3, if `stripes-c64.prg` runs on them), put them in
  `system/vice/C64` under VICE's names, record the source and licence above, and drop `allow_fail`.
- **State repeats** is not required for Dolphin: after loading a state the next pictures differ (GPU timing), which
  is expected; the state still has to save and load.

- **MAME (arcade)**: its xcframework has no simulator slice (device only). Add an `iphonesimulator` slice to
  `Tools/build_core_arcade.sh` (as `build_core_classic.sh` does), then a test with a freely licensed set (MAME's
  own "free ROMs" are non-commercial only, so check before committing one).
- **Beetle Saturn, ARMSX2 (PS2), Vita**: need firmware or a BIOS from the player's console, which may not be
  committed. Yabause (Saturn without BIOS) and Play! (PS2 without BIOS, OpenGL ES) can be tested once a freely
  licensed Saturn disc image / PS2 ELF is found (e.g. built from libyaul or ps2sdk samples).
- **PPSSPP (PSP)**: the Vulkan path is in place; it needs a freely licensed PSP homebrew `EBOOT.PBP`/ELF and the
  `ppsspp_assets` folder (`"assets": {"from": "ppsspp_assets", "to": "PPSSPP"}`).
- **ColecoVision (Gearcoleco), Intellivision (FreeIntv), PC-FX (Beetle PC-FX)**: every game starts through the console's
  own BIOS (colecovision.rom; exec.bin and grom.bin; pcfx.rom), which may not be committed, so there is no test. FreeIntv's
  sources carry a GPL homebrew game (open-content/4-Tris), usable once a free Executive replacement exists.
- **Lynx, Neo Geo Pocket, Virtual Boy**: the cores are in place; no freely licensed test program was found yet. A
  small hand-written program like `make_homebrew.py`'s would do (Handy boots `.lnx`/BS93 files without a BIOS).
- **Wii U (Cemu)**: not a libretro core.
- Frame hashes: `results.json` records `last_hash` for each test. A test can be made stricter by pinning it, but
  core updates legitimately change pictures, so the default checks are deliberately looser.
