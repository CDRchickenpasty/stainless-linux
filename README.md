# Stainless Linux

Independently assembled x86-64 Linux desktop built from pinned Debian packages, with Limine
(BIOS + UEFI), runit, a read-only compressed root, Btrfs data and **Boxes** (install, put away,
restore) as its signature feature. Binding product decisions are tracked in
[docs/requirements.md](docs/requirements.md); execution state is in
[docs/progress.md](docs/progress.md).

Current status: Phase 0 boot path (Limine ISO, BIOS + UEFI, runit console) and Phase 1 storage &
desktop foundation are verified in CI — pinned kernel 6.12.117 (Linux LTS, Debian trixie),
read-only SquashFS zstd-15 root (403.5 MB), Btrfs data subvolumes with cross-reboot persistence,
Xorg + dwm fork (floating default, optional tiling), fish, PipeWire/WirePlumber, DHCP networking,
Firefox ESR, Pelican terminal and Narwhal explorer; 10/10 in-guest tests pass, corrupt-image
rejection and negative harness tests pass, readiness memory snapshot 140,212 kB used. All results
are QEMU TCG emulator evidence; no physical hardware has been tested. Details and digests are in
[docs/progress.md](docs/progress.md). Start with `make help`; unimplemented targets fail
explicitly.
