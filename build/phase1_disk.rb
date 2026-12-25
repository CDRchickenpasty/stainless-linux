#!/usr/bin/env ruby
# frozen_string_literal: true

# Phase 1 · bootable disk image with read-only compressed root and Btrfs data.
#
#   disk : overlays desktop components and runit services into the Phase 1
#          rootfs, builds the read-only root image (SquashFS or EROFS), a
#          minimal initramfs (BusyBox + module closure), a FAT ESP with Limine
#          and the kernel, a Btrfs data image with @config/@appdata/@home
#          subvolumes, and a GPT disk image with a BIOS boot partition.
#
# Environment:
#   ROOT_FS=squashfs|erofs   (default squashfs)
#   ROOT_ARGS="..."          (codec args for mksquashfs or mkfs.erofs)

require "digest"
require "fileutils"
require "json"
require "shellwords"
require_relative "lib/stainless"

include Stainless
NAME = "phase1-disk"
BASE = File.join(OUT, "build", "phase1")
ROOTFS = File.join(BASE, "root")
MANIFEST = File.join(BASE, "manifest.json")
WORK = File.join(BASE, "disk-build")
PAYLOAD = File.join(BASE, "root-payload")
ROOT_IMG = File.join(BASE, "root.img")
INITRAMFS_ROOT = File.join(BASE, "initramfs-root")
INITRAMFS_CPIO = File.join(BASE, "initramfs.cpio.gz")
ESP_IMG = File.join(BASE, "esp.img")
DATA_IMG = File.join(BASE, "data.img")
DISK_IMG = File.join(OUT, "images", "stainless-phase1-disk.img")
REPORT = File.join(OUT, "reports", "artifacts-phase1.json")

P1_START = 2048
P1_SIZE = 2048
P2_START = 4096
P2_SIZE = 196_608 # 96 MiB
P3_START = P2_START + P2_SIZE
# Root partition is fixed at 412 MiB (see docs/decisions.md D-013): the Phase 1
# root image is ~403.7 MB, leaving ~27 MiB for Phase 2 (<=8 MiB) and Phase 3
# (<=16 MiB) additions under a 24 MiB reserved headroom budget. 412 MiB is the
# largest size that keeps the raw GPT image under 1 GiB (1023 MiB virtual).
ROOT_PART_MIB = 412
P3_SIZE = ROOT_PART_MIB * 2048
MIN_ROOT_HEADROOM = 24 * 1024 * 1024
P4_SIZE = 1_048_576 # 512 MiB

def sudo_prefix
  Process.uid.zero? ? "" : "sudo "
end

def install_text(rel, content, mode)
  tmp = File.join(OUT, "build", "tmp-#{File.basename(rel)}-#{Process.pid}")
  FileUtils.mkdir_p(File.dirname(tmp))
  File.write(tmp, content)
  dest = File.join(ROOTFS, rel)
  run!(NAME, root_cmd("install", "-D", "-m", format("%04o", mode), tmp, dest))
  FileUtils.rm_f(tmp)
end

