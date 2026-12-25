#!/bin/sh
# Stainless Linux · Phase 1 in-guest functional tests.
# Runs as root under runit after the readiness service has signed off.
# Every result line is produced inside the guest (STAINLESS_TEST ...).
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export PATH
export DISPLAY=:0
RUN=/usr/local/bin/stainless-run
PASS=0
FAIL=0
log() { printf 'STAINLESS_TEST %s\n' "$*"; }
ok() { PASS=$((PASS + 1)); log "$1=PASS"; }
bad() { FAIL=$((FAIL + 1)); log "$1=FAIL $2"; }
running() {
  for f in /proc/[0-9]*/comm; do
    c=$(cat "$f" 2>/dev/null) || continue
    [ "$c" = "$1" ] && return 0
  done
  return 1
}
killall_q() {
  for n in "$@"; do /bin/busybox killall "$n" >/dev/null 2>&1 || true; done
}

i=0
while [ ! -f /run/stainless-ready ] && [ "$i" -lt 1800 ]; do
  sleep 0.1
  i=$((i + 1))
done

# --- Phase 2 recovery state (set by the initramfs before this boot) -----------
state_get() {
  sed -n "s/^$1=//p" /stainless/snapshots/state/boot-health 2>/dev/null | head -n 1
}
if [ "$(state_get auto_rolled_back)" = "1" ]; then
  if [ "$(cat /stainless/config/rollback-probe 2>/dev/null)" = "good" ] \
     && [ "$(cat /stainless/appdata/rollback-probe 2>/dev/null)" = "good-app" ] \
     && [ ! -e /stainless/config/system.stainless ]; then
    ok recovery_auto_rollback
  else
    bad recovery_auto_rollback "automatic rollback did not restore the snapshot pair"
  fi
fi
if [ "$(state_get safe_mode)" = "1" ]; then
  if [ "$(cat /stainless/config/rollback-probe 2>/dev/null)" = "bad" ]; then
    ok recovery_safe_mode
    ok recovery_safe_mode_preserved
  else
    bad recovery_safe_mode "safe mode changed config before manual restore"
  fi
fi

# --- core session checks -----------------------------------------------------
if xdpyinfo >/dev/null 2>&1; then ok x11; else bad x11 "xdpyinfo failed"; fi
if xprop -root _NET_SUPPORTING_WM_CHECK 2>/dev/null | grep -q 'window id'; then ok wm; else bad wm "no EWMH check window"; fi
if fish -c 'echo fish-ok' 2>/dev/null | grep -q fish-ok; then ok fish; else bad fish "fish -c failed"; fi
if running pipewire && running wireplumber; then ok audio; else bad audio "pipewire/wireplumber not running"; fi
if ip -o -4 addr show scope global 2>/dev/null | grep -q inet; then ok network; else bad network "no IPv4 address"; fi

# --- Pelican: window, input via XTEST, floating default + tiling toggle ------
$RUN pelican >/tmp/pelican.log 2>&1 &
PW=
j=0
while [ "$j" -lt 150 ]; do
  PW=$(xdotool search --class Pelican 2>/dev/null | head -n 1)
  [ -n "$PW" ] && break
  sleep 0.1
  j=$((j + 1))
