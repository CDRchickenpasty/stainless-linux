# Component inventory and licence obligations

Status: scaffold only. This file must be audited against each pinned artifact before any release
(decision 66, 68). No release is authorised or possible yet.

| Component | Source | Licence (to verify against pinned artifact) | Obligations / notes |
|---|---|---|---|
| Limine v12.12.0 | Limine-Bootloader/Limine release tarball | see `COPYING` in tarball (verify) | include notice/licence with distributed images |
| Debian trixie packages (`busybox-static`, `runit`, `linux-image-amd64`, base set from debootstrap) | pinned snapshot.debian.org | per-package (GPL-2, BSD variants, etc.) | source availability per licence; record exact versions in `out/reports/phase0-packages.txt` |
| `debian-archive-keyring_2025.1_all.deb` | same snapshot | Debian keyring licence (verify) | used at build time only |
| Stainless original code (this repository) | this monorepo | component-specific (decide per component before first commit) | original code written in this repository |

Before release: record upstream source URLs, exact versions, patches, notices and redistribution
conditions; produce source archive alongside signed artifacts.
