#!/bin/sh
#
# One-shot installer for the NetBSD Linux-emulation Steam experiment.
#
# Usage: setup.sh [--no-kernel] [--no-emul] [--no-steam] [--no-boothook]
#
set -e

HERE=$(cd "$(dirname "$0")" && pwd)
DO_KERNEL=yes
DO_EMUL=yes
DO_STEAM=yes
DO_BOOTHOOK=yes

for arg in "$@"; do
	case "$arg" in
	--no-kernel) DO_KERNEL=no ;;
	--no-emul) DO_EMUL=no ;;
	--no-steam) DO_STEAM=no ;;
	--no-boothook) DO_BOOTHOOK=no ;;
	-h|--help) sed -n '2,6p' "$0"; exit 0 ;;
	*) echo "unknown option: $arg" >&2; exit 1 ;;
	esac
done

if [ "$(id -u)" != 0 ]; then
	echo "must be root" >&2
	exit 1
fi

case "$(uname -s)/$(uname -m)" in
NetBSD/amd64) ;;
*) echo "this script is for NetBSD/amd64" >&2; exit 1 ;;
esac

echo "== NetBSD $(uname -r) / $(uname -m)"

if [ "$DO_KERNEL" = yes ]; then
	"$HERE/build-kmods.sh"
fi

if [ "$DO_EMUL" = yes ]; then
	"$HERE/setup-emul.sh"
fi

if [ "$DO_STEAM" = yes ]; then
	"$HERE/install-steam.sh"
fi

if [ "$DO_BOOTHOOK" = yes ]; then
	hook="$HERE/boot-setup.sh"
	if [ -f /etc/rc.local ] && grep -q "netbsd-linux-steam" /etc/rc.local; then
		echo "== boot hook already present in /etc/rc.local"
	else
		echo "== adding boot hook to /etc/rc.local"
		{
			echo "# netbsd-linux-steam: linux emulation setup"
			echo "$hook >/dev/null 2>&1 || true"
		} >> /etc/rc.local
	fi
fi

cat <<EOF

Done.

  start Steam:  $HERE/start-steam.sh
  logs:         /emul/linux32/opt/steam/logs/
  modules:      /stand/\$(uname -m)/\$(uname -r)/modules/compat_linux*/

If something breaks after a kernel module update, the original modules
are kept next to the installed ones as *.kmod.orig.
EOF
