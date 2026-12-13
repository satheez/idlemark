#!/usr/bin/env python3
"""Render Resources/Logo.svg into Resources/AppIcon.icns and AppIcon.png.

Only needed after editing the logo. Needs `rsvg-convert` (brew install librsvg).
"""
import os, struct, subprocess

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
svg = os.path.join(root, "Resources", "Logo.svg")

# (icns type, pixel size)
entries = [
    (b"icp4", 16), (b"icp5", 32), (b"icp6", 64), (b"ic07", 128), (b"ic08", 256),
    (b"ic09", 512), (b"ic10", 1024), (b"ic11", 32), (b"ic12", 64), (b"ic13", 256), (b"ic14", 512),
]


def render(size):
    return subprocess.run(
        ["rsvg-convert", "-w", str(size), "-h", str(size), svg], check=True, capture_output=True).stdout


images = {size: render(size) for size in {size for _, size in entries}}
body = b"".join(kind + struct.pack(">I", len(images[size]) + 8) + images[size] for kind, size in entries)
with open(os.path.join(root, "Resources", "AppIcon.icns"), "wb") as f:
    f.write(b"icns" + struct.pack(">I", len(body) + 8) + body)
with open(os.path.join(root, "Resources", "AppIcon.png"), "wb") as f:
    f.write(images[1024])
print("Wrote AppIcon.icns and AppIcon.png")
