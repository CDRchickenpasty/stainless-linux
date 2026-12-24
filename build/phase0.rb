#!/usr/bin/env ruby
# frozen_string_literal: true

# Phase 0: assemble the smallest real bootable Stainless Linux image.
#
#   rootfs : debootstrap Debian trixie from the pinned snapshot (authenticated
#            via Release.gpg with the snapshot's debian-archive-keyring),
#            install busybox-static, runit and linux-image-amd64 inside a
#            chroot with /proc, /sys, /dev bind-mounted.
#   image  : pack the root as an initramfs (cpio+gzip), add /init and runit
#            service definitions, and build a hybrid Limine ISO.
#
# Outputs under out/: build/phase0/{root,initramfs,iso,manifest.json},
# images/stainless-phase0.iso, reports/artifacts-phase0.json and logs.

require "digest"
require "fileutils"
require "json"
require "shellwords"
require_relative "lib/stainless"
include Stainless
NAME = "phase0"
BASE = File.join(OUT, "build", "phase0")
ROOTFS = File.join(BASE, "root")
INITRAMFS = File.join(BASE, "initramfs")
ISOROOT = File.join(BASE, "iso")
MANIFEST = File.join(BASE, "manifest.json")
ISO = File.join(OUT, "images", "stainless-phase0.iso")
CPIO_GZ = File.join(BASE, "initramfs.cpio.gz")

def download!(url, dest)
  return if File.file?(dest)
  tmp = "#{dest}.part"
  FileUtils.rm_f(tmp)
  ok = system("curl", "-fsSL", "--retry", "3", "--retry-delay", "2", "-o", tmp, url)
  die "download failed: #{url}" unless ok
  File.rename(tmp, dest)
end

def fetch_keyring
  spec = lock.fetch("debian").fetch("keyring")
  deb = File.join(OUT, "cache", File.basename(spec.fetch("url")))
  FileUtils.mkdir_p(File.dirname(deb))
  download!(spec.fetch("url"), deb)
  sum = sha256(deb)
  pinned = spec["sha256"]
  if pinned && pinned != sum
    die "debian-archive-keyring sha256 mismatch: fetched #{sum}, lock has #{pinned}"
  end
  if pinned.nil?
    log(NAME, "keyring #{File.basename(deb)} sha256=#{sum} (UNPINNED first fetch; pin in build/lock.yml)")
  end
  ext = File.join(OUT, "cache", "keyring-extract")
  FileUtils.rm_rf(ext)
  run!(NAME, ["dpkg-deb", "-x", deb, ext])
  gpg = File.join(ext, "usr", "share", "keyrings", "debian-archive-keyring.gpg")
  die "debian-archive-keyring.gpg missing in #{deb}" unless File.file?(gpg)
  gpg
end

