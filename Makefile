# Stainless Linux · top-level orchestration (Make)
# Every target either does real work or fails loudly; nothing is a silent no-op.
SHELL := /bin/bash
RUBY ?= ruby
OUT ?= out
SMOKE_TIMEOUT ?= 240
ISO := $(OUT)/images/stainless-phase0.iso

.PHONY: help doctor fetch rootfs kernel image iso usb test smoke-bios smoke-uefi \
        negative-test recovery-test bench verify release clean \
        phase1-rootfs phase1-bench

help:
	@echo "Stainless Linux build targets"
	@echo "  make doctor         Record host capabilities to out/reports/doctor.json"
	@echo "  make fetch          Download, verify and build pinned Limine v12.12.0"
	@echo "  make rootfs         Build the Phase 0 Debian trixie root (pinned snapshot)"
	@echo "  make image          Assemble Phase 0 initramfs + hybrid ISO (BIOS+UEFI)"
	@echo "  make iso            Alias for image"
	@echo "  make test           Run unit tests (Ruby)"
	@echo "  make smoke-bios     Boot the ISO under QEMU/SeaBIOS, require serial markers"
	@echo "  make smoke-uefi     Boot the ISO under QEMU/OVMF (fresh NVRAM), require markers"
	@echo "  make negative-test  Prove the smoke harness fails on a missing marker / bad image"
	@echo "  make verify         test + image + smoke-bios + smoke-uefi + negative-test"
	@echo ""
	@echo "Phase 1 (storage foundation)"
	@echo "  make phase1-rootfs  Debian trixie rootfs with the Phase 1 desktop package set"
	@echo "  make phase1-bench   SquashFS vs EROFS codec/level/block-size comparison"
	@echo ""
	@echo "Not implemented yet (fail explicitly): kernel usb recovery-test bench release"

doctor:
	@$(RUBY) build/doctor.rb

fetch:
	@$(RUBY) build/fetch_limine.rb

rootfs:
	@$(RUBY) build/phase0.rb rootfs

kernel:
	@echo "FAIL: 'kernel' (configured LTS kernel build) is not implemented yet."; \
	 echo "      Phase 0 uses the Debian linux-image-amd64 package from the pinned snapshot."; exit 2

image:
	@$(RUBY) build/phase0.rb image

iso: image

usb:
	@echo "FAIL: 'usb' (raw USB image) is not implemented yet (Phase 4 / release)."; exit 2

test:
	@$(RUBY) tests/unit/run_all.rb

smoke-bios: image
	@$(RUBY) tests/images/qemu_smoke.rb --firmware bios --iso "$(ISO)" --out "$(OUT)" \
	  --timeout "$(SMOKE_TIMEOUT)" --report "$(OUT)/reports/tests/smoke-bios.json" \
	  --log "$(OUT)/logs/smoke-bios.serial.log"

smoke-uefi: image
	@$(RUBY) tests/images/qemu_smoke.rb --firmware uefi --iso "$(ISO)" --out "$(OUT)" \
	  --timeout "$(SMOKE_TIMEOUT)" --report "$(OUT)/reports/tests/smoke-uefi.json" \
	  --log "$(OUT)/logs/smoke-uefi.serial.log"

negative-test: image
	@$(RUBY) tests/images/negative_test.rb --out "$(OUT)" --iso "$(ISO)"

recovery-test:
	@echo "FAIL: 'recovery-test' is not implemented yet (Phase 2: snapshots/safe mode)."; exit 2

bench:
	@echo "FAIL: 'bench' is not implemented yet (no booted baseline to measure)."; exit 2

verify: test image smoke-bios smoke-uefi negative-test

phase1-rootfs:
	@$(RUBY) build/phase1.rb rootfs

phase1-bench: phase1-rootfs
	@$(RUBY) build/phase1.rb bench

release:
	@echo "FAIL: 'release' is not implemented; no signed artifacts or release decision exist."; exit 2

clean:
	@rm -rf "$(OUT)/build" "$(OUT)/reports" "$(OUT)/logs" "$(OUT)/images"
	@echo "Removed out/build, out/reports, out/logs, out/images (cache kept)."
