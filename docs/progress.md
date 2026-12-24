# Stainless Linux · progress

## Status (audited)

- **Verified-revision rule:** the verified revision is the last commit with a green CI run; HEAD may be ahead only if docs-only.
- **Session baseline (audit start):** verified 26c52a7 (CI run 51681227849); HEAD 1b41f32 (docs-only, not CI-verified).
- **Current:** verified 26c52a7 (CI run 51681227849); HEAD pending (fix commit, CI pending).
- **PASS IDs (16):** T-U-01, T-P0-01, T-P0-02, T-P0-03, T-P0-04, T-P0-05, T-P0-06, T-P0-07, T-P1-01, T-P1-02, T-P1-03, T-P1-04, T-P1-05, T-P1-06, T-P1-07, T-P1-08
- **Counts at this commit:** PASS 16 · FAIL 0 · SKIP 0 · BLOCKED 1 (T-P1-14 Wi-Fi switching, no Wi-Fi hardware in QEMU) · UNTESTED 14 test IDs (T-L-01…04, T-P1-09, T-P1-10, T-P1-11, T-P1-12, T-P1-13, T-P1-15, T-P1-16, T-P1-17, T-P1-18, T-P1-19; details in requirements.md).
- **Fix 1 audit finding:** the previous status line claimed "PASS 17 test IDs (T-U-01, T-P0-01…07, T-P1-01…08)"; that enumeration is 1 + 7 + 8 = **16**, so the count is corrected to 16 and the exact list above is now the single auditable source (checked by T-L-01 against requirements.md).

## Session fixes (measurement and ledger corrections, no stack change)

| Fix | Test ID(s) | Status at this commit | Exact reproduction command | Environment | Evidence path under out/ |
|---|---|---|---|---|---|
| 1. PASS count reconciled to 16 + auditable list | T-L-01 | UNTESTED until CI runs on this commit (`make test` expected PASS) | `make test` | GitHub ubuntu-24.04, Ruby 3.2.3 | `out/reports/tests/unit.json` |
| 2. Verified-revision vs HEAD rule explicit | T-L-02 | UNTESTED until CI runs on this commit | `make test` | same | `out/reports/tests/unit.json` |
| 3. Root partition widened 386→412 MiB, slack budget + assertion | T-P1-09 (with T-P1-04/05 re-verification) | UNTESTED until CI runs on this commit | `make phase1-rootfs desktop fetch phase1-disk phase1-budget` then `make phase1-smoke-bios phase1-smoke-uefi` | GitHub ubuntu-24.04, QEMU 8.2.2 TCG, OVMF 4M | `out/reports/tests/phase1-budget.json`, `out/reports/artifacts-phase1.json`, `out/reports/tests/phase1-smoke-bios.json`, `out/reports/tests/phase1-smoke-uefi.json` |
| 4. Codec cold-read column corrected (aggregate 150-file sample, cache dropped on host) + boot comparison flagged | T-P1-01 (method), T-P1-10 (boot compare) | T-P1-01 PASS with corrected method pending re-measure in CI; T-P1-10 UNTESTED | `make phase1-bench` (host tools squashfs-tools, erofs-utils, zstd, xz-utils) | GitHub ubuntu-24.04 host, mksquashfs/mkfs.erofs from Ubuntu 24.04 | `out/reports/phase1-compression.json`, `out/reports/phase1-compression.txt`, `out/logs/phase1.log` |
| 5. Codec choice recorded as provisional trade-off | T-L-03, T-P1-10 | UNTESTED until CI runs on this commit (D-010 recorded) | `make test` | GitHub ubuntu-24.04, Ruby 3.2.3 | `out/reports/tests/unit.json`; `docs/decisions.md` D-010 |
| 6. systemd/udev-under-runit gap recorded + postinst probe test | T-P1-11 | UNTESTED until CI runs on this commit; gap NOT closed | `make phase1-rootfs` then `make phase1-smoke-bios`; inspect `STAINLESS_SYSTEMD_PROBE` markers and `out/reports/phase1-systemd-postinst-chroot.log` | rootfs chroot build on ubuntu-24.04; guest run under runit in QEMU TCG | `out/reports/phase1-systemd-postinst-chroot.log`, `out/reports/phase1-systemd-deps.txt`, `out/logs/phase1-smoke-bios-boot1.serial.log`, `out/reports/tests/phase1-smoke-bios.json` |
| 7. Network benchmark scope gap recorded | T-P1-12, T-P1-13 (UNTESTED), T-P1-14 (BLOCKED), T-P1-15 (UNTESTED), T-L-04 | T-P1-12/13/15 UNTESTED, T-P1-14 BLOCKED (no Wi-Fi hardware in QEMU), T-L-04 UNTESTED until CI | `make test`; network live check is inside `make phase1-smoke-bios` | QEMU user-mode networking (no Wi-Fi device), GitHub ubuntu-24.04 | `out/reports/tests/unit.json`; `out/logs/phase1-smoke-bios-boot1.serial.log` (`network` test) |
| 8. GLX/DRI-disabled trade-off recorded + GLX client test | T-P1-16 (client probe), T-P1-17 (Firefox WebGL/video), T-P1-18 (gaming Box), T-L-04 | T-P1-16 UNTESTED until CI; T-P1-17/18 UNTESTED; D-014 recorded | `make desktop phase1-smoke-bios`; probe output line `glx_client_output=...` in serial log | GitHub ubuntu-24.04 host gcc; QEMU TCG guest, Xorg dummy 1024x768 with GLX/DRI disabled | `out/logs/phase1-smoke-bios-boot1.serial.log` (`glx_client=PASS`), `out/reports/tests/phase1-smoke-bios.json` |
| 9. PipeWire/WirePlumber idle cost flagged as optimisation candidate | T-P1-19 (on-demand start), T-L-04 | UNTESTED (documented candidate only) | `make test` (record checks) | — | `out/reports/tests/unit.json`; decision D-015; list below |

