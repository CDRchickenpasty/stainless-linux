# Stainless Linux · AppImage Boxes adapter.
# Installs an AppImage into its own box: extracts with --appimage-extract when
# the AppImage runtime supports it, otherwise keeps the AppImage as an opaque
# executable payload inside the box root. Either form packs/restores offline.

adapter_parse_package() { return 1; }

adapter_parse_primary() {
  file=$1
  [ -f "$file" ] || die "AppImage not found: $file"
  base=$(basename "$file")
  base=${base%.AppImage}
  base=${base%.appimage}
  candidate_name=${base%-*}
  candidate_ver=${base##*-}
  case "$candidate_ver" in
    [0-9]*.[0-9]*)
      P_NAME=$candidate_name
      P_VERSION=$candidate_ver
      ;;
    *)
      P_NAME=$base
      P_VERSION=1.0
      ;;
  esac
  P_DEPS=
}

adapter_extract_package() { die "AppImage adapter has no package dependencies"; }

adapter_extract_primary() {
  file=$1
  dest=$2
  mkdir -p "$dest"
  tmp=$(mktemp -d)
  cp "$file" "$tmp/appimage"
  chmod 0755 "$tmp/appimage"
  extracted=0
  if (cd "$tmp" && ./appimage --appimage-extract >/dev/null 2>&1) \
     && [ -d "$tmp/squashfs-root" ] && [ -n "$(ls -A "$tmp/squashfs-root" 2>/dev/null)" ]; then
    cp -a "$tmp/squashfs-root/." "$dest/"
    extracted=1
  fi
  if [ "$extracted" = 0 ]; then
    mkdir -p "$dest/opt/apps/$P_NAME"
    cp "$file" "$dest/opt/apps/$P_NAME/$(basename "$file")"
    chmod 0755 "$dest/opt/apps/$P_NAME/$(basename "$file")"
  fi
  rm -rf "$tmp"
}
