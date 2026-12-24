#!/usr/bin/env ruby
# frozen_string_literal: true

# Fetch, verify (sha256 + optional GPG) and build pinned Limine from source.
# Produces out/stage/limine/{bin,share}. The source tarball is cached in
# out/cache and never rebuilt when its checksum matches the lock.
#
# Trust model at this step:
#   - source tarball is matched against the sha256 pinned in build/lock.yml
#     (a trusted digest from the reviewed release listing);
#   - the detached signature is verified with the pinned release key when the
#     key can be fetched; otherwise the result is recorded as "key unavailable"
#     and never reported as a verified signature.

require "etc"
require "json"
require "shellwords"
require_relative "lib/stainless"

include Stainless
NAME = "fetch-limine"
L = lock.fetch("limine")
CACHE = File.join(OUT, "cache")
WORK = File.join(OUT, "build", "limine")
STAGE = limine_stage

FileUtils.mkdir_p(CACHE)

tarball = File.join(CACHE, "limine-#{L['version']}.tar.xz")
sig = "#{tarball}.sig"

def download(url, dest)
  tmp = "#{dest}.part"
  FileUtils.rm_f(tmp)
  ok = system("curl", "-fsSL", "--retry", "3", "--retry-delay", "2", "-o", tmp, url)
  Stainless.die("download failed: #{url}") unless ok
  File.rename(tmp, dest)
end

download(L.fetch("source_url"), tarball) unless File.file?(tarball)
actual = sha256(tarball)
if actual != L.fetch("source_sha256")
  die "Limine source checksum mismatch: got #{actual}, lock has #{L['source_sha256']}"
end
log(NAME, "source tarball sha256 verified: #{actual} (#{bytes(tarball)} bytes)")

gpg_result = "not attempted"
if which("gpg")
  key_imported = system("gpg", "--batch", "--quiet", "--keyserver", "hkps://keyserver.ubuntu.com",
                        "--recv-keys", L.fetch("signing_key"),
                        out: File::NULL, err: File::NULL)
  if key_imported
    download(L.fetch("source_sig_url"), sig) unless File.file?(sig)
    verified = system("gpg", "--batch", "--verify", sig, tarball,
                      out: logfile(NAME), err: [:child, :out])
    unless verified
      log(NAME, "GPG signature verification FAILED")
      die "Limine signature verification failed for #{tarball}"
    end
    gpg_result = "verified (key #{L['signing_key']})"
  else
    gpg_result = "key unavailable from keyserver; tarball accepted on pinned sha256 only"
  end
else
  gpg_result = "gpg missing; tarball accepted on pinned sha256 only"
end
log(NAME, "gpg: #{gpg_result}")

if File.file?(File.join(STAGE, "install.ok")) && !ENV["FORCE"]
  log(NAME, "stage already built at #{STAGE}; skipping rebuild (FORCE=1 to rebuild)")
  exit 0
end

FileUtils.rm_rf(WORK)
FileUtils.mkdir_p(WORK)
src = File.join(WORK, "src")
FileUtils.mkdir_p(src)
sh!(NAME, "tar -xJf #{tarball.shellescape} -C #{src.shellescape} --strip-components=1")

# Host toolchain for building Limine: clang + lld + nasm + mtools (for uefi-cd).
%w[clang ld.lld nasm mcopy].each do |t|
  die "required tool missing for Limine build: #{t}" unless which(t)
end

build = File.join(WORK, "build")
FileUtils.mkdir_p(build)
FileUtils.rm_rf(STAGE)
FileUtils.mkdir_p(STAGE)
run!(NAME, [File.join(src, "configure"), "--enable-all", "--prefix=#{STAGE}"], chdir: build)
run!(NAME, ["make", "-j#{Etc.nprocessors rescue 2}"], chdir: build)
run!(NAME, ["make", "install"], chdir: build)

required = %w[limine-bios.sys limine-bios-cd.bin limine-uefi-cd.bin BOOTX64.EFI]
found = required.to_h { |f| [f, Dir.glob(File.join(STAGE, "**", f)).first] }
missing = found.select { |_, v| v.nil? }.keys
die "Limine install incomplete, missing: #{missing.join(', ')}" unless missing.empty?
bin_path = limine_bin
log(NAME, "built Limine #{L['version']} -> #{STAGE} (#{required.map { |f| "#{f}=#{sha256(found[f])[0, 16]}" }.join(' ')}, tool=#{sha256(bin_path)[0, 16]})")

File.write(File.join(STAGE, "install.ok"), JSON.pretty_generate({
  schema: 1,
  limine_version: L["version"],
  source_sha256: actual,
  gpg: gpg_result,
  artifacts: required.to_h { |f| [f, { path: found[f], sha256: sha256(found[f]), bytes: bytes(found[f]) }] },
  host_tool: { path: bin_path, sha256: sha256(bin_path) },
  timestamp_utc: Time.now.utc.strftime("%Y-%m-%dT%H:%M:%SZ")
}) + "\n")
