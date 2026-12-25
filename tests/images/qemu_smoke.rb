#!/usr/bin/env ruby
# frozen_string_literal: true

# QEMU smoke harness for Stainless Linux images.
#
# Boots the ISO in a freshly-launched QEMU (BIOS: SeaBIOS on -machine pc;
# UEFI: OVMF pflash on -machine q35 with a fresh copy of the variable store),
# polls the serial log until every required guest-emitted marker matches,
# then stops QEMU. Writes a machine-readable report and exits:
#   0 = PASS, 1 = FAIL, 2 = BLOCKED (missing tool/firmware).
#
# Markers are produced inside the guest by /init and by the runit service
# readiness (see boot/init, boot/service/readiness/run). A marker printed by
# the host is never accepted.

require "digest"
require "fileutils"
require "json"
require "optparse"

opts = { firmware: "bios", iso: nil, out: "out", timeout: 240, memory: 1024, extra: [] }
OptionParser.new do |o|
  o.on("--firmware FW", %w[bios uefi]) { |v| opts[:firmware] = v }
  o.on("--iso PATH") { |v| opts[:iso] = v }
  o.on("--out DIR") { |v| opts[:out] = v }
  o.on("--timeout SEC", Integer) { |v| opts[:timeout] = v }
  o.on("--memory MB", Integer) { |v| opts[:memory] = v }
  o.on("--report PATH") { |v| opts[:report] = v }
  o.on("--log PATH") { |v| opts[:log] = v }
  o.on("--extra-require REGEX") { |v| opts[:extra] << Regexp.new(v) }
end.parse!

def utc
  Time.now.utc.strftime("%Y-%m-%dT%H:%M:%SZ")
end

def which(cmd)
  ENV.fetch("PATH", "").split(":").map { |d| File.join(d, cmd) }
     .find { |p| File.file?(p) && File.executable?(p) }
end

def ovmf
  [
    %w[/usr/share/OVMF/OVMF_CODE_4M.fd /usr/share/OVMF/OVMF_VARS_4M.fd],
    %w[/usr/share/OVMF/OVMF_CODE.fd /usr/share/OVMF/OVMF_VARS.fd],
    %w[/usr/share/edk2/x64/OVMF_CODE.4m.fd /usr/share/edk2/x64/OVMF_VARS.4m.fd],
    %w[/usr/share/edk2/ovmf/OVMF_CODE.fd /usr/share/edk2/ovmf/OVMF_VARS.fd]
  ].map { |c, v| [c, v] }.find { |c, v| File.file?(c) && File.file?(v) }
end

firmware = opts[:firmware]
report_path = opts[:report] || File.join(opts[:out], "reports", "tests", "smoke-#{firmware}.json")
log_path = opts[:log] || File.join(opts[:out], "logs", "smoke-#{firmware}.serial.log")
stderr_path = File.join(opts[:out], "logs", "smoke-#{firmware}.qemu.stderr.log")
manifest_path = File.join(opts[:out], "build", "phase0", "manifest.json")
FileUtils.mkdir_p([File.dirname(report_path), File.dirname(log_path), File.dirname(stderr_path)])

report = {
  "schema" => 1,
  "test_id" => "smoke-#{firmware}",
  "firmware" => firmware,
  "timestamp_utc" => utc,
  "environment" => {
    "host" => (`uname -srm 2>/dev/null`.strip rescue "unknown"),
    "ruby" => RUBY_VERSION,
    "ci_run_id" => ENV["GITHUB_RUN_ID"]
  }
}

def finish(report, report_path, result, reason, code)
  report["result"] = result
  report["result_reason"] = reason
  File.write(report_path, JSON.pretty_generate(report) + "\n")
  puts "RESULT #{result} (#{report['test_id']}): #{reason}"
  puts "report: #{report_path}"
  exit code
end

iso = opts[:iso]
if iso.nil? || !File.file?(iso)
  finish(report, report_path, "BLOCKED", "ISO missing: #{iso.inspect}", 2)
end
unless File.file?(manifest_path)
  finish(report, report_path, "BLOCKED", "manifest missing: #{manifest_path} (run `ruby build/phase0.rb rootfs`)", 2)
end
manifest = JSON.parse(File.read(manifest_path))
gen = manifest.fetch("generation")
krel = manifest.fetch("kernel_release")

qemu = which("qemu-system-x86_64")
finish(report, report_path, "BLOCKED", "qemu-system-x86_64 not found on PATH", 2) unless qemu

qemu_version = (`#{qemu} --version 2>/dev/null`.lines.first.to_s.strip rescue "unknown")
report["qemu_version"] = qemu_version
report["iso"] = { "path" => iso, "bytes" => File.size(iso), "sha256" => Digest::SHA256.file(iso).hexdigest }
report["expected_generation"] = gen
report["expected_kernel_release"] = krel
report["memory_mb"] = opts[:memory]
report["timeout_s"] = opts[:timeout]

kvm = File.exist?("/dev/kvm") && File.readable?("/dev/kvm") && File.writable?("/dev/kvm") &&
      ENV["STAINLESS_ACCEL"] != "tcg"
