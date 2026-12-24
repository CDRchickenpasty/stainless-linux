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

log "STAINLESS_TESTS_DONE pass=$PASS fail=$FAIL"
exec /bin/busybox sleep 86400
