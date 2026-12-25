# Stainless Linux · architecture

This document describes the architecture that is verified at commit `f64ca6a`
(CI job `phase1-desktop` 159913645799). Items that are planned but not implemented are marked
**planned** and are not part of the verified boot path.

## Design constraints

- **x86-64 only.** No 32-bit, ARM or RISC-V targets.
- **Independent Linux image**, not a remaster of an existing distribution:
  Debian trixie packages come from the pinned snapshot
  `20261214T204653Z` and are assembled by this repository's own builder.
- **Pinned, authenticated inputs:** debootstrap verifies `Release.gpg` with the
  Debian archive keyring (sha256 pinned in `build/lock.yml`); Limine v12.12.0 is
  fetched with sha256 + GPG verification and built from source.
- **glibc, runit and BusyBox.** runit is PID 1; BusyBox provides the initramfs
  shell/tools and the DHCP client; GNU tools remain in the rootfs.
- **Read-only compressed system root**, with writable state in Btrfs subvolumes
  and ephemeral paths in tmpfs.
- **Verification-first:** every claim in the README is backed by a guest-emitted
  marker, a test ID, a report under `out/reports/` and a CI artifact.

## Boot chain

```mermaid
flowchart TD
    A["Limine 12.12.0<br/>BIOS or UEFI (OVMF)"] --> B["FAT32 ESP (96 MiB)<br/>vmlinuz 6.12.117+deb13-amd64<br/>initramfs.cpio.gz"]
    B --> C["Initramfs /init (BusyBox)<br/>loads module closure:<br/>crc32c → libcrc32c → squashfs/erofs/btrfs/virtio_blk"]
    C --> D["Mount read-only SquashFS root<br/>/dev/vda3 → /newroot (ro=1)"]
    D --> E["Mount tmpfs layers<br/>/tmp /run /var/log /var/tmp /var/lib/dbus /dev/shm<br/>copy /etc/service → /run/service"]
    E --> F["Mount Btrfs subvolumes<br/>@config → /stainless/config<br/>@appdata → /stainless/appdata<br/>@home → /home"]
    F --> G["switch_root → /sbin/stainless-init<br/>runsvdir /run/service"]
    G --> H["runit services:<br/>xorg · net · session · readiness · selftest"]
    H --> I["dwm session (stainless)<br/>dbus · pipewire · wireplumber · fish · Firefox ESR"]
```

Key implementation details:

- **Module closure.** The initramfs carries only the modules the boot path
  needs (`crc32c_generic`, `crc32c-intel`, `squashfs`, `libcrc32c`, `erofs`,
  `xor`, `raid6_pq`, `btrfs`, `virtio_blk`; `virtio_pci` is built into the
  Debian kernel). `libcrc32c` requires a crc32c crypto algorithm module
  (MODULE_SOFTDEP, not a symbol dependency) to be loaded first.
- **Why services live on tmpfs.** `runsv` creates `<service>/supervise`
  directories inside its service directory, which fails on the read-only root;
  the initramfs copies `/etc/service` onto `/run/service` before `switch_root`.
- **Writable state.** Only Btrfs subvolumes and tmpfs paths are writable. The
  root SquashFS image is never written at runtime (`STAINLESS_STORAGE
  root_ro=1` is checked in the guest).
- **Generation manifest.** `/etc/stainless/generation` and
  `/etc/stainless/manifest.json` (schema 2) record the generation id, kernel,
  package versions, root codec and subvolume map inside the read-only root.

## Disk layout (GPT, 1,023 MiB virtual at `85f0847`)

| Partition | Size | Filesystem | Contents |
|---|---|---|---|
| 1 BIOS boot | 1 MiB | none (`ef02`) | Limine BIOS stage |
| 2 ESP | 96 MiB FAT32 | `vfat` | `EFI/BOOT/BOOTX64.EFI`, `boot/limine/limine.conf`, `limine-bios.sys`, `boot/kernel/vmlinuz`, `boot/kernel/initramfs.cpio.gz` |
| 3 Root | 412 MiB | SquashFS zstd-15, read-only | Debian trixie rootfs, desktop binaries, runit services, generation manifest, kernel modules |
| 4 Data | 512 MiB | Btrfs | subvolumes `@config`, `@appdata`, `@home`, `@snapshots` |

The root image measured 403,513,344 B as a storage payload; the builder asserts
`root image < 412 MiB partition` and headroom ≥ 24 MiB (`MIN_ROOT_HEADROOM`,
reserved as Phase 2 ≤ 8 MiB + Phase 3 ≤ 16 MiB, D-013). Raw virtual disk size is
1,072,693,248 B (1,023 MiB), below 1 GiB. The extra space is deliberate: the
previous 386 MiB partition left only 1,015,808 B slack.

## Desktop stack (Phase 1, verified in guest)

- **X11:** Xorg :0 with the dummy driver at 1024x768, 4 MiB VideoRam, GLX/DRI
  modules disabled (saves 48,984 kB Xorg RSS; trade-off D-014; Firefox still
  maps a window; WebGL/video and gaming remain untested).
