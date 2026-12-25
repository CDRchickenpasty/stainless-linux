# Stainless Linux · progress

## Status (audited)

- **Verified-revision rule:** the verified revision is the last commit with a green CI run; HEAD may be ahead only if docs-only.
- **Session baseline (audit start):** verified 26c52a7 (CI run 51681227849); HEAD 1b41f32 (docs-only, not CI-verified).
- **Current:** verified 494b925 (CI run 159987796671); HEAD pending (docs-only commits, not CI-verified). Version 3.0 (Boxes store and desktop front ends verified).
- **PASS IDs (37):** T-U-01, T-P0-01, T-P0-02, T-P0-03, T-P0-04, T-P0-05, T-P0-06, T-P0-07, T-P1-01, T-P1-02, T-P1-03, T-P1-04, T-P1-05, T-P1-06, T-P1-07, T-P1-08, T-P1-09, T-P1-11, T-P1-16, T-L-01, T-L-02, T-L-03, T-L-04, T-P2-01, T-P2-02, T-P2-03, T-P2-04, T-P2-05, T-P2-06, T-B-01, T-B-02, T-B-03, T-B-04, T-B-05, T-B-06, T-B-07, T-B-08
- **Counts at this commit:** PASS 37 · FAIL 0 · SKIP 0 · BLOCKED 1 (T-P1-14 Wi-Fi switching, no Wi-Fi hardware in QEMU) · UNTESTED 7 test IDs (T-P1-10, T-P1-12, T-P1-13, T-P1-15, T-P1-17, T-P1-18, T-P1-19; details in requirements.md). 37 + 1 + 7 = 45 test IDs total.
- **Fix 1 audit finding:** the previous status line claimed "PASS 17 test IDs (T-U-01, T-P0-01…07, T-P1-01…08)"; that enumeration is 1 + 7 + 8 = **16**, so the baseline count was corrected to 16 (T-L-01 enforced). After the fix commit's CI run, 7 new tests (T-L-01…04, T-P1-09, T-P1-11, T-P1-16) passed, making the auditable count **23** (see list above; 16 + 7 = 23).

## Session fixes (measurement and ledger corrections, no stack change) — verified on 85f0847

