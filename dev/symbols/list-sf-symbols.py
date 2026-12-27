#!/usr/bin/env python3
"""Writes sf-symbol-names.txt: every SF Symbol name and alias this Mac knows.

SystemSymbolGuardTests (RepoGuards) compares the app's strings with it. Run it
again on a new macOS to cover its new symbols: python3 dev/symbols/list-sf-symbols.py
"""
import pathlib
import plistlib
import subprocess

GLYPHS = pathlib.Path("/System/Library/CoreServices/CoreGlyphs.bundle/Contents/Resources")

names = set(plistlib.loads((GLYPHS / "name_availability.plist").read_bytes())["symbols"])
aliases = subprocess.run(
    ["plutil", "-convert", "xml1", "-o", "-", str(GLYPHS / "name_aliases.strings")],
    capture_output=True, check=True,
).stdout
names |= set(plistlib.loads(aliases))
out = pathlib.Path(__file__).with_name("sf-symbol-names.txt")
out.write_text("\n".join(sorted(names)) + "\n")
print(len(names), "names")