def overlay_rootfs(m, gen)
  stage = File.join(OUT, "stage", "desktop", "bin")
  %w[dwm pelican narwhal glxprobe stainless-boxes stainless-snapshots].each do |b|
    die "desktop binary missing: #{File.join(stage, b)} (run ruby build/desktop.rb)" unless File.file?(File.join(stage, b))
  end
  run!(NAME, root_cmd("install", "-d", File.join(ROOTFS, "usr/local/bin")))
  %w[dwm pelican narwhal glxprobe stainless-boxes stainless-snapshots].each do |b|
    run!(NAME, root_cmd("install", "-m", "0755", File.join(stage, b), File.join(ROOTFS, "usr/local/bin", b)))
  end
  scripts = {
    "boot/phase1/session.sh" => ["usr/local/bin/stainless-session", 0o755],
    "boot/phase1/stainless-run" => ["usr/local/bin/stainless-run", 0o755],
    "boot/phase1/selftest.sh" => ["usr/local/bin/stainless-selftest", 0o755],
    "boot/phase1/udhcpc.script" => ["etc/stainless/udhcpc.script", 0o755],
    "boot/phase1/xorg.conf" => ["etc/stainless/xorg.conf", 0o644],
    "core/transactions/stainless-txn" => ["usr/local/bin/stainless-txn", 0o755],
    "core/boxes/stainless-store" => ["usr/local/bin/stainless-store", 0o755],
    "core/adapters/apt-dpkg.sh" => ["usr/local/lib/stainless/adapters/apt-dpkg.sh", 0o644],
    "core/adapters/appimage.sh" => ["usr/local/lib/stainless/adapters/appimage.sh", 0o644],
    "core/adapters/flatpak.sh" => ["usr/local/lib/stainless/adapters/flatpak.sh", 0o644]
  }
  scripts.each do |src, (dest, mode)|
    run!(NAME, root_cmd("install", "-D", "-m", format("%04o", mode), File.join(ROOT, src), File.join(ROOTFS, dest)))
  end

  # runit service tree (replace the package's /etc/service entry with a real dir)
  run!(NAME, root_cmd("rm", "-rf", File.join(ROOTFS, "etc/service")))
  Dir[File.join(ROOT, "boot/phase1/services/*/run")].sort.each do |src|
    svc = File.basename(File.dirname(src))
    run!(NAME, root_cmd("install", "-D", "-m", "0755", src, File.join(ROOTFS, "etc/service", svc, "run")))
  end

  runsvdir = %w[/usr/bin/runsvdir /usr/sbin/runsvdir /bin/runsvdir /sbin/runsvdir]
             .find { |p| File.exist?(File.join(ROOTFS, p)) }
  die "runsvdir not found in rootfs" unless runsvdir
  install_text("/sbin/stainless-init", "#!/bin/sh\nexec #{runsvdir} /run/service\n", 0o755)

  %w[/stainless/config /stainless/appdata /stainless/snapshots /home /tmp /run /var/log /var/tmp /var/lib/dbus].each do |d|
    run!(NAME, root_cmd("install", "-d", "-m", "0755", File.join(ROOTFS, d)))
  end

  install_text("/etc/stainless/generation", "#{gen}\n", 0o644)
  subvols = ["@config", "@appdata", "@home", "@snapshots"]
  manifest = {
    "schema" => 2,
    "generation" => gen,
    "phase" => 1,
    "debian_suite" => m["debian_suite"],
    "debian_snapshot" => m["debian_snapshot"],
    "architecture" => "amd64",
    "kernel_release" => m["kernel_release"],
    "packages" => m["packages"],
    "root" => { "fstype" => ENV.fetch("ROOT_FS", "squashfs"), "codec_args" => ENV.fetch("ROOT_ARGS", "-comp zstd -Xcompression-level 15"),
                "partition_mib" => ROOT_PART_MIB, "headroom_budget_bytes" => MIN_ROOT_HEADROOM },
    "subvolumes" => subvols,
    "mounts" => { "@config" => "/stainless/config", "@appdata" => "/stainless/appdata",
                  "@home" => "/home", "@snapshots" => "/stainless/snapshots" },
    "desktop" => { "wm" => "dwm", "terminal" => "pelican", "explorer" => "narwhal", "shell" => "fish", "audio" => "pipewire+wireplumber" }
  }
  install_text("/etc/stainless/manifest.json", JSON.pretty_generate(manifest) + "\n", 0o644)
  manifest
end

def build_root_image
  FileUtils.rm_rf(PAYLOAD)
  FileUtils.mkdir_p(PAYLOAD)
  sh!(NAME, <<~SH)
    #{sudo_prefix}tar -C #{ROOTFS.shellescape} \
      --exclude=./boot --exclude=./var/cache/apt --exclude=./var/lib/apt/lists \
      --exclude=./var/cache/debconf --exclude=./usr/share/doc --exclude=./usr/share/man \
      --exclude=./usr/share/info --exclude=./var/log --exclude='./tmp/*' --exclude='./run/*' \
      --exclude='./proc/*' --exclude='./sys/*' --exclude='./dev/*' \
      -cf - . | #{sudo_prefix}tar -C #{PAYLOAD.shellescape} -xf -
    #{sudo_prefix}chown -R "$(id -u):$(id -g)" #{PAYLOAD.shellescape}
  SH

  fs = ENV.fetch("ROOT_FS", "squashfs")
  args = ENV.fetch("ROOT_ARGS", "-comp zstd -Xcompression-level 15").split
  FileUtils.rm_f(ROOT_IMG)
  t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  case fs
  when "squashfs"
    run!(NAME, ["mksquashfs", PAYLOAD, ROOT_IMG, "-noappend", "-no-progress", "-all-root", *args])
  when "erofs"
    run!(NAME, ["mkfs.erofs", *args, ROOT_IMG, PAYLOAD])
  else
    die "unsupported ROOT_FS=#{fs}"
  end
  dt = Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0
  die "root image was not created" unless File.file?(ROOT_IMG)
  log(NAME, "root image: #{fs} #{args.join(' ')} -> #{File.size(ROOT_IMG)} bytes in #{dt.round(1)}s")
  { "fstype" => fs, "args" => args.join(" "), "bytes" => File.size(ROOT_IMG), "sha256" => sha256(ROOT_IMG),
    "build_seconds" => dt.round(1) }
