# Stainless Linux · progress

## Phase 1 verified — CI run 51681227849 (commit 26c52a7, 2026-12-24)

- **Last verified revision:** `26c52a7` on `main` (CDRchickenpasty/stainless-linux).
- **CI results:** `unit` PASS (13 tests); `phase0-boot` PASS (8 m 41 s, Phase 0 regression kept);
  `phase1-storage` PASS (21 m 49 s); `phase1-desktop` PASS (26 m 20 s).
- **Environment:** GitHub-hosted `ubuntu-24.04` runner, Ruby 3.2.3, QEMU 8.2.2, TCG
  (`-accel tcg -cpu max`; runner `/dev/kvm` not read/write), OVMF 4M. **No physical hardware.**
- **Evidence artifacts (run 51681227849):**
  - `phase1-desktop-evidence-26c52a7e0d3e1231d6f8450c4757e34f2b75582b-1`
    (ID 17809110257, 109,756 B, zip sha256
    `61ddb8237da97d59b9523a2d3ec2b2f0b63e7c554c0b1e156449b211414ee796`) — reports, logs.
  - `phase1-storage-evidence-f4a9216be0308f9c86da3dfb586b2e85104f3dad-1`
    (ID 17803513038, 611,471 B, zip sha256
    `5950e0c6cf5715e09a8af8a5c551b8589a3782d9684088a61db6c9c90c4724c7`) — compression matrix.
  - Phase 0 artifact (run 51534186576): ISO 175,538,176 B, sha256
    `f5b137e3b6e374dddbe46a1e7ded2219aee11f459fcd25d3d942072874e34de3`.

### Phase 1 storage and boot chain (all proven in-guest)

- GPT disk image: BIOS boot (1 MiB) · FAT32 ESP 96 MiB (Limine 12.12.0, kernel
  `6.12.117+deb13-amd64`, initramfs 2,449,557 B) · read-only SquashFS root (zstd-15,
  **403,513,344 B** measured payload; 386 MiB partition) · Btrfs data partition 512 MiB with
  subvolumes `@config`→`/stainless/config`, `@appdata`→`/stainless/appdata` (root:stainless 0775),
  `@home`→`/home` (stainless 0755). Temporary layers tmpfs: `/tmp`, `/run`, `/var/log`,
  `/var/tmp`, `/var/lib/dbus`, `/dev/shm`; runit service tree copied to `/run/service`.
- Generation `g36982a2005be`, manifest schema 2 inside `/etc/stainless/manifest.json`.
- Guest markers verified on **both** firmware paths:
  `STAINLESS_ROOT_MOUNTED fstype=squashfs dev=/dev/vda3 generation=… ro=1`,
  `STAINLESS_STORAGE generation=… root_dev=/dev/vda3 root_fstype=squashfs root_ro=1
  data_fstype=btrfs subvols=@config,@appdata,@home`,
  `STAINLESS_SESSION_READY display=:0 wm=dwm shell=fish audio=pipewire network=ipv4 generation=…`,
  `STAINLESS_MEM …`, `STAINLESS_BOOTTIME uptime_s=…`, `STAINLESS_TESTS_DONE pass=10 fail=0`.
- **BIOS** (`-machine pc`, virtio-blk, SeaBIOS): PASS, 175.415 s TCG to all markers
  (includes selftest and Firefox window).
- **UEFI** (`-machine q35`, OVMF 4M pflash, fresh VARS): PASS, 177.346 s TCG.
- **Persistence across reboot** (same disk, 2 boots): PASS, [176.621, 170.297] s TCG — token
  written to `@config` on boot 1 verified on boot 2 (`STAINLESS_PERSIST mode=verify
  token=stainless-persist-ok-1`).
- **Corrupted/truncated image rejection:** PASS — zeroed root superblock yields guest
  `STAINLESS_ROOT_FAIL`, truncated disk fails cleanly; both rejected by the harness.

### In-guest functional tests (10/10 PASS, from serial log)

