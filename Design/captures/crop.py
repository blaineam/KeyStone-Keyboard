#!/usr/bin/env python3
"""Crops the real simulator captures down to the keyboard for the website. Usage: crop.py <out dir>"""
import sys, os
from PIL import Image
here = os.path.dirname(os.path.abspath(__file__)); out = sys.argv[1]; os.makedirs(out, exist_ok=True)
# name -> (mode, capture, top in points). Captures are 440x956 pt at 3x.
shots = {
    "kb-hero":       ("light", "cap-04-numberrow-row", 542),
    "kb-typing":     ("light", "cap-02-suggestions", 596),
    "kb-numbers":    ("dark",  "cap-04-numberrow-row", 542),
    "kb-themes":     ("light", "cap-12-themes", 596),
    "kb-midnight":   ("dark",  "cap-13-theme-midnight", 596),
    "kb-ocean":      ("light", "cap-13-theme-ocean", 596),
    "kb-gif":        ("light", "cap-09-gif-consent", 596),
    "kb-clipboard":  ("light", "cap-08-clipboard", 596),
    "kb-emoji":      ("light", "cap-05-emoji", 596),
    "kb-writing":    ("dark",  "cap-06-writing-tools", 596),
    "kb-settings":   ("dark",  "cap-11-settings", 596),
}
for name, (mode, cap, top) in shots.items():
    im = Image.open(f"{here}/{mode}/{cap}.png").convert("RGB")
    im = im.crop((0, top * 3, im.width, im.height)).resize((880, round((im.height - top * 3) * 880 / im.width)), Image.LANCZOS)
    im.save(f"{out}/{name}.png", optimize=True)
    print(name, im.size, os.path.getsize(f"{out}/{name}.png") // 1024, "KB")