| Fix | Test ID(s) | Status now | Exact reproduction command | Environment | Evidence path under out/ |
|---|---|---|---|---|---|
| 1. PASS count reconciled to auditable list | T-L-01 | **PASS** (unit 17/17 on 85f0847) | `make test` | GitHub ubuntu-24.04, Ruby 3.2.3 | `out/reports/tests/unit.json` (artifact `unit-evidence-85f08472d494ec8b632a2e385db8a3f471116dc1-1`, ID 17811381369, zip sha256 `c8b0527ff4110c9859912a100aaf3370a76d66ee1e1eb05f26962dd2f1e28155`) |
| 2. Verified-revision vs HEAD rule explicit | T-L-02 | **PASS** | `make test` | same | `out/reports/tests/unit.json` |
| 3. Root partition widened 386→412 MiB, slack budget + assertion | T-P1-09 (with T-P1-04/05 re-verified) | **PASS** on 85f0847: budget assertion PASS; BIOS and UEFI disk boots PASS on 412 MiB layout | `make phase1-rootfs desktop fetch phase1-disk phase1-budget` then `make phase1-smoke-bios phase1-smoke-uefi` | GitHub ubuntu-24.04, QEMU 8.2.2 TCG, OVMF 4M | `out/reports/tests/phase1-budget.json`, `out/reports/artifacts-phase1.json`, `out/reports/tests/phase1-smoke-bios.json`, `out/reports/tests/phase1-smoke-uefi.json` (artifact `phase1-desktop-evidence-85f08472d494ec8b632a2e385db8a3f471116dc1-1`, ID 17812756764) |
| 4. Codec cold-read column corrected (aggregate 150-file sample, cache dropped on host) + boot comparison flagged | T-P1-01 (method), T-P1-10 (boot compare) | **PASS** re-measured on 85f0847 with sample bytes and MB/s columns (table below); T-P1-10 **UNTESTED** | `make phase1-bench` (host tools squashfs-tools, erofs-utils, zstd, xz-utils) | GitHub ubuntu-24.04 host, mksquashfs/mkfs.erofs from Ubuntu 24.04 | `out/reports/phase1-compression.json`, `out/reports/phase1-compression.txt`, `out/logs/phase1.log` (artifact `phase1-storage-evidence-85f08472d494ec8b632a2e385db8a3f471116dc1-1`, ID 17813040615, zip sha256 `26baa7ba3e3824c353cb6d3815e544e5c227a45dea6ffce3e626831454628d10`) |
| 5. Codec choice recorded as provisional trade-off | T-L-03, T-P1-10 | **PASS** (T-L-03; D-010 updated with re-measured values); T-P1-10 **UNTESTED** | `make test` | GitHub ubuntu-24.04, Ruby 3.2.3 | `out/reports/tests/unit.json`; `docs/decisions.md` D-010 |
| 6. systemd/udev-under-runit gap recorded + postinst probe test | T-P1-11 | **PASS** test: probe installed in chroot and re-run under runit (`systemd_postinst=PASS rc=0 recorded=1 gap_closed=0`); gap remains **NOT CLOSED** (D-011) | `make phase1-rootfs` then `make phase1-smoke-bios`; inspect `STAINLESS_SYSTEMD_PROBE` markers and `out/reports/phase1-systemd-postinst-chroot.log` | rootfs chroot build on ubuntu-24.04; guest run under runit in QEMU TCG | `out/reports/phase1-systemd-postinst-chroot.log`, `out/reports/phase1-systemd-deps.txt`, `out/logs/phase1-smoke-bios-boot1.serial.log`, `out/reports/tests/phase1-smoke-bios.json` (artifact 17812756764) |
| 7. Network benchmark scope gap recorded | T-P1-12, T-P1-13 (UNTESTED), T-P1-14 (BLOCKED), T-P1-15 (UNTESTED), T-L-04 | T-L-04 **PASS**; T-P1-12/13/15 **UNTESTED**; T-P1-14 **BLOCKED** (no Wi-Fi hardware/firmware in QEMU) | `make test`; network live check is inside `make phase1-smoke-bios` | QEMU user-mode networking (no Wi-Fi device), GitHub ubuntu-24.04 | `out/reports/tests/unit.json`; `out/logs/phase1-smoke-bios-boot1.serial.log` (`network=PASS`) |
| 8. GLX/DRI-disabled trade-off recorded + GLX client test | T-P1-16 (client probe), T-P1-17 (Firefox WebGL/video), T-P1-18 (gaming Box), T-L-04 | T-P1-16 **PASS** on 85f0847 (`glxprobe display=ok libgl=loaded glx=absent rc=0`); T-P1-17/18 **UNTESTED**; D-014 updated; Firefox window still PASS (49 s TCG) | `make desktop phase1-smoke-bios`; probe output line `glx_client_output=...` in serial log | GitHub ubuntu-24.04 host gcc; QEMU TCG guest, Xorg dummy 1024x768 with GLX/DRI disabled | `out/logs/phase1-smoke-bios-boot1.serial.log` (`glx_client=PASS`), `out/reports/tests/phase1-smoke-bios.json` (artifact 17812756764) |
| 9. PipeWire/WirePlumber idle cost flagged as optimisation candidate | T-P1-19 (on-demand start), T-L-04 | T-L-04 **PASS**; T-P1-19 **UNTESTED** (documented candidate only) | `make test` (record checks) | — | `out/reports/tests/unit.json`; decision D-015; candidate list below |

## Boxes verified run — version 3.0 (commit 52b073a, 2026-12-25)

- **CI results:** `unit` PASS (17/17); `phase0-boot` PASS (7m 40s); `phase1-storage` PASS (13m 50s);
  `phase1-desktop` PASS (37m 54s). CI job ids: unit 159968453370, phase0-boot 159968571984,
  phase1-storage 159968571883, phase1-desktop 159968571917. All four jobs green.
