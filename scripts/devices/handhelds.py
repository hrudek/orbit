"""Phones, in centimetres."""
import math

from materials import material, wallpaper
from shapes import box, cylinder, folded, panel, pivot, ring, slab

OUTER = 1206 / 2622  # aspect of the tall wallpapers
INNER = 1000 / 704
FOLD = 31  # degrees that each half of the foldable leans forward


def lens(p, x, z, back, radius, parent):
    """One camera of the back: a metal ring, dark glass and the front element deep inside."""
    ring((x, back + 0.13, z), radius, radius * 0.8, 0.3, p.bright, "Y", 0.03, parent)
    cylinder((x, back + 0.12, z), radius * 0.82, 0.2, p.gloss, "Y", 0.01, parent)
    ring((x, back + 0.225, z), radius * 0.56, radius * 0.47, 0.02, p.graphite, "Y", 0.004, parent)
    glass = material("lens coating", (0.012, 0.018, 0.05), 0.6, 0.06, coat=1)
    cylinder((x, back + 0.226, z), radius * 0.4, 0.02, glass, "Y", 0.009, parent)


def handset(p, parent, image, frame, back):
    """A 6.3 inch phone, 7.19 x 15.0 x 0.85 cm, its screen towards -y."""
    w, h, d, z = 7.19, 15.0, 0.85, 7.5
    slab((0, 0, z), (w, d - 0.1, h), 1.25, frame, 0.17, "Y", parent, 2.3, 8)
    slab((0, -d / 2 + 0.03, z), (w - 0.13, 0.09, h - 0.13), 1.19, p.gloss, 0.05, "Y", parent, 2.3, 5)
    slab((0, d / 2 - 0.03, z), (w - 0.13, 0.09, h - 0.13), 1.19, back, 0.05, "Y", parent, 2.3, 5)
    if image:
        panel((0, -d / 2 - 0.0165, z), w - 0.42, h - 0.42, image, OUTER, parent, 1.05, 2.3)
        cylinder((0, -d / 2 - 0.02, h - 0.72), 0.17, 0.006, p.gloss, "Y", 0.002, parent)
        cylinder((0, -d / 2 - 0.024, h - 0.72), 0.075, 0.004, material("front lens", (0.02, 0.025, 0.06), 0.5, 0.1), "Y", 0.001,
                 parent)
    seam = material("antenna line", (0.34, 0.345, 0.355), 0, 0.5)
    for side in (-1, 1):
        for level in (1.9, 13.1):
            box((side * (w / 2 - 0.02), 0, level), (0.05, d - 0.36, 0.09), seam, 0.004, parent)
        box((side * 2.0, 0, h - 0.015), (0.09, d - 0.36, 0.04), seam, 0.004, parent)
    slab((w / 2, 0, 10.3), (0.09, 0.3, 1.7), 0.14, frame, 0.03, "X", parent)
    for level in (11.4, 9.9):
        slab((-w / 2, 0, level), (0.09, 0.3, 1.15), 0.14, frame, 0.03, "X", parent)


def phone(p):
    """The same phone twice: its screen in front, its back behind."""
    titanium = material("titanium", (0.40, 0.395, 0.39), 1, 0.3, grain=0.0006, variation=0.03)
    frosted = material("frosted glass", (0.36, 0.41, 0.49), 0.35, 0.36, grain=0.0004)
    front = pivot((-2.3, -1.6, 0), (0, 0, 0))
    handset(p, front, wallpaper("dusk-outer-night", 1.1), titanium, frosted)
    behind = pivot((3.0, 1.9, 0), (0, 0, 180))
    handset(p, behind, None, titanium, frosted)
    for level in (13.35, 11.35, 9.35):
        lens(p, -2.0, level, 0.42, 0.82, behind)
    cylinder((-0.45, 0.42, 13.35), 0.27, 0.05, p.cream, "Y", 0.01, behind)


def bend(reach, lift, radius, angle=FOLD):
    """The line of the open screen from above: two straight halves joined by a soft curve, `lift` in front of the body."""
    slope = math.radians(angle)
    start = radius * math.tan(slope)
    steps = [reach - 0.5 * (1 - math.cos(math.pi / 2 * i / 12)) for i in range(13)]
    right = [(along * math.cos(slope), -along * math.sin(slope)) for along in [*steps, start]]
    top = -start * math.sin(slope) - radius * math.cos(slope)
    curve = [(radius * math.sin(slope * i / 8), top + radius * math.cos(slope * i / 8)) for i in range(7, -1, -1)]
    line = right + curve
    line = [(-x, y) for x, y in line] + [(x, y) for x, y in line[-2::-1]]
    return [(x, y - lift) for x, y in line]


def foldable(p):
    """A book-style folding phone, 14.3 x 15.8 x 0.42 cm when open, standing half open."""
    w, h, d, z = 7.13, 15.84, 0.42, 7.92
    frame = material("titanium", (0.36, 0.365, 0.38), 1, 0.3, grain=0.0006, variation=0.03)
    image = wallpaper("bergsee-inner-light")
    for side in (-1, 1):
        half = pivot((0, 0, 0), (0, 0, -side * FOLD))
        x = side * (w / 2 + 0.03)
        slab((x, d / 2, z), (w, d, h), 0.5, frame, 0.1, "Y", half, 2.2, 6)
        slab((x - side * 0.02, 0.0, z), (w - 0.1, 0.07, h - 0.14), 0.45, p.plastic, 0.025, "Y", half, 2.2)
        slab((side * (w + 0.03), d / 2, 10.4 if side > 0 else 5), (0.06, 0.2, 1.5), 0.09, frame, 0.02, "X", half)
        for level in (2.0, h - 2.0):
            box((side * (w + 0.02), d / 2, level), (0.03, d - 0.16, 0.08), p.plastic, 0.002, half)
    slab((0, 0.42, z), (0.75, 0.5, h - 0.1), 0.2, frame, 0.08, segments=5)
    folded(bend(1.3, 0.037, 1.1), h - 0.14, 0, p.plastic, z)
    folded(bend(w - 0.24, 0.045, 1.1), h - 0.54, 0.34, image, z, INNER)
    right = pivot((0, 0, 0), (0, 0, -FOLD))
    cylinder((w / 2 + 0.6, -0.041, h - 0.85), 0.14, 0.006, p.gloss, "Y", 0.002, right)
