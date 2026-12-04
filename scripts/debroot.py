#!/usr/bin/env python3
"""
Minimal debootstrap replacement: download Debian .deb files for a package
list, resolve Depends/Pre-Depends recursively and extract them into a root.

Designed for NetBSD (works without dpkg). Requires ar + tar.

Usage:
  debroot.py --suite bookworm --arch i386 --root /emul/linux32 \
             --cache /var/cache/debroot pkg1 pkg2 ...

Dependencies are resolved against the same architecture index. Virtual and
unknown dependencies are skipped (with a warning) instead of failing, which
is good enough for a runtime root.
"""

import argparse
import lzma
import os
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.request

MIRROR = os.environ.get("DEBIAN_MIRROR", "https://deb.debian.org/debian")


def download(url, path):
    if os.path.exists(path) and os.path.getsize(path) > 0:
        return
    print("get", url, file=sys.stderr)
    urllib.request.urlretrieve(url, path)


def load_index(suite, arch, cache):
    path = os.path.join(cache, f"Packages-{suite}-{arch}.xz")
    url = f"{MIRROR}/dists/{suite}/main/binary-{arch}/Packages.xz"
    download(url, path)
    data = lzma.open(path, "rt", encoding="utf-8", errors="replace").read()
    index = {}
    cur = {}
    for line in data.split("\n"):
        if not line.strip():
            if "Package" in cur:
                index[cur["Package"]] = cur
            cur = {}
            continue
        if line[0] in " \t":
            continue
        if ":" in line:
            k, v = line.split(":", 1)
            cur[k] = v.strip()
    if "Package" in cur:
        index[cur["Package"]] = cur
    return index


def deps_of(pkg):
    out = []
    for field in ("Pre-Depends", "Depends"):
        for part in pkg.get(field, "").split(","):
            part = part.strip()
            if not part:
                continue
            alt = part.split("|")[0].strip()
            alt = re.sub(r"\s*\(.*\)", "", alt)
            alt = alt.split(":")[0].strip()
            out.append(alt)
    return out


def resolve(index, wanted):
    seen, stack, missing = set(), list(wanted), set()
    while stack:
        name = stack.pop()
        if not name or name in seen:
            continue
        if name not in index:
            missing.add(name)
            continue
        seen.add(name)
        for d in deps_of(index[name]):
            if d not in seen:
                stack.append(d)
    return seen, missing


def extract_deb(deb, root):
    tmp = tempfile.mkdtemp(prefix="debroot.")
    try:
        subprocess.run(["ar", "x", deb], cwd=tmp, check=True,
                       stdout=subprocess.DEVNULL)
        members = [f for f in os.listdir(tmp) if f.startswith("data.tar")]
        if not members:
            raise RuntimeError(f"no data.tar in {deb}")
        subprocess.run(["tar", "xf", members[0], "-C", root],
                       cwd=tmp, check=True)
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--suite", default="bookworm")
    ap.add_argument("--arch", default="i386")
    ap.add_argument("--root", required=True)
    ap.add_argument("--cache", default="/var/cache/debroot")
    ap.add_argument("packages", nargs="+")
    args = ap.parse_args()

    os.makedirs(args.root, exist_ok=True)
    os.makedirs(args.cache, exist_ok=True)

    index = load_index(args.suite, args.arch, args.cache)
    needed, missing = resolve(index, args.packages)
    if missing:
        print("warning: skipped virtual/unknown deps:", " ".join(sorted(missing)),
              file=sys.stderr)

    for name in sorted(needed):
        pkg = index[name]
        filename = pkg["Filename"]
        url = f"{MIRROR}/{filename}"
        local = os.path.join(args.cache, os.path.basename(filename))
        download(url, local)
        extract_deb(local, args.root)

    print(f"extracted {len(needed)} packages into {args.root}")


if __name__ == "__main__":
    main()