accel_args = kvm ? ["-enable-kvm", "-cpu", "host"] : ["-accel", "tcg", "-cpu", "max"]
report["accel"] = kvm ? "kvm" : "tcg"

common = ["-m", opts[:memory].to_s, "-smp", "1", "-display", "none", "-monitor", "none",
          "-serial", "file:#{log_path}", "-no-reboot", "-name", "stainless-smoke"]
if firmware == "bios"
  cmd = [qemu, "-machine", "pc", *common, "-boot", "d", "-cdrom", iso, *accel_args]
else
  code, vars = ovmf
  finish(report, report_path, "BLOCKED", "OVMF firmware files not found (install ovmf)", 2) unless code
  vars_copy = File.join(opts[:out], "build", "qemu", "vars-#{firmware}-#{Process.pid}.fd")
  FileUtils.mkdir_p(File.dirname(vars_copy))
  FileUtils.cp(vars, vars_copy)
  report["ovmf"] = { "code" => code, "vars_template" => vars, "vars_copy" => vars_copy }
  cmd = [qemu, "-machine", "q35", *common,
         "-drive", "if=pflash,format=raw,readonly=on,file=#{code}",
         "-drive", "if=pflash,format=raw,file=#{vars_copy}",
         "-cdrom", iso, *accel_args]
end
report["qemu_command"] = cmd.join(" ")

markers = [
  { "id" => "init_ok", "regex" => Regexp.new("STAINLESS_INIT_OK phase=early-userspace generation=#{Regexp.escape(gen)}") },
  { "id" => "ready", "regex" => Regexp.new("STAINLESS_READY schema=1 generation=#{Regexp.escape(gen)} arch=x86_64 kernel=#{Regexp.escape(krel)} pid=\\d+") },
  { "id" => "sv", "regex" => /STAINLESS_SV run: / }
]
opts[:extra].each_with_index do |re, i|
  markers << { "id" => "extra_#{i + 1}", "regex" => re }
end

FileUtils.rm_f(log_path)
FileUtils.rm_f(stderr_path)

pid = Process.spawn(*cmd, out: stderr_path, err: stderr_path, pgroup: true)
start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
satisfied = {}
exit_status = nil
timed_out = false
elapsed_to_markers = nil
bytes_at_done = 0

kill_group = lambda do
  begin
    Process.kill("TERM", -pid)
  rescue StandardError
    nil
  end
  deadline = Time.now + 3
  loop do
    begin
      w, st = Process.waitpid2(pid, Process::WNOHANG)
    rescue Errno::ECHILD
      break
    end
    if w
      exit_status ||= st
      break
    end
    break if Time.now > deadline
    sleep 0.05
  end
  begin
    Process.kill("KILL", -pid)
  rescue StandardError
    nil
  end
  begin
    Process.waitpid(pid)
  rescue StandardError
    nil
  end
end

begin
  loop do
    data = File.exist?(log_path) ? File.binread(log_path) : ""
    bytes_at_done = data.bytesize
    markers.each do |m|
      next if satisfied[m["id"]]
      if (hit = m["regex"].match(data))
        satisfied[m["id"]] = hit[0]
      end
    end
    if markers.all? { |m| satisfied[m["id"]] }
      elapsed_to_markers = (Process.clock_gettime(Process::CLOCK_MONOTONIC) - start).round(3)
      break
    end
    w, st = Process.waitpid2(pid, Process::WNOHANG)
    if w
      exit_status = st
      data = File.exist?(log_path) ? File.binread(log_path) : ""
      bytes_at_done = data.bytesize
      markers.each do |m|
        next if satisfied[m["id"]]
        if (hit = m["regex"].match(data))
          satisfied[m["id"]] = hit[0]
        end
      end
      break
    end
    if Process.clock_gettime(Process::CLOCK_MONOTONIC) - start > opts[:timeout]
      timed_out = true
      break
    end
    sleep 0.05
  end
ensure
  kill_group.call
end

serial = File.exist?(log_path) ? File.binread(log_path) : ""
report["markers"] = markers.map do |m|
  { "id" => m["id"], "regex" => m["regex"].source,
    "matched" => !satisfied[m["id"]].nil?, "line" => satisfied[m["id"]] }
end
report["timed_out"] = timed_out
report["elapsed_to_markers_s"] = elapsed_to_markers
report["qemu_exit_status"] = exit_status&.exitstatus
report["serial_log"] = log_path
report["serial_bytes"] = serial.bytesize
report["serial_sha256"] = Digest::SHA256.hexdigest(serial)
report["serial_lines"] = serial.byteslice(0, 1_048_576).scrub("?").lines.last(40).map(&:chomp)

missing = markers.reject { |m| satisfied[m["id"]] }.map { |m| m["id"] }
if missing.empty?
  finish(report, report_path, "PASS",
         "all #{markers.size} guest markers observed in #{elapsed_to_markers}s (#{report['accel']})", 0)
elsif timed_out
  finish(report, report_path, "FAIL",
         "timeout after #{opts[:timeout]}s; missing markers: #{missing.join(', ')}", 1)
else
  finish(report, report_path, "FAIL",
         "QEMU exited rc=#{exit_status&.exitstatus.inspect} before all markers; missing: #{missing.join(', ')}", 1)
end
