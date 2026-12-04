#!/usr/bin/env python3
"""
Neutralise the checks in the Steam launcher script that are fatal or
misleading under NetBSD Linux emulation:

  * show_message()            -- uses zenity/xterm; may abort on missing
                                 gdk-pixbuf loaders and block startup
  * get_missing_libraries()   -- uses ldd and reports false positives
  * check_requirements()      -- refuses to start without user namespaces
                                 (bubblewrap), which NetBSD does not have

Steam overwrites steam.sh on updates, so run this before every launch
(scripts/start-steam.sh does that).

Usage: patch-steam-sh.py /emul/linux32/opt/steam/steam.sh
"""

import re
import sys
import tempfile
import os

FUNCS = ("show_message", "get_missing_libraries", "check_requirements")


def patch(text, func):
    # Match "function name()\n{" and inject "return 0" unless present.
    pat = re.compile(
        r"(function\s+" + re.escape(func) + r"\s*\(\s*\)\s*\n\{\n)(?!\s*return 0)",
        re.M,
    )
    if not pat.search(text):
        return text, False
    return pat.sub(lambda m: m.group(1) + "\treturn 0\n", text, count=1), True


def main():
    if len(sys.argv) != 2:
        print(__doc__, file=sys.stderr)
        return 2

    path = sys.argv[1]
    with open(path, "r", encoding="utf-8", errors="surrogateescape") as f:
        text = f.read()

    changed = []
    for fn in FUNCS:
        text, did = patch(text, fn)
        if did:
            changed.append(fn)

    if not changed:
        print("steam.sh already patched")
        return 0

    st = os.stat(path)
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path))
    try:
        with os.fdopen(fd, "w", encoding="utf-8", errors="surrogateescape") as f:
            f.write(text)
        os.chmod(tmp, st.st_mode & 0o7777)
        os.rename(tmp, path)
    finally:
        if os.path.exists(tmp):
            os.unlink(tmp)

    print("patched steam.sh:", ", ".join(changed))
    return 0


if __name__ == "__main__":
    sys.exit(main())