done
if [ -n "$PW" ]; then
  sleep 1.5
  xdotool windowfocus "$PW" 2>/dev/null
  eval "$(xdotool getwindowgeometry --shell "$PW" 2>/dev/null)"
  W_FLOAT=${WIDTH:-}
  TYPED=0
  k=0
  while [ "$k" -lt 4 ]; do
    rm -f /tmp/pelican_proof
    xdotool windowfocus "$PW" 2>/dev/null
    sleep 0.2
    xdotool type --delay 30 'echo PELICAN_OK > /tmp/pelican_proof' 2>/dev/null
    xdotool key Return 2>/dev/null
    sleep 1
    if [ "$(cat /tmp/pelican_proof 2>/dev/null)" = "PELICAN_OK" ]; then
      TYPED=1
      break
    fi
    k=$((k + 1))
  done
  if [ "$TYPED" = 1 ]; then ok pelican_input; else bad pelican_input "typed command did not run"; fi

  xdotool windowfocus "$PW" 2>/dev/null
  xdotool key alt+t 2>/dev/null
  sleep 0.6
  eval "$(xdotool getwindowgeometry --shell "$PW" 2>/dev/null)"
  W_TILE=${WIDTH:-}
  xdotool key alt+f 2>/dev/null
  sleep 0.6
  eval "$(xdotool getwindowgeometry --shell "$PW" 2>/dev/null)"
  W_BACK=${WIDTH:-}
  if [ -n "$W_FLOAT" ] && [ -n "$W_TILE" ] && [ "$W_TILE" != "$W_FLOAT" ] \
     && [ "$W_TILE" -gt "$W_FLOAT" ]; then
    ok layout
    log "layout floating_width=$W_FLOAT tiled_width=$W_TILE back_width=$W_BACK"
  else
    bad layout "floating=$W_FLOAT tiled=$W_TILE back=$W_BACK"
  fi
else
  bad pelican_window "no Pelican window"
fi

# --- Narwhal: window, title, keyboard navigation into a subdirectory ---------
rm -rf /tmp/narwhal-test
mkdir -p /tmp/narwhal-test/alpha
touch /tmp/narwhal-test/alpha/hello.txt
$RUN narwhal /tmp/narwhal-test >/tmp/narwhal.log 2>&1 &
NW=
j=0
while [ "$j" -lt 150 ]; do
  NW=$(xdotool search --class Narwhal 2>/dev/null | head -n 1)
  [ -n "$NW" ] && break
  sleep 0.1
  j=$((j + 1))
done
if [ -n "$NW" ]; then
  sleep 0.6
  T0=$(xdotool getwindowname "$NW" 2>/dev/null)
  xdotool windowfocus "$NW" 2>/dev/null
  sleep 0.3
  xdotool key Down 2>/dev/null
  sleep 0.2
  xdotool key Return 2>/dev/null
  sleep 0.8
  T1=$(xdotool getwindowname "$NW" 2>/dev/null)
  case "$T0" in
    *narwhal-test*) A=1 ;;
    *) A=0 ;;
  esac
  case "$T1" in
    */alpha*) B=1 ;;
    *) B=0 ;;
  esac
  if [ "$A" = 1 ] && [ "$B" = 1 ]; then ok narwhal; else bad narwhal "title0=$T0 title1=$T1"; fi
else
  bad narwhal "no Narwhal window"
fi

# --- Firefox ESR: launch under X11 and wait for a mapped window --------------
MOZ_DISABLE_CONTENT_SANDBOX=1 $RUN firefox-esr --no-remote about:blank >/tmp/firefox.log 2>&1 &
FF_START=$(date +%s)
FFOK=0
j=0
while [ "$j" -lt 600 ]; do
  if xdotool search --onlyvisible --class firefox 2>/dev/null | grep -q .; then
    FFOK=1
    break
  fi
  sleep 0.2
  j=$((j + 1))
done
FF_SECS=$(( $(date +%s) - FF_START ))
if [ "$FFOK" = 1 ]; then ok firefox; log "firefox_window_seconds=$FF_SECS"; else bad firefox "no window after ${FF_SECS}s"; fi

killall_q firefox-esr firefox firefox-bin pelican narwhal
sleep 0.5

