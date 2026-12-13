# Kestrel Lab

Kestrel Lab is a private test build of Texel (originally at github.com/hernan0078/Texel, now off GitHub; its released source is at the start of this repository's history) (GPL-3.0), renamed with its own
icon and bundle ID. Its Switch core uses this repository's AArch64 interpreter, which is being made faster on the
`lab/*` branches (see `lab/README.md`). It goes only to the team's internal TestFlight testers. It is not a Texel
release and isn't supported by Texel's developer.

Source: this repository, branch `app` (`.github/workflows/app.yml` builds it), under the GPL-3.0 like Texel. Each
TestFlight build names the commit it was built from in its workflow run.

Console keys, firmware and games are never part of this repository or its builds. Testers use their own.
