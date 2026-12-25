#!/bin/sh
# Stainless Linux · user session, started by runit via chpst as stainless.
export HOME=/home/stainless
export USER=stainless
export LOGNAME=stainless
export SHELL=/usr/bin/fish
export PATH=/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin
export DISPLAY=:0
export XDG_RUNTIME_DIR=/run/user/1000
export XDG_SESSION_TYPE=x11
umask 022
mkdir -p "$HOME"
mkdir -p "$XDG_RUNTIME_DIR"
chmod 700 "$XDG_RUNTIME_DIR"

i=0
while [ ! -S /tmp/.X11-unix/X0 ] && [ "$i" -lt 600 ]; do
  sleep 0.1
  i=$((i + 1))
done
if [ ! -S /tmp/.X11-unix/X0 ]; then
  echo "stainless-session: X socket not available" >&2
  exit 1
fi

export DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus"
dbus-daemon --session --address="$DBUS_SESSION_BUS_ADDRESS" --fork >/dev/null 2>&1 || true
sleep 0.3
pipewire > "$XDG_RUNTIME_DIR/pipewire.log" 2>&1 &
sleep 1
wireplumber > "$XDG_RUNTIME_DIR/wireplumber.log" 2>&1 &
xsetroot -name "Stainless Linux" 2>/dev/null || true
if grep -q '^safe_mode=1$' /stainless/snapshots/state/boot-health 2>/dev/null; then
  xsetroot -name "Stainless Linux — safe mode" 2>/dev/null || true
fi
exec dwm > "$XDG_RUNTIME_DIR/dwm.log" 2>&1
