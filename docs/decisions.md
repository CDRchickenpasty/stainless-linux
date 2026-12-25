# Stainless Linux · decision records

Concise records of choices made while executing the plan. Open choices stay open until measured.

## D-001 · Debian snapshot pin (Phase 0)
- Pinned `https://snapshot.debian.org/archive/debian/20261214T204653Z` (trixie, amd64).
- The timestamp was checked against snapshot.debian.org's `project/trace` listing before pinning.
- Authentication: debootstrap verifies `Release.gpg` with `debian-archive-keyring_2025.1_all.deb`
  taken from the same snapshot over HTTPS. That keyring .deb was bootstrapped over TLS on the first
  CI run; its sha256 `9ea7778e443144ca490668737a8ab22dd3e748bb99e805e22ec055abeb3c7fac` (CI run
  51531579396, 2026-12-24) is now pinned in `build/lock.yml`. This limitation is explicit: a
  signed download is not a verified firmware boot chain.
- GitHub-hosted `ubuntu-24.04` runners expose `/dev/kvm` without read/write access for the job user
  (CI run 51531579396 doctor report), so QEMU smoke boots run under TCG (`-accel tcg -cpu max`).

## D-002 · Limine v12.12.0 built from the pinned source tarball
- Release `v12.12.0` (2026-12-16); `limine-12.12.0.tar.xz` sha256
  `5c33bcdccdf7bba02cd0be2d9621bb7db09187a0d9ed988d3babed6715ccb49d` (from the GitHub release asset
  digest) is pinned in `build/lock.yml`; detached `.sig` verified with key
  `05D29860D0A0668AAEFB9D691F3C021BECA23821` when the key is reachable.
- Built with `./configure --enable-all` (needs clang, lld, nasm, mtools) to get BIOS and
  x86-64 UEFI artifacts; installed to `out/stage/limine`.
- Hybrid ISO layout follows upstream USAGE.md for v12.12.0: xorriso `-b boot/limine-bios-cd.bin`
  + `--efi-boot boot/limine-uefi-cd.bin -efi-boot-part --efi-boot-image --protective-msdos-label`,
  then `limine bios-install` on the image. `limine.conf` lives at `/boot/limine/limine.conf`
  (documented search path); the menu has a default entry and an independent rescue entry.

## D-003 · Phase 0 root is an initramfs, not yet a compressed disk root
- Exit evidence for Phase 0 is a bootable x86-64 image with a runit console and guest-generated
  serial markers. An initramfs (cpio+gzip) avoids block drivers and filesystem dependencies in
  the boot path while the Limine handoff and runit supervision are proven.
- SquashFS vs EROFS comparison (decision 14/15) moves to Phase 1 when the root lives on a disk.

## D-004 · Serial console assumption checked at build time
- The build inspects `/boot/config-<release>` in the rootfs for `CONFIG_SERIAL_8250=y`.
  If the driver is a module instead, the build embeds `/lib/modules/<release>` in the initramfs
  and `/init` calls `modprobe serial8250` / `modprobe 8250` before starting runit; the log records
  which path was taken. (Debian trixie amd64 is expected to build 8250 in.)

## D-005 · Smoke harness is fail-closed
- `tests/images/qemu_smoke.rb` fails on timeout, on early QEMU exit, or on any missing marker.
- Required markers are generated inside the guest: `/init` prints `STAINLESS_INIT_OK`, the runit
  service prints `STAINLESS_READY` (with guest `uname -m`, `uname -r`, pid) and `STAINLESS_SV`
  (`sv status` showing `run:`). The host never prints markers.
- `tests/images/negative_test.rb` must prove the harness returns FAIL for (1) a booted guest
  missing one required marker and (2) a truncated ISO. **Verified** in CI run 51534186576:
  both cases returned FAIL and the negative test reported PASS.

## D-006 · Phase 0 verified on both firmware paths (CI run 51534186576)
- Commit `cab095f`, 2026-12-24: `smoke-bios` PASS (20.543 s TCG), `smoke-uefi` PASS (33.892 s TCG),
  `negative-test` PASS, unit tests 13/13 PASS.
- Kernel from the snapshot is `6.12.117+deb13-amd64` (LTS 6.12 branch); build log shows
  `CONFIG_SERIAL_8250=y` so no modules are embedded in the initramfs.
