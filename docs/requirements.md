# Stainless Linux · requirements ledger

Maps the 72 binding decisions to components, acceptance criteria, test IDs, status and evidence.
Status vocabulary: **PASS / FAIL / SKIP / BLOCKED / UNTESTED**. Nothing in this file is PASS until
a CI or local run has produced the named evidence report under `out/reports/`. "implemented" means
code exists but is **UNTESTED** — it is never a claim of working end-to-end functionality.

**Graphical parity (D-018):** every user-facing capability — Boxes, snapshots and recovery,
settings, updates and launching boxed apps — must be operable from a desktop app as well as the
CLI. CLI-only behaviour is incomplete until its app exists; the CLI stays for scripting, headless
and recovery use. The Boxes app (`stainless-boxes`) and Snapshots and Recovery app
(`stainless-snapshots`) are implemented in development HEAD with guest smoke tests and are
UNTESTED until CI records them; the Settings app and launcher are planned, so no PASS row claims
the apps yet.

Phase 0 executed in CI run 51534186576 (commit `cab095f`, 2026-12-24), job `phase0-boot` PASS;
evidence artifact `phase0-evidence-cab095fef05535aea93f2768963b2e8ec61ba87f-1` (artifact ID
17747042129, 171,785,807 bytes, zip sha256 `7a55fd2905468fc61c2447db599f51f816589039378508975a82ecadacf5a110`)
contains `out/reports/*.json`, `out/logs/*` and the ISO. Environment: GitHub ubuntu-24.04 runner,
QEMU 8.2.2, TCG (runner `/dev/kvm` not read/write). Physical-hardware validation remains UNTESTED.

| Test ID | Scope | Result | Evidence |
|---|---|---|---|
| T-U-01 | recipe parser unit tests (13 cases) | PASS | CI job unit 159267417626 |
| T-P0-01 | doctor capabilities report | PASS | out/reports/doctor.json |
| T-P0-02 | pinned Limine v12.12.0 fetch (sha256 + GPG) and source build | PASS | out/logs/fetch-limine.log, out/stage/limine/install.ok |
| T-P0-03 | debootstrap trixie snapshot + chroot package install | PASS | out/reports/phase0-packages.txt, manifest.json |
| T-P0-04 | initramfs + hybrid ISO assembly, artifact digests | PASS | out/reports/artifacts-phase0.json |
| T-P0-05 | QEMU SeaBIOS (`-machine pc`) smoke | PASS, 20.543 s TCG | out/reports/tests/smoke-bios.json |
| T-P0-06 | QEMU OVMF 4M pflash (`-machine q35`, fresh VARS) smoke | PASS, 33.892 s TCG | out/reports/tests/smoke-uefi.json |
| T-P0-07 | negative harness tests (missing marker, truncated ISO) | PASS | out/reports/tests/negative-test.json |

Verified guest markers (both firmwares, generation `g0f9c701a8152`, kernel `6.12.117+deb13-amd64`):
`STAINLESS_INIT_OK phase=early-userspace generation=g0f9c701a8152`,
`STAINLESS_READY schema=1 generation=g0f9c701a8152 arch=x86_64 kernel=6.12.117+deb13-amd64 pid=186`,
`STAINLESS_SV run: /etc/service/readiness: (pid 186) 0s`.
Artifact: `out/images/stainless-phase0.iso` 175,538,176 bytes, sha256
`f5b137e3b6e374dddbe46a1e7ded2219aee11f459fcd25d3d942072874e34de3`. No baseline exists before this run.