## Phase 1 verified baseline — CI run 51681227849 (commit 26c52a7, 2026-12-24)

- **CI results:** `unit` PASS (13 tests); `phase0-boot` PASS (8 m 41 s); `phase1-storage` PASS
  (21 m 49 s); `phase1-desktop` PASS (26 m 20 s).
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

### Phase 1 storage and boot chain (all proven in-guest on 26c52a7)

- GPT disk image on 26c52a7: BIOS boot (1 MiB) · FAT32 ESP 96 MiB (Limine 12.12.0, kernel
  `6.12.117+deb13-amd64`, initramfs 2,449,557 B) · read-only SquashFS root (zstd-15,
  **403,513,344 B** measured payload) · Btrfs data partition 512 MiB with subvolumes
  `@config`→`/stainless/config`, `@appdata`→`/stainless/appdata` (root:stainless 0775),
  `@home`→`/home` (stainless 0755). Temporary layers tmpfs: `/tmp`, `/run`, `/var/log`,
  `/var/tmp`, `/var/lib/dbus`, `/dev/shm`; runit service tree copied to `/run/service`.
- On 26c52a7 the root partition was **386 MiB (404,750,336 B)**; measured root image 403,734,528 B
  on `957afb1` left only **1,015,808 B** slack. This fix commit widens it to 412 MiB per D-013
  (re-verification pending CI on this commit; T-P1-09).
- Generation `g36982a2005be`, manifest schema 2 inside `/etc/stainless/manifest.json`.
- Guest markers verified on **both** firmware paths:
  `STAINLESS_ROOT_MOUNTED fstype=squashfs dev=/dev/vda3 generation=… ro=1`,
  `STAINLESS_STORAGE generation=… root_dev=/dev/vda3 root_fstype=squashfs root_ro=1
  data_fstype=btrfs subvols=@config,@appdata,@home`,
  `STAINLESS_SESSION_READY display=:0 wm=dwm shell=fish audio=pipewire network=ipv4 generation=…`,
  `STAINLESS_MEM …`, `STAINLESS_BOOTTIME uptime_s=…`, `STAINLESS_TESTS_DONE pass=10 fail=0`.
- **BIOS** (`-machine pc`, virtio-blk, SeaBIOS): PASS, 175.415 s TCG to all markers on 26c52a7.
- **UEFI** (`-machine q35`, OVMF 4M pflash, fresh VARS): PASS, 177.346 s TCG.
- **Persistence across reboot** (same disk, 2 boots): PASS, [176.621, 170.297] s TCG.
- **Corrupted/truncated image rejection:** PASS.

### In-guest functional tests (10/10 PASS on 26c52a7; this commit adds glx_client and systemd_postinst → 12)

x11, wm, fish, audio, network, pelican_input, layout (floating 896 px → tiled 1022 px),
narwhal, firefox (window mapped; 16–48 s under TCG), data_writable. New in this fix commit:
`glx_client` (T-P1-16, `glxprobe` reporting `libgl=loaded glx=absent`) and `systemd_postinst`
(T-P1-11, records output of the probe postinst under runit; gap not closed).

### Measurements (emulator TCG; no earlier baseline existed)

