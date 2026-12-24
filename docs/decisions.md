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
