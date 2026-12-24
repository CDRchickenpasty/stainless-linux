# Stainless Linux · requirements ledger

Maps the 72 binding decisions to components, acceptance criteria, test IDs, status and evidence.
Status vocabulary: **PASS / FAIL / SKIP / BLOCKED / UNTESTED**. Nothing in this file is PASS until
a CI or local run has produced the named evidence report under `out/reports/`. "implemented" means
code exists but is **UNTESTED** — it is never a claim of working end-to-end functionality.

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

Last verified Phase 1 baseline: commit `26c52a7`, CI run 51681227849 (2026-12-24), jobs `unit`
(13 tests), `phase0-boot`, `phase1-storage`, `phase1-desktop` all PASS. Environment: GitHub
ubuntu-24.04 runner, QEMU 8.2.2 TCG (`/dev/kvm` not read/write), OVMF 4M, no physical hardware.
Artifacts: `phase1-desktop-evidence-26c52a7e0d3e1231d6f8450c4757e34f2b75582b-1`
(ID 17809110257, 109,756 B, zip sha256
`61ddb8237da97d59b9523a2d3ec2b2f0b63e7c554c0b1e156449b211414ee796`) and
`phase1-storage-evidence-f4a9216be0308f9c86da3dfb586b2e85104f3dad-1` (ID 17803513038, 611,471 B,
zip sha256 `5950e0c6cf5715e09a8af8a5c551b8589a3782d9684088a61db6c9c90c4724c7`).
This fix commit (ledger/measurement corrections) adds tests whose status is UNTESTED until its CI
run passes; docs-only updates after that run record the new revision and digests.

| Test ID | Scope | Result | Evidence |
|---|---|---|---|
| T-P1-01 | SquashFS/EROFS codec matrix (11 built, 2 EROFS zstd unsupported); cold-read column is the aggregate 150-file sample latency with host page cache dropped | PASS | out/reports/phase1-compression.json (phase1-storage) |
| T-P1-02 | desktop build: pinned dwm 6.8 + config.h, Pelican, Narwhal, glxprobe; strip sizes | PASS (glxprobe pending CI) | out/reports/desktop-build.json |
| T-P1-03 | GPT disk image: ESP+read-only SquashFS root+Btrfs data, generation g36982a2005be | PASS | out/reports/artifacts-phase1.json |
| T-P1-04 | QEMU BIOS disk boot + in-guest tests (10 on 26c52a7; 12 on fix commit with glx_client/systemd_postinst) | PASS, 175.415 s TCG to all markers on 26c52a7; fix commit pending CI | out/reports/tests/phase1-smoke-bios.json |
| T-P1-05 | QEMU UEFI (OVMF 4M, fresh VARS) disk boot + in-guest tests | PASS, 177.346 s TCG on 26c52a7; fix commit pending CI (412 MiB root partition re-verification) | out/reports/tests/phase1-smoke-uefi.json |
| T-P1-06 | persistence across reboot: config token write then verify (2 boots) | PASS [176.621, 170.297] s TCG on 26c52a7 | out/reports/tests/phase1-persist.json |
| T-P1-07 | corrupted root superblock (STAINLESS_ROOT_FAIL) and truncated disk rejected | PASS | out/reports/tests/phase1-negative.json |
| T-P1-08 | guest measurements: memory, per-process RSS, boot uptime, size breakdown | PASS (snapshot; full settle protocol pending) | out/reports/artifacts-phase1.json; serial markers on 26c52a7 |
| T-L-01 | ledger audit: stated PASS count equals enumerated PASS IDs and matches requirements.md PASS rows | UNTESTED (pending CI on fix commit) | out/reports/tests/unit.json |
| T-L-02 | verified revision / HEAD rule present with current status line | UNTESTED (pending CI on fix commit) | out/reports/tests/unit.json |
| T-L-03 | codec sample-method footnote present; boot-time cross-check flagged (T-P1-10); D-010 provisional recorded | UNTESTED (pending CI on fix commit) | out/reports/tests/unit.json |
| T-L-04 | decision records D-011…D-015 present with test IDs for slack, systemd, network, GLX, audio | UNTESTED (pending CI on fix commit) | out/reports/tests/unit.json |
| T-P1-09 | root partition headroom assertion: root image < 412 MiB partition, headroom ≥ 24 MiB budget, raw virtual disk ≤ 1 GiB (D-013) | UNTESTED (pending CI on fix commit) | out/reports/tests/phase1-budget.json; out/reports/artifacts-phase1.json |
| T-P1-10 | per-codec guest boot-time comparison (SquashFS zstd-15 vs xz-bcj vs EROFS) under §8 protocol | UNTESTED | — (D-010 provisional choice) |
| T-P1-11 | systemd-expecting package postinst probe (`stainless-systemd-probe`) under chroot and under runit; records behavior, gap not closed | UNTESTED (pending CI on fix commit) | out/reports/phase1-systemd-postinst-chroot.log; out/reports/phase1-systemd-deps.txt; out/logs/phase1-smoke-bios-boot1.serial.log |
| T-P1-12 | network benchmark scope: cold connection (covered in T-P1-04), reconnect, Wi-Fi switching, RAM, size | UNTESTED (partial: cold connection verified via T-P1-04) | out/logs/phase1-smoke-bios-boot1.serial.log (`network=PASS`) |
| T-P1-13 | network reconnect after suspend/sleep | UNTESTED | — |
| T-P1-14 | Wi-Fi switching | BLOCKED (no Wi-Fi hardware/firmware in QEMU runner) | — |
| T-P1-15 | network candidate comparison (dhcpcd/udhcpc/NetworkManager/iwd: cold, reconnect, Wi-Fi, RAM, size) | UNTESTED | — |
| T-P1-16 | GLX client (`glxprobe`) under GLX/DRI-disabled Xorg reports `libgl=loaded glx=absent` | UNTESTED (pending CI on fix commit) | out/logs/phase1-smoke-bios-boot1.serial.log (`glx_client=PASS`) |
| T-P1-17 | Firefox ESR WebGL/video playback under disabled GLX/DRI | UNTESTED | — |
| T-P1-18 | optional gaming Box compatibility under disabled GLX/DRI | UNTESTED | — |
| T-P1-19 | PipeWire/WirePlumber on-demand start idle-RAM reduction test (19,724 kB idle candidate) | UNTESTED | — |

