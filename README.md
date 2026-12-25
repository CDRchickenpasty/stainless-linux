# Stainless Linux

Independently assembled x86-64 Linux desktop built from pinned Debian packages, with Limine
(BIOS + UEFI), runit, a read-only compressed root, Btrfs data and **Boxes** (install, put away,
restore) as its signature feature. Binding product decisions are tracked in
[docs/requirements.md](docs/requirements.md); execution state is in
[docs/progress.md](docs/progress.md).

Current status: Phase 0 boot path and Phase 1 storage/desktop foundation are verified in CI
(verified revision `85f0847`, CI run 51691832682; all four jobs PASS). Pinned kernel 6.12.117
(Linux LTS, Debian trixie), read-only SquashFS zstd-15 root (403.5 MB) on a 412 MiB root
partition with a 24 MiB reserved Phase 2+3 headroom budget (T-P1-09 PASS), Btrfs data
subvolumes with cross-reboot persistence, Xorg + dwm fork (floating default, optional tiling,
GLX/DRI disabled), fish, PipeWire/WirePlumber, DHCP networking, Firefox ESR, Pelican terminal,
Narwhal explorer and glxprobe; 12/12 in-guest tests pass, 17/17 unit tests pass (including
ledger audit T-L-01…04), corrupted-image rejection and negative harness tests pass, readiness
memory snapshot 142,736 kB used. All results are QEMU TCG emulator evidence; no physical
hardware has been tested, and the codec choice remains provisional until per-codec guest boot
times are measured. Details, measurement corrections and digests are in
[docs/progress.md](docs/progress.md) and [docs/decisions.md](docs/decisions.md). Start with
`make help`; unimplemented targets fail explicitly.
