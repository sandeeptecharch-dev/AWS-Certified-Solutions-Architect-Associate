#!/usr/bin/env python3
"""Suggest Cache-Control headers for every file in a static build folder (offline).

Rules (ShopFast SPA):
  index.html                        → no-cache                         (must always point to new assets)
  files with a content hash in name → public, max-age=31536000, immutable
  anything else                     → public, max-age=300              (and a warning: add a hash!)

Usage:
  python3 cache_headers.py site/
  python3 cache_headers.py selftest
"""
import os
import re
import sys

HASHED = re.compile(r"[.-][0-9a-f]{8,}\.(js|css|woff2?|png|jpe?g|webp|svg|avif|map)$", re.I)
LONG = "public, max-age=31536000, immutable"
SHORT = "public, max-age=300"


def header_for(path):
    name = os.path.basename(path)
    if name == "index.html":
        return "no-cache", None
    if HASHED.search(name):
        return LONG, None
    warn = "static asset without a content hash" if name.rsplit(".", 1)[-1].lower() in (
        "js", "css", "png", "jpg", "jpeg", "webp", "svg", "woff", "woff2") else None
    return SHORT, warn


def selftest():
    assert header_for("dist/index.html")[0] == "no-cache"
    assert header_for("dist/assets/app.3f9c1a7e.js")[0] == LONG
    assert header_for("dist/assets/index-4b2c9d1f.css")[0] == LONG
    assert header_for("dist/robots.txt") == (SHORT, None)
    assert header_for("dist/assets/logo.png")[1] is not None
    print("selftest OK")


def main(argv):
    if not argv or argv[0] in ("-h", "--help"):
        print(__doc__)
        return 0
    if argv[0] == "selftest":
        selftest()
        return 0
    root = argv[0]
    warnings = 0
    for dirpath, _, files in os.walk(root):
        for f in sorted(files):
            rel = os.path.relpath(os.path.join(dirpath, f), root)
            hdr, warn = header_for(rel)
            print(f"{rel:<40} {hdr}")
            if warn:
                warnings += 1
                print(f"{'':<40} ⚠️  {warn}: a deploy can serve a stale copy for 5 minutes")
    print(f"\n{warnings} warning(s). Deploy order: assets → other files → index.html → invalidate /index.html")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