Last verified revision: commit `85f0847`, CI run 51691832682 (2026-12-25), jobs `unit`
(17 tests: 13 recipe + 4 ledger audit), `phase0-boot` (13 m 42 s), `phase1-storage` (21 m 14 s),
`phase1-desktop` (27 m 25 s) all PASS. Environment: GitHub ubuntu-24.04 runner, QEMU 8.2.2 TCG
(`/dev/kvm` not read/write), OVMF 4M, no physical hardware. Artifacts of run 51691832682:
`unit-evidence-85f08472d494ec8b632a2e385db8a3f471116dc1-1` (ID 17811381369, 732 B, zip sha256
`c8b0527ff4110c9859912a100aaf3370a76d66ee1e1eb05f26962dd2f1e28155`),
`phase1-storage-evidence-85f08472d494ec8b632a2e385db8a3f471116dc1-1` (ID 17813040615, 612,730 B,
zip sha256 `26baa7ba3e3824c353cb6d3815e544e5c227a45dea6ffce3e626831454628d10`) and
`phase1-desktop-evidence-85f08472d494ec8b632a2e385db8a3f471116dc1-1` (ID 17812756764, 112,557 B,
zip sha256 `a268778a52ea257adcc05b7308cd035fae9e94f8b30891a0ce2885eaf41b63c8`).
Previous verified baseline: commit `26c52a7`, CI run 51681227849 (2026-12-24), all four jobs
PASS; artifacts `phase1-desktop-evidence-26c52a7…-1` (ID 17809110257) and
`phase1-storage-evidence-f4a9216…-1` (ID 17803513038). A docs-only HEAD on top of 85f0847 is
not CI-verified (see progress.md rule).

