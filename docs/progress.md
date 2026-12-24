# Stainless Linux · progress

## Status (first work session, in progress)

- **Revision:** uncommitted (empty git repository, no commits yet; no remote).
- **Verified builds:** none yet. Nothing in this session has been executed yet: the FreeMilk
  device environment has no shell, so execution happens through GitHub Actions once a repository
  is authorised. Do not read anything below as a passing test.
- **Last known-good artifact:** none.
- **Execution limit / blocker:** a GitHub repository does not exist for this project yet. Creating
  and pushing to GitHub requires owner authorisation; the next step is a private repository
  `CDRchickenpasty/stainless-linux` with the workflow `.github/workflows/ci.yml`.

## What exists in the working tree (UNTESTED)

Phase 0 boot path (implementation complete, 0 executed runs):

- `build/lock.yml` — pinned Debian snapshot `20261214T204653Z` (trixie, amd64) and Limine
  v12.12.0 source tarball (`sha256 5c33bcdc…`, release signing key recorded).
- `build/doctor.rb` — records host/toolchain/QEMU/OVMF/KVM/disk/privileges to
  `out/reports/doctor.json`.
- `build/fetch_limine.rb` — downloads the pinned Limine source, checks sha256, optionally verifies
  the GPG signature, builds with `--enable-all` and installs to `out/stage/limine`.
- `build/phase0.rb rootfs|image` — debootstrap from the snapshot with Release.gpg verified against
  the snapshot's `debian-archive-keyring`; installs `busybox-static`, `runit`,
  `linux-image-amd64` in a chroot with /proc,/sys,/dev bind-mounted; packs an initramfs with
  `boot/init` and `boot/service/readiness/run`; builds a hybrid Limine ISO (BIOS + UEFI).
- `boot/limine.conf`, `boot/init`, `boot/service/readiness/run` — guest-side serial markers:
  `STAINLESS_INIT_OK`, `STAINLESS_READY` (includes guest `uname -r`, `uname -m`),
  `STAINLESS_SV` (`sv status` output from runit).
- `tests/images/qemu_smoke.rb` — QEMU smoke harness (SeaBIOS `-machine pc`; OVMF pflash
  `-machine q35` with a fresh VARS copy per run), marker/timeout logic, JSON report.
- `tests/images/negative_test.rb` — proves the harness fails on a missing required marker and on
  a truncated ISO.
- `core/config/stainless_recipe.rb` + `tests/unit/recipe_test.rb` — strict declarative recipe
  parser (no eval, line-specific errors, deterministic export) and 11 unit tests.
- `Makefile` — `help, doctor, fetch, rootfs, image, iso, test, smoke-bios, smoke-uefi,
  negative-test, verify`; `kernel, usb, recovery-test, bench, release` fail explicitly as not
  implemented.
- `.github/workflows/ci.yml` — `unit` job (`make test`) then `phase0-boot` job running doctor →
  fetch → rootfs → image → smoke-bios → smoke-uefi → negative-test, uploading `out/reports`,
  `out/logs` and the ISO as artifacts.

## Reproduction commands (once a runner with the host tools is available)

```sh
make doctor          # records capabilities -> out/reports/doctor.json
make test            # recipe parser unit tests (no network)
make fetch           # pinned Limine v12.12.0 (sha256 verified) -> out/stage/limine
make rootfs          # debootstrap trixie from pinned snapshot (needs root/sudo)
make image           # initramfs + hybrid ISO -> out/images/stainless-phase0.iso
make smoke-bios      # QEMU SeaBIOS boot, requires guest markers, JSON report
make smoke-uefi      # QEMU OVMF boot (fresh NVRAM), requires guest markers
make negative-test   # harness must reject missing marker + corrupt ISO
make verify          # test + image + both smokes + negative-test
```

Host tool packages used by CI (ubuntu-24.04): `ruby-full debootstrap gpg dpkg-dev ca-certificates
curl qemu-system-x86 ovmf xorriso squashfs-tools cpio gzip tar build-essential clang lld nasm mtools`.

## Known gaps / failures

- No CI run yet; all statuses are UNTESTED.
- `debian-archive-keyring` sha256 is unpinned on first fetch (`null` in `build/lock.yml`); the first
  CI run logs the fetched digest, which must then be pinned in a follow-up commit.
- GPG verification of the Limine tarball depends on keyserver reachability from the runner; if the
  key cannot be fetched the build records that and relies on the pinned sha256 only.
- Phase 0 boots from initramfs (no squashfs/EROFS root, no Btrfs data, no X11, no Boxes).

## Next executable step

1. Owner authorises creating a private GitHub repository and pushing this tree.
2. Watch the `ci` workflow with `github_checks`; fix failures from run logs until
   `smoke-bios`, `smoke-uefi` and `negative-test` PASS.
3. Pin the fetched keyring sha256 in `build/lock.yml`; record decisions and artifact digests in
   `docs/decisions.md` and this file.
4. Then Phase 1: SquashFS/EROFS read-only root on a QEMU disk with Btrfs data subvolumes.