| Metric | Value | Notes |
|---|---|---|
| Idle RAM at readiness | **140,212 kB used** (MemTotal 988,552 − MemAvailable 848,340 kB = 143.6 MB decimal / 136.9 MiB) | single snapshot at session readiness in 1024 MiB QEMU, TCG on 26c52a7; prior 186,240 kB → −46,028 kB (−24.7 %). Full 60 s settle × 5 boots protocol still to be run. |
| Kernel start → session ready | `STAINLESS_BOOTTIME uptime_s=103.69` | TCG emulator; SSD <5 s target not measured (no physical hardware). |
| QEMU spawn → all markers incl. tests | BIOS 175.415 s, UEFI 177.346 s, persist 176.621/170.297 s | 26c52a7; includes 10 tests and Firefox launch. |
| Compressed root (SquashFS zstd-15) | 403,513,344 B | on 26c52a7; new root image on this fix commit pending CI (see artifacts). |
| Phase 0 ISO | 175,538,176 B | unchanged from Phase 0. |
| Desktop binary sizes | dwm 59,840 B, pelican 27,008 B, narwhal 18,592 B; glxprobe pending CI | stripped. |

Idle process RSS at readiness on 26c52a7 (kB): Xorg 14,884; wireplumber 12,948; pipewire 6,776;
dwm 5,792; dbus-daemon 2,096; runsvdir 1,444 + 5×runsv ~1,500 each; selftest 1,832; run 1,892;
busybox 1,440.

### Compression comparison (phase1-storage)

Method footnote (corrected Fix 4): each image was mounted `mount -o loop,ro` on the host, the
host page cache was dropped with `sync; echo 3 > /proc/sys/vm/drop_caches`, and then 150
deterministic regular files (2 KiB..256 KiB, sorted, one per floor(count/150)) were opened and
read sequentially with `File.binread`. The reported value is the **aggregate open+read+decompress
wall latency of the whole cold 150-file sample** — it is not a single-file latency and not an
image-wide cold-read throughput (the sample bytes are recorded per variant as `bytes_read`;
`phase1-bench` prints sample_B and sample_MB/s and the JSON `method.read` documents the exact
command). Values below are from the 26c52a7-era f4a9216 run and are re-measured by CI on this
commit with the clarified fields.

| variant | bytes | ratio | build s | cold 150-file sample total (s) |
|---|---|---|---|---|
| squashfs-xz-bcj | 369,659,904 | 0.3363 | 255.38 | 0.194 |
| squashfs-zstd-19-1M | 373,309,440 | 0.3396 | 145.21 | 0.174 |
| **squashfs-zstd-15 (chosen, provisional D-010)** | **403,513,344** | **0.3671** | **71.14** | **0.039** |
| squashfs-gzip | 438,288,384 | 0.3987 | 55.03 | 0.084 |
| squashfs-gzip-9 | 438,288,384 | 0.3987 | 55.28 | 0.083 |
| erofs-lzma | 456,179,712 | 0.4150 | 264.37 | 0.059 |
| squashfs-zstd-1 | 472,813,568 | 0.4301 | 4.37 | 0.037 |
| erofs-deflate | 555,319,296 | 0.5052 | 24.29 | 0.026 |
| squashfs-lz4 | 593,559,552 | 0.5400 | 4.10 | 0.035 |
| erofs-lz4hc | 617,046,016 | 0.5613 | 26.23 | 0.016 |
| erofs-lz4 | 671,125,504 | 0.6105 | 5.02 | 0.018 |
| erofs-zstd / erofs-zstd-15 | unsupported | — | — | Ubuntu 24.04 erofs-utils exits 1 |

Per-codec guest boot-time comparison: **UNTESTED (T-P1-10)** — only the chosen configuration
has been booted; the choice is provisional (D-010).

### Component size breakdown (dpkg Installed-Size kB, top; 26c52a7)

firefox-esr 301,518 · libllvm19 126,696 · linux-image-6.12.117+deb13-amd64 108,901 ·
mesa-libgallium 41,615 · cpp-14-x86-64-linux-gnu 34,503 · libgtk-3-common 30,916 ·
libperl5.40 29,322 · libz3-4 27,142 · perl-modules-5.40 19,993 · coreutils 18,457 ·
fish-common 13,493 · adwaita-icon-theme 13,448 · libc6 13,223 · udev 10,236 ·
libgtk-3-0t64 10,029 · systemd 9,944 · fish 9,511.
Rootfs directories (bytes): `/usr/lib` 840,254,062 · `/usr/lib/x86_64-linux-gnu` 372,091,212 ·
`/usr/lib/firefox-esr` 308,399,159 · `/usr/share` 180,032,261 · `/lib/modules` 99,985,879 ·
`/usr/bin` 60,165,686 · `/usr/lib/xorg` 3,884,747.

### Optimisations kept (measured on 26c52a7)

- Strip `--strip-unneeded`: dwm 71,264→59,840 B (−16.0 %), pelican 32,488→27,008 B (−16.9 %),
  narwhal 22,736→18,592 B (−18.2 %).
- Xorg: disabling GLX/DRI modules + VideoRam 32→8→4 MiB cut Xorg RSS **63,868→14,884 kB
  (−48,984 kB, −76.7 %)** and idle used memory **186,240→140,212 kB (−24.7 %)**; Firefox still
  launches and maps a window. Trade-offs recorded in D-014 (T-P1-16/17/18).
