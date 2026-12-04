#!/bin/sh
#
# Build Debian 12 i386/amd64 userlands for NetBSD Linux emulation.
#
# Usage: setup-emul.sh [--no-32] [--no-64]
#
set -e

HERE=$(cd "$(dirname "$0")" && pwd)
SUITE=${DEB_SUITE:-bookworm}
CACHE=${DEB_CACHE:-/var/cache/debroot}
ROOT32=/emul/linux32
ROOT64=/emul/linux

BUILD32=yes
BUILD64=yes
for arg in "$@"; do
	case "$arg" in
	--no-32) BUILD32=no ;;
	--no-64) BUILD64=no ;;
	-h|--help) sed -n '2,8p' "$0"; exit 0 ;;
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

# --- dependencies -----------------------------------------------------------
need_python() {
	if command -v python3 >/dev/null 2>&1; then
		return
	fi
	echo "python3 not found, trying to install it"
	if command -v pkgin >/dev/null 2>&1; then
		pkgin -y install python3
	elif command -v pkg_add >/dev/null 2>&1; then
		pkg_add python3
	else
		echo "install python3 (pkgin install python3) and re-run" >&2
		exit 1
	fi
}
need_python

for tool in ar tar; do
	command -v "$tool" >/dev/null 2>&1 || {
		echo "required tool not found: $tool" >&2
		exit 1
	}
done

# --- rootfs build -----------------------------------------------------------
build_root() {
	arch=$1
	root=$2
	list=$3
	echo "=== building $arch root in $root"
	mkdir -p "$root"
	# shellcheck disable=SC2046
	python3 "$HERE/debroot.py" --suite "$SUITE" --arch "$arch" \
	    --root "$root" --cache "$CACHE" $(cat "$list")
	configure_root "$root"
}

configure_root() {
	root=$1

	mkdir -p "$root/etc/ssl/certs" "$root/proc" "$root/dev" "$root/tmp" \
	    "$root/root" "$root/var/tmp"
	chmod 1777 "$root/tmp" "$root/var/tmp" 2>/dev/null || true

	# Debian merged-usr layout: make /usr/bin, /usr/sbin find the same
	# binaries as /bin, /sbin.  Without this, NetBSD's compat path lookup
	# falls back to the *host* /usr/bin (e.g. uname reports NetBSD and Steam
	# refuses to start).
	mkdir -p "$root/usr/bin" "$root/usr/sbin"
	for d in bin sbin; do
		[ -d "$root/$d" ] || continue
		for f in "$root/$d"/*; do
			[ -e "$f" ] || continue
			b=$(basename "$f")
			[ -e "$root/usr/$d/$b" ] || ln -sf "../../$d/$b" "$root/usr/$d/$b"
		done
	done

	# NetBSD's resolv.conf has no "options" line; glibc needs single-request
	# because the NetBSD compat resolver cannot do the parallel A+AAAA query.
	cp -p /etc/resolv.conf "$root/etc/resolv.conf" 2>/dev/null || \
	    echo "nameserver 10.0.2.3" > "$root/etc/resolv.conf"
	if ! grep -q '^options' "$root/etc/resolv.conf" 2>/dev/null; then
		echo "options single-request" >> "$root/etc/resolv.conf"
	fi

	cat > "$root/etc/nsswitch.conf" <<-EOF
	passwd: files
	group: files
	shadow: files
	hosts: files dns
	networks: files
	protocols: db files
	services: db files
	ethers: db files
	rpc: db files
	netgroup: nis
	EOF

	cat > "$root/etc/gai.conf" <<-EOF
	precedence ::ffff:0:0/96  100
	EOF

	cat > "$root/etc/passwd" <<-EOF
	root:x:0:0:root:/root:/bin/bash
	nobody:x:65534:65534:nobody:/nonexistent:/usr/sbin/nologin
	EOF
	cat > "$root/etc/group" <<-EOF
	root:x:0:
	wheel:x:0:root
	nogroup:x:65534:
	EOF
	cp -p /etc/hosts "$root/etc/hosts" 2>/dev/null || true

	# CA bundle (ca-certificates postinst is not run by debroot)
	cat "$root"/usr/share/ca-certificates/mozilla/*.crt \
	    > "$root/etc/ssl/certs/ca-certificates.crt" 2>/dev/null || true

	# Home for the emulated Steam.  Linux sees this as /root.
	chmod 700 "$root/root" 2>/dev/null || true
	mkdir -p "$root/root/.steam"
}

if [ "$BUILD32" = yes ]; then
	build_root i386 "$ROOT32" "$HERE/packages-i386.txt"
	mkdir -p "$ROOT32/opt"
	ln -sfn /opt/steam "$ROOT32/root/.steam/steam" 2>/dev/null || true
fi

if [ "$BUILD64" = yes ]; then
	build_root amd64 "$ROOT64" "$HERE/packages-amd64.txt"
	mkdir -p "$ROOT64/root"
fi

echo "done. Run scripts/boot-setup.sh as root to mount pseudo-filesystems."