x11, wm (dwm EWMH), fish, audio (pipewire + wireplumber running), network (DHCP IPv4 via
BusyBox udhcpc), pelican_input (PTY: typed `echo PELICAN_OK > /tmp/pelican_proof` via xdotool
XTEST and read it back), layout (floating default 896 px → Mod+t tiled 1022 px → Mod+f),
narwhal (window title, Down+Return into `alpha`), firefox (window mapped; 16–48 s under TCG),
data_writable (`@home` and `@appdata` written as stainless).

### Measurements (emulator TCG; no earlier baseline existed)

| Metric | Value | Notes |
|---|---|---|
| Idle RAM at readiness | **140,212 kB used** (MemTotal 988,552 − MemAvailable 848,340 kB = 143.6 MB decimal / 136.9 MiB) | single snapshot at session readiness in 1024 MiB QEMU, TCG; prior value 186,240 kB → **−46,028 kB (−24.7 %)**. Full 60 s settle × 5 boots protocol still to be run. |
| Kernel start → session ready | `STAINLESS_BOOTTIME uptime_s=103.69` | TCG emulator; SSD <5 s target not measured (no physical hardware). |
| QEMU spawn → all markers incl. tests | BIOS 175.415 s, UEFI 177.346 s, persist 176.621/170.297 s | includes 10 tests, Firefox launch and harness polling. |
| Compressed root (SquashFS zstd-15) | 403,513,344 B | 11.8 % under the 512 MB root figure; no installer/recovery yet. |
| Phase 0 ISO | 175,538,176 B | unchanged from Phase 0. |
| Desktop binary sizes | dwm 59,840 B, pelican 27,008 B, narwhal 18,592 B | stripped. |

Idle process RSS at readiness (kB): Xorg 14,884; wireplumber 12,948; pipewire 6,776; dwm 5,792;
dbus-daemon 2,096; runsvdir 1,444 + 5×runsv ~1,500 each; selftest 1,832; run 1,892; busybox 1,440.

### Compression comparison (phase1-storage, payload excluding /boot, apt caches, docs, logs)

| variant | bytes | ratio | build s | cold sample read s |
|---|---|---|---|---|
| squashfs-xz-bcj | 369,659,904 | 0.3363 | 255.38 | 0.194 |
| squashfs-zstd-19-1M | 373,309,440 | 0.3396 | 145.21 | 0.174 |
| **squashfs-zstd-15 (chosen)** | **403,513,344** | **0.3671** | **71.14** | **0.039** |
| squashfs-gzip | 438,288,384 | 0.3987 | 55.03 | 0.084 |
| squashfs-gzip-9 | 438,288,384 | 0.3987 | 55.28 | 0.083 |
| erofs-lzma | 456,179,712 | 0.4150 | 264.37 | 0.059 |
| squashfs-zstd-1 | 472,813,568 | 0.4301 | 4.37 | 0.037 |
| erofs-deflate | 555,319,296 | 0.5052 | 24.29 | 0.026 |
| squashfs-lz4 | 593,559,552 | 0.5400 | 4.10 | 0.035 |
| erofs-lz4hc | 617,046,016 | 0.5613 | 26.23 | 0.016 |
| erofs-lz4 | 671,125,504 | 0.6105 | 5.02 | 0.018 |
| erofs-zstd / erofs-zstd-15 | unsupported | — | — | Ubuntu 24.04 erofs-utils exits 1 |

Chosen SquashFS zstd-15 (128 KiB blocks): inside the 512 MB budget with 4–5× faster cold sample
read than xz-bcj/zstd-19-1M. Per-codec guest boot times were not compared (only the chosen
configuration was booted) — open measurement for Phase 6.

### Component size breakdown (dpkg Installed-Size kB, top)