| Test ID | Scope | Result | Evidence |
|---|---|---|---|
| T-P1-01 | SquashFS/EROFS codec matrix (11 built, 2 EROFS zstd unsupported); cold-read column is aggregate 150-file sample latency with host page cache dropped, re-measured on 85f0847 with sample bytes and MB/s | PASS | out/reports/phase1-compression.json/.txt (run 51691832682, artifact 17813040615) |
| T-P1-02 | desktop build: pinned dwm 6.8 + config.h, Pelican, Narwhal, glxprobe; strip sizes | PASS (glxprobe built & exercised by T-P1-16) | out/reports/desktop-build.json (artifact 17812756764) |
| T-P1-03 | GPT disk image: ESP+read-only SquashFS root+Btrfs data, generation g36982a2005be, root partition 412 MiB | PASS | out/reports/artifacts-phase1.json (artifact 17812756764) |
| T-P1-04 | QEMU BIOS disk boot + in-guest tests (12 on 85f0847 incl. glx_client, systemd_postinst) | PASS on 85f0847 (run 51691832682); 26c52a7 timing reference 175.415 s TCG | out/reports/tests/phase1-smoke-bios.json |
| T-P1-05 | QEMU UEFI (OVMF 4M, fresh VARS) disk boot + in-guest tests on 412 MiB layout | PASS on 85f0847; 26c52a7 timing reference 177.346 s TCG | out/reports/tests/phase1-smoke-uefi.json |
| T-P1-06 | persistence across reboot: config token write then verify (2 boots) | PASS on 85f0847 (2 boots); 26c52a7 timing [176.621, 170.297] s TCG | out/reports/tests/phase1-persist.json |
| T-P1-07 | corrupted root superblock (STAINLESS_ROOT_FAIL) and truncated disk rejected | PASS (85f0847) | out/reports/tests/phase1-negative.json |
| T-P1-08 | guest measurements: memory, per-process RSS, boot uptime, size breakdown | PASS (snapshot 142,736 kB used on 85f0847; full settle protocol pending) | serial markers on 85f0847; artifacts-phase1.json |
| T-L-01 | ledger audit: stated PASS count equals enumerated PASS IDs and matches requirements.md PASS rows | PASS on 85f0847 (unit 17/17) | out/reports/tests/unit.json (artifact 17811381369) |
| T-L-02 | verified revision / HEAD rule present with current status line | PASS on 85f0847 | out/reports/tests/unit.json |
| T-L-03 | codec sample-method footnote present; boot-time cross-check flagged (T-P1-10); D-010 provisional recorded | PASS on 85f0847 | out/reports/tests/unit.json |
| T-L-04 | decision records D-011…D-015 present with test IDs for slack, systemd, network, GLX, audio | PASS on 85f0847 | out/reports/tests/unit.json |
| T-P1-09 | root partition headroom assertion: root image < 412 MiB partition, headroom ≥ 24 MiB budget, raw virtual disk ≤ 1 GiB (D-013) | PASS on 85f0847 | out/reports/tests/phase1-budget.json; out/reports/artifacts-phase1.json (artifact 17812756764) |
| T-P1-10 | per-codec guest boot-time comparison (SquashFS zstd-15 vs xz-bcj vs EROFS) under §8 protocol | UNTESTED | — (D-010 provisional choice) |
| T-P1-11 | systemd-expecting package postinst probe (`stainless-systemd-probe`) under chroot and under runit; records behavior, gap not closed | PASS test on 85f0847 (`systemd_postinst=PASS rc=0 recorded=1 gap_closed=0`); gap NOT closed | out/reports/phase1-systemd-postinst-chroot.log; out/reports/phase1-systemd-deps.txt; out/logs/phase1-smoke-bios-boot1.serial.log |
| T-P1-12 | network benchmark scope: cold connection (covered in T-P1-04), reconnect, Wi-Fi switching, RAM, size | UNTESTED (partial: cold connection verified via T-P1-04 network=PASS) | out/logs/phase1-smoke-bios-boot1.serial.log |
| T-P1-13 | network reconnect after suspend/sleep | UNTESTED | — |
| T-P1-14 | Wi-Fi switching | BLOCKED (no Wi-Fi hardware/firmware in QEMU runner) | — |
| T-P1-15 | network candidate comparison (dhcpcd/udhcpc/NetworkManager/iwd: cold, reconnect, Wi-Fi, RAM, size) | UNTESTED | — |
| T-P1-16 | GLX client (`glxprobe`) under GLX/DRI-disabled Xorg reports `libgl=loaded glx=absent` | PASS on 85f0847 (`glxprobe display=ok libgl=loaded glx=absent rc=0`) | out/logs/phase1-smoke-bios-boot1.serial.log; artifact 17812756764 |
| T-P1-17 | Firefox ESR WebGL/video playback under disabled GLX/DRI | UNTESTED | — |
| T-P1-18 | optional gaming Box compatibility under disabled GLX/DRI | UNTESTED | — |
| T-P1-19 | PipeWire/WirePlumber on-demand start idle-RAM reduction test (19,920 kB idle on 85f0847) | UNTESTED | — |
| T-P2-01 | transaction begin/commit takes read-only Btrfs snapshot pair of @config and @appdata before the change | PASS on f64ca6a | out/logs/phase1-smoke-bios-boot1.serial.log (`recovery_snapshot_pair=PASS`); same on UEFI and persist boots (phase1-desktop job 159913645799) |
| T-P2-02 | generation manifest and journal record each committed transaction | PASS on f64ca6a | out/logs/phase1-smoke-bios-boot1.serial.log (`recovery_manifest=PASS`); manifest.json + journal under /stainless/snapshots |
| T-P2-03 | manual restore reverts @config/@appdata to a snapshot and preserves a sentinel document in @home | PASS on f64ca6a | out/logs/phase1-smoke-bios-boot1.serial.log (`recovery_restore=PASS`, `recovery_sentinel=PASS`) |
| T-P2-04 | two consecutive failed boots enter safe mode; automatic rollback stays off by default | PASS on f64ca6a | out/reports/tests/phase2-recovery.json (`safe_mode_after_two_failed_boots`, BIOS, 2 simulated failed boots) |
| T-P2-05 | opt-in automatic_rollback restores the snapshot pair after two failed boots | PASS on f64ca6a | out/reports/tests/phase2-recovery.json (`auto_rollback_after_two_failed_boots`, UEFI, 2 simulated failed boots) |
| T-P2-06 | recovery-test target runs QEMU BIOS safe-mode and UEFI auto-rollback scenarios | PASS on f64ca6a | out/reports/tests/phase2-recovery.json (7/7 checks PASS); phase1-desktop job 159913645799 |
| T-B-01 | APT/dpkg adapter installs a local .deb into a box and resolves a local dependency | PASS on version 3.0 | log `boxes_apt_install=PASS` (job 159968571917) |
| T-B-02 | separate boxes keep independent app roots while reusing a shared dependency | PASS on version 3.0 | log `boxes_separate=PASS` (job 159968571917) |
| T-B-03 | shared dependency reference count keeps the dep while another box uses it and cleans it at refs=0 | PASS on version 3.0 | log `boxes_shared_dep_refcount=PASS` (job 159968571917) |
| T-B-04 | put-away packs a verified offline bundle and removes the active box | PASS on version 3.0 | log `boxes_put_away=PASS` (job 159968571917) |
| T-B-05 | bundle verify accepts the valid bundle and rejects a tampered bundle | PASS on version 3.0 | log `boxes_verify=PASS` (job 159968571917) |
| T-B-06 | restore rebuilds the box and shared dependency offline from a bundle | PASS on version 3.0 | log `boxes_restore=PASS` (job 159968571917) |
| T-B-07 | AppImage and Flatpak adapters install into separate boxes | PASS on version 3.0 | log `boxes_adapters=PASS` (job 159968571917) |
| T-B-08 | updates are manual by default with an independent auto-update switch | PASS on version 3.0 | log `boxes_updates_default_switch=PASS` (job 159968571917) |

