# frozen_string_literal: true

# Ledger integrity and correction-record checks (T-L-01 .. T-L-04).
# These guard the audited PASS list, verified/HEAD rule, codec measurement
# method footnote and binding decision records in docs/.
require_relative "harness"

DOCS = File.expand_path("../../docs", __dir__)
PROGRESS = File.read(File.join(DOCS, "progress.md"))
REQ = File.read(File.join(DOCS, "requirements.md"))
DEC = File.read(File.join(DOCS, "decisions.md"))

MiniHarness.test "T-L-01 PASS count matches enumerated PASS IDs" do
  m = PROGRESS.match(/^- \*\*PASS IDs \((\d+)\):\*\* (.+)$/)
  assert m, "progress.md is missing the auditable PASS IDs line"
  stated = m[1].to_i
  ids = m[2].split(",").map(&:strip).reject(&:empty?)
  assert_equal stated, ids.size, "stated PASS count differs from enumerated ID count"
  assert_equal ids.size, ids.uniq.size, "duplicate PASS IDs in progress.md"
  req_pass = REQ.scan(/^\| (T-[A-Z0-9-]+) \|([^|]*)\|([^|]*)\|/)
                .select { |_, _, result| result.strip.match?(/\APASS\b/) }
                .map { |id, _, _| id }
  assert_equal req_pass.sort, ids.sort, "requirements.md PASS rows differ from progress.md PASS ID list"
end

MiniHarness.test "T-L-02 verified revision and HEAD rule are explicit" do
  assert_includes PROGRESS, "the verified revision is the last commit with a green CI run; HEAD may be ahead only if docs-only"
  assert_includes PROGRESS, "verified 26c52a7 (CI run 51681227849); HEAD 1b41f32 (docs-only, not CI-verified)"
  assert PROGRESS.match?(/verified [0-9a-f]{7} \(CI run \d{8,}\); HEAD (?:[0-9a-f]{7,}|pending)/),
         "missing current verified/HEAD status line"
end

MiniHarness.test "T-L-03 codec read column is corrected and boot comparison is flagged" do
  flat = PROGRESS.gsub(/\s+/, " ")
  assert_includes flat, "cold 150-file sample"
  assert_includes flat, "drop_caches"
  assert_includes flat, "not an image-wide cold-read throughput"
  assert_includes flat, "T-P1-10"
  assert_includes DEC, "D-010"
  assert_includes DEC, "PROVISIONAL"
end

MiniHarness.test "T-L-04 decision records cover slack, systemd, network, GLX, audio" do
  %w[D-011 D-012 D-013 D-014 D-015].each { |d| assert_includes DEC, d }
  assert_includes DEC, "T-P1-09"
  assert_includes DEC, "T-P1-11"
  assert_includes DEC, "T-P1-13"
  assert_includes DEC, "T-P1-14"
  assert_includes DEC, "T-P1-16"
  assert_includes PROGRESS, "T-P1-19"
  assert_includes PROGRESS, "on-demand"
end