firefox-esr 301,518 · libllvm19 126,696 · linux-image-6.12.117+deb13-amd64 108,901 ·
mesa-libgallium 41,615 · cpp-14-x86-64-linux-gnu 34,503 · libgtk-3-common 30,916 ·
libperl5.40 29,322 · libz3-4 27,142 · perl-modules-5.40 19,993 · coreutils 18,457 ·
fish-common 13,493 · adwaita-icon-theme 13,448 · libc6 13,223 · udev 10,236 ·
libgtk-3-0t64 10,029 · systemd 9,944 · fish 9,511.
Rootfs directories (bytes): `/usr/lib` 840,254,062 · `/usr/lib/x86_64-linux-gnu` 372,091,212 ·
`/usr/lib/firefox-esr` 308,399,159 · `/usr/share` 180,032,261 · `/lib/modules` 99,985,879 ·
`/usr/bin` 60,165,686 · `/usr/lib/xorg` 3,884,747.

### Optimisations kept (each measured)

- Strip `--strip-unneeded`: dwm 71,264→59,840 B (−16.0 %), pelican 32,488→27,008 B (−16.9 %),
  narwhal 22,736→18,592 B (−18.2 %).
- Xorg: disabling GLX/DRI modules + VideoRam 32→8→4 MiB cut Xorg RSS **63,868→14,884 kB
  (−48,984 kB, −76.7 %)** and idle used memory **186,240→140,212 kB (−24.7 %)**; Firefox still
  launches and maps a window.
- Network: dhcpcd respawn storm (6 processes ≈ 15 MB) replaced by single-process BusyBox udhcpc;
  `dhcpcd-base` removed from the package set.
- Readiness/selftest keep-alive switched to BusyBox sleep; rootfs excludes /boot, apt caches,
  docs, man/info, logs and pseudo-fs contents.
- Boot-chain fixes: runit service tree on tmpfs `/run/service`; `/run/user/1000` ownership;
  crc32c crypto algorithm modules loaded before libcrc32c (softdep) so erofs/btrfs load.

## Known gaps / blockers

- No physical hardware: SSD <5 s boot, real GPU/audio/Wi-Fi, USB and reference desktop remain
  UNTESTED; all timings are TCG emulator numbers.
- Idle-RAM protocol is a single readiness snapshot, not the 60 s settle + 60×1 s × 5 boots protocol.
- Per-codec guest boot-time comparison not measured (chosen config only).
- Not in Phase 1 scope yet: RAM boot (`stainless.ramboot`), Snapshots/Btrfs rollback/transactions
  and safe mode (Phase 2), settings GUI/recipe persistence, Boxes, installer, recovery, USB image,
  signed release, Wine/gaming, full Pelican/Narwhal feature sets, compositor on demand,
  multi-monitor profiles, sandboxing, full-disk encryption, screenshots of the live session.
- Disk contributors not yet trimmed: mesa/llvm19 (~230 MB installed) is a hard dependency chain of
  GTK/Firefox (`libgbm1 → mesa-libgallium → libllvm19`); xserver-xorg-core pulls systemd/udev.
- `make kernel|usb|recovery-test|bench|release` still fail explicitly.

## Reproduction commands

```sh
make test                          # 13 recipe-parser unit tests
make fetch                         # pinned Limine v12.12.0 (sha256 + GPG)
make phase1-rootfs                 # Debian snapshot rootfs + desktop package set
make desktop                       # dwm 6.8 fork + Pelican + Narwhal (host gcc, X11/Xft deps)
make phase1-disk                   # ESP + SquashFS root + Btrfs data + GPT image
make phase1-smoke-bios             # QEMU BIOS disk boot + 10 in-guest tests
make phase1-smoke-uefi             # QEMU UEFI disk boot + 10 in-guest tests
make phase1-persist                # 2-boot persistence (config token verify)
make phase1-negative               # corrupt root superblock + truncated disk rejected
make phase1-bench                  # SquashFS/EROFS codec matrix
make verify                        # Phase 0 ISO path (BIOS/UEFI/negative)
```

## Next executable step (Phase 2)

Btrfs snapshot journal and transaction service: pre-change snapshots of @config/@appdata,
generation manifests, boot-attempt/health tracking, automatic safe mode after two failed boots,
manual restore preserving a sentinel document, opt-in automatic rollback, plus config
`apply/export/reimport` wiring from the CLI. Then Phase 3/4 installer, Boxes round-trip, RAM boot,
installer modes and driver manager.
