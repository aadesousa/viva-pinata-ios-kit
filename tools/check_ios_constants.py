#!/usr/bin/env python3
"""Checks that the app looks for the disc in disc-manifest.json."""
import json
import re
from pathlib import Path

root = Path(__file__).resolve().parent.parent
disc = json.dumps(json.loads((root / "disc-manifest.json").read_text())).lower()
code = (root / "ios-app/disc_check.cpp").read_text()
screen = (root / "ios-app/start_screen.mm").read_text()
title, = re.findall(r"kTitleID = 0x(\w{8});", code)
media, = re.findall(r"kMediaID = 0x(\w{8});", code)
sha256, = re.findall(r'"([0-9a-f]{64})"', code)
for name, value in {"title": title, "media": media, "default.xex": sha256}.items():
    if value.lower() not in disc:
        raise SystemExit(f"ios-app/disc_check.cpp has another {name} than disc-manifest.json: {value}")
if media not in screen:
    raise SystemExit("ios-app/start_screen.mm names another media ID")
print("The app and disc-manifest.json agree")
