# Kestrel Lab

Kestrel Lab is a personal, modified build of an open-source emulator for iPhone. It's used for private testing only.
It isn't on the App Store and isn't offered to the public.

## Based on Texel

Kestrel Lab is a modified version of Texel, which is free software under the GNU GPL, version 3. Changes from Texel
are in this repository's history. Kestrel Lab isn't made, endorsed or supported by Texel's authors. It uses its own
name and icon, and doesn't use Texel's name, logo or artwork.

## What's in this repository

- `main`: the interpreter lab (`lab/`). These are experiments on the speed of a CPU interpreter,
  tested with `.github/workflows/lab.yml`.
- `app`: the Kestrel Lab app, built by `.github/workflows/app.yml`.
- `feature/*`, `cores/*` and `lab/*` branches: work in progress.

## Credits

Kestrel Lab's Pokemon companion core is based on PokeDaisy by Lidor Itzhari - https://pokedaisy.com (GPL-3.0; its
source is at https://gitlab.com/pokedaisy/pokedaisy).

## No games or system files

Kestrel Lab contains no games, BIOS files, firmware or console keys, and this repository never will.

## License

- Source code: GNU GPL, version 3 (`LICENSE`).
- Emulator cores and other third-party code: each project's own license (`NOTICE`, and the `LICENSE` file inside
  each core in `Cores/`).
