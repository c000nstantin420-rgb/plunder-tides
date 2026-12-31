#!/usr/bin/env python3
"""Objective sea-surface metrics for Plunder Tides screenshots.

Usage:  python3 tools/sea_metrics.py shots/s1_sea.png [--x 0 --y 0 --w 420 --h 300]

Reports, for the crop:
  luma_med / luma_p90   perceived brightness of the water (0..255)
  sat                   mean HSV saturation (a grey sea reads as washed out)
  detail                RMS of a 5x5 high-pass: how much visible texture (0..1)
  foam_frac             % of pixels that are pale and desaturated (whitecaps)
  banding               power of the dominant periodic component relative to the
                        median band power (1.0 = no repetition; corduroy > 8)
  stripes_deg           direction of that component in image space, degrees

The banding number is the one that matters for "the crests read as painted
stripes": take the high-pass, window it, FFT, fold the spectrum into a radial
profile over wavelengths of 8..240 px, and compare the largest peak with the
median of the same profile. Two identical frames give the same number within
~2 %, which makes it a usable before/after metric.
"""
import argparse

import numpy as np
from PIL import Image

W = np.array([0.2126, 0.7152, 0.0722], dtype=np.float32)


def load(path, x, y, w, h):
    im = Image.open(path).convert("RGB")
    arr = np.asarray(im).astype(np.float32)
    if w > 0 and h > 0:
        arr = arr[y:y + h, x:x + w]
    return arr


def box_blur(a, r):
    k = 2 * r + 1
    pad = np.pad(a, r, mode="edge")
    c = np.cumsum(np.cumsum(pad, axis=0), axis=1)
    c = np.pad(c, ((1, 0), (1, 0)))
    out = (c[k:, k:] - c[:-k, k:] - c[k:, :-k] + c[:-k, :-k]) / (k * k)
    return out[:a.shape[0], :a.shape[1]]


def metrics(arr):
    lum = arr @ W
    luma_med = float(np.percentile(lum, 50))
    luma_p90 = float(np.percentile(lum, 90))
    mx = arr.max(axis=2)
    mn = arr.min(axis=2)
    sat = float(np.mean(np.where(mx > 2, (mx - mn) / np.maximum(mx, 1e-3), 0.0)))
    hp = lum / 255.0 - box_blur(lum / 255.0, 2)
    detail = float(np.sqrt(np.mean(hp * hp)))
    foam_frac = float(np.mean(((mx - mn) / np.maximum(mx, 1e-3) < 0.25) & (lum > 110))) * 100.0

    h, w = lum.shape
    win = np.outer(np.hanning(h), np.hanning(w)).astype(np.float32)
    spec = np.abs(np.fft.fftshift(np.fft.fft2(hp * win))) ** 2
    yy, xx = np.mgrid[0:h, 0:w]
    fy = (yy - h / 2) / h
    fx = (xx - w / 2) / w
    freq = np.sqrt(fx * fx + fy * fy)
    wl_px = np.where(freq > 0, 1.0 / np.maximum(freq, 1e-6), 1e9)
    band = (wl_px >= 8) & (wl_px <= 240)
    if band.sum() < 8:
        return dict(luma_med=luma_med, luma_p90=luma_p90, sat=sat, detail=detail,
                    foam_frac=foam_frac, banding=float("nan"), stripes_deg=float("nan"),
                    aniso=float("nan"))
    pw = spec[band]
    med = float(np.median(pw))
    i = int(np.argmax(pw))
    banding = float(pw[i] / max(med, 1e-9))
    ys = yy[band][i]
    xs = xx[band][i]
    ang = float(np.degrees(np.arctan2(ys - h / 2, xs - w / 2)))

    # anisotropy: the same band folded into 24 angular bins; a sea of stripes has
    # one dominant direction, isotropic chop does not. Peak / median bin power.
    ang_bins = np.mod(np.degrees(np.arctan2(yy[band] - h / 2, xx[band] - w / 2)) + 360.0, 360.0)
    hist = np.zeros(24, dtype=np.float64)
    np.add.at(hist, (ang_bins / 15.0).astype(int) % 24, pw)
    aniso = float(hist.max() / max(np.median(hist), 1e-9))
    return dict(luma_med=luma_med, luma_p90=luma_p90, sat=sat, detail=detail,
                foam_frac=foam_frac, banding=banding, stripes_deg=ang, aniso=aniso)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("path")
    ap.add_argument("--x", type=int, default=0)
    ap.add_argument("--y", type=int, default=0)
    ap.add_argument("--w", type=int, default=0)
    ap.add_argument("--h", type=int, default=0)
    a = ap.parse_args()
    arr = load(a.path, a.x, a.y, a.w, a.h)
    m = metrics(arr)
    print("sea_metrics %s crop=(%d,%d %dx%d)" % (a.path, a.x, a.y, arr.shape[1], arr.shape[0]))
    print("  luma_med=%.1f  luma_p90=%.1f  sat=%.3f" % (m["luma_med"], m["luma_p90"], m["sat"]))
    print("  detail=%.4f  foam_frac=%.2f%%" % (m["detail"], m["foam_frac"]))
    print("  banding=%.2f  stripes_deg=%.1f  aniso=%.2f" % (m["banding"], m["stripes_deg"], m["aniso"]))


if __name__ == "__main__":
    main()
