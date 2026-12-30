#!/usr/bin/env python3
"""Draws the app icon (own drawing, no game art) into icons/ with ImageMagick's convert; run only to
change it:  docker run --rm -u $(id -u) -v "$PWD:/w" -w /w viva-linux python3 icon.py"""
import subprocess
from pathlib import Path

N = 1024
SIZES = {"AppIcon60x60@2x.png": 120, "AppIcon60x60@3x.png": 180,
         "AppIcon76x76@2x~ipad.png": 152, "AppIcon83.5x83.5@2x~ipad.png": 167}
BANDS = ["#e6258c", "#ff8a1c", "#ffd21f", "#39b54a", "#1fa0e0", "#7a3fc4", "#e6258c"]

# A paper ball of fringed bands, as on a party piñata, hanging from a string over a lawn.
draw = ["fill #f4efe2 stroke #f4efe2 stroke-width 14 line 512,0 512,190"]
top, height, teeth = 170, 110, 12
for i, colour in enumerate(BANDS):
    y = top + i * height
    points = [(112, y)]
    for t in range(teeth * 2 + 1):  # the fringe: a zigzag lower edge that overlaps the next band
        points.append((112 + t * 800 / (teeth * 2), y + height + (46 if t % 2 else 0)))
    points.append((912, y))
    draw.append(f"fill {colour} stroke none polygon " + " ".join(f"{x:.0f},{v:.0f}" for x, v in points))
bands = " ".join(draw[:0:-1])  # lowest first, so each fringe lies over the band below it

folder = Path(__file__).parent / "icons"
folder.mkdir(exist_ok=True)
master = folder / "master.png"
subprocess.run(
    ["convert", "-size", f"{N}x{N}", "gradient:#7fd3f7-#2f9e44",
     "(", "-size", f"{N}x{N}", "xc:none", "-draw", bands,
     "(", "-size", f"{N}x{N}", "xc:none", "-fill", "white", "-draw", "circle 512,560 512,200", ")",
     "-compose", "DstIn", "-composite", ")",
     "-compose", "Over", "-composite", "-draw", draw[0],
     "-fill", "#1b1b1b", "-draw", "circle 400,470 400,430", "-draw", "circle 624,470 624,430",
     "-fill", "white", "-draw", "circle 412,458 412,446", "-draw", "circle 636,458 636,446",
     str(master)], check=True)
for name, size in SIZES.items():
    subprocess.run(["convert", str(master), "-resize", f"{size}x{size}", "-strip", str(folder / name)],
                   check=True)
master.unlink()