# --- Boxes and Snapshots desktop apps: windows map under X11 -----------------
for APPSPEC in "stainless-boxes:StainlessBoxes:boxes_gui" "stainless-snapshots:StainlessSnapshots:snapshots_gui"; do
  APPBIN=${APPSPEC%%:*}
  REST=${APPSPEC#*:}
  APPCLASS=${REST%%:*}
  APPTEST=${REST#*:}
  if [ -x "/usr/local/bin/$APPBIN" ]; then
    $RUN "$APPBIN" >/tmp/$APPBIN.log 2>&1 &
    APP_PID=$!
    AW=
    j=0
    while [ "$j" -lt 100 ]; do
      AW=$(xdotool search --class "$APPCLASS" 2>/dev/null | head -n 1)
      [ -n "$AW" ] && break
      sleep 0.1
      j=$((j + 1))
    done
    if [ -n "$AW" ]; then ok "$APPTEST"; else bad "$APPTEST" "no $APPCLASS window"; fi
    kill "$APP_PID" 2>/dev/null || true
    sleep 0.2
  else
    bad "$APPTEST" "$APPBIN missing"
  fi
done

# --- GLX client under the GLX/DRI-disabled Xorg (T-P1-16) --------------------
if [ -x /usr/local/bin/glxprobe ]; then
  GOUT=$($RUN /usr/local/bin/glxprobe 2>&1)
  GRC=$?
  case "$GOUT" in
    *libgl=loaded*glx=absent*) GOK=1 ;;
    *) GOK=0 ;;
  esac
  log "glx_client_output=$(printf '%s' "$GOUT" | tr '\n' ';') rc=$GRC"
  if [ "$GRC" = 0 ] && [ "$GOK" = 1 ]; then ok glx_client; else bad glx_client "rc=$GRC output=$GOUT"; fi
else
  bad glx_client "glxprobe missing"
fi

# --- systemd-expecting postinst under runit (T-P1-11) ------------------------
# Records what happens; the systemd/runit gap is NOT closed by this test.
PROBE=/var/lib/dpkg/info/stainless-systemd-probe.postinst
if [ -x "$PROBE" ]; then
  SOUT=$("$PROBE" 2>&1)
  SRC=$?
  printf '%s\n' "$SOUT" | sed 's/^/STAINLESS_SYSTEMD_PROBE /'
  ok systemd_postinst
  log "systemd_postinst_rc=$SRC recorded=1 gap_closed=0"
else
  bad systemd_postinst "probe postinst missing"
fi

# --- writable data subvolumes (as stainless) ---------------------------------
if $RUN sh -c 'echo ok > /home/stainless/home-probe' 2>/dev/null \
   && $RUN sh -c 'echo ok > /stainless/appdata/appdata-probe' 2>/dev/null; then
  ok data_writable
else
  bad data_writable "home/appdata write failed"
fi

