# Stainless Linux

Independently assembled x86-64 Linux desktop built from pinned Debian packages, with Limine
(BIOS + UEFI), runit, a read-only compressed root, Btrfs data and **Boxes** (install, put away,
restore) as its signature feature. Binding product decisions are tracked in
[docs/requirements.md](docs/requirements.md); execution state is in
[docs/progress.md](docs/progress.md).

Current status: Phase 0 (boot path) verified in CI run 51534186576 — Limine v12.12.0 hybrid ISO
boots Debian LTS 6.12.117 under QEMU SeaBIOS and OVMF to a runit-supervised guest readiness
marker; 13 recipe-parser unit tests pass. Details and evidence digests are in
[docs/progress.md](docs/progress.md). Start with `make help`; every unimplemented target fails
explicitly.
