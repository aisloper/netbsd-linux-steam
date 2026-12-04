#!/bin/sh
#
# Launch the emulated Steam client.
#
# Requirements: X display in $DISPLAY (default :0), Xauthority readable
# by the emulated root user.
#
set -e

HERE=$(cd "$(dirname "$0")" && pwd)
STEAM_ROOT=/emul/linux32/opt/steam
DISPLAY=${DISPLAY:-:0}

if [ "$(id -u)" != 0 ]; then
	echo "must be root (the emulated home is /emul/linux32/root)" >&2
	exit 1
fi

[ -x "$STEAM_ROOT/steam.sh" ] || {
	echo "$STEAM_ROOT/steam.sh not found; run scripts/install-steam.sh" >&2
	exit 1
}

"$HERE/boot-setup.sh" >/dev/null

if [ ! -f /emul/linux32/opt/timefix.so ]; then
	echo "=== building timefix.so"
	cc -m32 -O2 -shared -fPIC -nostdlib -o /emul/linux32/opt/timefix.so \
	    "$HERE/timefix.c"
fi

python3 "$HERE/patch-steam-sh.py" "$STEAM_ROOT/steam.sh" >/dev/null
touch "$STEAM_ROOT/.steam-disable-steamrt64-client"

# X cookie: Linux resolves /root to /emul/linux32/root.
if [ -f /root/.Xauthority ]; then
	cp -p /root/.Xauthority /emul/linux32/root/.Xauthority
fi

# Optionally relax X access control for local clients (needed when the
# cookie cannot be used, e.g. xdm auth files with expired time offsets).
# Set STEAM_XHOST=1 to enable.
if [ "${STEAM_XHOST:-0}" = 1 ] && command -v xhost >/dev/null 2>&1; then
	DISPLAY=$DISPLAY XAUTHORITY=/root/.Xauthority xhost + >/dev/null 2>&1 || true
fi

export DISPLAY
export HOME=/root
export XAUTHORITY=/root/.Xauthority
export LANG=${LANG:-C.UTF-8}
export STEAM_RUNTIME=${STEAM_RUNTIME:-0}
export LD_PRELOAD="/emul/linux32/opt/timefix.so"

echo "=== starting Steam (STEAM_RUNTIME=$STEAM_RUNTIME, DISPLAY=$DISPLAY)"
exec /emul/linux32/bin/bash -c \
    "cd /opt/steam && exec ./steam.sh -cef-disable-gpu -no-cef-sandbox $*"
