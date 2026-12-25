#!/usr/bin/env ruby
# frozen_string_literal: true

# Phase 2 recovery test: failed-boot health tracking, safe mode (default,
# automatic_rollback off) and opt-in automatic rollback.
#
# Uses a private copy of the built Phase 1+2 disk image:
#   1. Boot once on BIOS: guest selftest creates a transaction snapshot pair
#      (rollback-probe good) and proves snapshot/manifest/restore/sentinel.
#   2. Safe-mode scenario (BIOS): overwrite rollback-probe in @config with a
#      bad value, simulate two failed boots, then a normal boot must enter safe
#      mode and leave the bad value untouched (automatic rollback off by
#      default); guest selftest logs recovery_safe_mode=PASS.
#   3. Automatic-rollback scenario (UEFI): set automatic_rollback true in the
#      recipe and overwrite the probes; after two simulated failed boots the
#      next boot must restore the snapshot pair, remove the recipe and log
#      recovery_auto_rollback=PASS.
#
# Usage: ruby tests/images/phase2_recovery.rb --out out --disk out/images/stainless-phase1-disk.img
# Output: out/reports/tests/phase2-recovery.json

require "fileutils"
require "json"
require "optparse"
require "rbconfig"

opts = { out: "out", disk: nil }
OptionParser.new do |o|
  o.on("--out DIR") { |v| opts[:out] = v }
  o.on("--disk PATH") { |v| opts[:disk] = v }
end.parse!

OUT = opts[:out]
DISK = opts[:disk] || File.join(OUT, "images", "stainless-phase1-disk.img")
ARTIFACTS = File.join(OUT, "reports", "artifacts-phase1.json")
WORK = File.join(OUT, "build", "phase2", "recovery")
REPORT = File.join(OUT, "reports", "tests", "phase2-recovery.json")
HARNESS = File.join(__dir__, "qemu_disk_smoke.rb")
FileUtils.mkdir_p([WORK, File.dirname(REPORT), File.join(OUT, "logs")])

def utc
  Time.now.utc.strftime("%Y-%m-%dT%H:%M:%SZ")
end

def root_cmd(*cmd)
  Process.uid.zero? ? cmd.flatten : ["sudo", *cmd.flatten]
end

def which(cmd)
  ENV.fetch("PATH", "").split(":").map { |d| File.join(d, cmd) }
     .find { |p| File.file?(p) && File.executable?(p) }
end

def finish(report, result, reason, code)
  report["result"] = result
  report["result_reason"] = reason
  File.write(REPORT, JSON.pretty_generate(report) + "\n")
  puts "RESULT #{result} (phase2-recovery): #{reason}"
  puts "report: #{REPORT}"
  exit code
end

report = {
  "schema" => 1, "test_id" => "phase2-recovery", "timestamp_utc" => utc,
  "environment" => { "host" => (`uname -srm 2>/dev/null`.strip rescue "unknown"),
                     "ruby" => RUBY_VERSION, "ci_run_id" => ENV["GITHUB_RUN_ID"] },
  "cases" => []
}

finish(report, "BLOCKED", "missing disk #{DISK}", 2) unless File.file?(DISK)
finish(report, "BLOCKED", "missing artifacts #{ARTIFACTS}", 2) unless File.file?(ARTIFACTS)
%w[mcopy dd].each do |tool|
  finish(report, "BLOCKED", "missing host tool: #{tool}", 2) unless which(tool)
end

art = JSON.parse(File.read(ARTIFACTS))
data_part = art.dig("partitions", "data") || {}
esp_part = art.dig("partitions", "esp") || {}
DATA_START = data_part["start_sector"].to_i
DATA_SECTORS = data_part["sectors"].to_i
ESP_OFFSET = esp_part["start_sector"].to_i * 512
finish(report, "BLOCKED", "artifact partition table missing", 2) if DATA_START.zero? || ESP_OFFSET.zero?

