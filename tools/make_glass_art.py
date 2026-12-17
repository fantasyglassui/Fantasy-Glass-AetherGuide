#!/usr/bin/env python3
"""Draws the Modern Glass surfaces (GlassFrame.lua) as clean vector shapes:
rounded rectangles with a soft 1px edge, anti-aliased by supersampling,
in the charcoal and blue of the design targets (docs: the owner's Modern
Glass reference, DEV14).

Art/GlassSurfaces.tga, 128 x 512: sixteen 64 px cells, two columns of
eight (state s: column s // 8, row s % 8). Each cell holds a 48 px rounded
rectangle in its top-left corner, cut by GlassFrame.lua into a nine-slice
of 16 px pieces.
  0 window     1 card        2 button       3 primary (blue)
  4 selected tab (outlined, blue edge)      5 field (search box)
  6 warning (a soft red box)                7 list row
  8 selected list row        9 tracker      10-15 spare (clear)
Surfaces (0, 1, 9) are drawn at 16 units a corner, so their 1 px edge stays
1 px; buttons and boxes (2-8) at 8 units, so their edge is 2 px here.

Art/GlassTimeline.tga, 64 x 16: four 16 px dots for the guide sections:
upcoming (a ring), current (blue), completed (a check), done (a quiet dot).

Art/GlassIcons.tga, 128 x 32: four 32 px white glyphs, tinted in the game:
  0 star (outline: not a favorite)   1 star (filled: a favorite)
  2 filter (a funnel)                3 more (three dots)

Art/GlassMaskTL.tga, ...TR, ...BL, ...BR, 32 x 32: one rounded corner each
for the banner pictures' masks (GlassFrame.lua G.RoundCorners). Opaque but
for the corner cut (a quarter circle of 24 px in its 32 px), so with the
game's CLAMP wrap the mask's edge rows carry on across the whole picture
and only that corner is cut.

The lettering, Art/Fonts/Inter-Regular.otf and Inter-SemiBold.otf: Inter
(SIL Open Font License 1.1, Art/Fonts/Inter-OFL.txt) cut down to the Latin
and Cyrillic letters the add-on's languages use, with --fonts DIR (DIR holds
Inter-Regular.otf and Inter-SemiBold.otf; needs fontTools).

Usage (repo root): python3 tools/make_glass_art.py [--fonts DIR]
"""
import os
import sys
from PIL import Image, ImageDraw

SS = 8
HERE = os.path.dirname(os.path.abspath(__file__))
ART = os.path.join(os.path.dirname(HERE), "Art")

# fill, edge, radius (px of the 48 px shape), edge width (px)
STATES = {
    0: ((23, 30, 37), (52, 63, 74), 12, 1),     # window
    1: ((32, 39, 46), (55, 66, 77), 12, 1),     # card
    2: ((34, 42, 50), (70, 84, 97), 12, 2),     # button
    3: ((21, 106, 171), (66, 146, 214), 12, 2),  # primary
    4: ((30, 54, 74), (58, 128, 186), 12, 2),    # selected tab
    5: ((19, 25, 31), (60, 72, 84), 12, 2),     # field
    6: ((58, 38, 40), (112, 62, 62), 12, 2),    # warning
    7: ((33, 41, 50), (52, 63, 74), 12, 2),     # list row
    8: ((30, 56, 76), (62, 126, 178), 12, 2),   # selected list row
    9: ((26, 34, 41), (58, 70, 82), 14, 1),     # tracker
}


def rounded(fill, edge, radius, width, size=48):
    big = size * SS
    img = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    r = radius * SS
    d.rounded_rectangle((0, 0, big - 1, big - 1), radius=r, fill=edge + (255,))
    w = width * SS
    d.rounded_rectangle((w, w, big - 1 - w, big - 1 - w), radius=max(0, r - w), fill=fill + (255,))
    return img.resize((size, size), Image.LANCZOS)