# --- Phase 2 transactions: snapshot, manifest, restore, sentinel -------------
TXN=/usr/local/bin/stainless-txn
if [ -x "$TXN" ]; then
  rm -f /stainless/config/txn-extra /stainless/appdata/txn-extra
  printf 'good\n' > /stainless/config/rollback-probe
  printf 'good-app\n' > /stainless/appdata/rollback-probe
  printf 'sentinel-keep\n' > /home/stainless/recovery-sentinel.txt
  TID=$($TXN begin selftest-transaction 2>/dev/null || true)
  printf 'bad\n' > /stainless/config/rollback-probe
  printf 'bad-app\n' > /stainless/appdata/rollback-probe
  printf 'after\n' > /stainless/config/txn-extra
  printf 'after-app\n' > /stainless/appdata/txn-extra
  $TXN commit selftest-transaction >/dev/null 2>&1 || true
  SDIR=/stainless/snapshots/transactions/$TID
  if [ -n "$TID" ] && [ -f "$SDIR/config/rollback-probe" ] \
     && [ "$(cat "$SDIR/config/rollback-probe" 2>/dev/null)" = "good" ] \
     && [ "$(cat "$SDIR/appdata/rollback-probe" 2>/dev/null)" = "good-app" ] \
     && [ ! -e "$SDIR/config/txn-extra" ] && [ ! -e "$SDIR/appdata/txn-extra" ]; then
    ok recovery_snapshot_pair
  else
    bad recovery_snapshot_pair "id=$TID snapshot did not capture pre-change state"
  fi
  if [ -n "$TID" ] && [ -f "$SDIR/manifest.json" ] \
     && grep -q '"status": "committed"' "$SDIR/manifest.json" \
     && grep -q "\"transaction\": \"$TID\"" "$SDIR/manifest.json" \
     && grep -q "commit $TID" /stainless/snapshots/state/journal.log; then
    ok recovery_manifest
  else
    bad recovery_manifest "manifest/journal missing for id=$TID"
  fi
  if [ -n "$TID" ] && $TXN restore "$TID" >/dev/null 2>&1 \
     && [ "$(cat /stainless/config/rollback-probe 2>/dev/null)" = "good" ] \
     && [ "$(cat /stainless/appdata/rollback-probe 2>/dev/null)" = "good-app" ] \
     && [ ! -e /stainless/config/txn-extra ] && [ ! -e /stainless/appdata/txn-extra ]; then
    ok recovery_restore
  else
    bad recovery_restore "restore did not revert config/appdata"
  fi
  if [ "$(cat /home/stainless/recovery-sentinel.txt 2>/dev/null)" = "sentinel-keep" ]; then
    ok recovery_sentinel
  else
    bad recovery_sentinel "sentinel document was not preserved"
  fi
else
  bad recovery_snapshot_pair "stainless-txn CLI missing"
  bad recovery_manifest "stainless-txn CLI missing"
  bad recovery_restore "stainless-txn CLI missing"
  bad recovery_sentinel "stainless-txn CLI missing"
fi

