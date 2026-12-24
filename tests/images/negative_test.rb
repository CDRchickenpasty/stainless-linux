#!/usr/bin/env ruby
# frozen_string_literal: true

# Negative tests for the smoke harness:
#  1. A booted guest missing one required marker must be reported FAIL even
#     though the core markers matched (proves the harness is not trivially green).
#  2. A truncated/corrupt ISO must be reported FAIL (timeout or early exit),
#     never PASS.
# Exits 0 only when both cases produced the expected failure.

require "fileutils"
require "json"
require "optparse"
require "rbconfig"

opts = { out: "out", iso: nil }
OptionParser.new do |o|
  o.on("--out DIR") { |v| opts[:out] = v }
  o.on("--iso PATH") { |v| opts[:iso] = v }
end.parse!

out = opts[:out]
iso = opts[:iso] || File.join(out, "images", "stainless-phase0.iso")
harness = File.join(__dir__, "qemu_smoke.rb")
report_path = File.join(out, "reports", "tests", "negative-test.json")
FileUtils.mkdir_p(File.dirname(report_path))
FileUtils.mkdir_p(File.join(out, "build", "negtest"))

def utc
  Time.now.utc.strftime("%Y-%m-%dT%H:%M:%SZ")
end

def run_harness(harness, out, iso, extra)
  report = File.join(out, "build", "negtest", "raw-#{extra[:name]}.json")
  log = File.join(out, "logs", "negtest-#{extra[:name]}.serial.log")
  cmd = [RbConfig.ruby, harness, "--firmware", "bios", "--iso", iso, "--out", out,
         "--timeout", extra[:timeout].to_s, "--report", report, "--log", log]
  (extra[:extra_require] || []).each { |r| cmd += ["--extra-require", r] }
  system(*cmd, out: File::NULL, err: File::NULL)
  [report, $?.exitstatus]
end

cases = []

# Case 1: boot the real image but demand a marker the guest never emits.
raw1, rc1 = nil, nil
if File.file?(iso)
  raw1, rc1 = run_harness(harness, out, iso, {
    name: "missing-marker", timeout: 240,
    extra_require: ["^STAINLESS_HARNESS_NEGATIVE_MARKER_NEVER_EMITTED$"]
  })
end
r1 = File.file?(raw1.to_s) ? JSON.parse(File.read(raw1)) : {}
core = %w[init_ok ready sv].all? { |id| (r1["markers"] || []).find { |m| m["id"] == id && m["matched"] } }
ok1 = rc1 == 1 && r1["result"] == "FAIL" && core
cases << {
  "id" => "missing-marker",
  "result" => ok1 ? "PASS" : "FAIL",
  "detail" => "harness rc=#{rc1.inspect} report_result=#{r1['result'].inspect} core_markers_matched=#{core}",
  "harness_report" => raw1
}

# Case 2: corrupt image (first 64 KiB only) must never pass.
corrupt = File.join(out, "build", "negtest", "truncated.iso")
if File.file?(iso)
  File.binwrite(corrupt, File.binread(iso, 65_536))
else
  File.binwrite(corrupt, "not an iso\n")
end
raw2, rc2 = run_harness(harness, out, corrupt, { name: "corrupt-image", timeout: 20 })
r2 = File.file?(raw2.to_s) ? JSON.parse(File.read(raw2)) : {}
ok2 = rc2 == 1 && r2["result"] == "FAIL"
cases << {
  "id" => "corrupt-image",
  "result" => ok2 ? "PASS" : "FAIL",
  "detail" => "harness rc=#{rc2.inspect} report_result=#{r2['result'].inspect} reason=#{r2['result_reason'].inspect}",
  "harness_report" => raw2
}

result = cases.all? { |c| c["result"] == "PASS" } ? "PASS" : "FAIL"
File.write(report_path, JSON.pretty_generate({
  "schema" => 1, "test_id" => "negative-test", "result" => result,
  "timestamp_utc" => utc, "cases" => cases
}) + "\n")
cases.each { |c| puts "NEGATIVE #{c['id']}: #{c['result']} (#{c['detail']})" }
puts "RESULT #{result} (negative-test)"
puts "report: #{report_path}"
exit(result == "PASS" ? 0 : 1)