- **Boxes store verified:** `core/boxes/stainless-store` and the three adapters in
  `core/adapters/` passed all eight guest checks T-B-01..08 on the normal BIOS, UEFI and
  persistence boots: APT/dpkg local `.deb` install with dependency resolution, separate box roots
  sharing `libshared`, reference-counted dependency retention and cleanup at `refs=0`, put-away
  to a checksummed offline bundle, verify rejecting a tampered bundle, offline restore rebuilding
  the box and dependency, AppImage and Flatpak adapters, and manual-default updates with the
  independent auto-update switch. Normal boots ran **24/24 in-guest tests** (12 Phase 1 + 4
  Phase 2 + 8 Boxes).
- **Headroom:** no packages added; `phase1-budget` passed the 412 MiB root partition and ≥ 24 MiB
  headroom assertion (T-P1-09). Evidence: `out/logs/phase1-smoke-bios-boot1.serial.log` with
  `STAINLESS_TEST boxes_*=PASS` and `STAINLESS_TESTS_DONE pass=24 fail=0`, uploaded by the
  `phase1-desktop` job (artifact pattern `phase1-desktop-evidence-52b073a…-1`).

## Phase 2 verified run — commit f64ca6a (2026-12-25)

- **CI results:** `unit` PASS (17/17, 15 s); `phase0-boot` PASS (9m 34s); `phase1-storage` PASS
  (17m 47s); `phase1-desktop` PASS (37m 17s, including `make recovery-test`). CI job ids:
  unit 159913535918, phase0-boot 159913645678, phase1-storage 159913645557, phase1-desktop
  159913645799. All environment and TCG limitations above still apply; no physical hardware.
- **Phase 2 implementation:** `core/transactions/stainless-txn` (installed as
  `/usr/local/bin/stainless-txn`) creates read-only Btrfs snapshot pairs of @config and @appdata
  on `begin`, records a deterministic generation manifest and journal entry on `commit`, and
  restores the pair on `restore` while leaving @home (sentinel documents) untouched. Persistent
  state, snapshots and journal live in the new `@snapshots` Btrfs subvolume mounted at
  `/stainless/snapshots`; the initramfs tracks boot attempts there (D-016).
- **Boot health and recovery:** each boot marks `status=booting`; the guest selftest marks the
  boot healthy only if all in-guest tests pass. Two consecutive failed boots make the next boot
  enter safe mode by default (recipe `automatic_rollback` off), or restore the `current_txn`
  snapshot pair when the recipe sets `automatic_rollback true`.
- **Guest tests:** normal BIOS/UEFI/persist boots now run **16/16 in-guest tests** (the original
  12 plus `recovery_snapshot_pair`, `recovery_manifest`, `recovery_restore`, `recovery_sentinel`).
  `make recovery-test` drove QEMU BIOS safe-mode and UEFI auto-rollback scenarios with two
  simulated failed boots each (`stainless.simulate.fail=1` on the Limine cmdline); its report
  `out/reports/tests/phase2-recovery.json` passed 7/7 checks, including
  `recovery_safe_mode=PASS`, `recovery_safe_mode_preserved=PASS` and
  `recovery_auto_rollback=PASS`.
- **Headroom:** no packages were added; `make phase1-budget` still passes the 412 MiB root
  partition and ≥ 24 MiB headroom assertion (T-P1-09).
- **Evidence artifacts:** uploaded by the `phase1-desktop` job (artifact name pattern
  `phase1-desktop-evidence-f64ca6a…-1`) containing `out/reports/tests/phase2-recovery.json`,
  `out/reports/artifacts-phase1.json`, `out/reports/tests/phase1-*.json` and serial logs with
  `STAINLESS_BOOT_HEALTH`, `STAINLESS_SAFE_MODE`, `STAINLESS_AUTO_ROLLBACK` and
  `STAINLESS_TESTS_DONE pass=16 fail=0` markers.

## Latest verified Phase 1 run — CI run 51691832682 (commit 85f0847, 2026-12-25)

- **CI results:** `unit` PASS (17 tests: 13 recipe + 4 ledger audit); `phase0-boot` PASS (13 m 42 s,
  Phase 0 regression preserved); `phase1-storage` PASS (21 m 14 s); `phase1-desktop` PASS
  (27 m 25 s: budget assertion PASS, BIOS + UEFI disk boots PASS, persistence PASS, corrupted
  image rejection PASS).