- Phase 0 ISO: 175,538,176 bytes, sha256 `f5b137e3b6e374dddbe46a1e7ded2219aee11f459fcd25d3d942072874e34de3`.
- Runner KVM is not usable by the job user; all QEMU timings are TCG emulator wall time and are
  kept separate from future SSD/USB/hardware numbers.
- Phase 0 root stays an initramfs; D-003's SquashFS/EROFS comparison is the first Phase 1 task.

## D-007 · Phase 1 storage configuration selected from measurements
Benchmark (CI job `phase1-storage`, run 51672272712, phase1 rootfs payload without /boot,
apt caches, docs/man/info, logs; host ubuntu-24.04, mksquashfs/erofs-utils from Ubuntu 24.04;
payload raw 1,099,196,xxx bytes — see report):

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
| erofs-zstd, erofs-zstd-15 | unsupported (erofs-utils in Ubuntu 24.04 exits 1) | | | |

- Selected **SquashFS + zstd level 15** (128 KiB blocks): 403.5 MB compressed root is inside the
  512 MB stretch budget, and its cold-cache sample read is 4–5× faster than xz-bcj / zstd-19-1M
  with ~2× faster image build. xz-bcj stays the smallest option (34 MB smaller, 3.6× build time,
  5× slower sample read); EROFS could not be tested with zstd on the available tools and was
  slower/larger in every supported configuration. Per-codec guest boot-time comparison has not
  been measured yet; only the chosen configuration was booted (recorded as an open measurement).
- Root is mounted read-only from the raw partition (`squashfs ro`); writable state lives on a
  Btrfs partition with subvolumes `@config` → `/stainless/config`, `@appdata` → `/stainless/appdata`
  (root:stainless 0775), `@home` → `/home` (stainless 0755). `/tmp`, `/run`, `/var/log`,
  `/var/tmp`, `/var/lib/dbus` are tmpfs; runit's live service tree is copied to `/run/service`
  because runsv creates `supervise/` directories.

## D-008 · Phase 1 desktop session ownership under runit
- Services: `xorg` (Xorg :0, dummy driver, 1024x768, 4 MiB VRAM, GLX/DRI disabled per D-014), `net` (BusyBox udhcpc on eth0),
  `session` (chpst as stainless: dbus session bus, pipewire, wireplumber, xsetroot, dwm),
  `readiness` (waits ≤60s + 30s, prints storage/memory/boot-time/process-RSS markers),
  `selftest` (in-guest functional tests, prints `STAINLESS_TEST` lines).
- Verified in guest on 957afb1/f4a9216: X11, dwm EWMH check window, fish, pipewire+wireplumber
  processes, DHCP IPv4, Pelican PTY typing (`echo PELICAN_OK > /tmp/pelican_proof`),
  floating default 896 px → tiled 1022 px with Mod+t, Narwhal title + arrow/Return navigation
  into `alpha`, Firefox ESR window in 16–22 s under TCG; 10/10 tests pass.
- Boot chain fixes found by CI: runit service tree on tmpfs; `/run/user/1000` owned by uid 1000;
  module softdep `crc32c` algorithm loaded before `libcrc32c` (otherwise erofs/btrfs fail with
  "Unknown symbol crc32c"); `virtio_pci` is built into Debian's kernel.

## D-009 · Phase 1 optimisations and measurements so far
- Stripping (`strip --strip-unneeded`): dwm 71,264→59,840 B (−11,424, −16.0 %),
  pelican 32,488→27,008 B (−5,480, −16.9 %), narwhal 22,736→18,592 B (−4,144, −18.2 %).
- Image exclusions: `/boot`, apt lists/cache, docs, man/info, logs, tmp/run/proc/sys/dev contents
  are not in the root image (kernel lives on the ESP).
- Processes: dhcpcd respawned by runsv (6 processes) → single-process BusyBox udhcpc,
  `dhcpcd-base` removed from the package set; readiness/selftest keep-alive moved to BusyBox
  sleep; dummy Xorg VideoRam 32 MiB → 8 MiB → 4 MiB; GLX/DRI modules disabled in the dummy X
  server (no GPU/GL clients needed). Measured on 26c52a7: Xorg RSS 63,868 → 14,884 kB
  (−48,984 kB, −76.7 %), readiness used memory 186,240 → **140,212 kB** (143.6 MB decimal,
  136.9 MiB) — under the 150 MB idle target for this single readiness snapshot
  (full 60 s settle × 5 boots protocol still pending); Firefox ESR still maps its window.
