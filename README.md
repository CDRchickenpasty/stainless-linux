# Stainless Linux

Independently assembled x86-64 Linux desktop built from pinned Debian packages, with Limine
(BIOS + UEFI), runit, a read-only compressed root, Btrfs data and **Boxes** (install, put away,
restore) as its signature feature. Binding product decisions are tracked in
[docs/requirements.md](docs/requirements.md); execution state is in
[docs/progress.md](docs/progress.md).

Current session: Phase 0 (prove the boot path) is implemented but **not yet executed**.
Start with `make help`; every unimplemented target fails explicitly.