- **Environment:** GitHub-hosted `ubuntu-24.04` runner, Ruby 3.2.3, QEMU 8.2.2, TCG
  (`-accel tcg -cpu max`; runner `/dev/kvm` not read/write), OVMF 4M. **No physical hardware.**
- **Evidence artifacts (run 51691832682):**
  - `unit-evidence-85f08472d494ec8b632a2e385db8a3f471116dc1-1`
    (ID 17811381369, 732 B, zip sha256
    `c8b0527ff4110c9859912a100aaf3370a76d66ee1e1eb05f26962dd2f1e28155`) — `unit.json` (17/17 PASS).
  - `phase1-storage-evidence-85f08472d494ec8b632a2e385db8a3f471116dc1-1`
    (ID 17813040615, 612,730 B, zip sha256
    `26baa7ba3e3824c353cb6d3815e544e5c227a45dea6ffce3e626831454628d10`) — corrected codec matrix.
  - `phase1-desktop-evidence-85f08472d494ec8b632a2e385db8a3f471116dc1-1`
    (ID 17812756764, 112,557 B, zip sha256
    `a268778a52ea257adcc05b7308cd035fae9e94f8b30891a0ce2885eaf41b63c8`) — reports and logs
    including `tests/phase1-budget.json`, `phase1-systemd-postinst-chroot.log`,
    `phase1-systemd-deps.txt`, `artifacts-phase1.json`.
  - Phase 0 baseline artifact (run 51534186576): ISO 175,538,176 B, sha256
    `f5b137e3b6e374dddbe46a1e7ded2219aee11f459fcd25d3d942072874e34de3`.

### Phase 1 storage and boot chain (verified on 85f0847)

- GPT disk image now has a fixed **412 MiB root partition** (432,013,312 B, sectors 843,776 at
  start 200,704; data partition moves to sector 1,044,480; raw virtual disk 1,072,693,248 B =
  1023 MiB, still < 1 GiB) per D-013. Builder asserts root image < partition and headroom ≥
  24 MiB reserved Phase 2+3 budget; T-P1-09 budget test PASS on 85f0847 (exact
  `image_bytes`/`headroom_bytes` in `out/reports/tests/phase1-budget.json` and
  `artifacts-phase1.json`; for reference the earlier 957afb1 root image 403,734,528 B in this
  partition leaves 28,278,784 B = 26.97 MiB).
- BIOS boot (1 MiB) · FAT32 ESP 96 MiB (Limine 12.12.0, kernel `6.12.117+deb13-amd64`,
  initramfs 2,449,557 B) · read-only SquashFS root (zstd-15; storage payload 403,513,344 B) ·
  Btrfs data partition 512 MiB with subvolumes `@config`→`/stainless/config`,
  `@appdata`→`/stainless/appdata` (root:stainless 0775), `@home`→`/home` (stainless 0755).
  Temporary layers tmpfs: `/tmp`, `/run`, `/var/log`, `/var/tmp`, `/var/lib/dbus`, `/dev/shm`;
  runit service tree copied to `/run/service`.
- Generation `g36982a2005be`, manifest schema 2 inside `/etc/stainless/manifest.json`.
- Guest markers verified on **both** firmware paths:
  `STAINLESS_ROOT_MOUNTED fstype=squashfs dev=/dev/vda3 generation=… ro=1`,
  `STAINLESS_STORAGE generation=… root_dev=/dev/vda3 root_fstype=squashfs root_ro=1
  data_fstype=btrfs subvols=@config,@appdata,@home`,
  `STAINLESS_SESSION_READY display=:0 wm=dwm shell=fish audio=pipewire network=ipv4 generation=…`,
  `STAINLESS_MEM …`, `STAINLESS_BOOTTIME uptime_s=…`, `STAINLESS_TESTS_DONE pass=12 fail=0`.