- **Window manager:** Stainless dwm fork — upstream dwm 6.8 (sha256 pinned) +
  `desktop/dwm/config.h` with a floating default layout, optional tiling
  (`Mod+t`), monocle (`Mod+m`), steel/ocean palette. Binary: 59,840 B stripped.
- **Pelican terminal:** original X11 + Xft + PTY terminal (27,008 B stripped):
  fish over PTY, UTF-8, bounded 2000-line scrollback, ANSI subset, selection
  and clipboard. Escape sequences are treated as untrusted input.
- **Narwhal explorer:** original X11 + Xft file explorer (18,592 B stripped):
  path bar, sorted directory list, keyboard and mouse navigation.
- **Audio:** PipeWire + WirePlumber under the stainless user session bus (idle
  RSS 19,920 kB measured; on-demand start is optimisation candidate T-P1-19).
- **Network:** BusyBox `udhcpc` on `eth0` (QEMU user networking; no Wi-Fi
  hardware tested; reconnect/Wi-Fi benchmark gaps recorded in D-012).
- **Browser:** Firefox ESR 153.5.1esr-1~deb13u1 launches under dwm and maps a
  window (49 s TCG on the latest verified run).

## Build pipeline

`make help` lists every target; unimplemented targets fail explicitly.

1. `make fetch` — download Limine v12.12.0, verify sha256 + GPG, build with
   clang/lld, install to `out/stage/limine`.
2. `make phase1-rootfs` — debootstrap trixie from the pinned snapshot with
   `Release.gpg` verification, install the Phase 1 package set
   (`--no-install-recommends`), create the stainless user, install the
   systemd-probe test package and record diagnostics.
3. `make desktop` — build the dwm fork, Pelican, Narwhal and glxprobe; strip
   and record sizes/sha256 in `out/reports/desktop-build.json`.
4. `make phase1-disk` — overlay desktop binaries and runit services, build the
   SquashFS root, minimal initramfs, FAT32 ESP, Btrfs data image and GPT disk;
   run `limine bios-install`; write `out/reports/artifacts-phase1.json`.
5. `make phase1-budget` — assert root image < partition, headroom ≥ 24 MiB,
   partition = 412 MiB and virtual disk ≤ 1 GiB (T-P1-09).
6. Verification — `make phase1-smoke-bios` / `phase1-smoke-uefi` /
   `phase1-persist` / `phase1-negative` / `make recovery-test` boot the disk in QEMU and require
   guest-emitted markers plus 16 in-guest functional tests.

The Phase 0 ISO path remains available: `make rootfs image verify`
(BIOS + UEFI + negative harness tests).

## Verification flow

The host never fabricates markers. The initramfs, readiness service and
selftest print markers from inside the guest:

- `STAINLESS_ROOT_MOUNTED` — fstype, device, generation, ro=1
- `STAINLESS_STORAGE` — root device/fstype/ro, Btrfs data fstype and subvolumes
- `STAINLESS_SESSION_READY` — display, WM, shell, audio, network, generation
- `STAINLESS_MEM` / `STAINLESS_PROC` / `STAINLESS_BOOTTIME` — measurements
- `STAINLESS_TEST <name>=PASS|FAIL` — 16 in-guest checks (12 Phase 1 + 4 Phase 2 transaction/restore)
- `STAINLESS_TESTS_DONE pass=16 fail=0`
- `STAINLESS_BOOT_HEALTH`, `STAINLESS_SAFE_MODE`, `STAINLESS_AUTO_ROLLBACK` — Phase 2 boot-health
  and recovery markers on `@snapshots/state/boot-health`

`tests/images/qemu_disk_smoke.rb` is fail-closed: it fails on timeout, early
QEMU exit or any missing marker. `tests/images/phase1_negative.rb` proves the
harness rejects a corrupted root superblock (guest prints `STAINLESS_ROOT_FAIL`)
and a truncated disk. Ledger integrity is enforced by unit tests T-L-01…04,
which reconcile the PASS ID list in `docs/progress.md` against
`docs/requirements.md`.

## Current gaps (verified at `85f0847`)

- All results are QEMU 8.2.2 **TCG emulator** evidence; no physical hardware,
  SSD boot time, real GPU, audio hardware, USB or Wi-Fi has been tested.
- Idle RAM is a single readiness snapshot (142,736 kB used), not the full
  60 s settle × 5 boots protocol.
- The codec choice (SquashFS zstd-15) is provisional until per-codec guest
  boot times are measured (T-P1-10); xz-bcj is the next candidate.
- systemd/udev packages are installed but not PID 1; affected packages are
  listed in D-011 and remain flagged unsupported/partial except where runit
  session definitions are supplied (PipeWire/WirePlumber, dbus session).
- RAM boot, installer/recovery, Boxes, signed release and the full Pelican/Narwhal feature
  sets are not built yet. Phase 2 transactions/safe mode/auto-rollback are verified at `f64ca6a`
  (`core/transactions/stainless-txn`, `@snapshots`, `make recovery-test`); config
  `apply/export/reimport` wiring remains pending.
