# frozen_string_literal: true

# Shared helpers for Stainless Linux build orchestration.
require "digest"
require "fileutils"
require "open3"
require "yaml"

module Stainless
  ROOT = File.expand_path("../..", __dir__)
  OUT = File.join(ROOT, "out")

  module_function

  def lock
    @lock ||= YAML.safe_load_file(File.join(ROOT, "build", "lock.yml"), aliases: false)
  end

  def die(msg)
    warn "ERROR: #{msg}"
    exit 1
  end

  def log(name, msg)
    FileUtils.mkdir_p(File.join(OUT, "logs"))
    line = "[#{Time.now.utc.strftime('%Y-%m-%dT%H:%M:%SZ')}] #{msg}"
    File.open(File.join(OUT, "logs", "#{name}.log"), "a") { |f| f.puts(line) }
    puts line
  end

  def logfile(name)
    FileUtils.mkdir_p(File.join(OUT, "logs"))
    File.join(OUT, "logs", "#{name}.log")
  end

  def sha256(path)
    Digest::SHA256.file(path).hexdigest
  end

  def bytes(path)
    File.size(path)
  end

  # Prefix a command with sudo unless already root.
  def root_cmd(*cmd)
    flat = cmd.flatten
    Process.uid.zero? ? flat : ["sudo", *flat]
  end

  # Run a command with array argv (no host shell interpretation).
  # Output is appended to out/logs/<name>.log; failures abort unless allow_fail.
  def run!(name, cmd, chdir: ROOT, env: {}, allow_fail: false)
    log(name, "$ #{cmd.join(' ')}")
    ok = system(env, *cmd, chdir: chdir,
                       out: [logfile(name), "a"], err: [:child, :out])
    unless ok || allow_fail
      log(name, "FAILED rc=#{$?&.exitstatus.inspect}: #{cmd.join(' ')}")
      die "command failed (see out/logs/#{name}.log): #{cmd.join(' ')}"
    end
    ok
  end

  # Run an explicit bash script (used only for pipelines we wrote ourselves).
  def sh!(name, script, chdir: ROOT, env: {}, allow_fail: false)
    run!(name, ["bash", "-euo", "pipefail", "-c", script], chdir: chdir, env: env, allow_fail: allow_fail)
  end

  def capture(*cmd)
    out, st = Open3.capture2e(*cmd)
    [out, st.exitstatus]
  rescue Errno::ENOENT
    [nil, nil]
  end

  def which(cmd)
    ENV.fetch("PATH", "").split(":").map { |d| File.join(d, cmd) }
       .find { |p| File.file?(p) && File.executable?(p) }
  end

  def limine_stage
    File.join(OUT, "stage", "limine")
  end

  def limine_file(basename)
    hit = Dir.glob(File.join(limine_stage, "**", basename)).find { |p| File.file?(p) }
    die "Limine artifact #{basename} not found under #{limine_stage}; run `make fetch` first" unless hit
    hit
  end

  def limine_bin
    hit = Dir.glob(File.join(limine_stage, "**", "limine")).find do |p|
      File.file?(p) && File.executable?(p) && File.basename(p) == "limine"
    end
    die "Limine host tool not found under #{limine_stage}; run `make fetch` first" unless hit
    hit
  end
end
