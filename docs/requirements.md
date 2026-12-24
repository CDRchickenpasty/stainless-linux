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

| # | Decision (binding) | Component(s) | Acceptance criteria / test IDs | Status | Evidence |
|---|---|---|---|---|---|
| 01 | x86-64 only | build, kernel | amd64 image boots under QEMU BIOS+UEFI; physical PCs UNTESTED | PASS | T-P0-05/06; CI 51534186576 |
| 02 | Independent Linux image | monorepo `build/`, `boot/`, `images/` | Phase 0 image assembled from pinned inputs, not a remaster | PASS | T-P0-03/04; artifact `artifacts-phase0.json` |
| 03 | Snapshot each managed change; safe mode after repeated failures; manual restore first; auto-rollback opt-in | `core/transactions/` (Phase 2) | one snapshot per committed op; 2 failed boots → safe mode; rollback switch independent, off by default | UNTESTED (not implemented) | — |
| 04 | Core from Debian packages (pinned stable) + scoped Stainless overrides | `build/lock.yml`, `build/phase0.rb` | snapshot `20261214T204653Z` + Release.gpg-authenticated debootstrap; overrides repo later | PASS | T-P0-03; out/logs/phase0.log |
| 05 | Configured LTS kernel | `kernel/`, `linux-image-amd64` (trixie) | boots Debian LTS 6.12.117+deb13-amd64; custom `kernel/` config fragments not built | UNTESTED | — |
| 06 | Skippable boot driver manager (auto match, manual, offline fallback) | `core/hardware/`, `apps/` (Phase 4) | — | UNTESTED | — |
| 07 | runit supervision | `boot/init`, `boot/service/readiness/run` | runsvdir PID 1; guest `sv status` shows `run: /etc/service/readiness` | PASS | T-P0-05/06; `STAINLESS_SV` marker |
| 08 | glibc | rootfs from Debian | glibc 2.41-12+deb13u5 userspace boots under runit | PASS | out/logs/phase0.log (libc-bin trigger) |
| 09 | BusyBox + GNU exceptions | `busybox-static` + Debian GNU tools | busybox-static 1:1.37.0-6+b9 installed in rootfs; minbase Debian tools present | PASS | T-P0-03; out/logs/phase0.log |
| 10 | Fish interactive shell | session (Phase 1) | retain /bin/sh for scripts | UNTESTED (not implemented) | — |
| 11 | Limine bootloader | `build/fetch_limine.rb`, `boot/limine.conf` | v12.12.0 source sha256 verified + GPG verified; built with clang/lld; boots both firmwares | PASS | T-P0-02/05/06; out/logs/fetch-limine.log |
| 12 | BIOS and UEFI | `boot/`, `tests/images/qemu_smoke.rb` | separate SeaBIOS and OVMF(Q35, fresh VARS) boots reach guest markers (QEMU only; physical hardware UNTESTED) | PASS | T-P0-05 (20.543 s TCG), T-P0-06 (33.892 s TCG) |
| 13 | Btrfs writable data | Phase 1/2 | subvolumes enumerated in manifest | UNTESTED (not implemented) | — |
| 14 | Compare SquashFS and EROFS | Phase 1 bench | identical content, measured table | UNTESTED (not implemented) | — |
| 15 | Tune compression codecs | Phase 6 bench | measured size/time comparison | UNTESTED (not implemented) | — |
| 16 | Hybrid mutability | Phase 1 | read-only base + explicit writable paths | UNTESTED (not implemented) | — |
| 17 | Separate layers | Phase 1 | config/appdata/home subvolumes | UNTESTED (not implemented) | — |
| 18 | Normal caching + optional RAM boot | Phase 4 | RAM-boot memory check + safe-to-remove proof | UNTESTED (not implemented) | — |
| 19 | <1 GB practical, 512 MB stretch | image | decimal-byte report incl. all components | UNTESTED (no full image yet) | — |
| 20 | <150 MB idle RAM | Phase 1 bench | 60 s settle + 60×1 s samples MemTotal−MemAvailable, 5 boots | UNTESTED (not implemented) | — |
| 21 | <5 s to interactive desktop | Phase 1 bench | ≥10 cold boots, median+max, separate SSD/USB/emu | UNTESTED (not implemented) | — |
| 22 | Adaptive CPU policy | Phase 4 `core/hardware/` | — | UNTESTED (not implemented) | — |
| 23 | Hardware-based low-memory policy | Phase 4 | compare swap/ZRAM/caching | UNTESTED (not implemented) | — |
| 24 | Conflict priority order | docs | used to resolve alternatives; recorded in decisions | UNTESTED (process rule) | docs/decisions.md |
| 25 | Custom APT/dpkg frontend | `cli/`, `core/adapters/apt` | shared store/CLI transaction service | UNTESTED (not implemented) | — |
| 26 | Flatpak/AppImage/EXE-MSIE/source/Arch/compressed modules | `core/adapters/`, `core/boxes/` | per-adapter install/archive/restore tests | UNTESTED (not implemented) | — |
| 27 | Unified store + CLI | `cli/`, `apps/store` | same operations both surfaces | UNTESTED (not implemented) | — |
| 28 | Shared deps with safeguards | `core/boxes/` refs | never remove shared dependency | UNTESTED (not implemented) | — |
| 29 | Stable core, current apps | `build/`, adapters | — | UNTESTED (not implemented) | — |
| 30 | Manual updates by default; separate auto-update switch | store (Phase 2) | independent of auto-rollback | UNTESTED (not implemented) | — |
| 31 | Custom dwm fork | `desktop/dwm/` | upstream-compatible C | UNTESTED (not implemented) | — |
| 32 | X11 | Phase 1 | — | UNTESTED (not implemented) | — |
| 33 | Floating windows with optional tiling | dwm fork, settings | switch without rebuild | UNTESTED (not implemented) | — |
| 34 | Original modern blend (stainless steel/ocean) | `desktop/themes` | — | UNTESTED (not implemented) | — |
| 35 | Configurable presets with preview/reset/recovery | settings | — | UNTESTED (not implemented) | — |
| 36 | Adaptive effects | settings | reduced motion; safe fallback | UNTESTED (not implemented) | — |
| 37 | Compositor on demand | session | no permanent compositor | UNTESTED (not implemented) | — |
| 38 | Compare toolkit vs custom-rendered settings | bench (Phase 6) | measured libs/memory/CPU | UNTESTED (not implemented) | — |
| 39 | Unified settings | `apps/settings` | — | UNTESTED (not implemented) | — |
| 40 | Editable desktop settings list | settings, `core/config/` | recipe parser exists (unit tests planned T-U-01) | UNTESTED (parser implemented) | — |
| 41 | Firefox ESR (LibreWolf only by approval) | `apps/` (Phase 1) | — | UNTESTED (not implemented) | — |
| 42 | Narwhal file manager | `apps/narwhal` | test large dirs, odd names, eject | UNTESTED (not implemented) | — |
| 43 | Pelican terminal (Kitty-inspired) | `apps/pelican` | PTY, Unicode, bounded scrollback; treat escapes as untrusted | UNTESTED (not implemented) | — |
| 44 | Basic offline docs + online office chooser | `apps/` | — | UNTESTED (not implemented) | — |
| 45 | Full utility catalogue as optional Boxes | `apps/`, `core/boxes` | core recovery works without them | UNTESTED (not implemented) | — |
| 46 | Detect and offer graphics drivers | driver manager | record hardware IDs | UNTESTED (not implemented) | — |
| 47 | Separate Wine envs; Proton for gaming | `core/adapters/wine` | repair/removal | UNTESTED (not implemented) | — |
| 48 | Optional gaming module | gaming Box | — | UNTESTED (not implemented) | — |
| 49 | 32-bit libs as needed | gaming Box | — | UNTESTED (not implemented) | — |
| 50 | PipeWire + WirePlumber | session | HDMI/speakers/mic/headphones tests | UNTESTED (not implemented) | — |
| 51 | Benchmark network candidates | Phase 4 bench | cold connect/reconnect/Wi-Fi switch | UNTESTED (not implemented) | — |
| 52 | Per-computer display profiles on USB, timed revert | `core/hardware/` | left primary, hot unplug, safe single display | UNTESTED (not implemented) | — |
| 53 | Standard account + graphical elevation | session, polkit (Phase 1) | — | UNTESTED (not implemented) | — |
| 54 | Untrusted apps sandboxed by default | sandbox adapter | block when isolation impossible | UNTESTED (not implemented) | — |
| 55 | Optional full-disk encryption | installer, early boot | disposable-key recovery test | UNTESTED (not implemented) | — |
| 56 | Required protections | all | each protection has a test ID | UNTESTED (not implemented) | — |
| 57 | Versioned rebuildable configuration | `core/config/` | parse/validate/export/reimport/migration | UNTESTED (parser implemented) | — |
| 58 | Ruby-inspired declarative config language | `core/config/stainless_recipe.rb` | strict grammar, no eval, line errors, deterministic export; migration/reimport in clean install still UNTESTED | PASS | T-U-01 (13 unit tests) |
| 59 | Installer boot modes (main/frugal/persistent USB/live/RAM) | installer (Phases 3–4) | mode-by-mode matrix | UNTESTED (not implemented) | — |
| 60 | One modular base | whole tree | Boxes = modules | UNTESTED (outline only) | — |
| 61 | Lightweight original graphical installer | `apps/installer` | minimal RAM/storage | UNTESTED (not implemented) | — |
| 62 | Portable drive adapts to new PC | profiles | detect changes, reuse profiles | UNTESTED (not implemented) | — |
| 63 | Extra drives suggested by placement | installer | — | UNTESTED (not implemented) | — |
| 64 | Ruby + C++ | build tooling Ruby; native tools C++ | Ruby 3.2 orchestration runs in CI; no C++ component exists yet | PASS | T-P0-01..04; T-U-01 |
| 65 | Make orchestration | `Makefile` | help first; doctor/fetch/rootfs/image/test/smoke-bios/smoke-uefi/negative-test/verify run in CI; unimplemented targets fail explicitly | PASS | CI job phase0-boot 159267553965 |
| 66 | Component-specific licences | `licenses/` | inventory + notices | UNTESTED (scaffold only) | — |
| 67 | Monorepo | repository layout | layout created and pushed to `CDRchickenpasty/stainless-linux` | PASS | commit cab095f |
| 68 | Release outputs (USB raw, source archive, checksums+signatures, hybrid ISO) | `release` target | `make release` currently fails explicitly; hybrid Phase 0 ISO exists, no signed release | UNTESTED (not implemented) | — |
| 69 | Full regression suite | `tests/`, `Makefile verify` | unit+image+failure injection+desktop | UNTESTED (harness + unit tests written) | — |
| 70 | Benchmark and escalate deviations | docs/decisions.md | deviations escalated before adoption | UNTESTED (process rule) | — |
| 71 | Boxes signature feature | `core/boxes/` | pack/verify/restore offline round-trip | UNTESTED (not implemented) | — |
| 72 | Name: Stainless Linux | all surfaces | product name in recipe/product checks, boot menu and markers | PASS | T-U-01; smoke reports |
