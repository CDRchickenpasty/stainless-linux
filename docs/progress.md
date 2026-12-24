# Stainless Linux · progress

## Phase 0 verified — CI run 51534186576

- **Last verified revision:** `cab095f` on `main` (CDRchickenpasty/stainless-linux), 2026-12-24.
- **Result:** PASS. CI workflow `ci` run 51534186576: job `unit` PASS (13/13 tests, 13 s);
  job `phase0-boot` PASS (8 m 18 s) covering doctor → fetch → rootfs → image → smoke-bios →
  smoke-uefi → negative-test.
- **Evidence bundle:** GitHub artifact `phase0-evidence-cab095fef05535aea93f2768963b2e8ec61ba87f-1`
  (artifact ID 17747042129, 171,785,807 bytes, zip sha256
  `7a55fd2905468fc61c2447db599f51f816589039378508975a82ecadacf5a110`); it holds `out/reports/*.json`,
  `out/logs/*` and `out/images/stainless-phase0.iso`.
- **Environment:** GitHub-hosted `ubuntu-24.04` runner (`Linux 7.0.0-1020-azure x86_64`, Ubuntu 24.04.5),
  Ruby 3.2.3, QEMU emulator 8.2.2, TCG (`-accel tcg -cpu max`; runner `/dev/kvm` present but not
  read/write), OVMF `OVMF_CODE_4M.fd`/`OVMF_VARS_4M.fd`. Physical hardware untested.

### Verified guest evidence (same on BIOS and UEFI)

```
STAINLESS_INIT_OK phase=early-userspace generation=g0f9c701a8152
STAINLESS_CMDLINE console=ttyS0,115200 loglevel=7 panic=5 rdinit=/init stainless.generation=g0f9c701a8152
STAINLESS_READY schema=1 generation=g0f9c701a8152 arch=x86_64 kernel=6.12.117+deb13-amd64 pid=186
STAINLESS_SV run: /etc/service/readiness: (pid 186) 0s
```

- BIOS smoke (`-machine pc`, SeaBIOS, `-cdrom`): **PASS**, all 3 markers in **20.543 s** (TCG),
  report `out/reports/tests/smoke-bios.json`.
- UEFI smoke (`-machine q35`, OVMF pflash, fresh `VARS` copy, `-cdrom`): **PASS**, all 3 markers
  in **33.892 s** (TCG), report `out/reports/tests/smoke-uefi.json`.
- Negative tests: **PASS** — harness returned FAIL for a booted guest missing one required marker
  (core markers matched) and for a 64 KiB truncated ISO; report `out/reports/tests/negative-test.json`.
- Serial log of the UEFI run: 33,499 bytes, sha256 `ced5e324fab8af36dc4d690f8a2edf524c62a142216c96e2a2157c6aa74025af`;
  kernel reaches `/init` at ~9.9 s guest time under TCG. These are emulator numbers, not SSD/USB.

### Verified inputs and artifacts

| Item | Value |
|---|---|
| Debian snapshot | `https://snapshot.debian.org/archive/debian/20261214T204653Z` (trixie, amd64) |
| debootstrap authentication | Release.gpg verified with `debian-archive-keyring_2025.1_all.deb`, sha256 `9ea7778e443144ca490668737a8ab22dd3e748bb99e805e22ec055abeb3c7fac` (pinned in `build/lock.yml`) |
| Packages | busybox-static `1:1.37.0-6+b9`, runit `2.2.0-3`, linux-image-amd64 `6.12.117-1` (glibc `2.41-12+deb13u5`) |
| Kernel | `6.12.117+deb13-amd64` (Debian LTS package) |
| Limine | v12.12.0, `limine-12.12.0.tar.xz` sha256 `5c33bcdccdf7bba02cd0be2d9621bb7db09187a0d9ed988d3babed6715ccb49d`, GPG verified (key `05D29860D0A0668AAEFB9D691F3C021BECA23821`); artifacts sha256 prefixes: limine-bios.sys `34447a86519a2bc1`, limine-bios-cd.bin `388fa6cf6ce96ee7`, limine-uefi-cd.bin `6c0d253509210c9f`, BOOTX64.EFI `2352629fda3e7286`, host tool `44849f62d7380365` |
| Generation | `g0f9c701a8152` (content-derived from snapshot + kernel release + package versions) |
| Phase 0 ISO | `out/images/stainless-phase0.iso`, **175,538,176 bytes**, sha256 `f5b137e3b6e374dddbe46a1e7ded2219aee11f459fcd25d3d942072874e34de3` |
| Initramfs / kernel sizes | recorded in `out/reports/artifacts-phase0.json` inside the artifact bundle |

### Performance versus baseline

No prior baseline exists. First recorded measurements (Phase 0, TCG emulator, from QEMU spawn to
all guest markers): BIOS **20.543 s**, UEFI **33.892 s**. Phase 0 is a boot-path increment
(initramfs root with Debian minbase; kernel modules excluded from the initramfs because
`CONFIG_SERIAL_8250=y` is built in) — the 150 MB idle, <1 GB full OS, 512 MB and <5 s targets
remain unmeasured.

## Known failures / gaps

- `phase0-boot` needed several CI attempts before passing; each failure was a scaffold bug
  (parser indentation rule, root-owned keyring copy, sudo tar copy, runit `/etc/service` entry)
  fixed in commits 392de11…cab095f. No open failure.
- Phase 1 not started: initramfs-only root (no SquashFS/EROFS disk root, no Btrfs data, no X11,
  dwm, Fish, PipeWire, Firefox ESR, Narwhal, Pelican).
- `make kernel|usb|recovery-test|bench|release` fail explicitly (not implemented).
- No C++ component, no installer, no transactions/Boxes, no physical hardware evidence.

## Reproduction commands

CI: push to `main` (or run the `ci` workflow); evidence lands in the workflow artifact.
Local (host with the CI tool packages listed in `.github/workflows/ci.yml`):

```sh
make doctor          # out/reports/doctor.json
make test            # 13 recipe-parser unit tests
make fetch           # pinned Limine v12.12.0 -> out/stage/limine
make rootfs          # debootstrap trixie from pinned snapshot (sudo)
make image           # initramfs + hybrid ISO -> out/images/stainless-phase0.iso
make smoke-bios      # QEMU SeaBIOS, requires guest markers -> out/reports/tests/smoke-bios.json
make smoke-uefi      # QEMU OVMF, fresh VARS -> out/reports/tests/smoke-uefi.json
make negative-test   # harness must reject missing marker + truncated ISO
make verify          # test + image + both smokes + negative-test
```

## Next executable step (Phase 1)

Start with the disk-root layout: build a read-only SquashFS root and compare against EROFS on
identical content (compressed size, boot time), place it on a sparse QEMU test disk with Btrfs
data subvolumes enumerated in a generation manifest, and boot it with Limine via a virtio disk.
Then bring up X11, the dwm fork, Fish, seat/D-Bus, network, PipeWire and Firefox ESR, and record
the first size / idle-memory / boot-time baseline.