- Boot time: guest `STAINLESS_BOOTTIME uptime_s=103.69` (kernel start → session ready) under
  TCG; the <5 s SSD target cannot be verified without physical hardware.
- Size contributors (dpkg Installed-Size, top): firefox-esr 301,518 kB, libllvm19 126,696 kB,
  linux-image-6.12.117+deb13-amd64 108,901 kB, mesa-libgallium 41,615 kB, cpp-14 34,503 kB,
  libgtk-3-common 30,916 kB, libperl5.40 29,322 kB, libz3-4 27,142 kB (rootfs dirs:
  /usr/lib 840 MB, /usr/lib/firefox-esr 308 MB, /usr/lib/x86_64-linux-gnu 372 MB,
  /usr/share 180 MB, /lib/modules 100 MB). libllvm19/mesa/libz3/cpp-14 (~230 MB installed) are
  transitive dependencies of the Xorg/GTK stack and are the next optimisation target
  (reverse-dependency diagnostics recorded in `out/reports/phase1-rdepends.txt`).

## D-010 · Compression choice is PROVISIONAL (zstd-15 over xz-bcj)
- Chosen: SquashFS zstd-15, 403,513,344 B. First measurement (f4a9216): build 71.1 s
  (71.14 s), aggregate cold 150-file sample 0.039 s. Re-measured on 85f0847 (run 51691832682,
  corrected method): build 93.38 s, sample 3,373,900 B, aggregate cold 150-file sample
  0.0698 s (48.35 MB/s).
- Alternative: SquashFS xz-bcj, 369,659,904 B (33,853,440 B / 8.4 % smaller). First measurement
  build 255.4 s (255.38 s), cold sample 0.194 s; re-measured on 85f0847: build 306.90 s, sample
  3,373,900 B, cold 150-file sample 0.2729 s (12.36 MB/s).
