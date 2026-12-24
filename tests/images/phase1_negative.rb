#!/usr/bin/env ruby
# frozen_string_literal: true

# Negative tests for the Phase 1 disk image:
#   1. corrupt root filesystem superblock -> guest must report STAINLESS_ROOT_FAIL
#      (or fail to reach the readiness markers) and the harness must FAIL;
#   2. truncated disk -> harness must FAIL (timeout or early QEMU exit).
# Exits 0 only when both corrupted images are rejected.

require "fileutils"
require "json"
require "optparse"
require "rbconfig"

opts = { out: "out", disk: nil }
OptionParser.new do |o|
  o.on("--out DIR") { |v| opts[:out] = v }
  o.on("--disk PATH") { |v| opts[:disk] = v }
end.parse!

out = opts[:out]
disk = opts[:disk] || File.join(out, "images", "stainless-phase1-disk.img")
harness = File.join(__dir__, "qemu_disk_smoke.rb")
artifacts = File.join(out, "reports", "artifacts-phase1.json")
work = File.join(out, "build", "phase1", "negtest")
report_path = File.join(out, "reports", "tests", "phase1-negative.json")
FileUtils.mkdir_p([work, File.dirname(report_path)])

def utc
  Time.now.utc.strftime("%Y-%m-%dT%H:%M:%SZ")
end

def run_harness(harness, out, disk, name, timeout)
  report = File.join(out, "build", "phase1", "negtest", "raw-#{name}.json")
  cmd = [RbConfig.ruby, harness, "--firmware", "bios", "--disk", disk, "--out", out,
         "--timeout", timeout.to_s, "--boots", "1", "--report", report]
  system(*cmd, out: File::NULL, err: File::NULL)
  [report, $?.exitstatus]
end

cases = []

root_start = File.file?(artifacts) ? JSON.parse(File.read(artifacts)).dig("partitions", "root", "start_sector").to_i : 0

# Case 1: corrupt the root filesystem superblock.
corrupt = File.join(work, "corrupt-root.img")
if File.file?(disk) && root_start.positive?
  system("cp", "--sparse=always", disk, corrupt)
  File.open(corrupt, "r+b") do |f|
    f.seek(root_start * 512)
    f.write("\0" * 65_536)
  end
  raw, rc = run_harness(harness, out, corrupt, "corrupt-root", 90)
  r = File.file?(raw) ? JSON.parse(File.read(raw)) : {}
  serial = File.file?(r.dig("boots", 0, "serial_log").to_s) ? File.read(r.dig("boots", 0, "serial_log")) : ""
  rejected = rc == 1 && r["result"] == "FAIL" && (serial.include?("STAINLESS_ROOT_FAIL") || r.dig("boots", 0, "timed_out") == true)
  cases << { "id" => "corrupt-root", "result" => rejected ? "PASS" : "FAIL",
             "detail" => "harness rc=#{rc.inspect} result=#{r['result'].inspect} root_fail_marker=#{serial.include?('STAINLESS_ROOT_FAIL')}",
             "harness_report" => raw }
  FileUtils.rm_f(corrupt)
else
  cases << { "id" => "corrupt-root", "result" => "FAIL", "detail" => "disk or artifacts missing" }
end

# Case 2: truncated disk (160 MiB) loses the root/data partitions.
truncated = File.join(work, "truncated.img")
if File.file?(disk)
  system("cp", "--sparse=always", disk, truncated)
  File.truncate(truncated, 160 * 1024 * 1024)
  raw, rc = run_harness(harness, out, truncated, "truncated-disk", 45)
  r = File.file?(raw) ? JSON.parse(File.read(raw)) : {}
  rejected = rc == 1 && r["result"] == "FAIL"
  cases << { "id" => "truncated-disk", "result" => rejected ? "PASS" : "FAIL",
             "detail" => "harness rc=#{rc.inspect} result=#{r['result'].inspect} reason=#{r['result_reason'].inspect}",
             "harness_report" => raw }
  FileUtils.rm_f(truncated)
else
  cases << { "id" => "truncated-disk", "result" => "FAIL", "detail" => "disk missing" }
end

result = cases.all? { |c| c["result"] == "PASS" } ? "PASS" : "FAIL"
File.write(report_path, JSON.pretty_generate({
  "schema" => 1, "test_id" => "phase1-negative", "result" => result,
  "timestamp_utc" => utc, "cases" => cases
}) + "\n")
cases.each { |c| puts "NEGATIVE #{c['id']}: #{c['result']} (#{c['detail']})" }
puts "RESULT #{result} (phase1-negative)"
exit(result == "PASS" ? 0 : 1)
