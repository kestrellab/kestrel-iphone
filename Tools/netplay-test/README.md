# Online test, the iPhone's half

The test in kestrel-android's `docs/online-cores.md` ("First"): each app plays the same program with the same recorded
buttons and writes the SHA-1 of the state and of the main memory every 120 frames. Equal results on the iPhone,
Android and Windows mean a console may be coded for online play between them.

- `.github/workflows/netplay-test.yml` runs it on the arm64 iOS Simulator, on pushes that touch this folder. The
  results are the `netplay-results` artifact: `<console>-halfway.txt` (to compare with the other apps; the state is
  saved and loaded before frame `frames / 2`) and `<console>-plain.txt` (the same run without that).
- `build_cores.sh` builds the simulator slices of the shared builds, with the patches in `patches/`. They are built
  for this test only and aren't the app's cores.
- Both cores carry a seed patch (`*-kestrel-seed.patch`): the core option `kestrel_seed` replaces the clock as the
  seed of their random number generator. The test sets it to 1. `stella-0003` drops a clear of all inputs that a
  timer thread made half a second after starting. `gearcoleco-0002-kestrel-keypad` is the keypad all three apps share:
  joypad ids 16-27 press keys 1-9, *, 0, # on ports 0 and 1 (written by kestrel-android); `freeintv-0001` and
  `a5200-0001` are the same for those cores. a5200 uses its built-in Altirra OS and keeps no main memory, so compare
  its state lines.
- Neo Geo and Sega CD use the app's own Geolith (b165a0d) and ClownMDEmu (004044c) simulator slices from `Cores/`.
  Neo Geo runs with `geolith_system_type=aes` and is compared by memory, because Geolith's state holds a clock set from
  the time of day.
- `Tools/boot-tests/boot_runner.m` plays the recording (`--kinp`, `--result`, `--no-halfway`).

## Content

All made by kestrel-android's `tools/make_test_roms.py --netplay` (the third version: the recording also holds keypad keys, which the ColecoVision program reads). Nothing in them comes from any
game. `colecoVision/colecovision.rom` and `intellivision/exec.bin` and `grom.bin` are stand-ins of ours that only start
the cartridge, not the consoles' own system files.

| File | SHA-1 |
|---|---|
| `recording.kinp` (2 players, 3,600 frames) | 5cab88439f52c35583187fddc59198941a446ea4 |
| `atari2600/stir.a26` | 53e778ccb46afdf439546af22a902f6dfe77b802 |
| `colecoVision/stir.col` | 31691f8683710848e884d42ecca719bbbc479b06 |
| `colecoVision/colecovision.rom` | 041db2177a8a58daa5585d57f14b9b8602fb5cd0 |
| `intellivision/stir.int` | a696bd81c68dc222b5a2f2288e26658fa38f2580 |
| `intellivision/exec.bin` | c029ef177da913d52a6208560f0d6ef673c00ec4 |
| `intellivision/grom.bin` | 605db3fdbaff4ba13729371ad0c4fbab3889378e |
| `atari5200/stir.a52` | 5c786c3fd871bbc15fa6de13c6a09c4990368ae4 |
| `neoGeo/stir.neo` | bf01466cdeacffcd1d838169735e985d279bcccf |
| `neoGeo/aes.zip` (a stand-in AES BIOS of ours) | b63c7bc86abdd89c6339093d215128cffaedf773 |
| `gamecube/stir.dol` | d40b197462e4f4692fd5020d02c14160e3a132fb |
| `segaCD/stir.iso` | 236eb4876c96b6f6f2098d0b274e3edca6f5b481 |
