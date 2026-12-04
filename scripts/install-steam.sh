#!/bin/sh
#
# Install the Steam Linux bootstrap into /emul/linux32/opt/steam and
# prepare the NetBSD-specific workarounds.
#
set -e

HERE=$(cd "$(dirname "$0")" && pwd)
STEAM_ROOT=/emul/linux32/opt/steam
URL=https://repo.steampowered.com/steam/archive/precise/steam_latest.deb

if [ "$(id -u)" != 0 ]; then
	echo "must be root" >&2
	exit 1
fi

if [ ! -d /emul/linux32 ]; then
	echo "/emul/linux32 missing; run scripts/setup-emul.sh first" >&2
	exit 1
fi

for tool in ar tar; do
	command -v "$tool" >/dev/null 2>&1 || {
		echo "required tool not found: $tool" >&2
		exit 1
	}
done

if ! command -v python3 >/dev/null 2>&1; then
	echo "python3 is required (pkgin install python3)" >&2
	exit 1
fi

tmp=$(mktemp -d /tmp/steam-install.XXXXXX)
trap 'rm -rf "$tmp"' EXIT INT TERM

echo "=== downloading Steam launcher"
if command -v curl >/dev/null 2>&1; then
	curl -fL -o "$tmp/steam.deb" "$URL"
elif command -v ftp >/dev/null 2>&1; then
	ftp -Vo "$tmp/steam.deb" "$URL"
else
	echo "need curl or ftp" >&2
	exit 1
fi

echo "=== unpacking launcher"
mkdir -p "$tmp/deb"
(cd "$tmp/deb" && ar x "$tmp/steam.deb")
tar -C "$tmp/deb" -xf "$tmp/deb"/data.tar.*

echo "=== installing bootstrap"
mkdir -p "$STEAM_ROOT"
tar -C "$STEAM_ROOT" -xf \
    "$tmp/deb/usr/lib/steam/bootstraplinux_ubuntu12_32.tar.xz"

# --- 32-bit time() workaround ----------------------------------------------
echo "=== building timefix.so"
cc -m32 -O2 -shared -fPIC -nostdlib -o /emul/linux32/opt/timefix.so \
    "$HERE/timefix.c"
cc -m64 -O2 -shared -fPIC -nostdlib -o /emul/linux32/opt/timefix64.so \
    "$HERE/timefix.c" 2>/dev/null || true

# --- launcher patches -------------------------------------------------------
echo "=== patching steam.sh"
python3 "$HERE/patch-steam-sh.py" "$STEAM_ROOT/steam.sh"

# Force the legacy (scout) client: SteamRT3 needs user namespaces.
touch "$STEAM_ROOT/.steam-disable-steamrt64-client"

# The emulated home is /emul/linux32/root (Linux sees it as /root).
mkdir -p /emul/linux32/root/.steam
ln -sfn /opt/steam /emul/linux32/root/.steam/steam
[ -f /root/.Xauthority ] && \
    cp -p /root/.Xauthority /emul/linux32/root/.Xauthority || true

echo
echo "Steam bootstrap installed in $STEAM_ROOT"
echo "Start it with: scripts/start-steam.sh"
