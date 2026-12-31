import sys
from PIL import Image

def stats(path, label):
    im = Image.open(path).convert("RGB")
    w, h = im.size
    px = im.load()
    pts = []
    for y in range(80, 560, 40):
        for x in range(80, 960, 40):
            pts.append(px[x, y])
    r = [p[0] for p in pts]
    g = [p[1] for p in pts]
    b = [p[2] for p in pts]
    print(label, "size", (w, h))
    print("  mean rgb  %.1f %.1f %.1f" % (sum(r) / len(r), sum(g) / len(g), sum(b) / len(b)))
    rows = []
    for y in range(60, 700, 20):
        col = []
        for x in range(80, 1200, 16):
            p = px[x, y]
            col.append(0.2126 * p[0] + 0.7152 * p[1] + 0.0722 * p[2])
        rows.append(round(sum(col) / len(col), 1))
    print("  row luma  ", rows)
    # horizontal repetition: compare column-mean vectors of two 64px tiles
    print()


for path, label in [("shots/w0_start.png", "BEFORE w0"), ("shots/w4_zoom120.png", "AFTER  w4")]:
    stats(path, label)