- Priority-order reasoning: RAM (#1) is equal for both; storage (#6) is satisfied by both
  configurations inside the 512 MB budget (403.5 MB vs 369.7 MB); therefore boot/read latency
  (#12) and build time decide in favour of zstd-15. This remains a **PROVISIONAL** trade-off
  until per-codec guest boot times are measured under the §8 protocol (test ID **T-P1-10**,
  UNTESTED).
- The spec asks to seek further reductions even when under budget: the next candidate to test is
  xz-bcj — switch to it if guest boot times are equivalent within noise, gaining 33.85 MB — and
  erofs-zstd once a newer erofs-utils supports it. Cold-read numbers use the corrected method
  (Fix 4, T-P1-01) and are aggregate 150-file sample latency, not image-wide throughput.

## D-011 · systemd/udev under runit — recorded gap (NOT closed)
Decision 07 makes runit PID 1, yet the Debian package closure installs systemd (9,944 kB) and
udev (10,236 kB). Packages recorded on 85f0847 by `out/reports/phase1-systemd-deps.txt`
(shipping systemd unit files or reverse-depending on systemd/udev/systemd-sysv/libpam-systemd/
dbus-user-session) and their disposition:
- **pipewire, wireplumber** — ship systemd user units (install log symlink observed); **compatible runit/session definition supplied**: `boot/phase1/services/session/run` + `boot/phase1/session.sh` start both under the stainless session; verified T-P1-04 audio test.
- **dbus, dbus-system-bus-common, dbus-user-session, dbus-bin, dbus-daemon** — systemd socket/unit files shipped; **compatible session handling supplied**: `dbus-daemon --session` started in `boot/phase1/session.sh`; system bus units unused so far (flagged partial for future system services).
- **xserver-xorg-core** — reverse-depends on systemd/udev libraries; run directly by `boot/phase1/services/xorg/run`; no logind/udev hotplug integration; flagged **partial/unsupported** for real input-device hotplug (dummy driver verified T-P1-04/05).
- **udev** — installed via xserver-xorg-core and initramfs-tools-core; `udevd` is NOT started under runit and no compatible runit definition is supplied: flagged **unsupported** (udev rules/hotplug inactive; virtio_net loaded by explicit modprobe).
- **systemd, systemd-sysv, libpam-systemd, libsystemd-shared, libsystemd0, libudev1** — installed as transitive dependency closure; systemd is not PID 1: `systemctl`/unit management flagged **unsupported** (runit definitions supplied for Stainless's own services instead).
- **apt** (apt-daily timers/services), **dpkg** (dpkg-db-backup timer/service), **man-db** (man-db timer/service), **util-linux** (fstrim timer etc.) — ship systemd timers/services; no runit timer equivalent supplied: flagged **unsupported** (not scheduled; manual updates by default per decision 30).
- **dconf-service** — D-Bus/systemd user-activated service; not started; flagged **unsupported/not needed yet**.
- **libpam-modules-bin** — ships a systemd unit file; sessions are started by chpst, not PAM/systemd; flagged **unsupported** (login-session PAM units unused).
- **initramfs-tools-core** — depends on udev only for initramfs build hooks; no runtime service required (postinst ran in chroot).
- Also installed for the probe: **stainless-systemd-probe** (test package, T-P1-11).
Test ID **T-P1-11**: rootfs build installs `stainless-systemd-probe` whose postinst calls
`systemctl daemon-reload/enable/start`, `deb-systemd-helper enable`, and `deb-systemd-invoke
start`; `dpkg -i` output is recorded to `out/reports/phase1-systemd-postinst-chroot.log`
(chroot, no systemd PID 1), and the postinst is re-executed in the guest under runit by selftest
with `STAINLESS_SYSTEMD_PROBE` markers. Result on 85f0847: **PASS** (`systemd_postinst=PASS
rc=0 recorded=1 gap_closed=0`). The test records behavior; the gap is **NOT closed** — every
affected package still needs either a compatible runit definition or remains flagged unsupported.

## D-012 · Network benchmark scope gap (dhcpcd → udhcpc)
Replacing the respawning dhcpcd (6 processes) with single-process BusyBox udhcpc measures only
cold connection and RAM saving. Decision 51 and §5 also require reconnect after sleep, Wi-Fi
switching, and size comparison. Test IDs: **T-P1-12** full network benchmark scope (UNTESTED;
cold connect is covered inside T-P1-04's `network=PASS`), **T-P1-13** reconnect after suspend/sleep
(UNTESTED: no suspend test in QEMU TCG), **T-P1-14** Wi-Fi switching (BLOCKED: QEMU runner has no
Wi-Fi hardware/firmware), **T-P1-15** candidate comparison (UNTESTED: dhcpcd vs udhcpc vs
NetworkManager/iwd on cold connect, reconnect, Wi-Fi switch, RAM and size). The RSS saving must
not be read as a complete benchmark.

## D-013 · Root partition slack budget (binding constraint)
- Measured baseline: root partition 386 MiB = 404,750,336 B; root image on 957afb1 = 403,734,528 B
  → only **1,015,808 B** slack. Phase 2 adds generation manifests, a snapshot journal and a
  transaction service; Phase 3 adds installer and recovery.
- Decision: widen the Phase 1 GPT root partition to **412 MiB** (432,013,312 B, 843,776 sectors at
  sector 200,704). Data partition moves to sector 1,044,480; raw GPT virtual image is
  1,072,693,248 B (1023 MiB), still under 1 GiB. On the earlier 957afb1 root image size
  (403,734,528 B) this partition leaves **28,278,784 B = 26.97 MiB** headroom; the exact
  `image_bytes`/`headroom_bytes` on the 85f0847 build are recorded in
  `out/reports/tests/phase1-budget.json` and `out/reports/artifacts-phase1.json`.
- Reserved growth budget: **Phase 2 ≤ 8 MiB; Phase 3 ≤ 16 MiB; total ≤ 24 MiB**
  (`MIN_ROOT_HEADROOM = 24 * 1024 * 1024` in `build/phase1_disk.rb`). The builder dies if the root
  image does not fit or headroom falls below the reserved budget; test ID **T-P1-09**
  (`tests/images/phase1_budget.rb`, evidence `out/reports/tests/phase1-budget.json`,
  fields recorded in `out/reports/artifacts-phase1.json` root partition entry) asserts
  image < partition, headroom ≥ budget, partition = 412 MiB and virtual disk ≤ 1 GiB.
- Growth mechanism before the budget is exceeded: edit `ROOT_PART_MIB` in `build/phase1_disk.rb`
  (maximum 413 MiB while keeping the raw virtual disk ≤ 1 GiB), update this record, rebuild and
  re-verify BIOS/UEFI (T-P1-04/05); growing further requires an explicit decision to raise the
  1 GiB raw-disk envelope or shrink the 512 MiB data partition.
- Status: **PASS on 85f0847** — T-P1-09 budget test PASS and BIOS/UEFI disk boots PASS on the
  412 MiB layout (T-P1-04/05).

## D-014 · GLX/DRI disabled in Xorg — RAM over compatibility trade-off
Disabling Xorg GLX/DRI modules and reducing VideoRam from 32→8→4 MiB cut Xorg RSS 63,868 →
14,884 kB (−48,984 kB, −76.7 %) and readiness used memory 186,240 → 140,212 kB (−24.7 %) on
26c52a7; the 85f0847 run measured Xorg 16,100 kB and used memory 142,736 kB (boot-to-boot
variation; still under 150 MB). Priority-order resolution: RAM (#1) over software compatibility
(#3); gaming (#5) is lower still. Observed effects: Firefox ESR still launches and maps its
window under the disabled configuration (T-P1-04 `firefox` test PASS; 49 s TCG on 85f0847).
Firefox WebGL/video playback under disabled GLX is **UNTESTED (T-P1-17)**; the optional gaming
Box (Wine/Proton requiring GL/DRI) is **UNTESTED (T-P1-18)**. GLX client check **T-P1-16**:
`glxprobe` (dlopen libGL.so.1, query glXQueryExtension) **PASS on 85f0847**
(`glxprobe display=ok libgl=loaded glx=absent rc=0`). Revert path: remove the
`Section "Module"` Disable lines and raise VideoRam in `boot/phase1/xorg.conf`.

## D-015 · PipeWire/WirePlumber idle cost is an optimisation candidate
Measured idle RSS on 85f0847: pipewire 6,828 kB + wireplumber 13,092 kB = **19,920 kB
(~19.5 MiB)** (26c52a7: 6,776 + 12,948 = 19,724 kB, ~19.3 MiB) with no audio client, which
conflicts with "start optional helpers only when needed". Not changed this session (would need
an on-demand supervisor and audio-session regression tests). Proposed test ID **T-P1-19**
(UNTESTED): start PipeWire/WirePlumber on first audio client, stop after idle timeout, verify
audio readiness still passes and measure idle RAM under the 60 s settle protocol. Priority
tension: RAM (#1) vs audio compatibility (#3) — keep the stack decision 50 unchanged until
measured.

## D-016 · Phase 2 transaction store, boot health and recovery policy
- Snapshots, manifests, the journal and boot-health state live in a new persistent Btrfs
  subvolume `@snapshots` mounted at `/stainless/snapshots`, so transaction state is never part
  of the data being restored. @config and @appdata remain the only snapshot-target subvolumes;
  @home is deliberately outside the pair so user documents (sentinel) survive a restore.
- `stainless-txn begin <label>` creates read-only Btrfs snapshots of @config and @appdata before
  the change (`transactions/<txn-id>/{config,appdata}`); `commit` writes a generation manifest
  (base generation + deterministic transaction generation) and journal entry, and records the
  transaction as `current_txn`. `restore <txn-id>` returns both subvolumes to the snapshot and
  keeps the snapshot; `abort` discards a pending pair.
- Boot health is tracked in `@snapshots/state/boot-health`. Each boot marks `status=booting`;
  a prior `booting` status counts as a failed boot. The guest selftest marks the boot healthy
  only after all in-guest tests pass. Two consecutive failed boots trigger recovery on the next
  boot: safe mode by default, or automatic rollback when the recipe sets
  `automatic_rollback true` (off by default; independent switch). Safe mode persists until
  `stainless-txn safe-mode clear` or a manual restore; automatic rollback restores the
  `current_txn` snapshot pair and is recorded as `auto_rolled_back=1`.
- Rootfs additions are one small shell CLI and no packages; the root image remains inside the
  reserved Phase 2+3 headroom budget (D-013) and the budget assertion script still enforces it.
- Test coverage: guest selftest on every boot exercises snapshot pair/manifest/restore/sentinel
  (T-P2-01..03); `tests/images/phase2_recovery.rb` drives QEMU failed-boot simulation via the Limine cmdline
  `stainless.simulate.fail=1` and verifies safe mode on BIOS (T-P2-04) and opt-in automatic
  rollback on UEFI (T-P2-05), reporting to `out/reports/tests/phase2-recovery.json` (T-P2-06).
- Verified on version 2.0 (commit `f64ca6a`, CI job `phase1-desktop` 159913645799, 37m 17s;
  unit, Phase 0, storage and desktop jobs all PASS): 16/16 in-guest tests on the normal boots and
  7/7 checks in `phase2-recovery.json`.

## D-017 · Boxes store layout, shared dependency references and updates
- Boxes live under the persistent store `/stainless/appdata/store` (overridable with
  `STAINLESS_STORE_ROOT` for guest tests): each app gets `boxes/<name>/root` (its own separate
  root) and a key=value `manifest` (adapter, package version, dependency list). Shared
  dependencies live once in `shared/<dep>/root` with `version` and an integer `refs` count.
  Installing a box increments `refs` for each dependency in its resolved closure; removing or
  putting away a box decrements them and a shared dependency directory is deleted only when
  `refs` reaches 0, so another box that still needs it keeps it.
- `stainless-store` is the unified store CLI: `install`, `list`, `status`, `deps`, `pack`,
  `verify`, `put-away`, `restore`, `remove`, `update` and `updates`. Offline bundles are
  tar.gz archives containing the box manifest, its payload and copies of its shared
  dependency payloads, with an internal `checksums.sha256` and an external `.sha256` sidecar;
  `verify` checks the sidecar, archive structure and every payload file, and `restore` rebuilds
  the box and shared dependency references offline.
- Adapters are sourced from `core/adapters/` (installed to `/usr/local/lib/stainless/adapters`):
  APT/dpkg is primary and resolves `Depends:` against existing shared deps or additional local
  `.deb` artifacts via `dpkg-deb`; AppImage extracts with `--appimage-extract` when supported
  (opaque fallback otherwise); Flatpak stores single-file `.flatpak` bundles as self-contained
  offline boxes.
- Updates are manual by default: the store settings file records `updates=manual` (switchable
  to `automatic` with `stainless-store updates mode automatic`). The switch is stored only in
  the store settings and is independent of the recipe's `automatic_rollback` flag; manual
  `update BOX ARTIFACT` replaces a box while preserving shared dependency reference counts, and
  `updates auto` applies `incoming/*.box` only when the switch is automatic.
- Guest coverage: selftest builds local .deb fixtures (no network), installs app-a with
  libshared, app-b reusing libshared (refs 2), puts app-a away (refs 1), verifies the bundle and
  rejects a tampered copy, removes app-b (refs 0 -> shared dep cleaned), restores app-a offline
  (refs 1), exercises AppImage/Flatpak adapters and checks the manual default plus independent
  auto-update switch (T-B-01..08). Rootfs additions are small shell files with no new packages;
  the root-image headroom assertion (T-P1-09) remains required in CI.
- Verified on version 3.0 (commit `52b073a`, CI job `phase1-desktop` 159968571917, 37m 54s; unit,
  Phase 0, storage and desktop jobs all PASS): 24/24 in-guest tests on the normal boots including
  `boxes_apt_install`, `boxes_separate`, `boxes_put_away`, `boxes_verify`,
  `boxes_shared_dep_refcount`, `boxes_restore`, `boxes_adapters` and
  `boxes_updates_default_switch`.



## D-018 · Graphical parity: everything must also be doable from an app
- Every user-facing capability must be operable from a graphical app inside the Stainless
  desktop session as well as from the command line. The CLI remains for scripting, headless use
  and recovery; it is not the only interface.
- Required desktop apps (planned, not implemented yet):
  - **Boxes app** — list installed boxes, show status/dependencies, install local artifacts,
    pack, verify, put away, restore, remove, update, switch the manual/automatic update mode.
  - **Snapshots and Recovery app** — list transactions, begin/commit/abort, restore a snapshot,
    show boot health and safe mode, clear safe mode, view the rollback setting.
  - **Settings app** — edit, apply/export/reimport the recipe, desktop layout/tiling/effects,
    update mode and rollback switch.
  - **Application launcher/menu integration** — start, put away and restore boxed applications
    from the desktop without typing paths.
- GUI apps must call the same `stainless-store` / `stainless-txn` / recipe engine rather than
  duplicating logic, stay small and original (C and X11/Xft like the existing tools), and add no
  packages unless recorded as a decision.
- A feature is not complete while it is CLI-only. Acceptance criteria for Boxes, transactions,
  recovery and settings include a desktop-app path; GUI test IDs are assigned when the apps land.
- Status: in development. The Boxes app (`apps/boxes/boxes.c`, `stainless-boxes`, `Mod+X`) and
  the Snapshots and Recovery app (`apps/snapshots/snapshots.c`, `stainless-snapshots`, `Mod+R`)
  are implemented and included in images built from development HEAD with guest smoke tests;
  they remain UNTESTED until the next green CI run. The Settings app and launcher/menu
  integration are still planned.
