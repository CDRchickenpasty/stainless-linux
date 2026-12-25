# Stainless Linux

<p align="center">
  <img alt="Stainless Linux logo" src="assets/logo.svg" width="72" height="72">
</p>

<p align="center">
  <img alt="Stainless Linux — independent x86-64 Linux desktop" src="https://img.shields.io/badge/Stainless%20Linux-Independent%20x86--64%20Linux%20desktop-1f6f8b?style=for-the-badge&labelColor=0e1a22">
</p>

<p align="center">
  <img alt="Status: Phase 2 verified" src="https://img.shields.io/badge/status-Phase%202%20verified-1f6f8b?style=flat-square">
  <img alt="Platform: x86-64" src="https://img.shields.io/badge/platform-x86--64-1f6f8b?style=flat-square">
  <img alt="Kernel: Linux 6.12 LTS" src="https://img.shields.io/badge/kernel-Linux%206.12%20LTS-1f6f8b?style=flat-square">
  <img alt="Firmware: BIOS + UEFI" src="https://img.shields.io/badge/firmware-BIOS%20%2B%20UEFI-1f6f8b?style=flat-square">
  <img alt="Root: SquashFS zstd-15, read-only" src="https://img.shields.io/badge/root-SquashFS%20zstd--15%20read--only-1f6f8b?style=flat-square">
  <img alt="Tests: 17 unit, 16 guest" src="https://img.shields.io/badge/tests-17%20unit%20%C2%B7%2016%20guest-1f6f8b?style=flat-square">
</p>

<p align="center"><b>An independently assembled x86-64 Linux desktop — pinned Debian packages, Limine BIOS/UEFI boot, runit, a read-only compressed root and Btrfs data, verified inside QEMU in CI.</b></p>

Stainless Linux is a from-first-principles desktop distribution project. It is not a remaster: a Ruby/Make
builder assembles the image from pinned inputs, boots it under Limine on both BIOS and UEFI, runs
runit as PID 1, and proves every claim with guest-emitted markers and automated tests. The long-term
signature feature is **Boxes** — install, put away and restore applications offline while keeping
core recovery independent.

> **Verified baseline:** commit `f64ca6a` — all CI jobs green (unit 17/17, Phase 0 regression,
> storage benchmark, Phase 1 desktop/disk and Phase 2 recovery). All measurements are QEMU 8.2.2
> **TCG emulator** results on GitHub ubuntu-24.04 runners; **no physical hardware has been
> tested**. The current docs-only HEAD is tracked in [docs/progress.md](docs/progress.md).

<p align="center"><a href="https://cdrchickenpasty.github.io/stainless-linux/"><b>Project website &rarr;</b></a> &middot; source in <code>docs/</code></p>

---

## Status at a glance

| Phase | Scope | Status |
|---|---|---|
| **0** | Boot path: pinned Limine v12.12.0 hybrid ISO, BIOS + UEFI, runit console, negative harness tests | **Verified** (CI run 51534186576, `cab095f`) |
| **1** | Storage foundation + minimal desktop: SquashFS zstd-15 root, Btrfs data, Xorg + dwm fork, fish, PipeWire/WirePlumber, Firefox ESR, Pelican, Narwhal | **Verified** in QEMU TCG (CI run 51691832682, `85f0847`) |
| **2** | Phase 2 transactions: Btrfs snapshot pairs of @config/@appdata, generation manifests and journal, boot health, safe mode after two failed boots, manual restore preserving sentinel documents, opt-in automatic rollback | **Verified** in QEMU TCG (CI job `phase1-desktop` 159913645799, `f64ca6a`) |
| **3** | Graphical installer, recovery, install modes | Planned |
| **4** | Driver manager, hardware support, portability, RAM boot | Planned |
| **5** | Applications, Boxes pack/verify/restore, office/docs chooser | Planned |
| **6** | Optimisation, per-codec boot benchmarks, compression tuning | Planned |
| **7** | Signed release artifacts, USB image, source archive | Planned |

## What is verified today

