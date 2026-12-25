# Stainless Linux · Flatpak Boxes adapter.
# Ships offline single-file .flatpak bundles as self-contained boxes: the
# bundle is stored under /opt/flatpak inside the box root so it can be packed,
# verified and restored without network access. A flatpak runtime is not
# required to archive or restore the box.

adapter_parse_package() { return 1; }

adapter_parse_primary() {
  file=$1
  [ -f "$file" ] || die "Flatpak bundle not found: $file"
  base=$(basename "$file")
  base=${base%.flatpak}
  P_NAME=$(printf '%s' "$base" | tr -c 'A-Za-z0-9._+-' '-' | sed 's/^-*//; s/-*$//')
  [ -n "$P_NAME" ] || P_NAME=flatpak-app
  P_VERSION=1.0
  P_DEPS=
}

adapter_extract_package() { die "Flatpak adapter has no package dependencies"; }

adapter_extract_primary() {
  file=$1
  dest=$2
  mkdir -p "$dest/opt/flatpak"
  cp "$file" "$dest/opt/flatpak/$(basename "$file")"
  chmod 0644 "$dest/opt/flatpak/$(basename "$file")"
}
