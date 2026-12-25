# Stainless Linux · APT/dpkg Boxes adapter.
# Local .deb packages are inspected with dpkg-deb and unpacked into separate
# box/shared roots; dependency resolution is done by the store CLI.

parse_depends_field() {
  {
    printf '%s' "$1" | tr '\n' ' ' | tr ',' '\n'
    printf '\n'
  } | while IFS= read -r clause; do
    alt=${clause%%|*}
    name=$(printf '%s' "$alt" | sed 's/([^)]*)//g; s/\[[^]]*\]//g; s/[[:space:]]//g; s/:.*$//')
    case "$name" in
      ''|*[!A-Za-z0-9._+-]*) ;;
      *) printf '%s\n' "$name" ;;
    esac
  done
}

adapter_parse_package() {
  deb=$1
  [ -f "$deb" ] || return 1
  PKG_NAME=$(dpkg-deb -f "$deb" Package 2>/dev/null | head -n 1)
  [ -n "$PKG_NAME" ] || return 1
  PKG_VERSION=$(dpkg-deb -f "$deb" Version 2>/dev/null | head -n 1)
  [ -n "$PKG_VERSION" ] || PKG_VERSION=0
  deps_raw=$(dpkg-deb -f "$deb" Depends 2>/dev/null || true)
  PKG_DEPS=$(parse_depends_field "$deps_raw" | tr '\n' ' ' | sed 's/[[:space:]]*$//')
  return 0
}

adapter_parse_primary() {
  adapter_parse_package "$1" || { echo "stainless-store: not a valid .deb package: $1" >&2; exit 1; }
  P_NAME=$PKG_NAME
  P_VERSION=$PKG_VERSION
  P_DEPS=$PKG_DEPS
}

adapter_extract_package() {
  deb=$1
  dest=$2
  mkdir -p "$dest"
  dpkg-deb -x "$deb" "$dest" || die "dpkg-deb failed to extract $deb"
}

adapter_extract_primary() {
  adapter_extract_package "$1" "$2"
}