| Area | Verified behaviour | Evidence |
|---|---|---|
| **Boot chain** | Limine 12.12.0 boots the kernel + minimal BusyBox initramfs on SeaBIOS and OVMF 4M (fresh NVRAM); initramfs loads only the needed module closure | `phase1-smoke-bios`, `phase1-smoke-uefi` |
| **Storage** | Read-only SquashFS zstd-15 root (`ro=1` in `/proc/mounts`), Btrfs data partition with `@config`, `@appdata`, `@home`, `@snapshots`, tmpfs runtime layers | `STAINLESS_STORAGE`, T-P1-03/04/05 |
| **Transactions & recovery** | `stainless-txn` snapshots @config and @appdata before a committed change, records a generation manifest and journal, restores while preserving sentinel documents in @home; two failed boots enter safe mode (default) or roll back when the recipe opts in | T-P2-01…06, `phase2-recovery.json`, `tests/images/phase2_recovery.rb` |
| **Persistence** | Config token written to `@config` on boot 1 is verified on boot 2 on the same disk | `phase1-persist` (2 boots) |
| **Desktop** | Xorg :0 (dummy 1024x768, 4 MiB VRAM, GLX/DRI disabled), dwm 6.8 fork (floating default, Mod+t tiling), fish, PipeWire + WirePlumber, DHCP via BusyBox udhcpc | 16/16 in-guest tests |
| **Apps** | Pelican terminal runs fish over PTY and accepts XTEST-typed commands; Narwhal navigates by keyboard; Firefox ESR 153 maps a window in 49 s TCG; `glxprobe` reports `libgl=loaded glx=absent` | `STAINLESS_TEST` markers |
| **Guardrails** | Root image < 412 MiB partition with ≥ 24 MiB headroom budget; corrupted root superblock and truncated disk are rejected; ledger audit T-L-01…04 reconciles PASS IDs with requirements | T-P1-09, T-P1-07, unit 17/17 |
| **Reproducibility** | Pinned Debian snapshot `20261214T204653Z` with `Release.gpg` verification, pinned Limine v12.12.0 sha256 + GPG, deterministic build make targets | `build/lock.yml`, `out/reports/` |

## Architecture

```mermaid
flowchart TD
    A["Limine 12.12.0<br/>BIOS or UEFI (OVMF)"] --> B["ESP 96 MiB (FAT32)<br/>vmlinuz 6.12.117+deb13-amd64 + initramfs"]
    B --> C["Initramfs /init (BusyBox)<br/>module closure: crc32c → libcrc32c → squashfs/btrfs/virtio_blk"]
    C --> D["Read-only SquashFS root (zstd-15)<br/>/dev/vda3 → /newroot, ro=1"]
    D --> E["tmpfs: /tmp /run /var/log /var/tmp /var/lib/dbus<br/>service tree copied to /run/service"]
    E --> F["Btrfs data (512 MiB)<br/>@config → /stainless/config<br/>@appdata → /stainless/appdata<br/>@home → /home<br/>@snapshots → /stainless/snapshots"]
    F --> G["switch_root → runsvdir /run/service"]
    G --> H["runit: xorg · net · session · readiness · selftest"]
    H --> I["stainless session: dwm + dbus + pipewire + wireplumber"]
```

**Disk layout (GPT, 1,023 MiB virtual)**

| # | Partition | Size | Filesystem | Contents |
|---|---|---|---|---|
| 1 | BIOS boot | 1 MiB | raw | Limine BIOS stage |
| 2 | ESP | 96 MiB | FAT32 | `BOOTX64.EFI`, `limine.conf`, `limine-bios.sys`, kernel, initramfs |
| 3 | Root | 412 MiB | SquashFS zstd-15, read-only | Debian rootfs, desktop, services, manifest, kernel modules |
| 4 | Data | 512 MiB | Btrfs | `@config`, `@appdata`, `@home`, `@snapshots` |

See [docs/decisions.md](docs/decisions.md) for the boot chain, storage and recovery decisions.

## Measurements (QEMU TCG emulator only)

