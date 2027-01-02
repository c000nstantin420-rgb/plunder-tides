#!/usr/bin/env python3
"""Numbers for the chart frames: is the plate light paper, is there ink on it, and did
each feature actually paint pixels? Read-only, no rendering."""
import sys, statistics
from PIL import Image

def stats(path, plate=None, label=""):
    im = Image.open(path).convert("RGB")
    W, H = im.size
    box = plate or (0, 0, W, H)
    crop = im.crop(box)
    px = list(crop.getdata())
    n = len(px)
    lum = [(0.2126*r + 0.7152*g + 0.0722*b) for r, g, b in px]
    mean = sum(lum)/n
    light = sum(1 for v in lum if v > 200)/n
    mid = sum(1 for v in lum if 120 < v <= 200)/n
    dark = sum(1 for v in lum if v <= 120)/n
    red = sum(1 for r, g, b in px if r > g + 18 and r > b + 18 and r < 200)/n
    blue = sum(1 for r, g, b in px if b > r + 10)/n
    distinct = len(set(px))
    sd = statistics.pstdev(lum)
    print(f"{label or path}")
    print(f"  size={W}x{H} plate={box[2]-box[0]}x{box[3]-box[1]}")
    print(f"  luma mean={mean:6.1f} sd={sd:5.1f}  light>200={light*100:5.1f}%  mid={mid*100:5.1f}%  dark<=120={dark*100:5.1f}%")
    print(f"  reddish={red*100:5.2f}%  bluish={blue*100:5.2f}%  distinct colours={distinct}")
    return dict(size=(W, H), mean=mean, light=light, dark=dark, distinct=distinct)

if __name__ == "__main__":
    for p in sys.argv[1:]:
        if ":" in p:
            path, box = p.split(":")
            x0, y0, x1, y1 = [int(float(v)) for v in box.split(",")]
            stats(path, (x0, y0, x1, y1))
        else:
            stats(p)
