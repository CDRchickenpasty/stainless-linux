#!/usr/bin/env ruby
# frozen_string_literal: true

# Build Stainless desktop components on the host and stage them in out/stage/desktop:
#   - dwm fork: upstream dwm 6.8 (pinned sha256) + desktop/dwm/config.h
#   - Pelican terminal: apps/pelican/pelican.c (X11 + Xft + PTY)
#   - Narwhal explorer: apps/narwhal/narwhal.c (X11 + Xft)
# Records pre/post-strip sizes and digests in out/reports/desktop-build.json.

require "digest"
require "fileutils"
require "json"
require "shellwords"
require_relative "lib/stainless"

include Stainless
NAME = "desktop"
BASE = File.join(OUT, "build", "desktop")
STAGE = File.join(OUT, "stage", "desktop")
D = lock.fetch("dwm")

def download!(url, dest)
  return if File.file?(dest)
  tmp = "#{dest}.part"
  ok = system("curl", "-fsSL", "--retry", "3", "--retry-delay", "2", "-o", tmp, url)
  die "download failed: #{url}" unless ok
  File.rename(tmp, dest)
end

%w[gcc make strip].each { |t| die "missing host tool: #{t}" unless which(t) }

FileUtils.mkdir_p(BASE)
tarball = File.join(OUT, "cache", "dwm-#{D['version']}.tar.gz")
download!(D.fetch("url"), tarball)
sum = sha256(tarball)
die "dwm tarball sha256 mismatch: got #{sum}, lock has #{D['sha256']}" unless sum == D.fetch("sha256")
log(NAME, "dwm #{D['version']} tarball sha256 verified: #{sum}")

src = File.join(BASE, "dwm-src")
FileUtils.rm_rf(src)
FileUtils.mkdir_p(src)
sh!(NAME, "tar -xzf #{tarball.shellescape} -C #{src.shellescape} --strip-components=1")
FileUtils.cp(File.join(ROOT, "desktop", "dwm", "config.h"), File.join(src, "config.h"))

run!(NAME, ["make", "clean"], chdir: src, allow_fail: true)
run!(NAME, ["make", "CC=gcc"], chdir: src)

FileUtils.rm_rf(STAGE)
FileUtils.mkdir_p(File.join(STAGE, "bin"))

components = {}
build_one = lambda do |name, src_bin, extra_cmd|
  out = File.join(STAGE, "bin", name)
  if extra_cmd
    run!(NAME, extra_cmd, allow_fail: false)
  else
    FileUtils.cp(src_bin, out)
  end
  File.chmod(0o755, out)
  before = File.size(out)
  run!(NAME, ["strip", "--strip-unneeded", out])
  after = File.size(out)
  components[name] = {
    "path" => out, "bytes_stripped" => after, "bytes_unstripped" => before,
    "stripped_saving_bytes" => before - after, "sha256" => sha256(out)
  }
  log(NAME, "#{name}: #{before} -> #{after} bytes (stripped), sha256=#{components[name]['sha256'][0, 16]}")
end

build_one.call("dwm", File.join(src, "dwm"), nil)

apps = {
  "pelican" => { src: "apps/pelican/pelican.c", libs: %w[-lX11 -lXft -lfontconfig -lXrender -lutil] },
  "narwhal" => { src: "apps/narwhal/narwhal.c", libs: %w[-lX11 -lXft -lfontconfig -lXrender] },
  "stainless-boxes" => { src: "apps/boxes/boxes.c", libs: %w[-lX11 -lXft -lfontconfig -lXrender] },
  "stainless-snapshots" => { src: "apps/snapshots/snapshots.c", libs: %w[-lX11 -lXft -lfontconfig -lXrender] }
}
apps.each do |name, spec|
  out = File.join(STAGE, "bin", name)
  cmd = ["gcc", "-Os", "-Wall", "-Wextra", "-std=c11", "-D_GNU_SOURCE",
         "-I/usr/include/freetype2", File.join(ROOT, spec[:src]), "-o", out, *spec[:libs]]
  build_one.call(name, nil, cmd)
end

# GLX probe used by the in-guest GLX/DRI-disabled verification (T-P1-16).
out = File.join(STAGE, "bin", "glxprobe")
cmd = ["gcc", "-Os", "-Wall", "-Wextra", "-std=c11", "-D_GNU_SOURCE",
       File.join(ROOT, "apps/glxprobe/glxprobe.c"), "-o", out, "-lX11", "-ldl"]
build_one.call("glxprobe", nil, cmd)

gcc_ver = capture("gcc", "--version")[0]&.lines&.first&.strip
FileUtils.mkdir_p(File.join(OUT, "reports"))
File.write(File.join(OUT, "reports", "desktop-build.json"), JSON.pretty_generate({
  "schema" => 1,
  "timestamp_utc" => Time.now.utc.strftime("%Y-%m-%dT%H:%M:%SZ"),
  "compiler" => gcc_ver,
  "dwm" => { "version" => D["version"], "tarball_sha256" => sum,
             "config" => "desktop/dwm/config.h (floating default, steel/ocean colours)" },
  "components" => components
}) + "\n")
log(NAME, "desktop components staged in #{STAGE}")
