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
- Services: `xorg` (Xorg :0, dummy driver, 1024x768, 8 MiB VRAM), `net` (BusyBox udhcpc on eth0),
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
