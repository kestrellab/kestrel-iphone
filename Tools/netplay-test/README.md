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
  joypad ids 16-27 press keys 1-9, *, 0, # on ports 0 and 1 (written by kestrel-android).
- `Tools/boot-tests/boot_runner.m` plays the recording (`--kinp`, `--result`, `--no-halfway`).

## Content

All made by kestrel-android's `tools/make_test_roms.py --netplay` (the third version: the recording also holds keypad keys, which the ColecoVision program reads). Nothing in them comes from any
game. `colecoVision/colecovision.rom` is a stand-in of ours that only starts the cartridge, not the console's BIOS.

| File | SHA-1 |
|---|---|
| `recording.kinp` (2 players, 3,600 frames) | 5cab88439f52c35583187fddc59198941a446ea4 |
| `atari2600/stir.a26` | 53e778ccb46afdf439546af22a902f6dfe77b802 |
| `colecoVision/stir.col` | 31691f8683710848e884d42ecca719bbbc479b06 |
| `colecoVision/colecovision.rom` | 041db2177a8a58daa5585d57f14b9b8602fb5cd0 |
