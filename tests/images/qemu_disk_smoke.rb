#!/usr/bin/env ruby
# frozen_string_literal: true

# QEMU disk-boot harness for the Stainless Linux Phase 1 disk image.
#
# Boots the GPT disk (Limine + kernel on ESP, read-only SquashFS/EROFS root
# partition, Btrfs data partition) in a fresh QEMU process, one or more times
# on the same disk (to prove persistence across reboot). Requires guest-emitted
# markers from the initramfs, readiness service and in-guest selftest.
#
# Exit: 0 PASS, 1 FAIL, 2 BLOCKED (missing qemu/OVMF/disk).

require "digest"
require "fileutils"
require "json"
require "optparse"

opts = { firmware: "bios", disk: nil, out: "out", timeout: 420, memory: 1024, boots: 1,
         extra: [], require_boot2: [], report: nil, persist_mode: nil }
OptionParser.new do |o|
  o.on("--firmware FW", %w[bios uefi]) { |v| opts[:firmware] = v }
  o.on("--disk PATH") { |v| opts[:disk] = v }
  o.on("--out DIR") { |v| opts[:out] = v }
  o.on("--timeout SEC", Integer) { |v| opts[:timeout] = v }
  o.on("--memory MB", Integer) { |v| opts[:memory] = v }
  o.on("--boots N", Integer) { |v| opts[:boots] = v }
  o.on("--report PATH") { |v| opts[:report] = v }
  o.on("--persist-mode MODE", %w[write verify any none]) { |v| opts[:persist_mode] = v }
  o.on("--extra-require REGEX") { |v| opts[:extra] << Regexp.new(v) }
  o.on("--require-boot2 REGEX") { |v| opts[:require_boot2] << Regexp.new(v) }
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
  ].find { |c, v| File.file?(c) && File.file?(v) }
end

firmware = opts[:firmware]
report_path = opts[:report] || File.join(opts[:out], "reports", "tests", "phase1-smoke-#{firmware}.json")
artifacts_path = File.join(opts[:out], "reports", "artifacts-phase1.json")
FileUtils.mkdir_p([File.dirname(report_path), File.join(opts[:out], "logs"), File.join(opts[:out], "build", "qemu")])

report = {
  "schema" => 1, "test_id" => "phase1-smoke-#{firmware}", "firmware" => firmware,
  "timestamp_utc" => utc, "boots_requested" => opts[:boots],
  "environment" => { "host" => (`uname -srm 2>/dev/null`.strip rescue "unknown"),
                     "ruby" => RUBY_VERSION, "ci_run_id" => ENV["GITHUB_RUN_ID"] }
}

def finish(report, report_path, result, reason, code)
  report["result"] = result
  report["result_reason"] = reason
  File.write(report_path, JSON.pretty_generate(report) + "\n")
  puts "RESULT #{result} (#{report['test_id']}): #{reason}"
  puts "report: #{report_path}"
  exit code
end

disk = opts[:disk] || File.join(opts[:out], "images", "stainless-phase1-disk.img")
finish(report, report_path, "BLOCKED", "disk missing: #{disk}", 2) unless File.file?(disk)
finish(report, report_path, "BLOCKED", "artifacts report missing: #{artifacts_path}", 2) unless File.file?(artifacts_path)
art = JSON.parse(File.read(artifacts_path))
gen = art.fetch("generation")
root_fstype = art.dig("partitions", "root", "fstype")
qemu = which("qemu-system-x86_64")
finish(report, report_path, "BLOCKED", "qemu-system-x86_64 not found", 2) unless qemu

report["qemu_version"] = (`#{qemu} --version 2>/dev/null`.lines.first.to_s.strip rescue "unknown")
report["generation"] = gen
report["root_fstype"] = root_fstype
report["disk"] = { "path" => disk, "bytes" => File.size(disk), "sha256_before" => Digest::SHA256.file(disk).hexdigest }
report["memory_mb"] = opts[:memory]
report["timeout_s"] = opts[:timeout]

kvm = File.exist?("/dev/kvm") && File.readable?("/dev/kvm") && File.writable?("/dev/kvm") &&
      ENV["STAINLESS_ACCEL"] != "tcg"
accel_args = kvm ? ["-enable-kvm", "-cpu", "host"] : ["-accel", "tcg", "-cpu", "max"]
report["accel"] = kvm ? "kvm" : "tcg"