| # | Decision (binding) | Component(s) | Acceptance criteria / test IDs | Status | Evidence |
|---|---|---|---|---|---|
| 01 | x86-64 only | build, kernel | amd64 image boots under QEMU BIOS+UEFI; physical PCs UNTESTED | PASS | T-P0-05/06; CI 51534186576 |
| 02 | Independent Linux image | monorepo `build/`, `boot/`, `images/` | Phase 0 image assembled from pinned inputs, not a remaster | PASS | T-P0-03/04; artifact `artifacts-phase0.json` |
| 03 | Snapshot each managed change; safe mode after repeated failures; manual restore first; auto-rollback opt-in | `core/transactions/` (Phase 2) | one snapshot per committed op; 2 failed boots → safe mode; rollback switch independent, off by default | UNTESTED (not implemented) | — |
| 04 | Core from Debian packages (pinned stable) + scoped Stainless overrides | `build/lock.yml`, `build/phase0.rb` | snapshot `20261214T204653Z` + Release.gpg-authenticated debootstrap; overrides repo later | PASS | T-P0-03; out/logs/phase0.log |
| 05 | Configured LTS kernel | `kernel/`, `linux-image-amd64` (trixie) | boots Debian LTS 6.12.117+deb13-amd64 (Phase 0+1); custom `kernel/` config fragments not built | UNTESTED | — |
| 06 | Skippable boot driver manager (auto match, manual, offline fallback) | `core/hardware/`, `apps/` (Phase 4) | — | UNTESTED | — |
| 07 | runit supervision | `boot/init`, `boot/service/readiness/run`, `boot/phase1/services/` | runsvdir PID 1; guest `sv status` shows `run:`; Phase 1 runs xorg, net, session, readiness, selftest under runit from tmpfs /run/service | PASS | T-P0-05/06; T-P1-04/05 |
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
| 19 | <1 GB practical, 512 MB stretch | image | root SquashFS 403,513,344 B (zstd-15) + initramfs 2,449,557 B + ESP files; root partition widened to 412 MiB per D-013 (T-P1-09); installer/recovery/signatures not built so full shipping artifact is not yet measurable | UNTESTED (partial) | T-P1-01/03/09; D-007/D-013 |
| 20 | <150 MB idle RAM | Phase 1 readiness snapshot | 140,212 kB used at session readiness (143.6 MB decimal / 136.9 MiB) in 1024 MiB QEMU TCG; meets snapshot target, full 60 s settle ×60×5 boots protocol still to run | PASS (snapshot) | T-P1-08; STAINLESS_MEM on 26c52a7 |
| 21 | <5 s to interactive desktop | guest `STAINLESS_BOOTTIME` | TCG emulator kernel→session ready 103.69 s; >=10 cold boots / SSD / USB / firmware-to-ready not measured (no physical hardware) | UNTESTED | — |
| 22 | Adaptive CPU policy | Phase 4 `core/hardware/` | — | UNTESTED (not implemented) | — |
| 23 | Hardware-based low-memory policy | Phase 4 | compare swap/ZRAM/caching | UNTESTED (not implemented) | — |
| 24 | Conflict priority order | docs | used to resolve alternatives; recorded in decisions | UNTESTED (process rule) | docs/decisions.md |
| 25 | Custom APT/dpkg frontend | `cli/`, `core/adapters/apt` | shared store/CLI transaction service | UNTESTED (not implemented) | — |
| 26 | Flatpak/AppImage/EXE-MSIE/source/Arch/compressed modules | `core/adapters/`, `core/boxes/` | per-adapter install/archive/restore tests | UNTESTED (not implemented) | — |
| 27 | Unified store + CLI | `cli/`, `apps/store` | same operations both surfaces | UNTESTED (not implemented) | — |
| 28 | Shared deps with safeguards | `core/boxes/` refs | never remove shared dependency | UNTESTED (not implemented) | — |
| 29 | Stable core, current apps | `build/`, adapters | — | UNTESTED (not implemented) | — |
| 30 | Manual updates by default; separate auto-update switch | store (Phase 2) | independent of auto-rollback | UNTESTED (not implemented) | — |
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
| 50 | PipeWire + WirePlumber | `boot/phase1/session.sh` | both run under stainless session bus and pass guest audio readiness; idle RSS 19,724 kB flagged as on-demand optimisation candidate (D-015, T-P1-19 UNTESTED); QEMU has no audio hardware → HDMI/speaker/mic tests UNTESTED | PASS (process/session) | T-P1-04 |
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
| 65 | Make orchestration | `Makefile` | help first; phase0 targets plus desktop/phase1-rootfs/phase1-bench/phase1-disk/phase1-smoke-bios/phase1-smoke-uefi/phase1-persist/phase1-negative run in CI; unimplemented targets fail explicitly | PASS | CI jobs phase0-boot, phase1-storage, phase1-desktop |
| 66 | Component-specific licences | `licenses/` | inventory + notices | UNTESTED (scaffold only) | — |
| 67 | Monorepo | repository layout | layout created and pushed to `CDRchickenpasty/stainless-linux` | PASS | commit cab095f |
| 68 | Release outputs (USB raw, source archive, checksums+signatures, hybrid ISO) | `release` target | `make release` fails explicitly; Phase 1 GPT disk image and Phase 0 hybrid ISO exist, no USB raw image, source archive or signed release | UNTESTED (not implemented) | — |
| 69 | Full regression suite | `tests/`, CI | CI runs unit (17 tests incl. T-L-01..04 ledger audit), phase0-boot (BIOS/UEFI ISO), phase1-storage, phase1-desktop (BIOS/UEFI disk, persist, negative, budget T-P1-09); desktop/failure-injection/interruption matrices still incomplete | UNTESTED (partial) | T-U-01; T-L-01..04; T-P0-*; T-P1-* |
| 70 | Benchmark and escalate deviations | docs/decisions.md | deviations escalated before adoption | UNTESTED (process rule) | — |
| 71 | Boxes signature feature | `core/boxes/` | pack/verify/restore offline round-trip | UNTESTED (not implemented) | — |
| 72 | Name: Stainless Linux | all surfaces | product name in recipe/product checks, boot menu and markers | PASS | T-U-01; smoke reports |
