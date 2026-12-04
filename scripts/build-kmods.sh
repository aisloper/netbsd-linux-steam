#!/bin/sh
#
# Fetch NetBSD syssrc (unless already present), apply the compat_linux{32}
# patches from this repository, rebuild the kernel modules and install them.
#
# Usage: build-kmods.sh [--no-load]
#
set -e

HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(cd "$HERE/.." && pwd)
SRC=/usr/src/sys
REL=$(uname -r)
MACH=$(uname -m)
KMODDIR=/stand/$MACH/$REL/modules
LOAD=yes

for arg in "$@"; do
	case "$arg" in
	--no-load) LOAD=no ;;
	-h|--help) sed -n '2,7p' "$0"; exit 0 ;;
	*) echo "unknown option: $arg" >&2; exit 1 ;;
	esac
done

if [ "$(id -u)" != 0 ]; then
	echo "must be root" >&2
	exit 1
fi

case "$(uname -s)/$MACH" in
NetBSD/amd64) ;;
*) echo "this script is for NetBSD/amd64" >&2; exit 1 ;;
esac

if [ ! -d "$SRC" ]; then
	url="https://cdn.netbsd.org/pub/NetBSD/NetBSD-$REL/source/sets/syssrc.tgz"
	echo "=== fetching $url"
	tmp=$(mktemp /tmp/syssrc.XXXXXX)
	if command -v curl >/dev/null 2>&1; then
		curl -fL -o "$tmp" "$url"
	elif command -v ftp >/dev/null 2>&1; then
		ftp -Vo "$tmp" "$url"
	else
		echo "need curl or ftp" >&2
		exit 1
	fi
	echo "=== extracting syssrc"
	tar -C / -xzf "$tmp"
	rm -f "$tmp"
fi

if [ ! -d "$SRC/compat/linux32" ]; then
	echo "syssrc does not look complete ($SRC/compat/linux32 missing)" >&2
	exit 1
fi

echo "=== applying patches"
cp -R "$REPO/patches/netbsd/sys/." "$SRC/"

echo "=== regenerating linux32 syscall tables"
(
	cd "$SRC/compat/linux32/arch/amd64"
	sh "$SRC/kern/makesyscalls.sh" syscalls.conf syscalls.master
)

for m in compat_linux compat_linux32; do
	echo "=== building $m"
	(
		cd "$SRC/modules/$m"
		make clean >/dev/null 2>&1 || true
		make
	)
done

echo "=== installing modules into $KMODDIR"
for m in compat_linux compat_linux32; do
	dir="$KMODDIR/$m"
	mkdir -p "$dir"
	if [ -f "$dir/$m.kmod" ] && [ ! -f "$dir/$m.kmod.orig" ]; then
		cp -p "$dir/$m.kmod" "$dir/$m.kmod.orig"
	fi
	cp -p "$SRC/modules/$m/$m.kmod" "$dir/$m.kmod"
done

if [ "$LOAD" = yes ]; then
	echo "=== loading modules"
	modunload compat_linux32 2>/dev/null || true
	modunload compat_linux 2>/dev/null || true
	modload "$KMODDIR/compat_linux/compat_linux.kmod"
	modload "$KMODDIR/compat_linux32/compat_linux32.kmod"
	modstat | grep compat_linux
fi

echo "done."