boots = []
opts[:boots].times do |i|
  boot_no = i + 1
  log_path = File.join(opts[:out], "logs", "#{File.basename(report_path, '.json')}-boot#{boot_no}.serial.log")
  err_path = File.join(opts[:out], "logs", "phase1-smoke-#{firmware}-boot#{boot_no}.qemu.stderr.log")
  FileUtils.rm_f(log_path)
  FileUtils.rm_f(err_path)

  markers = [
    { "id" => "root_mounted", "regex" => Regexp.new("STAINLESS_ROOT_MOUNTED fstype=#{Regexp.escape(root_fstype)} dev=/dev/vda3 generation=#{Regexp.escape(gen)} ro=1") },
    { "id" => "storage", "regex" => Regexp.new("STAINLESS_STORAGE generation=#{Regexp.escape(gen)} root_dev=/dev/vda3 root_fstype=#{Regexp.escape(root_fstype)} root_ro=1 data_fstype=btrfs subvols=@config,@appdata,@home,@snapshots") },
    { "id" => "session_ready", "regex" => Regexp.new("STAINLESS_SESSION_READY display=:0 wm=\\S+ shell=fish audio=pipewire network=ipv4 generation=#{Regexp.escape(gen)}") },
    { "id" => "mem", "regex" => /STAINLESS_MEM total_kb=\d+ available_kb=\d+ used_kb=\d+/ },
    { "id" => "tests_done", "regex" => /STAINLESS_TESTS_DONE pass=\d+ fail=0/ }
  ]
  case opts[:persist_mode]
  when "none"
    nil
  when "any"
    markers << { "id" => "persist_any", "regex" => /STAINLESS_PERSIST mode=(?:write|verify) token=stainless-persist-ok-1/ }
  when "write"
    markers << { "id" => "persist_write", "regex" => /STAINLESS_PERSIST mode=write token=stainless-persist-ok-1/ }
  when "verify"
    markers << { "id" => "persist_verify", "regex" => /STAINLESS_PERSIST mode=verify token=stainless-persist-ok-1/ }
  else
    if boot_no == 1
      markers << { "id" => "persist_write", "regex" => /STAINLESS_PERSIST mode=write token=stainless-persist-ok-1/ }
    else
      markers << { "id" => "persist_verify", "regex" => /STAINLESS_PERSIST mode=verify token=stainless-persist-ok-1/ }
    end
  end
  (opts[:extra] + (boot_no > 1 ? opts[:require_boot2] : [])).each_with_index do |re, k|
    markers << { "id" => "extra_#{boot_no}_#{k + 1}", "regex" => re }
  end

  common = ["-m", opts[:memory].to_s, "-smp", "1", "-display", "none", "-monitor", "none",
            "-serial", "file:#{log_path}", "-no-reboot", "-name", "stainless-phase1",
            "-drive", "file=#{disk},format=raw,if=virtio",
            "-nic", "user,model=virtio-net-pci"]
  cmd =
    if firmware == "bios"
      [qemu, "-machine", "pc", *common, *accel_args]
    else
      code, vars = ovmf
      finish(report, report_path, "BLOCKED", "OVMF firmware not found", 2) unless code
      vars_copy = File.join(opts[:out], "build", "qemu", "vars-phase1-#{firmware}-#{boot_no}-#{Process.pid}.fd")
      FileUtils.cp(vars, vars_copy)
      [qemu, "-machine", "q35", *common,
       "-drive", "if=pflash,format=raw,readonly=on,file=#{code}",
       "-drive", "if=pflash,format=raw,file=#{vars_copy}", *accel_args]
    end

  pid = Process.spawn(*cmd, out: err_path, err: err_path, pgroup: true)
  start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  satisfied = {}
  exit_status = nil
  timed_out = false
  elapsed = nil
  begin
    loop do
      data = File.exist?(log_path) ? File.binread(log_path) : ""
      markers.each do |m|
        next if satisfied[m["id"]]
        hit = m["regex"].match(data)
        satisfied[m["id"]] = hit[0] if hit
      end
      if markers.all? { |m| satisfied[m["id"]] }
        elapsed = (Process.clock_gettime(Process::CLOCK_MONOTONIC) - start).round(3)
        break
      end
      w, st = Process.waitpid2(pid, Process::WNOHANG)
      if w
        exit_status = st
        data = File.exist?(log_path) ? File.binread(log_path) : ""
        markers.each do |m|
          next if satisfied[m["id"]]
          hit = m["regex"].match(data)
          satisfied[m["id"]] = hit[0] if hit
        end
        break
      end
      if Process.clock_gettime(Process::CLOCK_MONOTONIC) - start > opts[:timeout]
        timed_out = true
        break
      end
      sleep 0.1
    end
  ensure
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

  serial = File.exist?(log_path) ? File.binread(log_path) : ""
  missing = markers.reject { |m| satisfied[m["id"]] }.map { |m| m["id"] }
  boot_result = missing.empty? ? "PASS" : "FAIL"
  boot = {
    "boot" => boot_no, "result" => boot_result, "elapsed_to_markers_s" => elapsed,
    "timed_out" => timed_out, "qemu_exit_status" => exit_status&.exitstatus,
    "qemu_command" => cmd.join(" "),
    "markers" => markers.map { |m| { "id" => m["id"], "matched" => !satisfied[m["id"]].nil?, "line" => satisfied[m["id"]] } },
    "serial_log" => log_path, "serial_bytes" => serial.bytesize,
    "serial_sha256" => Digest::SHA256.hexdigest(serial),
    "serial_tail" => serial.byteslice(0, 2_097_152).scrub("?").lines.last(60).map(&:chomp)
  }
  boots << boot
  puts "boot #{boot_no}: #{boot_result} elapsed=#{elapsed.inspect}s missing=#{missing.join(',')}"
  break if boot_result == "FAIL"
end

report["boots"] = boots
report["disk"]["sha256_after"] = Digest::SHA256.file(disk).hexdigest
all_ok = boots.size == opts[:boots] && boots.all? { |b| b["result"] == "PASS" }
if all_ok
  finish(report, report_path, "PASS",
         "#{boots.size} boot(s) passed; elapsed=#{boots.map { |b| b['elapsed_to_markers_s'] }.inspect}s (#{report['accel']})", 0)
else
  failed = boots.find { |b| b["result"] == "FAIL" }
  reason = failed && failed["timed_out"] ? "boot #{failed['boot']} timed out after #{opts[:timeout]}s" :
           "boot #{failed ? failed['boot'] : '?'} failed (qemu exit #{failed && failed['qemu_exit_status'].inspect})"
  finish(report, report_path, "FAIL", reason, 1)
end
