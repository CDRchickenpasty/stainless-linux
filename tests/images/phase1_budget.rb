#!/usr/bin/env ruby
# frozen_string_literal: true

# T-P1-09 · root partition headroom assertion for the Phase 1 disk image.
# Asserts root image bytes < root partition bytes, records documented headroom
# and checks the raw GPT virtual image stays below 1 GiB.
#
# Usage: ruby tests/images/phase1_budget.rb --out out
# Output: out/reports/tests/phase1-budget.json

require "fileutils"
require "json"
require "optparse"

opts = { out: "out" }
OptionParser.new do |o|
  o.on("--out DIR") { |v| opts[:out] = v }
end.parse!
out = opts[:out]
artifacts = File.join(out, "reports", "artifacts-phase1.json")
report_path = File.join(out, "reports", "tests", "phase1-budget.json")
FileUtils.mkdir_p(File.dirname(report_path))

checks = []
add = ->(id, ok, detail) { checks << { "id" => id, "result" => ok ? "PASS" : "FAIL", "detail" => detail } }

if File.file?(artifacts)
  art = JSON.parse(File.read(artifacts))
  root = art.dig("partitions", "root") || {}
  disk = art["disk"] || {}
  part = root["partition_bytes"].to_i
  img = root["image_bytes"].to_i
  img = root["bytes"].to_i if img.zero?
  headroom = part - img
  budget = root["headroom_budget_bytes"].to_i
  budget = 24 * 1024 * 1024 if budget.zero?

  add.call("image_fits_partition", img.positive? && part.positive? && img < part,
           "image=#{img} B partition=#{part} B headroom=#{headroom} B")
  add.call("headroom_matches_artifact", root["headroom_bytes"].to_i == headroom,
           "artifact=#{root['headroom_bytes'].inspect} computed=#{headroom}")
  add.call("headroom_at_least_budget", headroom >= budget,
           "headroom=#{headroom} B budget=#{budget} B (Phase 2 <=8 MiB + Phase 3 <=16 MiB, D-013)")
  add.call("partition_is_412_mib", part == 412 * 1024 * 1024,
           "partition=#{part} B sectors=#{root['sectors'].inspect}")
  add.call("disk_below_1gib", disk["virtual_bytes"].to_i.positive? && disk["virtual_bytes"].to_i <= 1024 * 1024 * 1024,
           "virtual_bytes=#{disk['virtual_bytes'].inspect}")
else
  add.call("artifacts_present", false, "missing #{artifacts}")
end

result = checks.all? { |c| c["result"] == "PASS" } ? "PASS" : "FAIL"
File.write(report_path, JSON.pretty_generate({
  "schema" => 1, "test_id" => "phase1-budget", "result" => result,
  "timestamp_utc" => Time.now.utc.strftime("%Y-%m-%dT%H:%M:%SZ"),
  "requirement" => "D-013 root partition budget (T-P1-09)",
  "checks" => checks
}) + "\n")
checks.each { |c| puts "BUDGET #{c['id']}: #{c['result']} (#{c['detail']})" }
puts "RESULT #{result} (phase1-budget)"
exit(result == "PASS" ? 0 : 1)
