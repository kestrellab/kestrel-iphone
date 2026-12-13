# Online test, the iPhone's half

The test in kestrel-android's `docs/online-cores.md` ("First"): each app plays the same program with the same recorded
buttons and writes the SHA-1 of the state and of the main memory every 120 frames. Equal results on the iPhone,
Android and Windows mean a console may be coded for online play between them.

- `.github/workflows/netplay-test.yml` runs it on the arm64 iOS Simulator, on pushes that touch this folder. The
  results are the `netplay-results` artifact: `<console>-halfway.txt` (to compare with the other apps; the state is
  saved and loaded before frame `frames / 2`) and `<console>-plain.txt` (the same run without that).
- `build_cores.sh` builds the simulator slices of the shared builds, with the patches in `patches/`. They are built
  for this test only and aren't the app's cores.
- Both cores carry a seed patch (`*-0002-kestrel-seed.patch`): the core option `kestrel_seed` replaces the clock as the
  seed of their random number generator. The test sets it to 1.
- `Tools/boot-tests/boot_runner.m` plays the recording (`--kinp`, `--result`, `--no-halfway`).

## Content

All made by kestrel-android's `tools/make_test_roms.py --netplay` (the second version, after both cores were found to seed from the clock). Nothing in them comes from any
game. `colecoVision/colecovision.rom` is a stand-in of ours that only starts the cartridge, not the console's BIOS.

| File | SHA-1 |
|---|---|
| `recording.kinp` (2 players, 3,600 frames) | 7324106b7450be73d10acceba703f81fd6d7c1fc |
| `atari2600/stir.a26` | 53e778ccb46afdf439546af22a902f6dfe77b802 |
| `colecoVision/stir.col` | fcf43bb4b576c449309df8f1168eee0619fb5d43 |
| `colecoVision/colecovision.rom` | 041db2177a8a58daa5585d57f14b9b8602fb5cd0 |
