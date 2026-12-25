# Stainless Linux

<p align="center">
  <img alt="Stainless Linux logo" src="assets/logo.svg" width="72" height="72">
</p>

<p align="center">
  <img alt="Stainless Linux - independent x86-64 Linux desktop" src="https://img.shields.io/badge/Stainless%20Linux-Independent%20x86--64%20Linux%20desktop-17697a?style=for-the-badge&labelColor=0b3c49">
</p>

<p align="center">
  <img alt="Status: Phase 2 verified" src="https://img.shields.io/badge/status-Phase%202%20verified-17697a?style=flat-square">
  <img alt="Platform: x86-64" src="https://img.shields.io/badge/platform-x86--64-17697a?style=flat-square">
  <img alt="Kernel: Linux 6.12 LTS" src="https://img.shields.io/badge/kernel-Linux%206.12%20LTS-17697a?style=flat-square">
  <img alt="Firmware: BIOS + UEFI" src="https://img.shields.io/badge/firmware-BIOS%20%2B%20UEFI-17697a?style=flat-square">
  <img alt="Root: SquashFS zstd-15, read-only" src="https://img.shields.io/badge/root-SquashFS%20zstd--15%20read--only-17697a?style=flat-square">
  <img alt="Tests: 17 unit, 24 guest verified" src="https://img.shields.io/badge/tests-17%20unit%20%C2%B7%2024%20guest%20verified-17697a?style=flat-square">
</p>

<p align="center"><b>A lightweight, recoverable x86-64 desktop - install apps, put them away, restore them with settings intact.</b></p>

Stainless Linux is a from-first-principles desktop distribution project. It is not a remaster: Ruby
builders assemble the image from pinned inputs, Limine boots it on both BIOS and UEFI, runit is
PID 1, the root filesystem is a read-only compressed image, and every claim is proven by markers
and tests printed from inside the running guest in QEMU.

This README is the long-form handbook for the repository. The project site at
<https://samritzenthaler.github.io/stainless-linux/> is a short summary; everything below goes
deeper into how the system works, how to build it, how it is tested, and where the evidence lives.

