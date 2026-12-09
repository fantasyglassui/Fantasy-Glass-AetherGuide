#!/usr/bin/env python3
"""Draws the rounded-glass art (Theme.lua, Engine.RoundGlass) as clean
vector shapes: a white edge ring and a white fill disc on transparency,
anti-aliased by supersampling. Same shapes as Art/RoundEdge.tga and
Art/RoundFill.tga (128 px); this makes the sharper 256 px copies the add-on
uses on large screens (Art/RoundEdgeHD.tga, Art/RoundFillHD.tga).

Usage (repo root): python3 tools/make_round_art.py [--size 512] [--suffix HD] [--check]
--check compares a 128 px drawing with the shipped art and exits 1 if they differ much.
"""
import argparse, sys
from PIL import Image, ImageDraw

# Radii as a share of half the image (measured from the shipped 128 px art).
OUTER, RING_INNER, FILL = 1.0, 54 / 64, 56.07 / 64
SS = 4  # supersampling

def disc(size, r_out, r_in=None):
    big = size * SS
    m = Image.new("L", (big, big), 0)
    d = ImageDraw.Draw(m)
    c = big / 2
    ro = r_out * c
    d.ellipse((c - ro, c - ro, c + ro, c + ro), fill=255)
    if r_in:
        ri = r_in * c
        d.ellipse((c - ri, c - ri, c + ri, c + ri), fill=0)
    m = m.resize((size, size), Image.LANCZOS)
    img = Image.new("RGBA", (size, size), (255, 255, 255, 0))
    img.putalpha(m)
    return img

def draw(size):
    return disc(size, OUTER, RING_INNER), disc(size, FILL)

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--size", type=int, default=256)
    ap.add_argument("--suffix", default="HD")
    ap.add_argument("--check", action="store_true")
    a = ap.parse_args()
    if a.check:
        edge, fill = draw(128)
        worst = 0
        for mine, path in ((edge, "Art/RoundEdge.tga"), (fill, "Art/RoundFill.tga")):
            ref = Image.open(path).getchannel("A")
            diff = sum(abs(x - y) for x, y in zip(mine.getchannel("A").tobytes(), ref.tobytes())) / (128 * 128)
            print(f"{path}: mean alpha difference {diff:.2f}")
            worst = max(worst, diff)
        sys.exit(0 if worst < 3 else 1)
    edge, fill = draw(a.size)
    edge.save(f"Art/RoundEdge{a.suffix}.tga")
    fill.save(f"Art/RoundFill{a.suffix}.tga")
    print(f"wrote Art/RoundEdge{a.suffix}.tga and Art/RoundFill{a.suffix}.tga ({a.size} px)")

if __name__ == "__main__":
    main()