def copy_sparse(src, dst)
  FileUtils.rm_f(dst)
  ok = system("cp", "--sparse=always", src, dst)
  raise "cp failed: #{src} -> #{dst}" unless ok
end

def run_harness(disk:, firmware:, report_path:, timeout:, persist_mode: nil, extras: [])
  cmd = [RbConfig.ruby, HARNESS, "--firmware", firmware, "--disk", disk, "--out", OUT,
         "--timeout", timeout.to_s, "--boots", "1", "--report", report_path]
  cmd += ["--persist-mode", persist_mode] if persist_mode
  extras.each { |re| cmd += ["--extra-require", re] }
  system(*cmd, out: File::NULL, err: File::NULL)
  rc = $?.exitstatus
  raw = File.file?(report_path) ? JSON.parse(File.read(report_path)) : {}
  serial_path = raw.dig("boots", 0, "serial_log").to_s
  serial = File.file?(serial_path) ? File.binread(serial_path).scrub("?") : ""
  { rc: rc, report: raw, serial: serial, report_path: report_path }
end

# Edit files inside a data-partition subvolume of the raw disk image by
# extracting the partition, loop-mounting it on the host, then writing it back.
def edit_data_subvol(disk, subvol, part_start, part_sectors)
  aligned = (part_start % 2048).zero? && (part_sectors % 2048).zero?
  bs = aligned ? 1_048_576 : 512
  skip = aligned ? part_start / 2048 : part_start
  count = aligned ? part_sectors / 2048 : part_sectors
  img = File.join(WORK, "data-#{Process.pid}-#{rand(100_000)}.img")
  mnt = File.join(WORK, "mnt-#{Process.pid}-#{rand(100_000)}")
  FileUtils.mkdir_p(mnt)
  ok = system("dd", "if=#{disk}", "of=#{img}", "bs=#{bs}", "skip=#{skip}",
              "count=#{count}", "conv=sparse", "status=none")
  raise "dd extract failed" unless ok
  mounted = false
  begin
    ok = system(*root_cmd("mount", "-o", "loop,subvol=#{subvol}", img, mnt),
                out: File::NULL, err: File::NULL)
    raise "could not loop-mount #{subvol}" unless ok
    mounted = true
    yield mnt
    system(*root_cmd("sync"), out: File::NULL, err: File::NULL)
  ensure
    system(*root_cmd("umount", mnt), out: File::NULL, err: File::NULL) if mounted
    FileUtils.rmdir(mnt) if File.directory?(mnt) && Dir.empty?(mnt)
  end
  ok = system("dd", "if=#{img}", "of=#{disk}", "bs=#{bs}", "seek=#{skip}",
              "count=#{count}", "conv=notrunc", "status=none")
  FileUtils.rm_f(img)
  raise "dd writeback failed" unless ok
end

def root_write(mnt, name, content)
  tmp = File.join(WORK, "tmp-#{Process.pid}-#{rand(100_000)}")
  File.write(tmp, content)
  dest = File.join(mnt, name)
  ok = system(*root_cmd("cp", tmp, dest))
  FileUtils.rm_f(tmp)
  raise "could not write #{dest}" unless ok
end

def root_remove(mnt, name)
  system(*root_cmd("rm", "-f", File.join(mnt, name)))
end

def esp_spec(disk)
  "#{disk}@@#{ESP_OFFSET}"
end

def read_limine(disk)
  tmp = File.join(WORK, "limine-#{Process.pid}-#{rand(100_000)}.conf")
  ok = system({ "MTOOLS_SKIP_CHECK" => "1" },
              "mcopy", "-n", "-i", esp_spec(disk), "::/boot/limine/limine.conf", tmp,
              out: File::NULL, err: File::NULL)
  raise "could not read limine.conf from #{disk}" unless ok && File.file?(tmp)
  text = File.read(tmp)
  FileUtils.rm_f(tmp)
  text
end