end

def build_initramfs(m)
  release = m.fetch("kernel_release")
  moddir = File.join(ROOTFS, "lib", "modules", release)
  die "modules dir missing: #{moddir}" unless File.directory?(moddir)
  run!(NAME, root_cmd("chroot", ROOTFS, "depmod", "-a", release), allow_fail: true)
  depfile = File.join(moddir, "modules.dep")
  die "modules.dep missing after depmod: #{depfile}" unless File.file?(depfile)

  depmap = {}
  File.foreach(depfile) do |line|
    path, deps = line.strip.split(":", 2)
    next unless path && path.start_with?("kernel/")
    depmap[path] = (deps || "").strip.split
  end

  order = []
  seen = {}
  visit = lambda do |p|
    return if seen[p]
    seen[p] = true
    (depmap[p] || []).each { |d| visit.call(d) if depmap.key?(d) }
    order << p
  end
  # Crypto algorithm modules are MODULE_SOFTDEP dependencies: libcrc32c's init
  # calls crypto_alloc_shash("crc32c") and fails unless an algorithm module is
  # registered first. List them first so the DFS load order puts them before
  # libcrc32c (which erofs and btrfs depend on).
  wanted = %w[crc32c_generic crc32c-intel squashfs erofs btrfs virtio_blk virtio_pci]
  wanted.each do |name|
    hit = depmap.keys.find { |k| File.basename(k).match?(/\A#{Regexp.escape(name)}\.ko(\.(xz|zst|gz))?\z/) }
    unless hit
      log(NAME, "module #{name}: not a loadable module (built-in or absent); skipping")
      next
    end
    visit.call(hit)
  end

  FileUtils.rm_rf(INITRAMFS_ROOT)
  %w[bin etc/stainless lib/modules dev proc sys newroot].each { |d| FileUtils.mkdir_p(File.join(INITRAMFS_ROOT, d)) }
  bb_src = File.join(ROOTFS, "bin", "busybox")
  die "busybox missing in rootfs" unless File.file?(bb_src)
  FileUtils.cp(bb_src, File.join(INITRAMFS_ROOT, "bin", "busybox"))
  File.chmod(0o755, File.join(INITRAMFS_ROOT, "bin", "busybox"))
  FileUtils.cp(File.join(ROOT, "boot/phase1/init"), File.join(INITRAMFS_ROOT, "init"))
  File.chmod(0o755, File.join(INITRAMFS_ROOT, "init"))

  load_list = []
  order.each do |rel|
    src = File.join(moddir, rel)
    die "module file missing: #{src}" unless File.file?(src)
    dest_rel = rel.sub(/\.(xz|zst|gz)\z/, "")
    dest = File.join(INITRAMFS_ROOT, "lib", "modules", release, dest_rel)
    FileUtils.mkdir_p(File.dirname(dest))
    if dest_rel == rel
      FileUtils.cp(src, dest)
    else
      tool = { "xz" => "xz", "zst" => "zstd", "gz" => "gzip" }[File.extname(rel).delete(".")]
      ok = system(tool, "-dc", src, out: dest)
      die "decompress failed: #{src}" unless ok
    end
    load_list << "/lib/modules/#{release}/#{dest_rel}"
  end
  File.write(File.join(INITRAMFS_ROOT, "etc/stainless/load-modules"), load_list.join("\n") + "\n")

  FileUtils.rm_f(INITRAMFS_CPIO)
  sh!(NAME, "cd #{INITRAMFS_ROOT.shellescape} && find . -print0 | LC_ALL=C sort -z | " \
            "cpio --null -o -H newc --owner=0:0 --reproducible 2>>#{logfile(NAME).shellescape} | " \
            "gzip -9n > #{INITRAMFS_CPIO.shellescape}")
  log(NAME, "initramfs: #{File.size(INITRAMFS_CPIO)} bytes, #{order.size} modules: #{order.map { |o| File.basename(o) }.join(', ')}")
  { "bytes" => File.size(INITRAMFS_CPIO), "sha256" => sha256(INITRAMFS_CPIO), "modules" => order.map { |o| File.basename(o) } }
end

def build_esp(m, root_info)
  kernel = Dir.glob(File.join(ROOTFS, "boot", "vmlinuz-*")).first
  die "kernel image missing" unless kernel
  stage = File.join(WORK, "esp")
  FileUtils.rm_rf(stage)
  %w[EFI/BOOT boot/limine boot/kernel].each { |d| FileUtils.mkdir_p(File.join(stage, d)) }
  FileUtils.cp(limine_file("BOOTX64.EFI"), File.join(stage, "EFI/BOOT/BOOTX64.EFI"))
  FileUtils.cp(limine_file("limine-bios.sys"), File.join(stage, "boot/limine/limine-bios.sys"))
  FileUtils.cp(kernel, File.join(stage, "boot/kernel/vmlinuz"))
  FileUtils.cp(INITRAMFS_CPIO, File.join(stage, "boot/kernel/initramfs.cpio.gz"))
  conf = File.read(File.join(ROOT, "boot/phase1/limine.conf.in"))
             .gsub("%GENERATION%", m.fetch("generation"))
             .gsub("%ROOTFSTYPE%", root_info.fetch("fstype"))
  File.write(File.join(stage, "boot/limine/limine.conf"), conf)

  FileUtils.rm_f(ESP_IMG)
  sh!(NAME, "truncate -s 96M #{ESP_IMG.shellescape} && mkfs.vfat -F 32 -n STAINLESS #{ESP_IMG.shellescape}")
  %w[/EFI /EFI/BOOT /boot /boot/limine /boot/kernel].each do |d|
    run!(NAME, ["mmd", "-i", ESP_IMG, "::#{d}"])
  end
  files = {
    "EFI/BOOT/BOOTX64.EFI" => "::/EFI/BOOT/BOOTX64.EFI",
    "boot/limine/limine-bios.sys" => "::/boot/limine/limine-bios.sys",
    "boot/limine/limine.conf" => "::/boot/limine/limine.conf",
    "boot/kernel/vmlinuz" => "::/boot/kernel/vmlinuz",
    "boot/kernel/initramfs.cpio.gz" => "::/boot/kernel/initramfs.cpio.gz"
  }
  files.each { |rel, dst| run!(NAME, ["mcopy", "-i", ESP_IMG, File.join(stage, rel), dst]) }
  { "bytes" => File.size(ESP_IMG), "sha256" => sha256(ESP_IMG), "files" => files.keys }
end

def build_data_image(m)
  uid_out, = capture(*root_cmd("chroot", ROOTFS, "id", "-u", "stainless"))
  gid_out, = capture(*root_cmd("chroot", ROOTFS, "id", "-g", "stainless"))
  uid = uid_out.strip.to_i
  gid = gid_out.strip.to_i
  die "could not resolve stainless uid/gid" unless uid.positive? && gid.positive?

  FileUtils.rm_f(DATA_IMG)
  sh!(NAME, "truncate -s 512M #{DATA_IMG.shellescape} && mkfs.btrfs -f -L STAINLESS-DATA #{DATA_IMG.shellescape}")
  mnt = File.join(WORK, "data-mnt")
  FileUtils.mkdir_p(mnt)
  mounted = system(*root_cmd("mount", "-o", "loop", DATA_IMG, mnt), out: [logfile(NAME), "a"], err: [:child, :out])
  unless mounted
    die "could not loop-mount Btrfs image on this host (needed to create subvolumes)"
  end
  begin
    %w[@config @appdata @home @snapshots].each { |sv| run!(NAME, root_cmd("btrfs", "subvolume", "create", File.join(mnt, sv))) }
    run!(NAME, root_cmd("chown", "#{uid}:#{gid}", File.join(mnt, "@home")))
    run!(NAME, root_cmd("chown", "0:#{gid}", File.join(mnt, "@appdata")))
    run!(NAME, root_cmd("chmod", "0775", File.join(mnt, "@appdata")))
    run!(NAME, root_cmd("chmod", "0755", File.join(mnt, "@config")))
    run!(NAME, root_cmd("chown", "0:#{gid}", File.join(mnt, "@snapshots")))
    run!(NAME, root_cmd("chmod", "2775", File.join(mnt, "@snapshots")))
    run!(NAME, root_cmd("sync"))
  ensure
    system(*root_cmd("umount", mnt), out: File::NULL, err: File::NULL)
  end
  log(NAME, "btrfs data image: #{File.size(DATA_IMG)} bytes, subvolumes @config @appdata @home @snapshots (uid=#{uid} gid=#{gid})")
  { "bytes" => File.size(DATA_IMG), "sha256" => sha256(DATA_IMG), "subvolumes" => ["@config", "@appdata", "@home", "@snapshots"],
    "uid" => uid, "gid" => gid }
end

def size_breakdown
  pkgs = []
  out, st = capture(*root_cmd("chroot", ROOTFS, "dpkg-query", "-W", "-f=${Installed-Size} ${Package}\\n"))
  if st&.zero? && out
    out.lines.each do |l|
      kb, name = l.strip.split(" ", 2)
      pkgs << { "package" => name, "installed_kb" => kb.to_i } if kb && kb.match?(/\A\d+\z/) && name
    end
    pkgs.sort_by! { |p| -p["installed_kb"] }
  end
  dirs = {}
  %w[usr/lib/x86_64-linux-gnu usr/lib/firefox-esr usr/lib/xorg usr/share lib/modules usr/bin usr/lib].each do |d|
    path = File.join(ROOTFS, d)
    next unless File.directory?(path)
    o, = capture(*root_cmd("du", "-sb", path))
    dirs["/#{d}"] = o.to_s.split(/\s+/).first.to_i
  end
  { "top_packages" => pkgs.first(20), "dirs_bytes" => dirs }
end

def assemble_disk(root_info, initramfs_info, esp_info, data_info, m)
  root_bytes = root_info.fetch("bytes")
  p3_size = P3_SIZE
  root_part_bytes = p3_size * 512
  headroom = root_part_bytes - root_bytes
  die "root image (#{root_bytes} B) does not fit the #{ROOT_PART_MIB} MiB root partition (#{root_part_bytes} B)" unless headroom.positive?
  if headroom < MIN_ROOT_HEADROOM
    die "root headroom #{headroom} B is below the reserved Phase 2+3 budget #{MIN_ROOT_HEADROOM} B (see docs/decisions.md D-013)"
  end
  p4_start = P3_START + p3_size
  total_sectors = p4_start + P4_SIZE + 2048
  die "disk virtual size #{total_sectors * 512} B exceeds 1 GiB" if total_sectors * 512 > 1024 * 1024 * 1024

  FileUtils.mkdir_p(File.dirname(DISK_IMG))
  FileUtils.rm_f(DISK_IMG)
  File.open(DISK_IMG, "wb") {} # File.truncate needs an existing file
  File.truncate(DISK_IMG, total_sectors * 512)
  run!(NAME, ["sgdisk", "-Z", DISK_IMG])
  run!(NAME, ["sgdisk",
              "-n", "1:#{P1_START}:+#{P1_SIZE}", "-t", "1:ef02", "-c", "1:BIOS boot",
              "-n", "2:#{P2_START}:+#{P2_SIZE}", "-t", "2:ef00", "-c", "2:Stainless boot",
              "-n", "3:#{P3_START}:+#{p3_size}", "-t", "3:8300", "-c", "3:Stainless root",
              "-n", "4:#{p4_start}:+#{P4_SIZE}", "-t", "4:8300", "-c", "4:Stainless data",
              DISK_IMG])
  sh!(NAME, "dd if=#{ESP_IMG.shellescape} of=#{DISK_IMG.shellescape} bs=1M seek=#{P2_START / 2048} conv=notrunc status=none")
  sh!(NAME, "dd if=#{ROOT_IMG.shellescape} of=#{DISK_IMG.shellescape} bs=1M seek=#{P3_START / 2048} conv=notrunc status=none")
  sh!(NAME, "dd if=#{DATA_IMG.shellescape} of=#{DISK_IMG.shellescape} bs=1M seek=#{p4_start / 2048} conv=notrunc status=none")
  run!(NAME, [limine_bin, "bios-install", DISK_IMG, "1"])
  table, = capture("sgdisk", "-p", DISK_IMG)
  log(NAME, "partition table:\n#{table}")

  artifacts = {
    "schema" => 1,
    "generation" => m.fetch("generation"),
    "built_at_utc" => Time.now.utc.strftime("%Y-%m-%dT%H:%M:%SZ"),
    "disk" => { "path" => DISK_IMG, "bytes" => File.size(DISK_IMG), "sha256" => sha256(DISK_IMG),
                "virtual_bytes" => total_sectors * 512 },
    "partitions" => {
      "bios_boot" => { "start_sector" => P1_START, "sectors" => P1_SIZE },
      "esp" => { "start_sector" => P2_START, "sectors" => P2_SIZE, "bytes" => esp_info["bytes"], "sha256" => esp_info["sha256"] },
      "root" => { "start_sector" => P3_START, "sectors" => p3_size, "bytes" => root_info["bytes"],
                  "partition_bytes" => root_part_bytes, "image_bytes" => root_bytes,
                  "headroom_bytes" => headroom, "headroom_budget_bytes" => MIN_ROOT_HEADROOM,
                  "sha256" => root_info["sha256"], "fstype" => root_info["fstype"], "args" => root_info["args"] },
      "data" => { "start_sector" => p4_start, "sectors" => P4_SIZE, "bytes" => data_info["bytes"],
                  "sha256" => data_info["sha256"], "subvolumes" => data_info["subvolumes"] }
    },
    "initramfs" => initramfs_info,
    "kernel_release" => m.fetch("kernel_release"),
    "size_breakdown" => size_breakdown
  }
  FileUtils.mkdir_p(File.dirname(REPORT))
  File.write(REPORT, JSON.pretty_generate(artifacts) + "\n")
  log(NAME, "disk image: #{DISK_IMG} bytes=#{artifacts['disk']['bytes']} (virtual #{artifacts['disk']['virtual_bytes']}) sha256=#{artifacts['disk']['sha256']}")
  log(NAME, "root=#{root_info['bytes']} bytes (#{root_info['fstype']} #{root_info['args']}), partition=#{root_part_bytes} bytes (#{ROOT_PART_MIB} MiB), headroom=#{headroom} bytes, initramfs=#{initramfs_info['bytes']} bytes, esp=#{esp_info['bytes']} bytes, data=#{data_info['bytes']} bytes")
end

def fresh?
  return false if ENV["FORCE"]
  return false unless File.file?(DISK_IMG) && File.file?(REPORT)
  inputs = [MANIFEST, File.join(ROOT, "build/lock.yml"), __FILE__, File.join(ROOT, "build/desktop.rb"),
            limine_stage + "/install.ok"]
  inputs += Dir[File.join(ROOT, "boot/phase1/**/*")].select { |p| File.file?(p) }
  inputs += Dir[File.join(ROOT, "core/transactions/**/*")].select { |p| File.file?(p) }
  inputs += Dir[File.join(ROOT, "core/boxes/**/*")].select { |p| File.file?(p) }
  inputs += Dir[File.join(ROOT, "core/adapters/**/*")].select { |p| File.file?(p) }
  inputs += Dir[File.join(OUT, "stage/desktop/bin/*")].select { |p| File.file?(p) }
  inputs.all? { |f| File.mtime(f) <= File.mtime(DISK_IMG) }
end

if ARGV[0] == "disk"
  if fresh?
    log(NAME, "disk image up to date (#{DISK_IMG}); skipping (FORCE=1 to rebuild)")
    exit 0
  end
  die "phase1 manifest missing; run `make phase1-rootfs`" unless File.file?(MANIFEST)
  die "desktop stage missing; run `make desktop`" unless File.file?(File.join(OUT, "stage", "desktop", "bin", "dwm"))
  die "Limine stage missing; run `make fetch`" unless File.file?(limine_stage + "/install.ok")
  %w[mksquashfs mkfs.erofs sgdisk mkfs.vfat mcopy cpio gzip btrfs truncate].each do |t|
    die "missing host tool: #{t}" unless which(t)
  end
  m = JSON.parse(File.read(MANIFEST))
  FileUtils.mkdir_p(WORK)
  gen = m.fetch("generation")
  manifest = overlay_rootfs(m, gen)
  root_info = build_root_image
  initramfs_info = build_initramfs(m)
  esp_info = build_esp(manifest, root_info)
  data_info = build_data_image(manifest)
  assemble_disk(root_info, initramfs_info, esp_info, data_info, manifest)
else
  warn "usage: phase1_disk.rb disk"
  exit 2
end