| # | Decision (binding) | Component(s) | Acceptance criteria / test IDs | Status | Evidence |
|---|---|---|---|---|---|
| 01 | x86-64 only | build, kernel | amd64 image boots under QEMU BIOS+UEFI; physical PCs UNTESTED | PASS | T-P0-05/06; CI 51534186576 |
| 02 | Independent Linux image | monorepo `build/`, `boot/`, `images/` | Phase 0 image assembled from pinned inputs, not a remaster | PASS | T-P0-03/04; artifact `artifacts-phase0.json` |
| 03 | Snapshot each managed change; safe mode after repeated failures; manual restore first; auto-rollback opt-in | `core/transactions/` (Phase 2) | one snapshot per committed op; 2 failed boots → safe mode; rollback switch independent, off by default | PASS | T-P2-01..06; out/reports/tests/phase2-recovery.json (f64ca6a) |
| 04 | Core from Debian packages (pinned stable) + scoped Stainless overrides | `build/lock.yml`, `build/phase0.rb` | snapshot `20261214T204653Z` + Release.gpg-authenticated debootstrap; overrides repo later | PASS | T-P0-03; out/logs/phase0.log |
| 05 | Configured LTS kernel | `kernel/`, `linux-image-amd64` (trixie) | boots Debian LTS 6.12.117+deb13-amd64 (Phase 0+1); custom `kernel/` config fragments not built | UNTESTED | — |
| 06 | Skippable boot driver manager (auto match, manual, offline fallback) | `core/hardware/`, `apps/` (Phase 4) | — | UNTESTED | — |
| 07 | runit supervision | `boot/init`, `boot/service/readiness/run`, `boot/phase1/services/` | runsvdir PID 1; guest `sv status` shows `run:`; Phase 1 runs xorg, net, session, readiness, selftest under runit from tmpfs /run/service; systemd/udev packages installed but not PID 1 — gap recorded in D-011 and probe T-P1-11 PASS; gap NOT closed | PASS | T-P0-05/06; T-P1-04/05/11 |
| 08 | glibc | rootfs from Debian | glibc 2.41-12+deb13u5 userspace boots under runit | PASS | out/logs/phase0.log (libc-bin trigger) |
| 09 | BusyBox + GNU exceptions | `busybox-static` + Debian GNU tools | busybox-static 1:1.37.0-6+b9 is initramfs sh/mount/insmod, udhcpc DHCP client and sleeper; Debian GNU tools remain in rootfs | PASS | T-P0-03; T-P1-04 |
| 10 | Fish interactive shell | session (Phase 1) | retain /bin/sh for scripts | UNTESTED (not implemented) | — |
| 11 | Limine bootloader | `build/fetch_limine.rb`, `boot/limine.conf` | v12.12.0 source sha256 verified + GPG verified; built with clang/lld; boots both firmwares | PASS | T-P0-02/05/06; out/logs/fetch-limine.log |
| 12 | BIOS and UEFI | `boot/`, `tests/images/qemu_smoke.rb` | separate SeaBIOS and OVMF(Q35, fresh VARS) boots reach guest markers (QEMU only; physical hardware UNTESTED) | PASS | T-P0-05 (20.543 s TCG), T-P0-06 (33.892 s TCG) |
| 13 | Btrfs writable data | `build/phase1_disk.rb`, `boot/phase1/init` | Btrfs partition with @config/@appdata/@home mounted at boot; token written to @config survives reboot | PASS | T-P1-03/04/06 |
| 14 | Compare SquashFS and EROFS | `build/phase1.rb bench` | identical payload, 11 variants built (7 SquashFS, 4 EROFS; EROFS zstd unsupported by erofs-utils); SquashFS zstd-15 chosen | PASS | T-P1-01; D-007 |
| 15 | Tune compression codecs | `build/phase1.rb bench` | codecs, levels (zstd 1/15/19, gzip 9, lz4hc), block sizes (128K/1M) measured; deeper tuning in Phase 6 | PASS | T-P1-01; D-007 |
| 16 | Hybrid mutability | `boot/phase1/init` | read-only SquashFS root (ro=1 verified) + writable Btrfs subvolumes/tmpfs; root image never written at runtime | PASS | T-P1-04/05; `STAINLESS_STORAGE` |
| 17 | Separate layers | `build/phase1_disk.rb` | @config → /stainless/config, @appdata → /stainless/appdata, @home → /home; /tmp,/run,/var/log,/var/tmp,/var/lib/dbus tmpfs | PASS | T-P1-03/04/06 |
| 18 | Normal caching + optional RAM boot | Phase 4 | RAM-boot memory check + safe-to-remove proof | UNTESTED (not implemented) | — |
| 19 | <1 GB practical, 512 MB stretch | image | root SquashFS 403,513,344 B (zstd-15) + initramfs 2,449,557 B + ESP files; root partition 412 MiB (T-P1-09 PASS on 85f0847); installer/recovery/signatures not built so full shipping artifact is not yet measurable | UNTESTED (partial) | T-P1-01/03/09; D-007/D-013 |
| 20 | <150 MB idle RAM | Phase 1 readiness snapshot | 142,736 kB used on 85f0847 (146.2 MB decimal / 139.4 MiB); previous 26c52a7 run 140,212 kB; single snapshot in 1024 MiB QEMU TCG, full 60 s settle ×60×5 boots protocol still to run | PASS (snapshot) | T-P1-08; STAINLESS_MEM on 85f0847 |
| 21 | <5 s to interactive desktop | guest `STAINLESS_BOOTTIME` | TCG emulator kernel→session ready 103.69 s; >=10 cold boots / SSD / USB / firmware-to-ready not measured (no physical hardware) | UNTESTED | — |
| 22 | Adaptive CPU policy | Phase 4 `core/hardware/` | — | UNTESTED (not implemented) | — |
| 23 | Hardware-based low-memory policy | Phase 4 | compare swap/ZRAM/caching | UNTESTED (not implemented) | — |
| 24 | Conflict priority order | docs | used to resolve alternatives; recorded in decisions | UNTESTED (process rule) | docs/decisions.md |
| 25 | Custom APT/dpkg frontend | `core/adapters/apt-dpkg.sh`, `core/boxes/stainless-store` | shared store/CLI local .deb install with dependency resolution | PASS | T-B-01; version 3.0 |
| 26 | Flatpak/AppImage/EXE-MSIE/source/Arch/compressed modules | `core/adapters/`, `core/boxes/` | Flatpak and AppImage adapters install/archive/restore offline; other adapter modules pending | PASS (partial) | T-B-07; version 3.0 |
| 27 | Unified store + CLI | `core/boxes/stainless-store` | shared store/CLI install, list, deps, pack, verify, put-away, restore, remove, update, updates | PASS | T-B-01..08; version 3.0 |
| 28 | Shared deps with safeguards | `core/boxes/` refs | never remove shared dependency while referenced; clean at refs=0 | PASS | T-B-02/03/06; version 3.0 |
| 29 | Stable core, current apps | `build/`, adapters | — | UNTESTED (not implemented) | — |
| 30 | Manual updates by default; separate auto-update switch | `core/boxes/stainless-store` settings | independent of auto-rollback; manual default, automatic opt-in | PASS | T-B-08; version 3.0 |
| 31 | Custom dwm fork | `desktop/dwm/config.h`, `build/desktop.rb` | upstream dwm 6.8 (sha256 pinned) + Stainless config.h; binary 59,840 B stripped | PASS | T-P1-02/04 |
| 32 | X11 | `boot/phase1/services/xorg/run` | real Xorg server :0 (dummy driver 1024x768) in guest; xdpyinfo + EWMH check pass | PASS | T-P1-04/05 |
| 33 | Floating windows with optional tiling | dwm fork | floating default 896 px, Mod+t tiled 1022 px at runtime, Mod+f back | PASS | T-P1-04; `layout` test |
| 34 | Original modern blend (stainless steel/ocean) | `desktop/dwm/config.h` | steel/ocean colours on dwm; full theme system + settings app not implemented | UNTESTED (partial) | — |
| 35 | Configurable presets with preview/reset/recovery | settings | — | UNTESTED (not implemented) | — |
| 36 | Adaptive effects | settings | reduced motion; safe fallback | UNTESTED (not implemented) | — |
| 37 | Compositor on demand | session | no permanent compositor | UNTESTED (not implemented) | — |
| 38 | Compare toolkit vs custom-rendered settings | bench (Phase 6) | measured libs/memory/CPU | UNTESTED (not implemented) | — |
| 39 | Unified settings | `apps/settings` | — | UNTESTED (not implemented) | — |
| 40 | Editable desktop settings list | settings, `core/config/` | recipe parser exists (unit tests planned T-U-01) | UNTESTED (parser implemented) | — |
| 41 | Firefox ESR (LibreWolf only by approval) | rootfs `firefox-esr` 153.5.1esr-1~deb13u1 | launches under X11/dwm in guest and maps a visible window (16–22 s TCG); LibreWolf not evaluated | PASS | T-P1-04; `firefox` test |
| 42 | Narwhal file manager | `apps/narwhal/narwhal.c` | initial X11+Xft explorer: path bar, sorted list, keyboard/mouse nav; window+title+navigation verified in guest; tabs/copy/trash/previews not yet | PASS (initial) | T-P1-02/04 |
| 43 | Pelican terminal (Kitty-inspired) | `apps/pelican/pelican.c` | initial X11+Xft terminal: fish over PTY, UTF-8, bounded scrollback (2000), ANSI subset, selection/clipboard code; typing via XTEST verified in guest | PASS (initial) | T-P1-02/04 |
| 44 | Basic offline docs + online office chooser | `apps/` | — | UNTESTED (not implemented) | — |
| 45 | Full utility catalogue as optional Boxes | `apps/`, `core/boxes` | core recovery works without them | UNTESTED (not implemented) | — |
| 46 | Detect and offer graphics drivers | driver manager | record hardware IDs | UNTESTED (not implemented) | — |
| 47 | Separate Wine envs; Proton for gaming | `core/adapters/wine` | repair/removal | UNTESTED (not implemented) | — |
| 48 | Optional gaming module | gaming Box | — | UNTESTED (not implemented) | — |
| 49 | 32-bit libs as needed | gaming Box | — | UNTESTED (not implemented) | — |
| 50 | PipeWire + WirePlumber | `boot/phase1/session.sh` | both run under stainless session bus and pass guest audio readiness; idle RSS 19,920 kB on 85f0847 (26c52a7: 19,724 kB) flagged as on-demand optimisation candidate (D-015, T-P1-19 UNTESTED); QEMU has no audio hardware → HDMI/speaker/mic tests UNTESTED | PASS (process/session) | T-P1-04 |
| 51 | Benchmark network candidates | `boot/phase1/services/net/run` | BusyBox udhcpc obtains IPv4 via QEMU user net (cold connect verified inside T-P1-04); reconnect-after-sleep (T-P1-13 UNTESTED), Wi-Fi switching (T-P1-14 BLOCKED, no Wi-Fi hardware in QEMU), candidate comparison (T-P1-15 UNTESTED), scope benchmark T-P1-12; D-012 | UNTESTED (partial) | T-P1-04; D-012 |
| 52 | Per-computer display profiles on USB, timed revert | `core/hardware/` | left primary, hot unplug, safe single display | UNTESTED (not implemented) | — |
| 53 | Standard account + graphical elevation | session | stainless uid 1000 session via chpst; graphical elevation UI not implemented | UNTESTED (partial) | — |
| 54 | Untrusted apps sandboxed by default | sandbox adapter | block when isolation impossible | UNTESTED (not implemented) | — |
| 55 | Optional full-disk encryption | installer, early boot | disposable-key recovery test | UNTESTED (not implemented) | — |
| 56 | Required protections | all | each protection has a test ID | UNTESTED (not implemented) | — |
| 57 | Versioned rebuildable configuration | `core/config/` | parser/export tested; generation manifest schema 2 written; GUI/CLI settings commit path (Phase 2) not built | UNTESTED (partial) | T-U-01 |
| 58 | Ruby-inspired declarative config language | `core/config/stainless_recipe.rb` | strict grammar, no eval, line errors, deterministic export; GUI settings persistence via recipe still pending | PASS | T-U-01 (13 unit tests) |
| 59 | Installer boot modes (main/frugal/persistent USB/live/RAM) | installer (Phases 3–4) | mode-by-mode matrix | UNTESTED (not implemented) | — |
| 60 | One modular base | whole tree | Boxes = modules | UNTESTED (outline only) | — |
| 61 | Lightweight original graphical installer | `apps/installer` | minimal RAM/storage | UNTESTED (not implemented) | — |
| 62 | Portable drive adapts to new PC | profiles | detect changes, reuse profiles | UNTESTED (not implemented) | — |
| 63 | Extra drives suggested by placement | installer | — | UNTESTED (not implemented) | — |
| 64 | Ruby + C++ | build tooling Ruby; native tools C | Ruby 3.2 orchestration in CI; dwm fork (upstream C, MIT/X) and original Pelican/Narwhal in C compiled and run in guest; no C++ component yet | PASS | T-P1-02/04; T-P0-01..04 |
| 65 | Ruby script orchestration | `build/`, `tests/`, `.github/workflows/ci.yml` | Ruby build and test scripts invoked directly in CI; each script does real work or fails loudly | PASS | CI jobs phase0-boot, phase1-storage, phase1-desktop |
| 66 | Component-specific licences | `licenses/` | inventory + notices | UNTESTED (scaffold only) | — |
| 67 | Monorepo | repository layout | layout created and pushed to `samritzenthaler/stainless-linux` | PASS | commit cab095f |
| 68 | Release outputs (USB raw, source archive, checksums+signatures, hybrid ISO) | release scripts | release outputs not implemented; Phase 1 GPT disk image and Phase 0 hybrid ISO exist, no USB raw image, source archive or signed release | UNTESTED (not implemented) | — |
| 69 | Full regression suite | `tests/`, CI | CI runs unit (17 tests incl. T-L-01..04 ledger audit), phase0-boot (BIOS/UEFI ISO), phase1-storage, phase1-desktop (BIOS/UEFI disk, persist, negative, budget T-P1-09); desktop/failure-injection/interruption matrices still incomplete | UNTESTED (partial) | T-U-01; T-L-01..04; T-P0-*; T-P1-* |
| 70 | Benchmark and escalate deviations | docs/decisions.md | deviations escalated before adoption | UNTESTED (process rule) | — |
| 71 | Boxes signature feature | `core/boxes/`, `core/adapters/` | pack/verify/restore offline round-trip, separate boxes and reference-counted shared deps | PASS | T-B-01..08; version 3.0 |
| 72 | Name: Stainless Linux | all surfaces | product name in recipe/product checks, boot menu and markers | PASS | T-U-01; smoke reports |
