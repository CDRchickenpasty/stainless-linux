#!/usr/bin/env ruby
# frozen_string_literal: true

# Phase 1 · storage foundation.
#
#   rootfs : debootstrap Debian trixie (pinned snapshot) and install the
#            Phase 1 desktop package set into out/build/phase1/root.
#   bench  : compare SquashFS and EROFS codecs/levels/block sizes on the same
#            payload (rootfs minus /boot, apt caches, docs, logs). Measures
#            compressed bytes, build time and a cold-cache 150-file sample
#            latency (aggregate open+read+decompress; not an image-wide read test).
#
# Outputs: out/build/phase1/*, out/reports/phase1-compression.json, out/logs/phase1.log

require "digest"
require "fileutils"
require "json"
require "shellwords"
require_relative "lib/stainless"

include Stainless
NAME = "phase1"
BASE = File.join(OUT, "build", "phase1")
ROOTFS = File.join(BASE, "root")
MANIFEST = File.join(BASE, "manifest.json")
PAYLOAD = File.join(BASE, "payload")

BASE_PACKAGES = %w[busybox-static runit linux-image-amd64].freeze
DESKTOP_PACKAGES = %w[
  xserver-xorg-core xserver-xorg-video-dummy x11-utils x11-xserver-utils xdotool
  libx11-6 libxft2 libxinerama1 libxrender1 libfontconfig1 libfreetype6 fonts-dejavu-core
  fish pipewire wireplumber dbus iproute2 firefox-esr btrfs-progs
].freeze
PHASE1_PACKAGES = (BASE_PACKAGES + DESKTOP_PACKAGES).freeze

# [id, mksquashfs args]
SQUASHFS_VARIANTS = [
  ["squashfs-gzip", %w[-comp gzip]],
  ["squashfs-gzip-9", %w[-comp gzip -Xcompression-level 9]],
  ["squashfs-lz4", %w[-comp lz4]],
  ["squashfs-zstd-1", %w[-comp zstd -Xcompression-level 1]],
  ["squashfs-zstd-15", %w[-comp zstd -Xcompression-level 15]],
  ["squashfs-zstd-19-1M", %w[-comp zstd -Xcompression-level 19 -b 1M]],
  ["squashfs-xz-bcj", %w[-comp xz -Xbcj x86]]
].freeze

# [id, mkfs.erofs args] — options unsupported by the installed erofs-utils are
# recorded as status "unsupported" rather than silently dropped.
EROFS_VARIANTS = [
  ["erofs-lz4", %w[-zlz4]],
  ["erofs-lz4hc", %w[-zlz4hc]],
  ["erofs-zstd", %w[-zzstd]],
  ["erofs-zstd-15", %w[-zzstd,15]],
  ["erofs-deflate", %w[-zdeflate]],
  ["erofs-lzma", %w[-zlzma]]
].freeze

