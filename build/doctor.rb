#!/usr/bin/env ruby
# frozen_string_literal: true

# Doctor: record host capabilities, toolchain, privileges and emulation support.
# Writes out/reports/doctor.json and prints a summary. Never pretends a missing
# capability is present; the JSON is the durable record.

require "json"
require "rbconfig"
require_relative "lib/stainless"

include Stainless
STAMP = Time.now.utc.strftime("%Y-%m-%dT%H:%M:%SZ")

def first_line(out)
  out&.lines&.first&.strip
end

tools = %w[
  ruby make bash gcc clang lld ld.lld nasm mcopy xorriso
  debootstrap dpkg-deb gpg qemu-system-x86_64 mksquashfs mkfs.btrfs
  cpio gzip tar curl git sgdisk mkfs.vfat
]
tool_report = {}
tools.each do |t|
  path = which(t)
  version = nil
  version_arg = { "make" => "--version", "bash" => "--version", "cpio" => "--version",
                  "gcc" => "--version", "clang" => "--version", "ld.lld" => "--version" }[t] || "--version"
  version = first_line(capture(t, version_arg)[0]) if path && !%w[debootstrap sgdisk mkfs.vfat].include?(t)
  tool_report[t] = { "path" => path, "version" => version }
end

uname = first_line(capture("uname", "-srm")[0])
os_release = File.exist?("/etc/os-release") ? File.read("/etc/os-release")[/^PRETTY_NAME="?([^"\n]+)/, 1] : nil

ovmf_candidates = [
  %w[/usr/share/OVMF/OVMF_CODE_4M.fd /usr/share/OVMF/OVMF_VARS_4M.fd],
  %w[/usr/share/OVMF/OVMF_CODE.fd /usr/share/OVMF/OVMF_VARS.fd],
  %w[/usr/share/edk2/x64/OVMF_CODE.4m.fd /usr/share/edk2/x64/OVMF_VARS.4m.fd],
  %w[/usr/share/edk2/ovmf/OVMF_CODE.fd /usr/share/edk2/ovmf/OVMF_VARS.fd]
]
ovmf = ovmf_candidates.map { |pair| { code: pair[0], vars: pair[1] } }
                     .find { |h| File.file?(h[:code]) && File.file?(h[:vars]) }

kvm = File.exist?("/dev/kvm")
kvm_rw = kvm && File.readable?("/dev/kvm") && File.writable?("/dev/kvm")

sudo_ok = if Process.uid.zero?
            true
          else
            system("sudo", "-n", "true", out: File::NULL, err: File::NULL) ? true : false
          end

disk_free_bytes = begin
  out, = capture("df", "-B1", "--output=avail", ROOT)
  out.lines[1]&.strip&.to_i
end

report = {
  "schema" => 1,
  "timestamp_utc" => STAMP,
  "host" => uname,
  "os" => os_release,
  "kernel_release" => (RbConfig::CONFIG["host_os"] rescue nil),
  "ruby" => RUBY_VERSION,
  "uid" => Process.uid,
  "sudo_noninteractive" => sudo_ok,
  "kvm_device" => kvm,
  "kvm_read_write" => kvm_rw,
  "ovmf" => ovmf,
  "disk_free_bytes" => disk_free_bytes,
  "disk_free_gib_decimal" => disk_free_bytes && (disk_free_bytes / 1_000_000_000.0).round(2),
  "tools" => tool_report,
  "host_devices_readonly_note" => "This report never modifies host block devices; all tests use QEMU with file-backed media.",
  "git" => {
    "head" => (capture("git", "rev-parse", "HEAD")[0]&.strip if which("git")),
    "status_short" => (capture("git", "status", "--short")[0] if which("git"))
  }
}

FileUtils.mkdir_p(File.join(OUT, "reports"))
path = File.join(OUT, "reports", "doctor.json")
File.write(path, JSON.pretty_generate(report) + "\n")

puts "Stainless Linux doctor"
puts "  host            : #{uname} (#{os_release})"
puts "  ruby            : #{RUBY_VERSION} at #{RbConfig.ruby}"
puts "  uid / sudo      : #{Process.uid} / #{sudo_ok ? 'non-interactive sudo OK' : 'NO non-interactive sudo'}"
puts "  KVM             : #{kvm_rw ? 'usable (/dev/kvm rw)' : (kvm ? 'present but not rw' : 'absent -> TCG emulation')}"
puts "  OVMF firmware   : #{ovmf ? "#{ovmf[:code]} + #{ovmf[:vars]}" : 'MISSING (UEFI smoke will report BLOCKED)'}"
puts "  free disk       : #{disk_free_bytes ? "#{disk_free_bytes} bytes" : 'unknown'}"
pairs = tools.map { |t| "#{t}=#{tool_report[t]['path'] ? 'ok' : 'MISSING'}" }
puts "  tools           : #{pairs.join(' ')}"
puts "  report          : #{path}"