| Metric | Value | Notes |
|---|---|---|
| Compressed root | **403,513,344 B** | SquashFS zstd-15 storage payload; root partition 412 MiB with 24 MiB reserved headroom (T-P1-09 PASS) |
| Initramfs | 2,449,557 B | BusyBox + 9-module closure |
| Idle RAM snapshot | **142,736 kB used** (146.2 MB decimal / 139.4 MiB) | single readiness snapshot on `85f0847`; `26c52a7` measured 140,212 kB; full 60 s settle × 5 boots protocol pending |
| Kernel start → session ready | 100.78 s | TCG emulator; SSD/USB targets not measured (no physical hardware) |
| QEMU spawn → all markers incl. tests | BIOS 175.4 s, UEFI 177.3 s, persistence 176.6 / 170.3 s | `26c52a7` baseline (~101 s separate guest uptime; includes 10–12 tests and Firefox) |
| Desktop binaries (stripped) | dwm 59,840 B · Pelican 27,008 B · Narwhal 18,592 B | `strip --strip-unneeded`, savings 16–18 % |
| Unit tests | 17/17 PASS | 13 recipe-parser + 4 ledger-audit tests |

<details>
<summary><b>Storage codec comparison (provisional choice)</b></summary>

Payload: rootfs without `/boot`, apt caches, docs, logs. Cold-read column is the **aggregate
wall latency of a cold 150-file sample** (3,373,900 B) after `mount -o loop,ro` and host
`sync; echo 3 > /proc/sys/vm/drop_caches` — not an image-wide cold-read throughput.
Re-measured on `85f0847`:

| Variant | Compressed bytes | Ratio | Build s | Cold 150-file sample s | Sample MB/s |
|---|---|---|---|---|---|
| SquashFS xz-bcj | 369,659,904 | 0.3363 | 306.90 | 0.2729 | 12.36 |
| SquashFS zstd-19-1M | 373,309,440 | 0.3396 | 210.05 | 0.2625 | 12.85 |
| **SquashFS zstd-15 (chosen, provisional)** | **403,513,344** | **0.3671** | **93.38** | **0.0698** | **48.35** |
| SquashFS gzip | 438,292,480 | 0.3987 | 68.19 | 0.1106 | 30.49 |
| EROFS lzma | 456,183,808 | 0.4150 | 280.57 | 0.0914 | 36.90 |
| EROFS zstd | unsupported | — | — | — | Ubuntu 24.04 erofs-utils exits 1 |

zstd-15 is selected provisionally (D-010): both zstd-15 and xz-bcj fit the 512 MB budget, so
boot/read latency and build time decide. xz-bcj remains the next candidate if per-codec guest
boot times are equivalent within noise (T-P1-10 UNTESTED).

</details>

<details>
<summary><b>Largest installed components (dpkg Installed-Size)</b></summary>

| Package | Installed kB |
|---|---|
| firefox-esr | 301,518 |
| libllvm19 | 126,696 |
| linux-image-6.12.117+deb13-amd64 | 108,901 |
| mesa-libgallium | 41,615 |
| cpp-14-x86-64-linux-gnu | 34,503 |
| libgtk-3-common | 30,916 |
| libperl5.40 | 29,322 |
| libz3-4 | 27,142 |
| udev | 10,236 |
| systemd | 9,944 |

</details>

## Build and verify

Host tools (Ubuntu 24.04 CI runner): Ruby, debootstrap, gpg, dpkg-dev, squashfs-tools,
erofs-utils, zstd, xz-utils, btrfs-progs, qemu-system-x86, ovmf, mtools, gdisk, dosfstools,
cpio, gzip, tar, build-essential, libx11-dev, libxft-dev, libxinerama-dev, libfontconfig1-dev,
libfreetype-dev; clang/lld/llvm/nasm for Limine.

```bash
ruby tests/unit/run_all.rb             # 17 unit tests (recipe parser + ledger audit)
ruby build/fetch_limine.rb             # pinned Limine v12.12.0 (sha256 + GPG, built from source)
ruby build/phase1.rb rootfs            # Debian trixie snapshot rootfs + desktop package set
ruby build/desktop.rb                  # dwm 6.8 fork + Pelican + Narwhal + glxprobe
ruby build/phase1_disk.rb disk         # ESP + SquashFS root (412 MiB) + Btrfs data + GPT image
ruby tests/images/phase1_budget.rb --out out
ruby tests/images/qemu_disk_smoke.rb --firmware bios --disk out/images/stainless-phase1-disk.img --out out --timeout 480 --boots 1 --report out/reports/tests/phase1-smoke-bios.json
ruby tests/images/qemu_disk_smoke.rb --firmware uefi --disk out/images/stainless-phase1-disk.img --out out --timeout 480 --boots 1 --report out/reports/tests/phase1-smoke-uefi.json
ruby tests/images/qemu_disk_smoke.rb --firmware bios --disk out/images/stainless-phase1-disk.img --out out --timeout 480 --boots 2 --report out/reports/tests/phase1-persist.json
ruby tests/images/phase1_negative.rb --out out --disk out/images/stainless-phase1-disk.img
ruby tests/images/phase2_recovery.rb --out out --disk out/images/stainless-phase1-disk.img
ruby build/phase1.rb bench             # SquashFS/EROFS codec matrix (cold 150-file sample method)
```