- **BIOS** (`-machine pc`, virtio-blk, SeaBIOS): PASS on 85f0847 (T-P1-04).
  **UEFI** (`-machine q35`, OVMF 4M pflash, fresh VARS): PASS on 85f0847 (T-P1-05).
  **Persistence across reboot** (same disk, 2 boots): PASS on 85f0847 (T-P1-06).
  **Corrupted/truncated image rejection:** PASS on 85f0847 (T-P1-07).
  (Per-boot elapsed times for this run are in the artifacts' test JSON/serial logs; the previous
  verified baseline 26c52a7 recorded BIOS 175.415 s, UEFI 177.346 s, persist [176.621, 170.297] s.)

### In-guest functional tests (12/12 PASS on 85f0847)

x11, wm, fish, audio, network, pelican_input, layout (floating 896 px → tiled 1022 px),
narwhal, firefox (window mapped; 49 s under TCG on this run), glx_client (T-P1-16:
`glxprobe display=ok libgl=loaded glx=absent rc=0`), systemd_postinst (T-P1-11: probe postinst
re-run under runit, `rc=0 recorded=1 gap_closed=0`), data_writable.

### Measurements (emulator TCG; no earlier baseline existed)

| Metric | Value | Notes |
|---|---|---|
| Idle RAM at readiness | **142,736 kB used** (MemTotal 988,552 − MemAvailable 845,816 kB = 146.2 MB decimal / 139.4 MiB) | single readiness snapshot on 85f0847 in 1024 MiB QEMU TCG; previous verified 26c52a7 run measured 140,212 kB (boot-to-boot variation 1.8 %); full 60 s settle × 5 boots protocol still pending. |
| Kernel start → session ready | `STAINLESS_BOOTTIME uptime_s=100.78` | TCG emulator on 85f0847 (26c52a7: 103.69 s); SSD <5 s target not measured (no physical hardware). |
| QEMU spawn → all markers incl. tests | 85f0847 run PASS (timings in artifact JSON); 26c52a7 baseline: BIOS 175.415 s, UEFI 177.346 s, persist [176.621, 170.297] s | includes 12 tests (85f0847) and Firefox launch. |
| Compressed root (SquashFS zstd-15) | 403,513,344 B | storage payload on 85f0847. |
| Root partition | 412 MiB = 432,013,312 B | headroom budget 24 MiB reserved and asserted PASS (T-P1-09); exact image/headroom bytes in artifact. |
| Phase 0 ISO | 175,538,176 B | unchanged from Phase 0. |
| Desktop binary sizes | dwm 59,840 B, pelican 27,008 B, narwhal 18,592 B; glxprobe built (size in desktop-build.json) | stripped. |

Idle process RSS at readiness on 85f0847 (kB): Xorg 16,100; wireplumber 13,092; pipewire 6,828;
dwm 5,884; dbus-daemon 2,164; runsvdir 1,396 + 5×runsv ~1,488 each; selftest 1,788; run 1,836;
busybox 1,440. (26c52a7 comparison: Xorg 14,884; wireplumber 12,948; pipewire 6,776; dwm 5,792.)

### Compression comparison (phase1-storage re-measured on 85f0847, run 51691832682)

Method footnote (corrected Fix 4): each image was mounted `mount -o loop,ro` on the host, the
host page cache was dropped with `sync; echo 3 > /proc/sys/vm/drop_caches`, and then 150
deterministic regular files (2 KiB..256 KiB, sorted, one per floor(count/150)) were opened and
read sequentially with `File.binread`. The reported value is the **aggregate open+read+decompress
wall latency of the whole cold 150-file sample** — it is not a single-file latency and not an
image-wide cold-read throughput; sample_files, sample_B (3,373,900 B for SquashFS images,
3,373,386 B for EROFS images) and sample_MB/s are recorded per variant and printed by
`phase1-bench`; the JSON `method.read` documents the exact command.