def fetch_keyring
  spec = lock.fetch("debian").fetch("keyring")
  deb = File.join(OUT, "cache", File.basename(spec.fetch("url")))
  FileUtils.mkdir_p(File.dirname(deb))
  unless File.file?(deb)
    tmp = "#{deb}.part"
    ok = system("curl", "-fsSL", "--retry", "3", "--retry-delay", "2", "-o", tmp, spec.fetch("url"))
    die "download failed: #{spec.fetch('url')}" unless ok
    File.rename(tmp, deb)
  end
  sum = sha256(deb)
  if spec["sha256"] && spec["sha256"] != sum
    die "debian-archive-keyring sha256 mismatch: fetched #{sum}, lock has #{spec['sha256']}"
  end
  ext = File.join(OUT, "cache", "keyring-extract")
  unless File.file?(File.join(ext, "usr", "share", "keyrings", "debian-archive-keyring.gpg"))
    FileUtils.rm_rf(ext)
    run!(NAME, ["dpkg-deb", "-x", deb, ext])
  end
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
    script = <<~SH
      set -eux
      export DEBIAN_FRONTEND=noninteractive
      apt-get update -q
      apt-get install -y --no-install-recommends #{PHASE1_PACKAGES.join(' ')}
      groupadd -f audio || true
      groupadd -f video || true
      groupadd -f render || true
      id stainless >/dev/null 2>&1 || useradd -m -u 1000 -s /usr/bin/fish -G audio,video,render stainless
      apt-get clean
      rm -rf /var/lib/apt/lists/*
    SH
    run!(NAME, root_cmd("chroot", ROOTFS, "/bin/sh", "-c", script), env: { "LC_ALL" => "C" })

    # Build a tiny package whose postinst calls systemd tools, install it in
    # the chroot and record what happens without systemd as init (T-P1-11).
    probe_dir = File.join(BASE, "systemd-probe-pkg")
    FileUtils.rm_rf(probe_dir)
    FileUtils.mkdir_p(File.join(probe_dir, "DEBIAN"))
    File.write(File.join(probe_dir, "DEBIAN", "control"), <<~CONTROL)
      Package: stainless-systemd-probe
      Version: 1.0
      Section: misc
      Priority: optional
      Architecture: amd64
      Maintainer: Stainless Linux <root@localhost>
      Description: Records a systemd-expecting postinst under non-systemd init
    CONTROL
    FileUtils.cp(File.join(ROOT, "boot/phase1/systemd-probe.postinst"),
                 File.join(probe_dir, "DEBIAN", "postinst"))
    File.chmod(0o755, File.join(probe_dir, "DEBIAN", "postinst"))
    probe_deb = File.join(BASE, "stainless-systemd-probe.deb")
    run!(NAME, ["dpkg-deb", "--build", probe_dir, probe_deb])
    run!(NAME, root_cmd("install", "-m", "0644", probe_deb, File.join(ROOTFS, "tmp", "probe.deb")))
    pout, pst = capture(*root_cmd("chroot", ROOTFS, "dpkg", "-i", "/tmp/probe.deb"))
    FileUtils.mkdir_p(File.join(OUT, "reports"))
    File.write(File.join(OUT, "reports", "phase1-systemd-postinst-chroot.log"),
               "dpkg -i /tmp/probe.deb exit=#{pst&.exitstatus}\n#{pout}\n")
    run!(NAME, root_cmd("rm", "-f", File.join(ROOTFS, "tmp", "probe.deb")))

    # Record every installed package that ships systemd units and the reverse
    # dependencies of systemd/udev under runit (T-P1-11 evidence, D-011).
    sdiag = <<~SH
      echo "===== installed packages shipping systemd unit files ====="
      dpkg-query -S '/usr/lib/systemd/system/*' '/lib/systemd/system/*' '/etc/systemd/system/*' '/usr/lib/systemd/user/*' 2>/dev/null | cut -d: -f1 | sort -u
      echo "===== apt-cache rdepends --installed --no-recurse systemd udev systemd-sysv libpam-systemd dbus-user-session ====="
      apt-cache rdepends --installed --no-recurse systemd udev systemd-sysv libpam-systemd dbus-user-session 2>&1 || true
      echo "===== installed packages matching systemd|udev|dbus|pipewire|wireplumber|init-system|elogind ====="
      dpkg-query -W -f='${Package} ${Version}\\n' 2>/dev/null | grep -Ei 'systemd|udev|dbus|pipewire|wireplumber|init-system|elogind' || true
    SH
    sout, = capture(*root_cmd("chroot", ROOTFS, "/bin/sh", "-c", sdiag))
    File.write(File.join(OUT, "reports", "phase1-systemd-deps.txt"), sout.to_s)

    # Optimisation diagnostics: what pulls the largest installed packages, and
    # a full installed-size listing. Written for review; not part of the image.
    diag = <<~SH
      apt-cache rdepends --installed --no-recurse libllvm19 mesa-libgallium libz3-4 \
        cpp-14-x86-64-linux-gnu libperl5.40 perl-modules-5.40 systemd udev \
        adwaita-icon-theme libgtk-3-common xserver-xorg-core firefox-esr 2>&1 || true
      echo "===== installed sizes (kB) ====="
      dpkg-query -W -f='${Installed-Size} ${Package}\\n' | sort -rn | head -n 60
    SH
    dout, = capture(*root_cmd("chroot", ROOTFS, "/bin/sh", "-c", diag))
    FileUtils.mkdir_p(File.join(OUT, "reports"))
    File.write(File.join(OUT, "reports", "phase1-rdepends.txt"), dout.to_s)
  ensure
    mounts.reverse_each do |dir|
      system(*root_cmd("umount", dir), out: File::NULL, err: File::NULL)
    end
  end

  kernel = Dir.glob(File.join(ROOTFS, "boot", "vmlinuz-*")).first
  die "no /boot/vmlinuz-* after installing linux-image-amd64" unless kernel
  release = File.basename(kernel).sub(/\Avmlinuz-/, "")

  q = "dpkg-query -W -f='${Package} ${Version}\\n' #{PHASE1_PACKAGES.join(' ')}"
  out, st = capture(*root_cmd("chroot", ROOTFS, "/bin/sh", "-c", q))
  die "dpkg-query failed: #{out}" unless st.zero?
  versions = {}
  out.lines.each do |l|
    pkg, ver = l.strip.split(" ", 2)
    versions[pkg] = ver if pkg && ver
  end
  missing = PHASE1_PACKAGES - versions.keys
  die "packages not installed: #{missing.join(', ')}" unless missing.empty?

  list, = capture(*root_cmd("chroot", ROOTFS, "/bin/sh", "-c", "dpkg-query -W -f='${Package} ${Version}\\n'"))
  FileUtils.mkdir_p(File.join(OUT, "reports"))
  File.write(File.join(OUT, "reports", "phase1-packages.txt"), list)

  gen_seed = "#{d.fetch('snapshot')}|#{release}|#{versions.sort.map { |k, v| "#{k}=#{v}" }.join(';')}"
  generation = "g#{Digest::SHA256.hexdigest(gen_seed)[0, 12]}"

  manifest = {
    "schema" => 1,
    "generation" => generation,
    "phase" => 1,
    "debian_suite" => d.fetch("suite"),
    "debian_snapshot" => d.fetch("snapshot"),
    "architecture" => "amd64",
    "kernel_release" => release,
    "packages" => versions,
    "generation_seed" => gen_seed,
    "built_at_utc" => Time.now.utc.strftime("%Y-%m-%dT%H:%M:%SZ")
  }
  File.write(MANIFEST, JSON.pretty_generate(manifest) + "\n")
  log(NAME, "phase1 rootfs built: generation=#{generation} kernel=#{release} packages=#{versions.size}")
end

def prepare_payload
  FileUtils.rm_rf(PAYLOAD)
  FileUtils.mkdir_p(PAYLOAD)
  sudo = Process.uid.zero? ? "" : "sudo "
  sh!(NAME, <<~SH)
    #{sudo}tar -C #{ROOTFS.shellescape} \
      --exclude=./boot --exclude=./var/cache/apt --exclude=./var/lib/apt/lists \
      --exclude=./var/cache/debconf --exclude=./usr/share/doc --exclude=./usr/share/man \
      --exclude=./usr/share/info --exclude=./var/log --exclude='./tmp/*' --exclude='./run/*' \
      --exclude='./proc/*' --exclude='./sys/*' --exclude='./dev/*' \
      -cf - . | #{sudo}tar -C #{PAYLOAD.shellescape} -xf -
    #{sudo}chown -R "$(id -u):$(id -g)" #{PAYLOAD.shellescape}
  SH
end

def tree_stats(dir)
  files = 0
  bytes = 0
  Dir.glob(File.join(dir, "**", "*"), File::FNM_DOTMATCH).each do |p|
    next unless File.file?(p) && !File.symlink?(p)
    files += 1
    bytes += File.size(p)
  end
  { "files" => files, "bytes" => bytes }
end

def sample_files(mnt, limit = 150)
  all = Dir.glob(File.join(mnt, "**", "*")).select do |p|
    File.file?(p) && !File.symlink?(p) && File.size(p).between?(2048, 262_144) && File.readable?(p)
  end.sort
  return [] if all.empty?
  step = [all.size / limit, 1].max
  all.each_slice(step).map(&:first).first(limit)
end

def measure_reads(img, id)
  mnt = File.join(BASE, "mnt-#{id}")
  FileUtils.mkdir_p(mnt)
  mounted = system(*root_cmd("mount", "-o", "loop,ro", img, mnt),
                   out: File::NULL, err: [logfile(NAME), "a"])
  unless mounted
    log(NAME, "#{id}: loop mount unavailable, skipping read sample")
    return { "mounted" => false }
  end
  begin
    system(*root_cmd("sh", "-c", "sync; echo 3 > /proc/sys/vm/drop_caches"),
           out: File::NULL, err: File::NULL)
    files = sample_files(mnt)
    total_bytes = 0
    t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    files.each do |f|
      begin
        data = File.binread(f)
        total_bytes += data.bytesize
      rescue StandardError
        next
      end
    end
    dt = Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0
    mbps = dt.positive? ? ((total_bytes / 1_000_000.0) / dt).round(2) : nil
    { "mounted" => true, "cold_cache_sample_files" => files.size, "bytes_read" => total_bytes,
      "seconds" => dt.round(4), "mb_per_s" => mbps,
      "method" => "aggregate latency for the whole cold-cache 150-file sample (open+read+decompress), not a single-file or image-wide cold-read throughput",
      "cache_drop_command" => "sync; echo 3 > /proc/sys/vm/drop_caches (host root, after mount -o loop,ro)" }
  ensure
    system(*root_cmd("umount", mnt), out: File::NULL, err: File::NULL)
    FileUtils.rmdir(mnt) if File.directory?(mnt) && Dir.empty?(mnt)
  end
end

def run_variant(id, tool, args, payload, raw_bytes)
  img = File.join(BASE, "bench-#{id}.img")
  FileUtils.rm_f(img)
  cmd =
    if tool == "mksquashfs"
      ["mksquashfs", payload, img, "-noappend", "-no-progress", "-all-root", *args]
    else
      ["mkfs.erofs", *args, img, payload]
    end
  t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  ok = system(*cmd, out: [logfile(NAME), "a"], err: [:child, :out])
  dt = Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0
  rc = $?&.exitstatus
  entry = { "id" => id, "tool" => tool, "args" => args.join(" "), "command" => cmd.join(" "),
            "build_seconds" => dt.round(2) }
  if ok && File.file?(img) && File.size(img).positive?
    size = File.size(img)
    entry.merge!(
      "status" => "ok",
      "bytes" => size,
      "ratio_vs_raw" => (size.to_f / raw_bytes).round(4),
      "sha256" => sha256(img)
    )
    entry["read"] = measure_reads(img, id)
    log(NAME, format("%-20s bytes=%-10d ratio=%.4f build=%6.2fs cold150=%s", id, size,
                     entry["ratio_vs_raw"], dt,
                     entry["read"]["mounted"] ? "#{entry['read']['seconds']}s" : "n/a"))
  else
    entry.merge!("status" => "unsupported", "exit_status" => rc)
    log(NAME, format("%-20s UNSUPPORTED (exit %s)", id, rc.inspect))
  end
  FileUtils.rm_f(img)
  entry
end

def run_bench
  die "phase1 rootfs missing; run `make phase1-rootfs`" unless File.file?(MANIFEST)
  prepare_payload
  stats = tree_stats(PAYLOAD)
  raw_bytes = stats.fetch("bytes")
  log(NAME, "payload: #{stats['files']} files, #{raw_bytes} bytes")

  variants = []
  SQUASHFS_VARIANTS.each { |id, args| variants << run_variant(id, "mksquashfs", args, PAYLOAD, raw_bytes) }
  EROFS_VARIANTS.each { |id, args| variants << run_variant(id, "mkfs.erofs", args, PAYLOAD, raw_bytes) }

  mksq_ver = capture("mksquashfs", "-version")[0]&.lines&.first&.strip
  erofs_ver = capture("mkfs.erofs", "--version")[0]&.lines&.first&.strip
  report = {
    "schema" => 1,
    "timestamp_utc" => Time.now.utc.strftime("%Y-%m-%dT%H:%M:%SZ"),
    "environment" => {
      "host" => (`uname -srm 2>/dev/null`.strip rescue "unknown"),
      "ruby" => RUBY_VERSION,
      "mksquashfs" => mksq_ver,
      "mkfs_erofs" => erofs_ver,
      "ci_run_id" => ENV["GITHUB_RUN_ID"]
    },
    "method" => {
      "payload" => "phase1 rootfs minus /boot, apt caches, docs, man/info, logs, pseudo-fs contents",
      "build_seconds" => "wall time of mksquashfs/mkfs.erofs on the payload (host, page cache warm)",
      "read" => "aggregate wall latency of a cold-cache 150-file sample: image mounted `mount -o loop,ro` on the host, host page cache dropped with `sync; echo 3 > /proc/sys/vm/drop_caches`, then 150 deterministic files (2 KiB..256 KiB each) opened and read sequentially; includes on-demand block decompression. NOT a single-file latency and NOT an image-wide cold-read throughput; bytes_read is reported per variant.",
      "read_files_selection" => "sorted readable regular files 2 KiB..256 KiB, one every floor(count/150) entries, first 150"
    },
    "payload" => stats,
    "variants" => variants,
    "selection" => {
      "rule" => "provisional: SquashFS zstd-15 per docs/decisions.md D-010; per-codec guest boot-time comparison UNTESTED (T-P1-10)",
      "chosen" => "squashfs-zstd-15"
    }
  }
  FileUtils.mkdir_p(File.join(OUT, "reports"))
  path = File.join(OUT, "reports", "phase1-compression.json")
  File.write(path, JSON.pretty_generate(report) + "\n")
  ok = variants.select { |v| v["status"] == "ok" }
  best = ok.min_by { |v| v["bytes"] }
  lines = [format("%-20s %12s %7s %8s %5s %10s %12s %9s", "variant", "bytes", "ratio", "build_s",
                  "files", "sample_B", "cold150_s", "sample_MB/s")]
  ok.sort_by { |v| v["bytes"] }.each do |v|
    r = v["read"] || {}
    lines << format("%-20s %12d %7.4f %8.2f %5s %10s %12s %9s", v["id"], v["bytes"], v["ratio_vs_raw"],
                    v["build_seconds"], r["cold_cache_sample_files"].inspect, r["bytes_read"].inspect,
                    r["seconds"].inspect, r["mb_per_s"].inspect)
  end
  variants.reject { |v| v["status"] == "ok" }.each do |v|
    lines << format("%-20s UNSUPPORTED exit=%s", v["id"], v["exit_status"].inspect)
  end
  summary = lines.join("\n") + "\n"
  File.write(File.join(OUT, "reports", "phase1-compression.txt"), summary)
  log(NAME, "compression report: #{path} (#{ok.size}/#{variants.size} variants built; smallest=#{best && best['id']} #{best && best['bytes']} bytes)\n#{summary}")
end

case ARGV[0]
when "rootfs" then build_rootfs
when "bench" then run_bench
else
  warn "usage: phase1.rb rootfs|bench"
  exit 2
end