def write_limine(disk, text)
  tmp = File.join(WORK, "limine-#{Process.pid}-#{rand(100_000)}.conf")
  File.write(tmp, text)
  ok = system({ "MTOOLS_SKIP_CHECK" => "1" },
              "mcopy", "-o", "-i", esp_spec(disk), tmp, "::/boot/limine/limine.conf",
              out: File::NULL, err: File::NULL)
  FileUtils.rm_f(tmp)
  raise "could not write limine.conf to #{disk}" unless ok
end

def set_simulate_fail(disk, on)
  conf = read_limine(disk)
  changed = false
  conf = conf.lines.map do |line|
    next line unless !changed && line =~ /^(\s*)cmdline:(.*)$/
    changed = true
    prefix = Regexp.last_match(1)
    rest = Regexp.last_match(2).sub(/\s*stainless\.simulate\.fail=1\b/, "")
    rest += " stainless.simulate.fail=1" if on
    "#{prefix}cmdline:#{rest}\n"
  end.join
  raise "limine.conf has no cmdline entry" unless changed
  write_limine(disk, conf)
end

cases = []
add_case = lambda do |id, ok, detail, extra = {}|
  cases << { "id" => id, "result" => ok ? "PASS" : "FAIL", "detail" => detail }.merge(extra)
  puts "RECOVERY #{id}: #{ok ? 'PASS' : 'FAIL'} (#{detail})"
end

def check_failed_boot(res, expected_failed, expected_recovery)
  return [false, "harness result #{res[:report]['result'].inspect} rc=#{res[:rc].inspect}"] unless
    res[:report]["result"] == "FAIL" && res[:rc] == 1
  serial = res[:serial]
  return [false, "missing STAINLESS_SIMULATED_FAIL"] unless serial.include?("STAINLESS_SIMULATED_FAIL")
  pat = /STAINLESS_BOOT_HEALTH attempts=\d+ failed_boots=#{expected_failed} recovery=#{expected_recovery}/
  return [false, "missing boot health marker failed_boots=#{expected_failed} recovery=#{expected_recovery}"] unless serial.match?(pat)
  [true, "simulated failed boot recorded (failed_boots=#{expected_failed}, recovery=#{expected_recovery})"]
end

