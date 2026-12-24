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
mkdir -p "$XDG_RUNTIME_DIR"
chmod 700 "$XDG_RUNTIME_DIR"

i=0
while [ ! -S /tmp/.X11-unix/X0 ] && [ "$i" -lt 300 ]; do
  sleep 0.1
  i=$((i + 1))
done

export DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus"
dbus-daemon --session --address="$DBUS_SESSION_BUS_ADDRESS" --fork >/dev/null 2>&1 || true
sleep 0.2
pipewire > /run/user/1000/pipewire.log 2>&1 &
wireplumber > /run/user/1000/wireplumber.log 2>&1 &
xsetroot -name "Stainless Linux" 2>/dev/null || true
exec dwm > /run/user/1000/dwm.log 2>&1