# --- Boxes store: APT/dpkg, adapters, offline round-trip, refcounts ----------
STORE=/usr/local/bin/stainless-store
if [ -x "$STORE" ] && command -v dpkg-deb >/dev/null 2>&1; then
  SROOT=/tmp/stainless-store-selftest
  FIX=/tmp/stainless-store-fixtures
  rm -rf "$SROOT" "$FIX"
  mkdir -p "$FIX"
  export STAINLESS_STORE_ROOT="$SROOT"
  scmd() { "$STORE" "$@"; }
  make_fixture_deb() {
    name=$1
    version=$2
    depends=$3
    relpath=$4
    content=$5
    d="$FIX/$name-$version"
    mkdir -p "$d/DEBIAN" "$(dirname "$d/$relpath")"
    {
      echo "Package: $name"
      echo "Version: $version"
      echo "Architecture: all"
      echo "Maintainer: Stainless Linux <root@localhost>"
      if [ -n "$depends" ]; then echo "Depends: $depends"; fi
      echo "Description: Stainless Boxes guest fixture $name $version"
    } > "$d/DEBIAN/control"
    printf '%s\n' "$content" > "$d/$relpath"
    dpkg-deb --build "$d" "$FIX/$name-$version.deb" >/dev/null 2>&1
  }
  FIXOK=1
  make_fixture_deb libshared 1.0 "" usr/lib/libshared/shared.txt "shared-v1" || FIXOK=0
  make_fixture_deb app-a 1.0 "libshared" usr/bin/app-a "app-a-v1" || FIXOK=0
  make_fixture_deb app-a 1.1 "libshared" usr/bin/app-a "app-a-v11" || FIXOK=0
  make_fixture_deb app-b 1.0 "libshared" usr/bin/app-b "app-b-v1" || FIXOK=0
  if [ "$FIXOK" = 1 ] \
     && scmd install --adapter apt "$FIX/app-a-1.0.deb" "$FIX/libshared-1.0.deb" >/dev/null 2>&1 \
     && [ -f "$SROOT/boxes/app-a/root/usr/bin/app-a" ] \
     && grep -q 'shared-v1' "$SROOT/shared/libshared/root/usr/lib/libshared/shared.txt" \
     && [ "$(cat "$SROOT/shared/libshared/refs" 2>/dev/null)" = "1" ] \
     && scmd list 2>/dev/null | grep -q 'box=app-a adapter=apt version=1.0 deps=libshared'; then
    ok boxes_apt_install
  else
    bad boxes_apt_install "APT/dpkg adapter install or dependency resolution failed"
  fi
  if scmd install "$FIX/app-b-1.0.deb" >/dev/null 2>&1 \
     && [ -f "$SROOT/boxes/app-b/root/usr/bin/app-b" ] \
     && [ -f "$SROOT/boxes/app-a/root/usr/bin/app-a" ] \
     && [ ! -e "$SROOT/boxes/app-b/root/usr/bin/app-a" ] \
     && [ "$(cat "$SROOT/shared/libshared/refs" 2>/dev/null)" = "2" ]; then
    ok boxes_separate
  else
    bad boxes_separate "separate box roots or shared dependency reuse failed"
  fi
  BUNDLE=$SROOT/bundles/app-a-1.0.box
  if scmd put-away app-a >/dev/null 2>&1 \
     && [ -f "$BUNDLE" ] && [ -f "$BUNDLE.sha256" ] \
     && [ ! -e "$SROOT/boxes/app-a" ] \
     && [ -d "$SROOT/shared/libshared" ] \
     && [ "$(cat "$SROOT/shared/libshared/refs" 2>/dev/null)" = "1" ]; then
    ok boxes_put_away
  else
    bad boxes_put_away "put-away did not pack/remove box or keep shared dep"
  fi
  if scmd verify "$BUNDLE" >/dev/null 2>&1; then
    cp "$BUNDLE" "$FIX/tampered.box"
    cp "$BUNDLE.sha256" "$FIX/tampered.box.sha256"
    printf 'tamper\n' >> "$FIX/tampered.box"
    if scmd verify "$FIX/tampered.box" >/dev/null 2>&1; then
      bad boxes_verify "tampered bundle unexpectedly verified"
    else
      ok boxes_verify
    fi
  else
    bad boxes_verify "valid bundle failed verification"
  fi
  if scmd remove app-b >/dev/null 2>&1 \
     && [ ! -e "$SROOT/shared/libshared" ] \
     && [ ! -e "$SROOT/boxes/app-b" ]; then
    ok boxes_shared_dep_refcount
  else
    bad boxes_shared_dep_refcount "shared dependency not removed at refs=0"
  fi
  if scmd restore "$BUNDLE" >/dev/null 2>&1 \
     && [ "$(cat "$SROOT/boxes/app-a/root/usr/bin/app-a" 2>/dev/null)" = "app-a-v1" ] \
     && [ "$(cat "$SROOT/shared/libshared/refs" 2>/dev/null)" = "1" ] \
     && grep -q 'shared-v1' "$SROOT/shared/libshared/root/usr/lib/libshared/shared.txt"; then
    ok boxes_restore
  else
    bad boxes_restore "offline restore did not rebuild box and shared dep"
  fi
  cat > "$FIX/demo-app-1.2.AppImage" <<'EOF'
#!/bin/sh
if [ "$1" = "--appimage-extract" ]; then
  mkdir -p squashfs-root
  printf 'AppRun demo\n' > squashfs-root/AppRun
  printf 'demo-payload\n' > squashfs-root/demo.txt
  exit 0
