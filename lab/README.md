# Interpreter lab

Experiments on the speed of Texel's no-JIT AArch64 interpreter. This repository is a fork of Texel (originally at github.com/hernan0078/Texel, now off GitHub; its released source is at the start of this repository's history) (GPL-3.0); it is not the Texel app
and ships no app. It contains no games, keys or firmware.

- `lab/kernels/`: guest benchmark programs (C built for a Cortex-A57) that stand in for game code.
- `lab/lab.c`: the harness. `lab diff` checks builds against Unicorn and each other on random instruction sequences;
  `lab bench` times builds against each other on the kernels.
- `lab/build.sh`: builds both interpreters, the kernels and the harness on an Apple Silicon Mac.
- `.github/workflows/lab.yml`: runs all of it on a macOS runner for every push; results are in the run summary.
- `lab/BASE_REF`: the upstream commit every change is measured against.

A change is kept only if `lab diff` reports no regressions and `lab bench` shows it is faster.
