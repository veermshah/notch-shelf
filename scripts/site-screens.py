"""Turns composed screenshots (from compose-snapshots.py) into the site's /screens/*.jpg.
Usage: python3 site-screens.py <composed folder> <site/public/screens>"""
import sys
from PIL import Image

src, dst = sys.argv[1], sys.argv[2]
K = 2
# Open tabs: the panel, cropped to 932 x 280 points around the notch.
opens = {"home": "02-open-home", "music": "03-open-music", "shelf": "04-open-shelf",
         "calendar": "05-open-calendar", "controls": "09-open-controls", "buddy": "10-open-buddy",
         "agents": "12-open-agents"}
for name, file in opens.items():
    img = Image.open(f"{src}/{file}.png").convert("RGB")
    w, h = 932 * K, 280 * K
    x = (img.width - w) // 2
    img.crop((x, 0, x + w, h)).save(f"{dst}/{name}.jpg", quality=86, optimize=True)
# Live activity: the song change banner.
img = Image.open(f"{src}/01b-closed-track-change.png").convert("RGB")
img.save(f"{dst}/live.jpg", quality=86, optimize=True)
img = Image.open(f"{src}/13-prompter.png").convert("RGB")
img.save(f"{dst}/prompter.jpg", quality=86, optimize=True)
# The clipboard history window, straight from the raw renders.
import os
raw = os.path.join(os.path.dirname(os.path.abspath(src)), "shots")
for name in ["clipboard-panel", "clipboard-panel-actions", "closed-claude", "settings-general"]:
    path = f"{raw}/{name}-window.png"
    if os.path.exists(path):
        Image.open(path).convert("RGB").save(f"{dst}/{name}.jpg", quality=88, optimize=True)
print("Wrote site screens to", dst)
