#!/bin/sh
#
# Mount pseudo-filesystems and load the Linux emulation modules.
# Idempotent; safe to run at boot and manually.
#
set -e

KMODDIR=/stand/$(uname -m)/$(uname -r)/modules

[ "$(id -u)" = 0 ] || { echo "must be root" >&2; exit 1; }

mkdir -p /proc /emul/linux32/proc /emul/linux/proc \
    /emul/linux32/dev /emul/linux/dev

mount_procfs procfs /proc 2>/dev/null || true
mount_procfs -o linux procfs /emul/linux32/proc 2>/dev/null || true
mount_procfs -o linux procfs /emul/linux/proc 2>/dev/null || true
mount_null /dev /emul/linux32/dev 2>/dev/null || true
mount_null /dev /emul/linux/dev 2>/dev/null || true

# compat_linux must be loaded before compat_linux32.
if ! modstat 2>/dev/null | grep -q '^compat_linux '; then
	modload "$KMODDIR/compat_linux/compat_linux.kmod" 2>/dev/null || true
fi
if ! modstat 2>/dev/null | grep -q '^compat_linux32 '; then
	modload "$KMODDIR/compat_linux32/compat_linux32.kmod" 2>/dev/null || true
fi

modstat 2>/dev/null | grep compat_linux || true