begin
  # ---- Boot 1: normal BIOS boot, initialize transactions + Phase 2 tests ----
  boot1 = File.join(WORK, "boot1.img")
  copy_sparse(DISK, boot1)
  r1 = run_harness(disk: boot1, firmware: "bios",
                   report_path: File.join(WORK, "boot1.json"), timeout: 480,
                   extras: ["recovery_snapshot_pair=PASS", "recovery_manifest=PASS",
                            "recovery_restore=PASS", "recovery_sentinel=PASS"])
  ok1 = r1[:rc].zero? && r1[:report]["result"] == "PASS"
  add_case.call("normal_boot_phase2_guest_tests", ok1,
                "result=#{r1[:report]['result'].inspect} rc=#{r1[:rc].inspect}",
                "harness_report" => r1[:report_path])
  unless ok1
    report["cases"] = cases
    finish(report, "FAIL", "normal BIOS boot with Phase 2 guest tests failed", 1)
  end

  # ---- Scenario A: safe mode after two failed boots (BIOS) ------------------
  safe = File.join(WORK, "safe.img")
  copy_sparse(boot1, safe)
  edit_data_subvol(safe, "@config", DATA_START, DATA_SECTORS) do |mnt|
    root_write(mnt, "rollback-probe", "bad\n")
    root_remove(mnt, "system.stainless")
  end
  set_simulate_fail(safe, true)
  f1 = run_harness(disk: safe, firmware: "bios",
                   report_path: File.join(WORK, "safe-fail1.json"), timeout: 180,
                   persist_mode: "none")
  okf1, df1 = check_failed_boot(f1, 0, 0)
  add_case.call("safe_mode_failed_boot_1", okf1, df1, "harness_report" => f1[:report_path])
  f2 = run_harness(disk: safe, firmware: "bios",
                   report_path: File.join(WORK, "safe-fail2.json"), timeout: 180,
                   persist_mode: "none")
  okf2, df2 = check_failed_boot(f2, 1, 0)
  add_case.call("safe_mode_failed_boot_2", okf2, df2, "harness_report" => f2[:report_path])
  set_simulate_fail(safe, false)
  s3 = run_harness(disk: safe, firmware: "bios",
                   report_path: File.join(WORK, "safe-mode.json"), timeout: 480,
                   persist_mode: "any",
                   extras: ["STAINLESS_SAFE_MODE active=1",
                            "STAINLESS_BOOT_HEALTH attempts=\\d+ failed_boots=2 recovery=1",
                            "recovery_safe_mode=PASS",
                            "recovery_safe_mode_preserved=PASS",
                            "recovery_restore=PASS", "recovery_sentinel=PASS"])
  oks3 = s3[:rc].zero? && s3[:report]["result"] == "PASS"
  add_case.call("safe_mode_after_two_failed_boots", oks3,
                "result=#{s3[:report]['result'].inspect} rc=#{s3[:rc].inspect}",
                "harness_report" => s3[:report_path])

  # ---- Scenario B: opt-in automatic rollback after two failed boots (UEFI) --
  rollback = File.join(WORK, "rollback.img")
  copy_sparse(boot1, rollback)
  recipe = <<~RECIPE
    system "Stainless Linux" do
      schema 1
      automatic_rollback true
    end
  RECIPE
  edit_data_subvol(rollback, "@config", DATA_START, DATA_SECTORS) do |mnt|
    root_write(mnt, "rollback-probe", "bad\n")
    root_write(mnt, "system.stainless", recipe)
  end
  edit_data_subvol(rollback, "@appdata", DATA_START, DATA_SECTORS) do |mnt|
    root_write(mnt, "rollback-probe", "bad-app\n")
  end
  set_simulate_fail(rollback, true)
  u1 = run_harness(disk: rollback, firmware: "uefi",
                   report_path: File.join(WORK, "rollback-fail1.json"), timeout: 240,
                   persist_mode: "none")
  oku1, du1 = check_failed_boot(u1, 0, 0)
  add_case.call("auto_rollback_failed_boot_1", oku1, du1, "harness_report" => u1[:report_path])
  u2 = run_harness(disk: rollback, firmware: "uefi",
                   report_path: File.join(WORK, "rollback-fail2.json"), timeout: 240,
                   persist_mode: "none")
  oku2, du2 = check_failed_boot(u2, 1, 0)
  add_case.call("auto_rollback_failed_boot_2", oku2, du2, "harness_report" => u2[:report_path])
  set_simulate_fail(rollback, false)
  u3 = run_harness(disk: rollback, firmware: "uefi",
                   report_path: File.join(WORK, "auto-rollback.json"), timeout: 480,
                   persist_mode: "any",
                   extras: ["STAINLESS_AUTO_ROLLBACK active=1",
                            "STAINLESS_BOOT_HEALTH attempts=\\d+ failed_boots=2 recovery=1",
                            "recovery_auto_rollback=PASS",
                            "recovery_restore=PASS", "recovery_sentinel=PASS"])
  oku3 = u3[:rc].zero? && u3[:report]["result"] == "PASS"
  add_case.call("auto_rollback_after_two_failed_boots", oku3,
                "result=#{u3[:report]['result'].inspect} rc=#{u3[:rc].inspect}",
                "harness_report" => u3[:report_path])
rescue StandardError => e
  add_case.call("exception", false, "#{e.class}: #{e.message}")
end

report["cases"] = cases
all_ok = cases.any? && cases.all? { |c| c["result"] == "PASS" }
if all_ok
  finish(report, "PASS", "#{cases.size}/#{cases.size} recovery checks passed (BIOS safe mode, UEFI auto rollback)", 0)
else
  bad = cases.reject { |c| c["result"] == "PASS" }.map { |c| c["id"] }
  finish(report, "FAIL", "failed: #{bad.join(', ')}", 1)
end