fi
exit 0
EOF
  chmod 0755 "$FIX/demo-app-1.2.AppImage"
  printf 'flatpak-demo-bundle\n' > "$FIX/demo.flatpak"
  if scmd install "$FIX/demo-app-1.2.AppImage" >/dev/null 2>&1 \
     && scmd list 2>/dev/null | grep -q 'box=demo-app adapter=appimage version=1.2' \
     && { [ -f "$SROOT/boxes/demo-app/root/AppRun" ] || [ -f "$SROOT/boxes/demo-app/root/opt/apps/demo-app/demo-app-1.2.AppImage" ]; } \
     && scmd install "$FIX/demo.flatpak" >/dev/null 2>&1 \
     && [ -f "$SROOT/boxes/demo/root/opt/flatpak/demo.flatpak" ] \
     && scmd list 2>/dev/null | grep -q 'box=demo adapter=flatpak'; then
    ok boxes_adapters
  else
    bad boxes_adapters "AppImage or Flatpak adapter failed"
  fi
  UOK=1
  case "$(scmd updates status 2>/dev/null)" in *updates=manual*) ;; *) UOK=0 ;; esac
  scmd update app-a "$FIX/app-a-1.1.deb" >/dev/null 2>&1 || UOK=0
  [ "$(cat "$SROOT/boxes/app-a/root/usr/bin/app-a" 2>/dev/null)" = "app-a-v11" ] || UOK=0
  grep -q '^version=1.1$' "$SROOT/boxes/app-a/manifest" 2>/dev/null || UOK=0
  [ "$(cat "$SROOT/shared/libshared/refs" 2>/dev/null)" = "1" ] || UOK=0
  scmd put-away app-a >/dev/null 2>&1 || UOK=0
  NEWBUNDLE=$SROOT/bundles/app-a-1.1.box
  [ -f "$NEWBUNDLE" ] || UOK=0
  if [ -f "$NEWBUNDLE" ]; then
    cp "$NEWBUNDLE" "$SROOT/incoming/app-a-1.1.box"
    cp "$NEWBUNDLE.sha256" "$SROOT/incoming/app-a-1.1.box.sha256"
  fi
  scmd updates auto >/dev/null 2>&1 || UOK=0
  [ ! -e "$SROOT/boxes/app-a" ] || UOK=0
  scmd updates mode automatic >/dev/null 2>&1 || UOK=0
  [ ! -e /stainless/config/system.stainless ] || UOK=0
  scmd updates auto >/dev/null 2>&1 || UOK=0
  [ "$(cat "$SROOT/boxes/app-a/root/usr/bin/app-a" 2>/dev/null)" = "app-a-v11" ] || UOK=0
  case "$(scmd updates status 2>/dev/null)" in *updates=automatic*) ;; *) UOK=0 ;; esac
  if [ "$UOK" = 1 ]; then
    ok boxes_updates_default_switch
  else
    bad boxes_updates_default_switch "update mode/switch behavior failed"
  fi
  rm -rf "$SROOT" "$FIX"
  unset STAINLESS_STORE_ROOT
else
  bad boxes_apt_install "store CLI or dpkg-deb missing"
  bad boxes_separate "store CLI or dpkg-deb missing"
  bad boxes_put_away "store CLI or dpkg-deb missing"
  bad boxes_verify "store CLI or dpkg-deb missing"
  bad boxes_shared_dep_refcount "store CLI or dpkg-deb missing"
  bad boxes_restore "store CLI or dpkg-deb missing"
  bad boxes_adapters "store CLI or dpkg-deb missing"
  bad boxes_updates_default_switch "store CLI or dpkg-deb missing"
fi

# --- persistent configuration across reboot ----------------------------------
TOKEN=stainless-persist-ok-1
if [ -f /stainless/config/persist-token ]; then
  VAL=$(cat /stainless/config/persist-token)
  log "STAINLESS_PERSIST mode=verify token=$VAL"
else
  printf '%s\n' "$TOKEN" > /stainless/config/persist-token
  sync
  log "STAINLESS_PERSIST mode=write token=$TOKEN"
fi

if [ "$FAIL" = 0 ] && [ -x "$TXN" ]; then
  $TXN mark-healthy >/dev/null 2>&1 || true
fi
log "STAINLESS_TESTS_DONE pass=$PASS fail=$FAIL"
exec /bin/busybox sleep 86400