def surfaces():
    atlas = Image.new("RGBA", (128, 512), (0, 0, 0, 0))
    for state, (fill, edge, radius, width) in STATES.items():
        x, y = (state // 8) * 64, (state % 8) * 64
        atlas.alpha_composite(rounded(fill, edge, radius, width), (x, y))
    return atlas


def dot(kind):
    big = 16 * SS
    img = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    c = big / 2
    def circle(r, fill):
        d.ellipse((c - r, c - r, c + r, c + r), fill=fill)
    if kind == "upcoming":
        circle(6.5 * SS, (99, 132, 155, 255))
        circle(5.0 * SS, (30, 40, 48, 255))
    elif kind == "current":
        circle(6.5 * SS, (120, 190, 240, 255))
        circle(5.2 * SS, (37, 140, 202, 255))
    elif kind == "completed":
        circle(6.5 * SS, (99, 132, 155, 255))
        circle(5.0 * SS, (52, 73, 87, 255))
    else:  # done: a quiet filled dot
        circle(6.5 * SS, (99, 132, 155, 255))
        circle(5.0 * SS, (52, 73, 87, 255))
    return img.resize((16, 16), Image.LANCZOS)


def timeline():
    strip = Image.new("RGBA", (64, 16), (0, 0, 0, 0))
    for i, kind in enumerate(("upcoming", "current", "completed", "done")):
        strip.alpha_composite(dot(kind), (i * 16, 0))
    return strip


def star_points(cx, cy, outer, inner):
    import math
    pts = []
    for i in range(10):
        r = outer if i % 2 == 0 else inner
        a = -math.pi / 2 + i * math.pi / 5
        pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    return pts


def glyph(kind):
    big = 32 * SS
    img = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    white = (255, 255, 255, 255)
    c = big / 2
    if kind in ("star", "starFilled"):
        outer, inner = 13.5 * SS, 5.6 * SS
        d.polygon(star_points(c, c + 0.8 * SS, outer, inner), fill=white)
        if kind == "star":
            w = 2.2 * SS
            d.polygon(star_points(c, c + 0.8 * SS, outer - w * 1.9, inner - w * 0.8), fill=(0, 0, 0, 0))
    elif kind == "filter":
        s = SS
        d.polygon([(5 * s, 7 * s), (27 * s, 7 * s), (18.5 * s, 17 * s), (18.5 * s, 25 * s), (13.5 * s, 27.5 * s),
                   (13.5 * s, 17 * s)], fill=white)
    else:  # more
        for x in (8, 16, 24):
            r = 2.6 * SS
            d.ellipse((x * SS - r, c - r, x * SS + r, c + r), fill=white)
    return img.resize((32, 32), Image.LANCZOS)


def icons():
    strip = Image.new("RGBA", (128, 32), (0, 0, 0, 0))
    for i, kind in enumerate(("star", "starFilled", "filter", "more")):
        strip.alpha_composite(glyph(kind), (i * 32, 0))
    return strip


def corner_mask(corner):
    """32 x 32, opaque (white) but for a quarter circle cut of 24 px at one corner."""
    big = 32 * SS
    r = 24 * SS
    img = Image.new("L", (big, big), 255)
    d = ImageDraw.Draw(img)
    d.rectangle((0, 0, r, r), fill=0)
    d.ellipse((0, 0, 2 * r, 2 * r), fill=255)
    img = img.resize((32, 32), Image.LANCZOS)
    if "R" in corner[1]:
        img = img.transpose(Image.FLIP_LEFT_RIGHT)
    if corner[0] == "B":
        img = img.transpose(Image.FLIP_TOP_BOTTOM)
    # White where it shows, black where it doesn't, the same in the alpha:
    # the game reads either.
    return Image.merge("RGBA", (img, img, img, img))


UNICODES = ("U+0020-007E,U+00A0-017F,U+0218-021B,U+0400-045F,U+0490-0491,U+2010-2027,"
            "U+2030-203A,U+20AC,U+2116,U+2122,U+2190-2193,U+2212,U+25CF,U+2713,U+2715")


def fonts(src):
    from fontTools import subset
    for weight in ("Regular", "SemiBold"):
        subset.main([os.path.join(src, "Inter-%s.otf" % weight), "--unicodes=" + UNICODES,
                     "--layout-features=kern", "--no-hinting", "--desubroutinize",
                     "--output-file=" + os.path.join(ART, "Fonts", "Inter-%s.otf" % weight)])
    print("Art/Fonts/Inter-Regular.otf, Art/Fonts/Inter-SemiBold.otf")


def main():
    if "--fonts" in sys.argv:
        fonts(sys.argv[sys.argv.index("--fonts") + 1])
        return
    surfaces().save(os.path.join(ART, "GlassSurfaces.tga"))
    timeline().save(os.path.join(ART, "GlassTimeline.tga"))
    icons().save(os.path.join(ART, "GlassIcons.tga"))
    for corner in ("TL", "TR", "BL", "BR"):
        corner_mask(corner).save(os.path.join(ART, "GlassMask%s.tga" % corner))
    print("Art/GlassSurfaces.tga, Art/GlassTimeline.tga, Art/GlassIcons.tga, Art/GlassMask*.tga")


if __name__ == "__main__":
    main()