def build_rootfs
  if File.file?(MANIFEST) && !ENV["FORCE"]
    log(NAME, "rootfs already built (#{MANIFEST}); skipping (FORCE=1 to rebuild)")
    return
  end
  %w[debootstrap curl dpkg-deb chroot].each { |t| die "missing host tool: #{t}" unless which(t) }
  FileUtils.mkdir_p(BASE)
  keyring = fetch_keyring
  FileUtils.rm_rf(ROOTFS)
  d = lock.fetch("debian")
  run!(NAME, root_cmd("debootstrap", "--keyring=#{keyring}", "--arch=amd64", "--variant=minbase",
                      d.fetch("suite"), ROOTFS, d.fetch("snapshot")))

  # Make the snapshot keyring explicit inside the chroot for apt-get update.
  # debootstrap runs as root, so the chroot tree is root-owned: install via sudo.
  trusted_file = File.join(ROOTFS, "etc", "apt", "trusted.gpg.d", "stainless-archive-keyring.gpg")
  run!(NAME, root_cmd("install", "-D", "-m", "0644", keyring, trusted_file))

  mounts = []
  begin
    %w[proc sys dev].each do |m|
      dir = File.join(ROOTFS, m)
      FileUtils.mkdir_p(dir)
      run!(NAME, root_cmd("mount", "--bind", "/#{m}", dir))
      mounts << dir
    end
    script = <<~'SH'
      set -eux
      export DEBIAN_FRONTEND=noninteractive
      apt-get update -q
      apt-get install -y --no-install-recommends busybox-static runit linux-image-amd64
      apt-get clean
      rm -rf /var/lib/apt/lists/*
    SH
    run!(NAME, root_cmd("chroot", ROOTFS, "/bin/sh", "-c", script), env: { "LC_ALL" => "C" })
  ensure
    mounts.reverse_each do |dir|
      system(*root_cmd("umount", dir), out: File::NULL, err: File::NULL)
    end
  end

  kernel = Dir.glob(File.join(ROOTFS, "boot", "vmlinuz-*")).first
  die "no /boot/vmlinuz-* after installing linux-image-amd64" unless kernel
  release = File.basename(kernel).sub(/\Avmlinuz-/, "")

  pkgs = %w[busybox-static runit linux-image-amd64]
  q = "dpkg-query -W -f='${Package} ${Version}\\n' #{pkgs.join(' ')}"
  out, st = capture(*root_cmd("chroot", ROOTFS, "/bin/sh", "-c", q))
  die "dpkg-query failed: #{out}" unless st.zero?
  versions = {}
  out.lines.each do |l|
    pkg, ver = l.strip.split(" ", 2)
    versions[pkg] = ver if pkg && ver
  end

  list, = capture(*root_cmd("chroot", ROOTFS, "/bin/sh", "-c", "dpkg-query -W -f='${Package} ${Version}\\n'"))
  FileUtils.mkdir_p(File.join(OUT, "reports"))
  File.write(File.join(OUT, "reports", "phase0-packages.txt"), list)

  gen_seed = "#{d.fetch('snapshot')}|#{release}|#{versions['busybox-static']}|#{versions['runit']}|#{versions['linux-image-amd64']}"
  generation = "g#{Digest::SHA256.hexdigest(gen_seed)[0, 12]}"

  manifest = {
    "schema" => 1,
    "generation" => generation,
    "phase" => 0,
    "debian_suite" => d.fetch("suite"),
    "debian_snapshot" => d.fetch("snapshot"),
    "architecture" => "amd64",
    "kernel_release" => release,
    "kernel_package" => versions["linux-image-amd64"],
    "packages" => versions,
    "generation_seed" => gen_seed,
    "subvolumes" => [],
    "root_storage" => "initramfs (cpio+gzip); read-only SquashFS/EROFS root arrives in Phase 1",
    "built_at_utc" => Time.now.utc.strftime("%Y-%m-%dT%H:%M:%SZ")
  }
  File.write(MANIFEST, JSON.pretty_generate(manifest) + "\n")
  log(NAME, "rootfs built: generation=#{generation} kernel=#{release} packages=#{versions.inspect}")
end

def build_image
  die "manifest missing; run `make rootfs` first" unless File.file?(MANIFEST)
  inputs = [MANIFEST, File.join(ROOT, "boot", "init"), File.join(ROOT, "boot", "limine.conf"),
            File.join(ROOT, "boot", "service", "readiness", "run"), __FILE__]
  if File.file?(ISO) && !ENV["FORCE"] && inputs.all? { |f| File.mtime(f) <= File.mtime(ISO) }
    log(NAME, "image is up to date (#{ISO}); skipping (FORCE=1 to rebuild)")
    return
  end
  m = JSON.parse(File.read(MANIFEST))
  gen = m.fetch("generation")
  release = m.fetch("kernel_release")
  kernel_src = Dir.glob(File.join(ROOTFS, "boot", "vmlinuz-*")).first
  die "kernel image missing under #{ROOTFS}/boot" unless kernel_src

  FileUtils.rm_rf(INITRAMFS)
  FileUtils.mkdir_p(INITRAMFS)
  # The chroot tree is root-owned (debootstrap ran as root), so both sides of
  # the copy run via sudo; the extracted tree is then handed back to the build
  # user so the remaining assembly steps can edit it.
  sudo = Process.uid.zero? ? "" : "sudo "
  sh!(NAME, <<~SH)
    #{sudo}tar -C #{ROOTFS.shellescape} \
      --exclude=./boot --exclude=./lib/modules \
      --exclude=./var/cache/apt --exclude=./var/lib/apt/lists --exclude=./var/cache/debconf \
      --exclude=./usr/share/doc --exclude=./usr/share/man --exclude=./usr/share/info \
      --exclude=./var/log --exclude='./tmp/*' --exclude='./run/*' \
      --exclude='./proc/*' --exclude='./sys/*' --exclude='./dev/*' \
      -cf - . | #{sudo}tar -C #{INITRAMFS.shellescape} -xf -
    #{sudo}chown -R "$(id -u):$(id -g)" #{INITRAMFS.shellescape}
  SH
  %w[proc sys dev dev/pts run tmp].each { |d| FileUtils.mkdir_p(File.join(INITRAMFS, d)) }
  File.chmod(0o1777, File.join(INITRAMFS, "tmp"))

  # Debian's runit package ships /etc/service as a symlink (or directory);
  # Phase 0 defines its own real service directory in the initramfs.
  svc_root = File.join(INITRAMFS, "etc", "service")
  FileUtils.rm_rf(svc_root)

  before = Dir.glob(File.join(INITRAMFS, "**", "*"), File::FNM_DOTMATCH).size

  install = lambda do |src, dest, mode|
    target = File.join(INITRAMFS, dest)
    FileUtils.mkdir_p(File.dirname(target))
    FileUtils.cp(File.join(ROOT, src), target)
    File.chmod(mode, target)
  end
  install.call("boot/init", "init", 0o755)
  install.call("boot/service/readiness/run", "etc/service/readiness/run", 0o755)

  FileUtils.mkdir_p(File.join(INITRAMFS, "etc", "stainless"))
  File.write(File.join(INITRAMFS, "etc", "stainless", "generation"), "#{gen}\n")

  # Serial driver: Debian's amd64 kernel builds 8250 in (y). If that ever
  # changes, embed the modules and let /init modprobe them before runit.
  cfg = File.join(ROOTFS, "boot", "config-#{release}")
  serial_builtin = File.file?(cfg) && File.read(cfg).match?(/^CONFIG_SERIAL_8250=y$/)
  if serial_builtin
    log(NAME, "kernel config: CONFIG_SERIAL_8250=y (no modules needed for serial console)")
  else
    log(NAME, "kernel config: CONFIG_SERIAL_8250 not built-in; embedding modules")
    File.write(File.join(INITRAMFS, "etc", "stainless", "needs-modprobe"), "1\n")
    run!(NAME, root_cmd("chroot", ROOTFS, "depmod", "-a", release), allow_fail: true)
    modsrc = File.join(ROOTFS, "lib", "modules", release)
    die "modules dir missing: #{modsrc}" unless File.directory?(modsrc)
    FileUtils.mkdir_p(File.join(INITRAMFS, "lib", "modules"))
    FileUtils.cp_r(modsrc, File.join(INITRAMFS, "lib", "modules", release))
  end

  after = Dir.glob(File.join(INITRAMFS, "**", "*"), File::FNM_DOTMATCH).size
  log(NAME, "initramfs tree assembled (#{after} entries, #{before} from root)")

  FileUtils.rm_f(CPIO_GZ)
  sh!(NAME, "cd #{INITRAMFS.shellescape} && find . -print0 | LC_ALL=C sort -z | " \
            "cpio --null -o -H newc --owner=0:0 --reproducible 2>>#{logfile(NAME).shellescape} | " \
            "gzip -9n > #{CPIO_GZ.shellescape}")
  log(NAME, "initramfs.cpio.gz = #{bytes(CPIO_GZ)} bytes sha256=#{sha256(CPIO_GZ)}")

  FileUtils.rm_rf(ISOROOT)
  %w[boot/limine boot/kernel EFI/BOOT].each { |d| FileUtils.mkdir_p(File.join(ISOROOT, d)) }
  FileUtils.cp(kernel_src, File.join(ISOROOT, "boot/kernel/vmlinuz"))
  FileUtils.cp(CPIO_GZ, File.join(ISOROOT, "boot/kernel/initramfs.cpio.gz"))
  FileUtils.cp(limine_file("limine-bios.sys"), File.join(ISOROOT, "boot/limine/limine-bios.sys"))
  FileUtils.cp(limine_file("limine-bios-cd.bin"), File.join(ISOROOT, "boot/limine-bios-cd.bin"))
  FileUtils.cp(limine_file("limine-uefi-cd.bin"), File.join(ISOROOT, "boot/limine-uefi-cd.bin"))
  FileUtils.cp(limine_file("BOOTX64.EFI"), File.join(ISOROOT, "EFI/BOOT/BOOTX64.EFI"))

  conf = File.read(File.join(ROOT, "boot", "limine.conf")).gsub("%GENERATION%", gen)
  File.write(File.join(ISOROOT, "boot/limine/limine.conf"), conf)

  FileUtils.mkdir_p(File.join(OUT, "images"))
  tmp_iso = File.join(BASE, "stainless-phase0.iso")
  FileUtils.rm_f(tmp_iso)
  run!(NAME, ["xorriso", "-as", "mkisofs", "-R", "-r", "-J",
              "-b", "boot/limine-bios-cd.bin", "-no-emul-boot", "-boot-load-size", "4",
              "-boot-info-table", "-hfsplus", "-apm-block-size", "2048",
              "--efi-boot", "boot/limine-uefi-cd.bin", "-efi-boot-part", "--efi-boot-image",
              "--protective-msdos-label", ISOROOT, "-o", tmp_iso])
  run!(NAME, [limine_bin, "bios-install", tmp_iso])
  FileUtils.rm_f(ISO)
  FileUtils.mv(tmp_iso, ISO)

  artifacts = {
    "iso" => { "path" => ISO, "bytes" => bytes(ISO), "sha256" => sha256(ISO) },
    "initramfs" => { "path" => CPIO_GZ, "bytes" => bytes(CPIO_GZ), "sha256" => sha256(CPIO_GZ) },
    "kernel" => { "path" => kernel_src, "bytes" => bytes(kernel_src), "sha256" => sha256(kernel_src),
                  "release" => release },
    "limine_conf" => { "path" => File.join(ISOROOT, "boot/limine/limine.conf"),
                       "sha256" => sha256(File.join(ISOROOT, "boot/limine/limine.conf")) }
  }
  FileUtils.mkdir_p(File.join(OUT, "reports"))
  File.write(File.join(OUT, "reports", "artifacts-phase0.json"),
             JSON.pretty_generate({ "schema" => 1, "generation" => gen, "artifacts" => artifacts,
                                    "built_at_utc" => Time.now.utc.strftime("%Y-%m-%dT%H:%M:%SZ") }) + "\n")
  log(NAME, "ISO built: #{ISO} bytes=#{artifacts['iso']['bytes']} sha256=#{artifacts['iso']['sha256']}")
end

case ARGV[0]
when "rootfs" then build_rootfs
when "image" then build_image
else
  warn "usage: phase0.rb rootfs|image"
  exit 2
end