**Download:** the first public download is the Stainless Linux 0.1 Phase 0 hybrid boot ISO in the
[GitHub releases](https://github.com/samritzenthaler/stainless-linux/releases) — it boots Limine
on BIOS/UEFI to the runit console and includes a SHA-256 sidecar. The desktop image is still built
from source (see [Build from source](#build-from-source)); the site also has a
[Download page](https://samritzenthaler.github.io/stainless-linux/download.html).

> **Verified baseline:** version `3.0` (2026-12-25), CI jobs `unit` 159968453370,
> `phase0-boot` 159968571984, `phase1-storage` 159968571883 and `phase1-desktop` 159968571917,
> all green. Phase 0, Phase 1, Phase 2 and the Boxes store are verified: 37 PASS, 1 BLOCKED,
> 7 UNTESTED of 45 tracked test IDs (see [docs/progress.md](docs/progress.md)). All measurements
> are QEMU 8.2.2 **TCG emulator** results on GitHub ubuntu-24.04 runners; **no physical hardware
> has been tested**. Desktop front ends added on development HEAD await their own CI run.

**Version scheme used on the site:** Phase 0 = 0.1, Phase 1 = 1.0, Phase 2 = 2.0, Boxes store =
3.0. The ledgers in `docs/` and the CI runs are authoritative for exactly what is verified.

---

## Contents

- [What Stainless Linux is](#what-stainless-linux-is)
- [Current status](#current-status)
- [Quick facts](#quick-facts)
- [Design principles and priorities](#design-principles-and-priorities)
- [Architecture: how the disk becomes a desktop](#architecture-how-the-disk-becomes-a-desktop)
- [Disk layout and storage](#disk-layout-and-storage)
- [The desktop session](#the-desktop-session)
- [Transactions, boot health and recovery](#transactions-boot-health-and-recovery)
- [Boxes: offline applications with shared dependencies](#boxes-offline-applications-with-shared-dependencies)
- [The declarative recipe language](#the-declarative-recipe-language)
- [Verification: how claims are proven](#verification-how-claims-are-proven)
- [Measurements](#measurements)
- [Build from source](#build-from-source)
- [Tests and evidence](#tests-and-evidence)
- [Repository layout](#repository-layout)
- [Documentation and reading order](#documentation-and-reading-order)
- [Milestones and what comes next](#milestones-and-what-comes-next)
- [Known limitations and open items](#known-limitations-and-open-items)
- [Frequently asked questions](#frequently-asked-questions)
- [Licences and release status](#licences-and-release-status)
- [Contributing rules](#contributing-rules)

---

## What Stainless Linux is

Stainless Linux is a lightweight Linux desktop for the x86-64 architecture targeted at experienced
Linux users. The primary focus is keep it simple, which is reflected in a small pinned package set
built from a Debian trixie snapshot, Limine on BIOS and UEFI, runit supervision, a read-only
SquashFS root and explicit Btrfs data subvolumes. The secondary focus is verifiable behaviour: CI
boots the real disk in QEMU, runs the actual desktop, and reads the markers and test results the
guest prints itself. There is no host-generated success marker anywhere.

The long-term signature feature is **Boxes**: every application lives in its own root and manifest,
can be packed into a checksummed offline bundle, put away, verified and restored later. Shared
dependencies are reference-counted so a dependency is only removed when the last box that needs it
goes away. Core recovery never depends on any application.

What the project deliberately is not:

- **Not a remaster.** There is no base image being modified. The build fetches pinned inputs,
  builds the rootfs from debootstrap, compiles the desktop pieces, and assembles every byte of the
  GPT disk.
- **Not a general-purpose distro.** It targets x86-64, a single declarative configuration, a
  small set of components, and recovery-first storage.
- **Not verified on real hardware yet.** Everything proven so far is QEMU TCG emulator evidence.

## Current status

| Phase | Scope | State |
|---|---|---|
| 0 | Boot path: pinned Limine v12.12.0 hybrid ISO, BIOS + UEFI, runit console, negative harness tests | Verified (version 0.1, run 51534186576) |
| 1 | Storage foundation and minimal desktop: SquashFS zstd-15 root, Btrfs data, Xorg + dwm fork, fish, PipeWire/WirePlumber, Firefox ESR, Pelican, Narwhal | Verified (version 1.0, run 51691832682) |
| 2 | Transactions: paired `@config`/`@appdata` snapshots, manifests and journal, boot health, safe mode, manual restore preserving `@home`, opt-in automatic rollback | Verified in QEMU TCG (version 2.0, run 159913645799) |
| 3.0 | Boxes store and unified CLI: per-app isolated roots, reference-counted shared dependencies, pack/verify/put-away/restore offline, APT/dpkg, AppImage and Flatpak adapters | Verified in QEMU TCG (version 3.0, job 159968571917) |
| 3 | Graphical installer, recovery and install modes | Planned |
| 4 | Driver manager, hardware support, portability, RAM boot, network candidate benchmark | Planned |
| 5 | Applications, Boxes pack/verify/restore, office and documentation chooser | Planned |
| 6 | Optimisation, per-codec guest boot benchmarks, compression tuning | Planned |
| 7 | Signed release artifacts, USB raw image, source archive and notices | Planned |

Verified baseline details on version `3.0`:

- **37 PASS, 0 FAIL, 0 SKIP, 1 BLOCKED, 7 UNTESTED** of 45 tracked test IDs
  (T-P1-14 Wi-Fi switching is blocked: no Wi-Fi hardware in the QEMU runner).
- All four CI jobs green: `unit` (17/17 tests), `phase0-boot`, `phase1-storage`,
  `phase1-desktop` (including `ruby tests/images/phase2_recovery.rb`, 7/7 checks).
- Normal BIOS, UEFI and persistence boots run **24/24 in-guest tests** on this baseline: the 12
  Phase 1 tests, 4 Phase 2 recovery tests and 8 Boxes store tests (T-B-01 to T-B-08).
- The verified-revision rule is enforced by unit test T-L-01: a revision counts as verified only
  when its CI run is green; a later HEAD may run ahead only for documentation-only changes.

## Quick facts

| Item | Value |
|---|---|
| Architecture | x86-64 only |
| Kernel | Debian LTS `6.12.117+deb13-amd64` (Linux 6.12 branch) |
| Bootloader | Limine v12.12.0, built from pinned source, BIOS and UEFI |
| PID 1 | runit (`runsvdir /run/service`) over a BusyBox initramfs |
| Root filesystem | SquashFS zstd-15, read-only, 403,513,344 B payload in a 412 MiB partition |
| Data filesystem | Btrfs 512 MiB: `@config`, `@appdata`, `@home`, `@snapshots` |
| Runtime scratch | tmpfs: `/tmp`, `/run`, `/var/log`, `/var/tmp`, `/var/lib/dbus`, `/dev/shm` |
| Virtual disk | GPT, 1,023 MiB raw (under 1 GiB) |
| Display stack | Xorg :0 with dummy driver, 1024x768, 4 MiB VideoRam, GLX/DRI disabled |
| Window manager | Stainless dwm fork (upstream dwm 6.8): floating default, `Mod+t` tiling, `Mod+m` monocle |
| Shell and tools | fish, Pelican terminal (C), Narwhal file explorer (C), glxprobe (C) |
| Audio and network | PipeWire 1.4.2 + WirePlumber 0.5.8; BusyBox udhcpc over virtio-net |
| Browser | Firefox ESR 153.5.1esr-1~deb13u1 |
| Apps model | Boxes store (`stainless-store`) with isolated roots and offline bundles |
| Config model | Strict declarative recipe (`core/config/stainless_recipe.rb`) |
| Build tooling | Ruby scripts invoked directly; no Makefile |
| CI | GitHub Actions, ubuntu-24.04, QEMU 8.2.2 under TCG, OVMF 4M |
| Physical hardware | Untested |

## Design principles and priorities

The 72 binding product decisions in [docs/requirements.md](docs/requirements.md) are governed by
these rules (also recorded in [docs/decisions.md](docs/decisions.md)):

- **Stability before new features.** Working behaviour is preserved and regression-tested;
  failures are fixed before the next feature lands.
- **No invented success.** No placeholder data, no host-generated markers, no implied
  verification. Unmeasured means untested; missing hardware means blocked.
- **Pinned and reproducible.** Archive keyring, Limine tarball and dwm tarball are hash-pinned
  and verified; the image is assembled by in-repo builders, never patched by hand.
- **Read-only root, explicit writable state.** The system generation is an immutable compressed
  image. Persistent state lives only in named Btrfs subvolumes; disposable state lives in tmpfs.
- **Smallest sufficient components.** x86-64 only, glibc, runit and BusyBox, a custom dwm fork
  and small original C tools. Every helper has to justify itself.
- **Lightness over convenience.** When goals collide, the documented priority order decides:
  RAM 1st, compatibility 3rd, gaming 5th, storage 6th, boot speed 12th. Trade-offs are recorded
  as decisions (D-010, D-014, D-015).
- **One reusable engine.** The declarative recipe language describes configurable state; the
  store and CLI call the same transaction and configuration engine.
- **Boxes without lock-in.** Applications become self-contained offline Boxes that can be put
  away and restored while core recovery stays independent of them.
- **Everything from an app, not just the terminal.** Boxes, snapshots and recovery, settings and
  updates must all be operable from desktop apps; the CLI stays for scripting, headless use and
  recovery. A feature is not complete while it is CLI-only (D-018).

## Architecture: how the disk becomes a desktop

This is the full boot sequence implemented in `boot/` and assembled by `build/`:

```mermaid
flowchart TD
    A["Limine 12.12.0<br/>BIOS or UEFI (OVMF 4M)"] --> B["ESP 96 MiB FAT32<br/>kernel 6.12.117+deb13-amd64 + initramfs"]
    B --> C["initramfs /init (BusyBox)<br/>loads 9-module closure, mounts @snapshots<br/>tracks boot health and recovery"]
    C --> D["Read-only SquashFS root (zstd-15)<br/>/dev/vda3 -> /newroot, ro=1"]
    D --> E["tmpfs layers and /run/service<br/>/tmp /run /var/log /var/tmp /var/lib/dbus /dev/shm"]
    E --> F["Btrfs data /dev/vda4<br/>@config @appdata @home @snapshots"]
    F --> G["switch_root /newroot /sbin/stainless-init<br/>runsvdir /run/service"]
    G --> H["runit services: xorg, net, session, readiness, selftest"]
    H --> I["stainless session (uid 1000): dbus, pipewire, wireplumber, dwm"]
```

Step by step:

1. **Firmware and Limine.** The GPT disk carries a 1 MiB raw BIOS boot partition with the Limine
   BIOS stage and a 96 MiB FAT32 ESP with `BOOTX64.EFI`, `limine.conf`, `limine-bios.sys`, the
   kernel and the initramfs. Both SeaBIOS and OVMF (4M pflash, fresh NVRAM) boot paths are tested
   in QEMU on every change.
2. **Kernel and initramfs.** Debian's LTS kernel boots with a 2,449,557 B BusyBox initramfs.
   `/init` loads exactly nine modules: `crc32c_generic`, `crc32c-intel`, `squashfs`,
   `libcrc32c`, `erofs`, `xor`, `raid6_pq`, `btrfs` and `virtio_blk`. `libcrc32c` fails to
   initialise unless a crc32c crypto algorithm is registered first: that module soft dependency
   is loaded before it and broke the earliest boots.
3. **Boot health and recovery.** The initramfs mounts `@snapshots` from the data partition,
   reads `/stainless/snapshots/state/boot-health`, increments the boot attempt, marks the boot
   as `booting` and, after two consecutive failed boots, either enters safe mode (default) or
   restores the current transaction pair when the recipe sets `automatic_rollback true`.
4. **Read-only root.** `/dev/vda3` mounts `ro` at `/newroot`. The root image includes a schema 2
   `/etc/stainless/manifest.json` and `/etc/stainless/generation` recording generation id,
   kernel, package versions, root codec and subvolume map.
5. **tmpfs and runit service tree.** `/tmp`, `/run`, `/var/log`, `/var/tmp`, `/var/lib/dbus`
   and `/dev/shm` are tmpfs; `/run/user/1000` is created for the stainless account. Because
   `runsv` creates a `supervise/` directory beside each service, `/etc/service` is copied from
   the read-only root to `/run/service` before the root is sealed.
6. **Btrfs subvolumes.** `@config` at `/stainless/config`, `@appdata` at `/stainless/appdata`
   (root:stainless, 0775), `@home` at `/home` (stainless, 0755) and `@snapshots` at
   `/stainless/snapshots`. Those are the only persistent writable locations.
7. **switch_root into runit.** `/sbin/stainless-init` runs `runsvdir /run/service`. systemd is
   installed in the package closure but is not PID 1; the gap is recorded in D-011.
8. **Services and session.** runit starts `xorg`, `net`, `session`, `readiness` and `selftest`.
   The session drops to uid 1000 with `chpst`, starts a D-Bus session bus, PipeWire,
   WirePlumber, sets the root window name and execs dwm.

## Disk layout and storage

GPT virtual disk: 1,023 MiB raw (`1,072,693,248 B`), under the 1 GiB design envelope.

| # | Partition | Size | Filesystem | Contents |
|---|---|---|---|---|
| 1 | BIOS boot | 1 MiB | raw, type ef02 | Limine BIOS stage |
| 2 | ESP | 96 MiB | FAT32 | `BOOTX64.EFI`, `limine.conf`, `limine-bios.sys`, kernel, initramfs |
| 3 | Root | 412 MiB | SquashFS zstd-15, read-only | Debian trixie rootfs, desktop binaries, runit services, kernel modules, generation manifest |
| 4 | Data | 512 MiB | Btrfs | `@config`, `@appdata`, `@home`, `@snapshots` |

The root partition budget is a binding constraint (D-013): the builder asserts that the root
image fits the 412 MiB partition with at least 24 MiB of headroom reserved for Phase 2 (up to
8 MiB) and Phase 3 (up to 16 MiB). The assertion is T-P1-09 and runs in CI. Growing beyond the
envelope requires an explicit decision to raise the 1 GiB raw-disk limit or shrink the data
partition.

Storage design choices:

- Root is mounted read-only; the guest parses `/proc/mounts` and prints `root_ro=1` on every
  boot. Writable configuration, app data and home live in named subvolumes.
- `@snapshots` is never part of the state being restored, so transaction manifests, the journal
  and boot-health state survive a rollback.
- The codec choice (SquashFS zstd-15) is provisional pending per-codec guest boot measurements
  (T-P1-10); D-007 and D-010 record the measured matrix.

## The desktop session

| Component | Details |
|---|---|
| X server | Xorg on `:0`, dummy driver, 1024x768, 4 MiB VideoRam, GLX and DRI disabled, no TCP listener. Xorg RSS fell from 63,868 kB to 14,884 kB on the earlier baseline; the Phase 1 baseline measured 16,100 kB. |
| Window manager | Stainless dwm fork, upstream dwm 6.8 with local `desktop/dwm/config.h`: floating by default, tiling on `Mod+t`, monocle on `Mod+m`, steel/ocean colours. 59,840 B stripped. |
| Pelican terminal | Original C X11/Xft terminal: fish over a real PTY, UTF-8, bounded 2000-line scrollback, ANSI subset, selection and clipboard. Escape sequences are treated as untrusted input. 27,008 B stripped. |
| Narwhal explorer | Original C X11/Xft file explorer: path bar, sorted list, keyboard and mouse navigation. 18,592 B stripped. |
| Shell | fish as the interactive shell; `/bin/sh` kept for scripts. |
| Audio | PipeWire 1.4.2 with WirePlumber 0.5.8 under the stainless session bus. Idle RSS was 19,920 kB at the Phase 1 baseline; on-demand start is an open candidate (D-015, T-P1-19). |
| Network | Cold DHCP over QEMU user networking through BusyBox `udhcpc`; virtio-net loaded by the `net` service. Reconnect after sleep and Wi-Fi switching are untested (D-012). |
| Browser | Firefox ESR 153.5.1esr-1~deb13u1 launches under dwm and maps a window (49 s under TCG on the Phase 1 baseline). WebGL and video playback under disabled GLX are untested. |
| glxprobe | Original C probe that dlopens libGL.so.1 and queries GLX. Reports `libgl=loaded glx=absent`, proving GLX is disabled as intended (T-P1-16). |

runit services in `/run/service`:

| Service | Runs as | What it does |
|---|---|---|
| `xorg` | root | Starts Xorg `:0` with `/etc/stainless/xorg.conf`, no listening TCP, log at `/tmp/Xorg.0.log`. |
| `net` | root | Loads `virtio_net`, brings `eth0` up and runs BusyBox `udhcpc` with a small hook script. |
| `session` | stainless | Waits for the X socket, exports the session environment, starts D-Bus, PipeWire, WirePlumber, sets the root window name (marks safe mode) and execs dwm. |
| `readiness` | root | Waits for X, dwm, audio and network, then prints guest-derived storage, session, memory, boot-time and per-process RSS markers and touches `/run/stainless-ready`. |
| `selftest` | root | Waits for readiness, runs the in-guest functional tests and prints `STAINLESS_TEST` lines and the final `STAINLESS_TESTS_DONE` marker; marks the boot healthy only when all tests pass. |

## Transactions, boot health and recovery

Phase 2 makes changes to configuration and app data transactional. The CLI is
`core/transactions/stainless-txn` (installed as `/usr/local/bin/stainless-txn`). The graphical
Snapshots and Recovery app is `apps/snapshots/snapshots.c` (installed as `stainless-snapshots`,
opened with `Mod+R`); it uses the same CLI engine and carries a guest smoke test. The CLI remains
the scripting and emergency interface:

| Command | What it does |
|---|---|
| `begin <label>` | Creates read-only Btrfs snapshot pairs of `@config` and `@appdata` under `/stainless/snapshots/transactions/<txn-id>/{config,appdata}` and records the pending transaction. Prints the txn id. |
| `commit [label]` | Commits the pending transaction, writes a deterministic generation manifest (`manifest.json`, schema 1) with base and transaction generation ids, records the journal entry and sets `current_txn`. |
| `abort` | Discards the pending transaction and its snapshots. |
| `restore <txn-id>` | Restores `@config` and `@appdata` from the snapshot pair; `@home` (user documents, sentinel files) is deliberately outside the pair and survives. |
| `status` | Shows boot-health counters, current/last-good transaction, safe-mode flag and auto-rollback flag. |
| `list` | Lists committed transactions from the journal/manifests. |
| `mark-healthy` | Marks the current boot healthy (called by selftest only when all guest tests pass). |
| `safe-mode [clear]` | Shows or clears the safe-mode flag. |

Boot-health policy:

- Each boot starts as `booting`; a previous `booting` status counts as a failed boot.
- Two consecutive failed boots trigger recovery on the next boot.
- **Default:** safe mode (`automatic_rollback` off). Nothing is changed automatically; safe mode
  persists until `stainless-txn safe-mode clear` or a manual restore.
- **Opt-in:** if the recipe in `@config` sets `automatic_rollback true`, the initramfs restores
  the `current_txn` snapshot pair and records `auto_rolled_back=1`.
- `@snapshots` holds transactions, the journal (`state/journal.log`), the sequence counter and
  boot-health state (`state/boot-health`), so recovery state is never inside the data being
  restored.

Verification on commit `f64ca6a`: guest selftests T-P2-01 to T-P2-03 (snapshot pair, manifest and
journal, restore with sentinel preserved) pass on normal boots, and
`tests/images/phase2_recovery.rb` drives simulated failed boots (`stainless.simulate.fail=1`) to
verify BIOS safe mode (T-P2-04), UEFI opt-in auto rollback (T-P2-05) and the recovery target
itself (T-P2-06, 7/7 checks in `out/reports/tests/phase2-recovery.json`).

## Boxes: offline applications with shared dependencies

Boxes is the signature application model (decision D-017). Each application is installed into
its own separate root, never into the system root. The implementation lives in
`core/boxes/stainless-store` (installed as `/usr/local/bin/stainless-store`) and adapters in
`core/adapters/` (installed to `/usr/local/lib/stainless/adapters`). The graphical Boxes app is
`apps/boxes/boxes.c` (installed as `stainless-boxes`, opened with `Mod+X`); it exposes the same
operations through the same CLI engine and carries a guest smoke test. The Settings app and
launcher integration required by D-018 are still planned.

Store layout under `/stainless/appdata/store` (override with `STAINLESS_STORE_ROOT` for tests):

```text
boxes/<name>/root        application files (separate root per box)
boxes/<name>/manifest    name, adapter, version, dependency list, created time
shared/<dep>/root        shared dependency files, installed once
shared/<dep>/version     shared dependency version
shared/<dep>/refs        integer reference count
bundles/<name>-<ver>.box offline bundle (tar.gz) plus .sha256 sidecar
incoming/*.box           bundles waiting for update apply
settings                 updates=manual (default) or updates=automatic
```

CLI reference:

| Command | Behaviour |
|---|---|
| `install [--name NAME] [--adapter apt\|appimage\|flatpak] ARTIFACT [DEPS...]` | Offline install into a separate box. APT/dpkg resolves `Depends:` from existing shared dependencies or supplied local `.deb` artifacts; AppImage extracts with `--appimage-extract` (opaque fallback otherwise); Flatpak stores single-file `.flatpak` bundles as self-contained boxes. Increments `refs` for each shared dependency in the closure. |
| `list` | Lists installed boxes with adapter, version and dependencies. |
| `status BOX` | Shows the box manifest. |
| `deps` | Lists shared dependencies and their reference counts. |
| `pack BOX [DEST]` | Packs the box and the shared dependency payloads it needs into a `.box` tar.gz bundle with an internal `checksums.sha256` and an external `.sha256` sidecar. |
| `verify BUNDLE` | Verifies the sidecar, archive structure and every payload checksum; rejects tampered bundles. |
| `put-away BOX` | Packs the box into a bundle, removes the active box files and decrements its shared dependency references. |
| `restore BUNDLE` | Rebuilds the box and shared dependency payloads offline from a verified bundle, restoring reference counts. |
| `remove BOX` | Removes an active box; a shared dependency directory is deleted only when its `refs` reaches 0. |
| `update BOX ARTIFACT [DEPS...]` | Manual update from a new artifact while preserving shared dependency reference counts. |
| `updates status` | Shows the update mode (`manual` default) and pending bundles in `incoming/`. |
| `updates mode manual\|automatic` | Toggles the independent auto-update switch stored in the store settings. |
| `updates auto` | Applies `incoming/*.box` bundles only when the mode is `automatic`. |

Design guarantees:

- Each box has its own root, so two apps can be present at once without sharing their own files.
- Shared dependencies are stored once and reference-counted; removing one box never removes a
  dependency another box still needs, and removing the last box cleans up `refs=0`.
- Bundles are deterministic tar.gz archives with checksums; verification checks the sidecar,
  structure and payload, and restore works offline.
- Updates are manual by default and the auto-update switch is independent of the recipe's
  `automatic_rollback` flag.
- No packages were added for Boxes; the root image stays inside the reserved headroom budget.

Guest selftest coverage for the Boxes store (T-B-01 to T-B-08, verified in version 3.0): local
`.deb` fixtures are built in the guest with no network, `app-a` depends on `libshared`, `app-b`
reuses it (`refs=2`), `put-away` packs and removes `app-a` (`refs=1`), `verify` accepts the valid
bundle and rejects a tampered copy, `remove app-b` cleans the shared dependency at `refs=0`,
`restore` rebuilds the box offline, AppImage and Flatpak adapters install into separate boxes,
and the manual default plus independent auto-update switch behaves as specified.

## The declarative recipe language

`core/config/stainless_recipe.rb` implements a strict, Ruby-inspired data language with a fixed
grammar, typed values, known keys, deterministic export and line-specific diagnostics. It never
evaluates Ruby, executes commands, expands macros or includes files. The parser has 13 unit tests
(T-U-01).

```text
system "Stainless Linux" do
  schema 1
  updates "manual"            # "manual" | "automatic"
  snapshots true              # true | false
  automatic_rollback false    # true | false
  desktop do
    layout "floating"         # "floating" | "tiling"
    tiling "optional"         # "optional" | "required" | "off"
    effects "adaptive"        # "adaptive" | "reduced" | "off"
  end
end
```

- Only the exact forms above are accepted; unknown keys, wrong types and malformed lines are
  rejected with a line-numbered error and a diagnostic code.
- Defaults are applied to produce the effective state: schema 1, updates manual, snapshots true,
  automatic rollback false, layout floating, tiling optional, effects adaptive.
- Export is canonical and deterministic.
- The `automatic_rollback` switch is independent of the store's `updates` switch.
- Persisting GUI settings edits into the recipe/transaction path (config apply/export/reimport) is
  the next Phase 2 follow-up and is not implemented yet.

## Verification: how claims are proven

Stainless Linux is built around guest-emitted evidence:

- **No host-generated success.** Required markers are printed inside the guest by the initramfs,
  runit services and selftest. The host only waits for them, checks them and fails closed.
- **Fail-closed harnesses.** A timeout, an early QEMU exit or any missing marker is a failure.
  Negative tests prove the harness fails when a required marker is removed or an image is
  truncated (`tests/images/negative_test.rb`, T-P0-07) and when the root superblock is corrupted
  or the disk truncated (`tests/images/phase1_negative.rb`, T-P1-07).
- **Ledger audit.** Unit tests T-L-01 to T-L-04 reconcile the stated PASS count against the
  enumerated PASS IDs and the requirements tables, enforce the verified-revision rule, and check
  that required trade-offs and provisional choices are recorded.
- **Both firmwares.** Every disk build is booted on SeaBIOS (`-machine pc`, virtio-blk) and OVMF
  4M (`-machine q35`, pflash, fresh VARS) in QEMU, not just one.
- **Persistence.** A config token is written on boot 1 and verified on boot 2 against the same
  disk (T-P1-06).
- **Recovery.** Simulated failed boots prove safe mode and opt-in rollback paths (T-P2-04 to 06).

Guest markers used by the harnesses include:

```text
STAINLESS_INIT_OK
STAINLESS_READY
STAINLESS_SV
STAINLESS_ROOT_MOUNTED fstype=squashfs dev=/dev/vda3 ... ro=1
STAINLESS_STORAGE generation=... root_dev=/dev/vda3 root_fstype=squashfs root_ro=1 data_fstype=btrfs subvols=...
STAINLESS_SESSION_READY display=:0 wm=dwm shell=fish audio=pipewire network=ipv4 generation=...
STAINLESS_MEM total_kb=... available_kb=... used_kb=...
STAINLESS_BOOTTIME uptime_s=...
STAINLESS_PROC comm=... rss_kb=...
STAINLESS_BOOT_HEALTH attempts=... failed_boots=... recovery=... mode=...
STAINLESS_SAFE_MODE active=0|1
STAINLESS_AUTO_ROLLBACK active=1 txn=... failed_boots=...
STAINLESS_TEST <name>=PASS|FAIL ...
STAINLESS_TESTS_DONE pass=16 fail=0
STAINLESS_PERSIST mode=write|verify token=...
STAINLESS_SYSTEMD_PROBE ...
```

In-guest tests at the verified baseline: `x11`, `wm`, `fish`, `audio`, `network`,
`pelican_input`, `layout` (floating 896 px -> tiled 1022 px), `narwhal`, `firefox` (window mapped;
49 s TCG), `glx_client`, `systemd_postinst`, `data_writable`, `recovery_snapshot_pair`,
`recovery_manifest`, `recovery_restore`, `recovery_sentinel` (16 total). Development HEAD adds
the eight Boxes tests.

CI jobs in [.github/workflows/ci.yml](.github/workflows/ci.yml):

| Job | What it builds and proves | Timeout |
|---|---|---|
| `unit` | Runs `ruby tests/unit/run_all.rb`: 13 recipe-parser tests + 4 ledger-audit tests; uploads `out/reports/tests/unit.json`. | 10 min |
| `phase0-boot` | Checks host capabilities, fetches and builds pinned Limine, builds the pinned Debian Phase 0 rootfs and hybrid ISO, boots SeaBIOS and OVMF, runs negative harness tests; uploads reports, logs and ISO. | 90 min |
| `phase1-storage` | Builds the Phase 1 rootfs and runs the SquashFS/EROFS codec benchmark (cold 150-file sample method); uploads compression reports and logs. | 90 min |
| `phase1-desktop` | Fetches and builds Limine, rootfs, desktop binaries, disk image, budget assertion T-P1-09, BIOS and UEFI disk boots, two-boot persistence, corrupted/truncated rejection, Phase 2 recovery test; uploads all reports and logs. | 120 min |

Evidence artifacts from the verified baseline:

- `unit-evidence-f64ca6a...-1`: `out/reports/tests/unit.json`, 17/17 PASS.
- `phase1-desktop-evidence-f64ca6a...-1`: `out/reports/tests/phase2-recovery.json` (7/7 checks),
  `out/reports/artifacts-phase1.json`, `out/reports/tests/phase1-*.json` and serial logs with
  `STAINLESS_BOOT_HEALTH`, `STAINLESS_SAFE_MODE`, `STAINLESS_AUTO_ROLLBACK` and
  `STAINLESS_TESTS_DONE pass=16 fail=0`.
- Phase 1 baseline artifacts (run 51691832682, commit `85f0847`):
  - `unit-evidence-85f08472d494ec8b632a2e385db8a3f471116dc1-1` (ID 17811381369, 732 B, zip
    sha256 `c8b0527ff4110c9859912a100aaf3370a76d66ee1e1eb05f26962dd2f1e28155`);
  - `phase1-storage-evidence-85f08472d494ec8b632a2e385db8a3f471116dc1-1` (ID 17813040615,
    612,730 B, zip sha256
    `26baa7ba3e3824c353cb6d3815e544e5c227a45dea6ffce3e626831454628d10`);
  - `phase1-desktop-evidence-85f08472d494ec8b632a2e385db8a3f471116dc1-1` (ID 17812756764,
    112,557 B, zip sha256
    `a268778a52ea257adcc05b7308cd035fae9e94f8b30891a0ce2885eaf41b63c8`).
- Phase 0 baseline (run 51534186576): hybrid ISO 175,538,176 B, sha256
  `f5b137e3b6e374dddbe46a1e7ded2219aee11f459fcd25d3d942072874e34de3`.

The full test-ID ledger, statuses and evidence paths are in
[docs/requirements.md](docs/requirements.md) and [docs/progress.md](docs/progress.md).

## Measurements

All numbers are QEMU 8.2.2 TCG emulator measurements on GitHub ubuntu-24.04 runners
(`-accel tcg -cpu max`, runner `/dev/kvm` not readable/writable by the job user), OVMF 4M,
1024 MiB guest RAM. No physical hardware has been tested.

| Metric | Value | Notes |
|---|---|---|
| Compressed root | 403,513,344 B | SquashFS zstd-15 storage payload; root partition 412 MiB with at least 24 MiB headroom (T-P1-09 PASS) |
| Initramfs | 2,449,557 B | BusyBox plus the 9-module closure |
| Idle RAM snapshot | 142,736 kB used | 146.2 MB decimal / 139.4 MiB at readiness on the Phase 1 baseline; earlier baseline measured 140,212 kB; full 60 s settle x 5 cold-boot protocol pending |
| Kernel start to session ready | 100.78 s | Guest uptime under TCG; SSD/ USB targets not measured |
| QEMU spawn to all markers | BIOS 175.4 s, UEFI 177.3 s, persistence 176.6 / 170.3 s | Earlier baseline timings; includes tests and Firefox launch |
| Stripped desktop binaries | dwm 59,840 B, Pelican 27,008 B, Narwhal 18,592 B | `strip --strip-unneeded`, savings 16 to 18 percent |
| Unit tests | 17/17 PASS | 13 recipe-parser + 4 ledger-audit tests |

Idle process RSS at readiness on the Phase 1 baseline (kB): Xorg 16,100; wireplumber 13,092;
pipewire 6,828; dwm 5,884; dbus-daemon 2,164; runsvdir 1,396 + five runsv about 1,488 each;
selftest 1,788; run 1,836; busybox 1,440. PipeWire and WirePlumber together are 19,920 kB
(about 19.5 MiB) at idle with no audio client, recorded as an on-demand start candidate (D-015,
T-P1-19).

<details>
<summary><b>Storage codec comparison (full matrix, provisional choice)</b></summary>

Payload: Phase 1 rootfs without `/boot`, apt caches, docs and logs. The cold-read column is the
aggregate open+read+decompress wall latency of a cold 150-file sample (3,373,900 B for SquashFS,
3,373,386 B for EROFS) after `mount -o loop,ro` and host
`sync; echo 3 > /proc/sys/vm/drop_caches`; it is not an image-wide throughput. Re-measured on the
Phase 1 baseline:

| Variant | Compressed bytes | Ratio | Build s | Cold 150-file sample s | Sample MB/s |
|---|---|---|---|---|---|
| SquashFS xz-bcj | 369,659,904 | 0.3363 | 306.90 | 0.2729 | 12.36 |
| SquashFS zstd-19-1M | 373,309,440 | 0.3396 | 210.05 | 0.2625 | 12.85 |
| **SquashFS zstd-15 (chosen, provisional)** | **403,513,344** | **0.3671** | **93.38** | **0.0698** | **48.35** |
| SquashFS gzip | 438,292,480 | 0.3987 | 68.19 | 0.1106 | 30.49 |
| SquashFS gzip-9 | 438,292,480 | 0.3987 | 69.16 | 0.1124 | 30.01 |
| EROFS lzma | 456,183,808 | 0.4150 | 280.57 | 0.0914 | 36.90 |
| SquashFS zstd-1 | 472,813,568 | 0.4301 | 7.41 | 0.0690 | 48.87 |
| EROFS deflate | 555,319,296 | 0.5052 | 33.54 | 0.0425 | 79.32 |
| SquashFS lz4 | 593,559,552 | 0.5400 | 7.26 | 0.0630 | 53.52 |
| EROFS lz4hc | 617,041,920 | 0.5613 | 33.98 | 0.0306 | 110.12 |
| EROFS lz4 | 671,125,504 | 0.6105 | 8.86 | 0.0318 | 106.24 |
| EROFS zstd / EROFS zstd-15 | unsupported | - | - | - | Ubuntu 24.04 erofs-utils exits 1 |

zstd-15 is selected provisionally (D-010): both zstd-15 and xz-bcj fit the size budget, so build
time and sample latency decide, but per-codec guest boot-time comparison (T-P1-10) has not been
measured. xz-bcj remains the next candidate if guest boot times are equivalent within noise.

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
| perl-modules-5.40 | 19,993 |
| coreutils | 18,457 |
| fish-common | 13,493 |
| adwaita-icon-theme | 13,448 |
| libc6 | 13,223 |
| udev | 10,236 |
| systemd | 9,944 |

libllvm19, mesa and libz3 (about 230 MB installed) are transitive dependencies of the
GTK/Firefox stack; Xorg no longer loads them at runtime after GLX/DRI were disabled.

</details>

## Build from source

Host tools (as installed on the CI ubuntu-24.04 runner): `ruby-full`, `debootstrap`, `gpg`,
`dpkg-dev`, `ca-certificates`, `curl`, `squashfs-tools`, `erofs-utils`, `zstd`, `xz-utils`,
`btrfs-progs`, `qemu-system-x86`, `ovmf`, `mtools`, `gdisk`, `dosfstools`, `cpio`, `gzip`, `tar`,
`build-essential`, `clang`, `lld`, `llvm`, `nasm`, `libx11-dev`, `libxft-dev`,
`libxinerama-dev`, `libfontconfig1-dev`, `libfreetype-dev`. Loop devices must be available for
Btrfs image preparation. There is no Makefile; build and test scripts are invoked directly with
Ruby.

Pinned inputs in [build/lock.yml](build/lock.yml):

| Input | Pin |
|---|---|
| Debian | trixie amd64 snapshot `https://snapshot.debian.org/archive/debian/20261214T204653Z`; `Release.gpg` verified with `debian-archive-keyring_2025.1_all.deb` from the same snapshot, keyring sha256 `9ea7778e443144ca490668737a8ab22dd3e748bb99e805e22ec055abeb3c7fac` |
| Limine | v12.12.0 source tarball sha256 `5c33bcdccdf7bba02cd0be2d9621bb7db09187a0d9ed988d3babed6715ccb49d`; detached signature checked with key `05D29860D0A0668AAEFB9D691F3C021BECA23821`; built with clang and lld |
| dwm | 6.8 tarball from `dl.suckless.org`, sha256 `bcf540589ad174d4073f4efa658828411e2f5ba63196cfaf6b71363700f590b7` |
| Kernel | Debian trixie `linux-image-amd64`, `6.12.117+deb13-amd64` |

Commands, in pipeline order:

```bash
# Host capability report
ruby build/doctor.rb

# Pin check and Limine source build (sha256 + GPG)
ruby build/fetch_limine.rb

# Phase 0: rootfs, hybrid ISO, BIOS/UEFI smoke and negative harness
ruby build/phase0.rb rootfs
ruby build/phase0.rb image
ruby tests/images/qemu_smoke.rb --firmware bios --iso out/images/stainless-phase0.iso --out out --timeout 240 --report out/reports/tests/smoke-bios.json --log out/logs/smoke-bios.serial.log
ruby tests/images/qemu_smoke.rb --firmware uefi --iso out/images/stainless-phase0.iso --out out --timeout 240 --report out/reports/tests/smoke-uefi.json --log out/logs/smoke-uefi.serial.log
ruby tests/images/negative_test.rb --out out --iso out/images/stainless-phase0.iso

# Phase 1 and 2: rootfs, desktop, disk, budget, boots, persistence, negative, recovery
ruby build/phase1.rb rootfs
ruby build/desktop.rb
ruby build/phase1_disk.rb disk          # FORCE=1 rebuilds the disk before repeat boots
ruby tests/images/phase1_budget.rb --out out
ruby tests/images/qemu_disk_smoke.rb --firmware bios --disk out/images/stainless-phase1-disk.img --out out --timeout 480 --boots 1 --report out/reports/tests/phase1-smoke-bios.json
ruby tests/images/qemu_disk_smoke.rb --firmware uefi --disk out/images/stainless-phase1-disk.img --out out --timeout 480 --boots 1 --report out/reports/tests/phase1-smoke-uefi.json
ruby tests/images/qemu_disk_smoke.rb --firmware bios --disk out/images/stainless-phase1-disk.img --out out --timeout 480 --boots 2 --report out/reports/tests/phase1-persist.json
ruby tests/images/phase1_negative.rb --out out --disk out/images/stainless-phase1-disk.img
ruby tests/images/phase2_recovery.rb --out out --disk out/images/stainless-phase1-disk.img

# Storage codec benchmark and unit tests
ruby build/phase1.rb bench
ruby tests/unit/run_all.rb
```

The CI workflow uses `FORCE=1 ruby build/phase1_disk.rb disk` to refresh the disk before each
independent boot test so state from one boot does not leak into the next.

Outputs live under `out/` (gitignored):

- `out/reports/` - machine-readable report JSON and text: `artifacts-phase0.json`,
  `artifacts-phase1.json`, `desktop-build.json`, `phase1-compression.json/.txt`,
  `phase1-budget.json`, `phase1-packages.txt`, `phase1-rdepends.txt`,
  `phase1-systemd-deps.txt`, `phase1-systemd-postinst-chroot.log`, `tests/*.json`.
- `out/logs/` - build logs and QEMU serial logs with guest markers.
- `out/images/` - generated disk and ISO images (not committed).
- `out/build/` and `out/stage/` - intermediate rootfs, staged binaries and initramfs tree.

## Tests and evidence

- **Unit tests** (`ruby tests/unit/run_all.rb`): 13 recipe-parser tests and 4 ledger-audit tests
  (T-L-01 to T-L-04). The ledger audit checks that stated PASS counts match the enumerated PASS
  IDs and requirements rows, that the verified-revision rule is present, and that required
  decision records exist.
- **Image harnesses** (`tests/images/`): `qemu_smoke.rb` (Phase 0 ISO on BIOS/UEFI),
  `negative_test.rb` (missing marker and truncated ISO must fail), `qemu_disk_smoke.rb` (disk
  boots, persistence, guest tests), `phase1_budget.rb` (root headroom), `phase1_negative.rb`
  (corrupted superblock / truncated disk), `phase2_recovery.rb` (simulated failed boots, safe
  mode, auto rollback).
- **Guest selftest** (`boot/phase1/selftest.sh`): runs inside the guest under runit after
  readiness; prints `STAINLESS_TEST` lines and `STAINLESS_TESTS_DONE`. It also marks the boot
  healthy through `stainless-txn mark-healthy` only when all tests pass.

Reading the ledgers:

- `docs/requirements.md` is the map from the 72 binding decisions to components, acceptance
  criteria, test IDs, status and evidence. Status vocabulary: PASS / FAIL / SKIP / BLOCKED /
  UNTESTED. "Implemented" is never treated as a claim of working end-to-end functionality.
- `docs/progress.md` holds the verified revision rule, auditable PASS ID list, counts, artifact
  digests, measurements, corrections and exact reproduction commands.
- `docs/decisions.md` holds D-001 through D-017 with the measurements and rationale behind each
  choice.

## Repository layout

```text
apps/                 Original C desktop tools
  pelican/            Pelican terminal (X11 + Xft + PTY)
  narwhal/            Narwhal file explorer (X11 + Xft)
  glxprobe/           GLX presence probe
assets/               Logo and brand banner artwork
boot/                 Boot chain
  init, limine.conf   Phase 0 initramfs init and Limine config
  phase1/             Phase 1+2 initramfs /init, services, session, selftest, xorg.conf,
                      udhcpc script, systemd probe postinst, stainless-run helper
  service/            Phase 0 runit service tree
build/                Ruby builders and pinned inputs
  lock.yml            Debian snapshot, Limine and dwm pins
  doctor.rb           Host capability report
  fetch_limine.rb     Pinned Limine fetch, verify and build
  phase0.rb           Phase 0 rootfs / hybrid ISO
  phase1.rb           Phase 1 rootfs / compression benchmark
  phase1_disk.rb      GPT disk: ESP, SquashFS root, Btrfs data, budget assertion
  desktop.rb          dwm fork, Pelican, Narwhal, glxprobe build and strip
  lib/                Shared Ruby build helpers
core/                 System engine
  adapters/           Boxes adapters: apt-dpkg.sh, appimage.sh, flatpak.sh
  boxes/              stainless-store unified Boxes/store CLI
  config/             stainless_recipe.rb declarative recipe parser
  transactions/       stainless-txn transaction and boot-health CLI
desktop/dwm/          Stainless dwm fork config.h for upstream dwm 6.8
docs/                 Ledgers and static project site
  requirements.md     72 binding decisions and test IDs
  progress.md         Verified revision, PASS IDs, artifacts, measurements
  decisions.md        Decision records D-001 to D-017
  *.html, style.css, assets/   Hand-written static site (no JavaScript)
licenses/README.md    Component licence inventory (scaffold; audit required before release)
tests/                Unit tests and QEMU image harnesses
  unit/               13 recipe-parser + 4 ledger-audit tests
  images/             ISO smoke, disk smoke, negative, budget, Phase 2 recovery harnesses
.github/workflows/    ci.yml: unit, phase0-boot, phase1-storage, phase1-desktop
```

## Documentation and reading order

Start with the result, then check what it rests on:

1. [docs/progress.md](docs/progress.md) - verified baseline, PASS ID list, artifact digests,
   measurements and reproduction commands.
2. [docs/requirements.md](docs/requirements.md) - 72 binding decisions mapped to acceptance
   criteria, test IDs, status and evidence.
3. [docs/decisions.md](docs/decisions.md) - why each choice was made, including provisional
   choices and recorded gaps.
4. `boot/` and `build/` - the actual scripts that create and boot the image.
5. `core/` - the recipe language, transaction service, Boxes store and adapters.
6. [licenses/README.md](licenses/README.md) - component licence inventory.

Project site pages: home, architecture, verification, build and docs index under `docs/`.
The site is a hand-written static reading layer; the site footer has the last-updated date and
points here for full technical detail.

## Milestones and what comes next

Phases 0, 1 and 2 and the Boxes store are verified. The immediate next work is:

1. Verify the desktop apps required by D-018: the Boxes app (`stainless-boxes`) and Snapshots
   and Recovery app (`stainless-snapshots`) are implemented with guest smoke tests and await CI;
   next add the Settings app and application launcher/menu integration, all driven by the same
   engines as the CLI.
2. Boxes store verified in CI (T-B-01 to T-B-08, version 3.0).
3. Wire recipe config `apply`, `export` and `reimport` into the transaction/journal path so
   desktop and config edits persist.
3. Phase 3: graphical installer, recovery and install modes inside the reserved headroom.
4. Phase 4: driver manager, hardware support, portability, RAM boot, network candidate benchmark.
5. Phase 5: full application set, Boxes pack/verify/restore flows, office and docs chooser.
6. Phase 6: optimisation, per-codec guest boot benchmarks, compression tuning.
7. Phase 7: signed release artifacts, USB raw image, source archive and notices.

## Known limitations and open items

- **Emulator evidence only.** Every boot, timing and test was run in QEMU 8.2.2 with TCG on
  GitHub ubuntu-24.04 runners. Physical hardware, real SSD/USB boot times, GPUs, audio hardware,
  Wi-Fi, suspend and USB are untested.
- **Idle RAM protocol pending.** 142,736 kB is a single readiness snapshot, not the 60 s settle
  across five cold boots. Observed snapshots ranged from 140,212 to 142,736 kB.
- **Provisional codec.** zstd-15 is chosen pending per-codec guest boot comparisons (T-P1-10).
- **systemd and udev under runit.** Both packages are installed while runit is PID 1. D-011
  lists each affected package as supplied with a runit definition, partial or unsupported. The
  probe test T-P1-11 records behaviour but does not close the gap.
- **Network benchmark scope.** Only cold DHCP connect is verified. Reconnect after sleep is
  untested, Wi-Fi switching is blocked in QEMU (no Wi-Fi hardware), and the candidate comparison
  is untested.
- **GLX and DRI disabled** to meet the RAM target; the Firefox window is verified, WebGL, video
  playback and the optional gaming Box are untested.
- **Config apply/export/reimport not wired** into the CLI/transaction path yet.
- **No release yet.** Installer, recovery, full Boxes catalogue, USB image, signed release and
  licence audit are not built. There is no downloadable release ISO/USB image; the build and
  QEMU harness scripts are the way to run it today.
- **Build tooling shells out** to system tools (debootstrap, mksquashfs, mkfs.erofs, QEMU,
  btrfs-progs, mtools, gdisk, dosfstools) rather than replacing them.

## Frequently asked questions

**Can I download an ISO or USB image?** Not yet. No release is authorised; the Phase 0 hybrid
ISO and Phase 1 GPT disk image are build outputs from the repository scripts and CI artifacts.

**How do I run it?** Build the disk image with the Ruby scripts above and boot it in QEMU with
`tests/images/qemu_disk_smoke.rb` (BIOS or UEFI). That is also how CI runs it.

**Why QEMU TCG and not KVM?** GitHub-hosted ubuntu-24.04 runners expose `/dev/kvm` without
read/write access for the job user, so QEMU runs under TCG (`-accel tcg -cpu max`). All timings
are therefore emulator wall time and are never presented as hardware numbers.

**What happens if a boot fails?** Each boot marks itself `booting`. Two consecutive failed boots
enter safe mode on the next boot by default; if the recipe sets `automatic_rollback true`, the
initramfs restores the `current_txn` snapshot pair instead. `@home` is never part of the
snapshot pair, so documents survive.

**What is a Box?** An application installed into its own root under
`/stainless/appdata/store/boxes/`, with a manifest and reference-counted shared dependencies.
Boxes can be packed into checksummed offline bundles, verified, put away, restored and removed.

**What is the declarative recipe?** A strict configuration language (`system "Stainless Linux"
do ... end`) for system-level switches such as update mode, snapshots, automatic rollback and
desktop defaults. It never evaluates Ruby and exports canonical text.

**How do I know a claim is true?** Find the test ID in `docs/requirements.md`, follow it to
`docs/progress.md` and the CI run, and read the uploaded report/log under `out/reports/` or
`out/logs/`. Guest markers are emitted from inside the booted guest; the host fails closed.

**Why are some features marked UNTESTED even though code exists?** The project's rule is that
implemented code is not a claim of working end-to-end functionality until a CI run produces the
named evidence report. Unmeasured means untested, and missing hardware means blocked.

**Why does the site not use commit hashes?** The site displays simplified version numbers
(0.1, 1.0, 2.0) and a last-updated date; the repository ledgers and CI artifacts carry the exact
commit hashes, run ids and digests.

## Licences and release status

No release is authorised yet. The licence inventory in
[licenses/README.md](licenses/README.md) is a scaffold to be audited against every pinned
artifact before any release. Upstream components such as Limine, Debian packages, dwm, Firefox
ESR, PipeWire and WirePlumber keep their own licences and notices; original Stainless code in
this repository is component-specific and its licence decision is recorded before release.
Nothing here is copied from another distribution.

## Contributing rules

- Pin inputs: every external input is checked before use; a digest mismatch aborts the build.
- Keep changes small and let each script either do real work or fail loudly.
- Update the ledgers (`docs/progress.md`, `docs/requirements.md`, `docs/decisions.md`) in the same
  commit when behaviour, tests or measurements change.
- Never claim unverified functionality: code exists -> UNTESTED until its CI evidence is
  recorded.
- The verified-revision rule: a revision counts as verified only when its CI run is green; HEAD
  may run ahead only for documentation-only changes.
- Record trade-offs and open gaps in `docs/decisions.md` with test IDs; do not close gaps in
  prose.
- The site is plain HTML/CSS in `docs/`: no JavaScript, no trackers, no external requests.

---

<p align="center"><sub>Stainless Linux - pinned inputs - guest-verified - evidence in <code>out/reports/</code></sub></p>
