"""Presses in the test client what portal_check.nut asks for: python3 tests/game/portal_keys.py <server log> <client folder> [display]"""
import os
import subprocess
import sys
import time
from pathlib import Path

KEYS = {"forward": "w", "back": "s", "moveleft": "a", "moveright": "d", "jump": "space", "duck": "ctrl", "speed": "shift", "walk": "alt"}

log, client = open(sys.argv[1], errors="replace"), Path(sys.argv[2])
os.environ["DISPLAY"] = sys.argv[3] if len(sys.argv) > 3 else ":80"
log.seek(0, os.SEEK_END)
half = ""
while True:
    half += log.readline()
    if not half.endswith("\n"):
        time.sleep(0.002)
        continue
    line, half = half, ""
    if "[keys] " not in line:
        continue
    ask = line.split("[keys] ", 1)[1].strip()
    if ask[1:] in KEYS:
        subprocess.run(["xdotool", "keydown" if ask[0] == "+" else "keyup", KEYS[ask[1:]]])
    else:
        (client / "hl2mp/cfg/pgtest.cfg").write_text(ask + "\n")
        subprocess.run(["xdotool", "key", "F9"])