| variant | bytes | ratio | build s | files | sample B | cold 150-file sample total (s) | sample MB/s |
|---|---|---|---|---|---|---|---|
| squashfs-xz-bcj | 369,659,904 | 0.3363 | 306.90 | 150 | 3,373,900 | 0.2729 | 12.36 |
| squashfs-zstd-19-1M | 373,309,440 | 0.3396 | 210.05 | 150 | 3,373,900 | 0.2625 | 12.85 |
| **squashfs-zstd-15 (chosen, provisional D-010)** | **403,513,344** | **0.3671** | **93.38** | **150** | **3,373,900** | **0.0698** | **48.35** |
| squashfs-gzip | 438,292,480 | 0.3987 | 68.19 | 150 | 3,373,900 | 0.1106 | 30.49 |
| squashfs-gzip-9 | 438,292,480 | 0.3987 | 69.16 | 150 | 3,373,900 | 0.1124 | 30.01 |
| erofs-lzma | 456,183,808 | 0.4150 | 280.57 | 150 | 3,373,386 | 0.0914 | 36.90 |
| squashfs-zstd-1 | 472,813,568 | 0.4301 | 7.41 | 150 | 3,373,900 | 0.0690 | 48.87 |
| erofs-deflate | 555,319,296 | 0.5052 | 33.54 | 150 | 3,373,386 | 0.0425 | 79.32 |
| squashfs-lz4 | 593,559,552 | 0.5400 | 7.26 | 150 | 3,373,900 | 0.0630 | 53.52 |
| erofs-lz4hc | 617,041,920 | 0.5613 | 33.98 | 150 | 3,373,386 | 0.0306 | 110.12 |
| erofs-lz4 | 671,125,504 | 0.6105 | 8.86 | 150 | 3,373,386 | 0.0318 | 106.24 |
| erofs-zstd / erofs-zstd-15 | unsupported | — | — | — | — | — | Ubuntu 24.04 erofs-utils exits 1 |

Per-codec guest boot-time comparison: **UNTESTED (T-P1-10)** — only the chosen configuration
has been booted; the choice is provisional (D-010).

### Component size breakdown (dpkg Installed-Size kB, top; unchanged on 85f0847)

firefox-esr 301,518 · libllvm19 126,696 · linux-image-6.12.117+deb13-amd64 108,901 ·
mesa-libgallium 41,615 · cpp-14-x86-64-linux-gnu 34,503 · libgtk-3-common 30,916 ·
libperl5.40 29,322 · libz3-4 27,142 · perl-modules-5.40 19,993 · coreutils 18,457 ·
fish-common 13,493 · adwaita-icon-theme 13,448 · libc6 13,223 · udev 10,236 ·
libgtk-3-0t64 10,029 · systemd 9,944 · fish 9,511.

### Optimisations kept (measured on 26c52a7; 85f0847 confirms RSS range)

- Strip `--strip-unneeded`: dwm 71,264→59,840 B (−16.0 %), pelican 32,488→27,008 B (−16.9 %),
  narwhal 22,736→18,592 B (−18.2 %).
- Xorg: disabling GLX/DRI modules + VideoRam 32→8→4 MiB cut Xorg RSS **63,868→14,884 kB
  (−48,984 kB, −76.7 %)** on 26c52a7; 85f0847 measured Xorg RSS 16,100 kB and idle used
  142,736 kB (still under 150 MB). Firefox still launches/maps a window (T-P1-04). Trade-offs:
  D-014, T-P1-16 PASS, T-P1-17/18 UNTESTED.
- Network: dhcpcd respawn storm replaced by single-process BusyBox udhcpc; `dhcpcd-base`
  removed. Covers cold connection + RAM only — D-012, T-P1-12..15.
- Readiness/selftest keep-alive switched to BusyBox sleep; rootfs excludes /boot, apt caches,
  docs, man/info, logs and pseudo-fs contents.
- Boot-chain fixes: runit service tree on tmpfs `/run/service`; `/run/user/1000` ownership;
  crc32c crypto algorithm modules loaded before libcrc32c (softdep).

### Known optimisation candidates (not changed this session)

- **PipeWire/WirePlumber idle cost (T-P1-19 UNTESTED):** measured RSS 6,828 kB + 13,092 kB =
  **19,920 kB (~19.5 MiB)** on 85f0847 (26c52a7: 6,776 + 12,948 = 19,724 kB, ~19.3 MiB) at
  idle with no audio client, conflicting with the spec rule to start optional helpers only when
  needed. Proposed on-demand start test: start PipeWire/WirePlumber on first audio client and
  stop after an idle timeout; verify audio session still passes and measure idle RAM reduction
  under the 60 s settle protocol. Decision D-015.