The full CI workflow lives in [.github/workflows/ci.yml](.github/workflows/ci.yml): `unit`,
`phase1-storage`, `phase1-desktop` and the Phase 0 regression `phase0-boot`, each uploading
reports, logs and digests as artifacts.

## Repository layout

```text
apps/         Pelican terminal (C, X11+Xft+PTY), Narwhal explorer (C), glxprobe (C)
assets/       Stainless Linux logo (SVG) and brand banner artwork
boot/         Phase 0 initramfs init, Limine config; boot/phase1/ init, services, session
build/        Ruby builders: phase0 ISO, phase1 rootfs/bench/disk, desktop, Limine fetch,
              lock.yml (pinned Debian snapshot + Limine + dwm)
core/config/  Stainless declarative configuration language parser (stainless_recipe.rb)
core/transactions/  Phase 2 transaction CLI (snapshots, manifests, boot health, restore)
desktop/dwm/  Stainless dwm fork configuration (upstream dwm 6.8 + config.h)
docs/         requirements.md (72 binding decisions), progress.md (evidence), decisions.md
licenses/     component licence inventory (scaffold; audit required before any release)
tests/        unit tests (17) plus image harnesses: ISO smoke, disk smoke, negative, budget
```

## Documentation

- [docs/requirements.md](docs/requirements.md) — the 72 binding product decisions mapped to
  components, acceptance criteria, test IDs, status and evidence.
- [docs/progress.md](docs/progress.md) — verified revision, auditable PASS list, artifact
  digests, measurements, corrections and reproduction commands.
- [docs/decisions.md](docs/decisions.md) — decision records D-001…D-016 (storage choice,
  systemd/udev gap, root headroom budget, GLX trade-off, network scope, audio idle cost,
  Phase 2 transaction/recovery policy).
- [licenses/README.md](licenses/README.md) — licence inventory scaffold; no release is
  authorised yet.

## Honest limitations

- **Emulator evidence only.** Every boot and timing is QEMU TCG under GitHub Actions. Physical
  hardware, real SSD/USB boot times, GPUs, audio hardware, Wi-Fi and suspend are untested.
- **Idle RAM protocol pending.** 142,736 kB is a single readiness snapshot (target < 150 MB),
  not the full 60 s settle × 5 cold-boot protocol.
- **Provisional codec.** zstd-15 is chosen pending per-codec guest boot comparisons (T-P1-10).
- **systemd/udev gap.** Packages in the Debian closure ship systemd units while runit is PID 1;
  D-011 lists each affected package as supplied-with-runit-definition, partial or unsupported.
  The probe test records behaviour; it does not close the gap.
- **Network benchmark scope.** Only cold DHCP connect is verified; reconnect-after-sleep and
  Wi-Fi switching remain untested (Wi-Fi blocked: no hardware in QEMU).
- **GLX/DRI disabled** to meet the RAM target; Firefox window launch is verified, WebGL/video
  and gaming remain untested.
- **No release yet.** Installer, recovery, Boxes, USB image, signed release and licence audit
  are not implemented; `make kernel|usb|bench|release` fail explicitly.

## Roadmap

Phase 2 transactions, boot health, safe mode, manual restore and opt-in automatic rollback are
implemented and verified (T-P2-01…06). Next are the remaining Phase 2 config
`apply/export/reimport` wiring and the later milestones: Boxes store, graphical installer and
recovery, hardware manager/RAM boot, desktop apps, and signed releases.

---

<p align="center"><sub>Stainless Linux · pinned inputs · guest-verified · evidence in <code>out/reports/</code></sub></p>