- Network: dhcpcd respawn storm replaced by single-process BusyBox udhcpc; `dhcpcd-base`
  removed. This covers cold connection + RAM only — see D-012 and T-P1-12..15.
- Readiness/selftest keep-alive switched to BusyBox sleep; rootfs excludes /boot, apt caches,
  docs, man/info, logs and pseudo-fs contents.
- Boot-chain fixes: runit service tree on tmpfs `/run/service`; `/run/user/1000` ownership;
  crc32c crypto algorithm modules loaded before libcrc32c (softdep).

### Known optimisation candidates (not changed this session)

- **PipeWire/WirePlumber idle cost (T-P1-19 UNTESTED):** measured RSS 6,776 kB + 12,948 kB =
  **19,724 kB (~19.3 MiB)** at idle with no audio client, conflicting with the spec rule to start
  optional helpers only when needed. Proposed on-demand start test: start PipeWire/WirePlumber on
  first audio client and stop after an idle timeout; verify audio session still passes and
  measure idle RAM reduction under the 60 s settle protocol. Decision D-015.
- **mesa/llvm19 (~230 MB installed)** hard dependency chain of GTK/Firefox
  (`libgbm1 → mesa-libgallium → libllvm19`); Xorg no longer loads it at runtime after GLX/DRI
  was disabled (Xorg RSS 14,884 kB).
- **systemd/udev packages (20,180 kB installed)** installed but not PID 1 — see D-011.

## Known gaps / blockers

- **Physical hardware:** SSD <5 s boot, real GPU/audio/Wi-Fi, USB and reference desktop remain
  UNTESTED/BLOCKED (T-P1-14 Wi-Fi switching BLOCKED: no Wi-Fi hardware/firmware in QEMU runner).
- **Idle-RAM protocol:** single readiness snapshot, not 60 s settle + 60×1 s × 5 boots.
- **Codec boot-time comparison (T-P1-10):** UNTESTED; selection provisional (D-010).
- **systemd-under-runit gap (T-P1-11 / D-011):** recorded and probe test added; NOT closed.
  `udev` daemon is not started; `systemctl` unit handling is unsupported under runit.
- **Network benchmark scope (T-P1-12..15 / D-012):** reconnect-after-sleep UNTESTED, Wi-Fi
  switching BLOCKED, candidate comparison UNTESTED; only cold DHCP connect is covered (inside
  T-P1-04).
- **GLX/DRI disabled (T-P1-17/18 / D-014):** Firefox WebGL/video and optional gaming Box are
  UNTESTED under the disabled configuration.
- **Root partition headroom:** widened to 412 MiB (D-013); re-verification of BIOS/UEFI and the
  headroom assertion are pending CI on this commit (T-P1-09, T-P1-04/05).
- Not in Phase 1 scope yet: RAM boot (`stainless.ramboot`), snapshots/safe mode/rollback
  (Phase 2), settings GUI/recipe persistence, Boxes, installer, recovery, USB image, signed
  release, Wine/gaming, full Pelican/Narwhal feature sets, compositor on demand, multi-monitor
  profiles, sandboxing, full-disk encryption.
- `make kernel|usb|recovery-test|bench|release` still fail explicitly.

## Reproduction commands

```sh
make test                          # 17 unit tests (13 recipe parser + 4 ledger audit T-L-01..04)
make fetch                         # pinned Limine v12.12.0 (sha256 + GPG)
make phase1-rootfs                 # Debian snapshot rootfs + desktop package set + systemd probe
make desktop                       # dwm 6.8 fork + Pelican + Narwhal + glxprobe
make phase1-disk                   # ESP + SquashFS root (412 MiB partition) + Btrfs data + GPT image
make phase1-budget                 # T-P1-09 root image vs partition headroom assertion
make phase1-smoke-bios             # QEMU BIOS disk boot + 12 in-guest tests
make phase1-smoke-uefi             # QEMU UEFI disk boot + 12 in-guest tests
make phase1-persist                # 2-boot persistence (config token verify)
make phase1-negative               # corrupt root superblock + truncated disk rejected
make phase1-bench                  # SquashFS/EROFS codec matrix (corrected sample method)
make verify                        # Phase 0 ISO path (BIOS/UEFI/negative)
```

## Next executable step (Phase 2 — not started in this session)

Btrfs snapshot journal and transaction service: pre-change snapshots of @config/@appdata,
generation manifests, boot-attempt/health tracking, automatic safe mode after two failed boots,
manual restore preserving a sentinel document, opt-in automatic rollback, plus config
`apply/export/reimport` wiring from the CLI. Phase 2 additions are budgeted at ≤8 MiB of the
24 MiB root partition headroom reserved in D-013.