- **mesa/llvm19 (~230 MB installed)** hard dependency chain of GTK/Firefox
  (`libgbm1 → mesa-libgallium → libllvm19`); Xorg no longer loads it at runtime after GLX/DRI
  was disabled.
- **systemd/udev packages (20,180 kB installed)** installed but not PID 1 — see D-011.

## Known gaps / blockers

- **Physical hardware:** SSD <5 s boot, real GPU/audio/Wi-Fi, USB and reference desktop remain
  UNTESTED/BLOCKED (T-P1-14 Wi-Fi switching BLOCKED: no Wi-Fi hardware/firmware in QEMU runner).
- **Idle-RAM protocol:** single readiness snapshot, not 60 s settle + 60×1 s × 5 boots; observed
  snapshot range 140,212–142,736 kB across 26c52a7/85f0847.
- **Codec boot-time comparison (T-P1-10):** UNTESTED; selection provisional (D-010).
- **systemd-under-runit gap (T-P1-11 / D-011):** probe test PASS on 85f0847; gap NOT closed.
  Installed packages shipping systemd units are listed in D-011; udev daemon is not started and
  systemctl unit handling is unsupported under runit.
- **Network benchmark scope (T-P1-12..15 / D-012):** reconnect-after-sleep UNTESTED, Wi-Fi
  switching BLOCKED, candidate comparison UNTESTED; only cold DHCP connect is covered (inside
  T-P1-04).
- **GLX/DRI disabled (T-P1-17/18 / D-014):** Firefox WebGL/video and optional gaming Box remain
  UNTESTED under the disabled configuration.
- Not in Phase 1 scope yet: RAM boot (`stainless.ramboot`), settings GUI/recipe persistence, Boxes, installer, recovery, USB image, signed release, Wine/gaming, full Pelican/Narwhal feature sets, compositor on demand, multi-monitor profiles, sandboxing, full-disk encryption. (Phase 2 transactions, boot health, safe mode, manual restore and opt-in automatic rollback are now implemented and verified — see the Phase 2 run above and T-P2-01..06.)
- `make kernel|usb|bench|release` still fail explicitly.
- Phase 2 root additions use well under the ≤8 MiB budgeted headroom; `make phase1-budget` passes.

## Reproduction commands

```sh
ruby tests/unit/run_all.rb             # 17 unit tests (13 recipe parser + 4 ledger audit T-L-01..04)
ruby build/fetch_limine.rb             # pinned Limine v12.12.0 (sha256 + GPG)
ruby build/phase1.rb rootfs            # Debian snapshot rootfs + desktop package set + systemd probe
ruby build/desktop.rb                  # dwm 6.8 fork + Pelican + Narwhal + glxprobe
ruby build/phase1_disk.rb disk         # ESP + SquashFS root (412 MiB partition) + Btrfs data + GPT image
ruby tests/images/phase1_budget.rb --out out
ruby tests/images/qemu_disk_smoke.rb --firmware bios --disk out/images/stainless-phase1-disk.img --out out --timeout 480 --boots 1 --report out/reports/tests/phase1-smoke-bios.json
ruby tests/images/qemu_disk_smoke.rb --firmware uefi --disk out/images/stainless-phase1-disk.img --out out --timeout 480 --boots 1 --report out/reports/tests/phase1-smoke-uefi.json
ruby tests/images/qemu_disk_smoke.rb --firmware bios --disk out/images/stainless-phase1-disk.img --out out --timeout 480 --boots 2 --report out/reports/tests/phase1-persist.json
ruby tests/images/phase1_negative.rb --out out --disk out/images/stainless-phase1-disk.img
ruby tests/images/phase2_recovery.rb --out out --disk out/images/stainless-phase1-disk.img
ruby build/phase1.rb bench             # SquashFS/EROFS codec matrix (corrected cold-sample method)
```

## Next executable step (Phase 2 follow-ups — not started in this session)

Config `apply/export/reimport` CLI wiring for the recipe (persisting desktop/config edits into
the transaction/journal path), then the remaining roadmap features (Boxes store, graphical
installer and recovery, hardware manager/RAM boot, desktop apps, signed releases).
