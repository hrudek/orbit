"""Computers and network hardware, in centimetres."""
import bpy
from PIL import Image, ImageDraw

from materials import picture, rising_glow, wallpaper
from shapes import Face, again, box, cut, cylinder, label, mesh_plate, panel, pivot, ring, screw, slab

INNER = 1000 / 704  # aspect of the wide wallpapers


def keyboard(p, left, back, z, pitch=1.87):
    """Rows of a US notebook keyboard; `left` and `back` are the outer corner of the first key."""
    rows = [
        (0.95, [(1, name) for name in ("esc", *(f"f{i}" for i in range(1, 13)), "prt", "del")]),
        (pitch, [(1, c) for c in "`1234567890-="] + [(2, "backspace")]),
        (pitch, [(1.5, "tab")] + [(1, c) for c in "QWERTYUIOP[]"] + [(1.5, "\\")]),
        (pitch, [(1.75, "caps")] + [(1, c) for c in "ASDFGHJKL;'"] + [(2.25, "enter")]),
        (pitch, [(2.25, "shift")] + [(1, c) for c in "ZXCVBNM,./"] + [(2.75, "shift")]),
        (pitch, [(1.25, "ctrl"), (1, "fn"), (1, ""), (1.25, "alt"), (5.5, ""), (1, "alt"), (1, "ctrl"), (1, "<"), (1, None),
                 (1, ">")]),
    ]
    gap, y = 0.26, back
    caps = {}

    def cap(x, y, width, depth):
        size = (round(width, 3), round(depth, 3))
        if size in caps:
            again(caps[size], (x, y, z))
        else:
            caps[size] = slab((x, y, z), (*size, 0.17), 0.13, p.key, 0.035, segments=3)

    for depth, keys in rows:
        x = left
        for units, name in keys:
            width = units * pitch - gap
            middle = x + units * pitch / 2
            if name is None:  # the up and down arrows share one place
                for shift in (0.25, -0.25):
                    cap(middle, y - depth / 2 + shift * (depth - 0.1), width, (depth - gap) / 2 - 0.05)
            else:
                cap(middle, y - depth / 2, width, depth - gap)
                word = len(name) > 1
                size = 0.32 if word else 0.52
                if word and units > 1:
                    label(name, (x + 0.32, y - depth / 2 - 0.25, z + 0.087), size, p.legend, align="LEFT")
                elif name:
                    label(name, (middle, y - depth / 2, z + 0.087), size, p.legend)
            x += units * pitch
        y -= depth


def laptop(p):
    """A slim 14 inch business notebook: 32.2 x 21.4 x 2.0 cm, lid 0.6 cm."""
    base = slab((0, 0, 0.78), (32.2, 21.4, 1.16), 1.1, p.silver, 0.16, segments=6)
    left = Face(p, (-16.1, 0, 0.82), -90)
    left.usb_a(-3.2, 0)
    left.jack(-5.2, 0)
    left.usb_c(-1.3, 0)
    for i in range(12):
        left.opening(2.0 + i * 0.42, 0, 0.2, 0.55, 0.08, 0.5, p.hole)
    pitch = 1.87
    wells = [slab((0, 3.45, 1.36), (15 * pitch + 0.16, 10.62, 0.3), 0.22, p.plastic, 0),
             slab((0, -6.2, 1.36), (11.6, 6.7, 0.07), 0.3, p.hole, 0),
             slab((0, -10.85, 1.36), (3.0, 0.5, 0.2), 0.2, p.silver, 0)]
    cut(base, left.tools + wells, 0.018)
    keyboard(p, -7.5 * pitch, 8.62, 1.31)
    slab((0, -6.2, 1.33), (11.52, 6.62, 0.05), 0.28, p.silver, 0.012)
    slab((14.9, 8.0, 1.362), (0.9, 0.9, 0.012), 0.2, p.graphite, 0.004)
    for x in (-12.5, 12.5):
        for y in (-8.5, 8.0):
            cylinder((x, y, 0.1), 0.6, 0.22, p.rubber)
    lid = pivot((0, 10.0, 1.25), (-17, 0, 0))
    cylinder((0, 10.0, 1.25), 0.42, 26.5, p.plastic, "X", 0.05)
    slab((0, 0.22, 10.15), (32.2, 0.52, 20.0), 0.9, p.silver, 0.12, "Y", lid, segments=5)
    slab((0, -0.045, 10.15), (31.85, 0.06, 19.65), 0.75, p.plastic, 0.02, "Y", lid)
    panel((0, -0.079, 10.55), 30.95, 17.4, wallpaper("horizon-inner-night"), INNER, lid, 0.12)
    cylinder((0, -0.08, 19.6), 0.13, 0.012, p.gloss, "Y", 0.003, lid)
    ring((0, -0.08, 19.6), 0.17, 0.13, 0.012, p.graphite, "Y", 0.002, lid)


def monitor(p, x, y):
    """A 27 inch display, 61.2 x 36 cm."""
    z = 30.5
    slab((x, y + 4.5, 0.4), (24, 18, 0.8), 1.6, p.silver, 0.12, segments=5)
    slab((x, y + 7.5, 16), (6.2, 1.6, 31), 0.5, p.silver, 0.2, segments=5)
    slab((x, y + 3.4, z), (22, 4.6, 16), 2, p.graphite, 0.8, "Y", segments=6)
    slab((x, y + 0.6, z), (61.2, 1.5, 36.2), 0.7, p.silver, 0.22, "Y", segments=5)
    slab((x, y - 0.17, z), (60.9, 0.12, 35.9), 0.55, p.gloss, 0.03, "Y")
    panel((x, y - 0.235, z + 0.25), 59.8, 33.9, wallpaper("dusk-inner-night", 1.15), INNER, None, 0.08)
    cylinder((x + 27, y - 0.2, z - 17.45), 0.12, 0.1, p.ice, "Y", 0.01)


def desktop(p):
    """A compact tower, 17 x 30 x 36 cm, beside a 27 inch display."""
    monitor(p, -13, 0)
    x, y, w, d, h = 30.5, 8, 17.0, 30.0, 36.5
    slab((x, y, h / 2 + 0.8), (w, d, h), 0.5, p.coated, 0.12, segments=5)
    for dx in (-6, 6):
        for dy in (-12, 12):
            cylinder((x + dx, y + dy, 0.45), 1.3, 0.9, p.rubber, bevel=0.1)
    front = y - d / 2
    face = Face(p, (x, front - 0.95, h / 2 + 0.8))
    bezel = slab((x, front - 0.45, h / 2 + 0.8), (w, 1.0, h), 0.5, p.plastic, 0.18, "Y", segments=5)
    face.opening(-1.9, -2.5, 11.4, 29.0, 0.4, 0.6, p.hole)
    face.opening(6.1, 15.2, 1.5, 1.5, 0.74, 0.12, p.plastic)
    face.usb_c(6.1, 12.6, True)
    face.usb_a(6.1, 10.4, True)
    face.usb_a(6.1, 8.2, True, p.blue_tongue)
    face.jack(6.1, 6.4)
    face.cut_from(bezel, 0.04)
    mesh_plate((x - 1.9, front - 0.72, h / 2 - 1.7), 11.4, 29.0, 0.56, 0.21, 0.12, p.dark_steel)
    cylinder((x + 6.1, front - 0.9, h / 2 + 16.0), 0.66, 0.18, p.bright, "Y", 0.05)
    ring((x + 6.1, front - 1.0, h / 2 + 16.0), 0.34, 0.26, 0.03, p.ice, "Y", 0.004)


def mini(p):
    """A small business PC, 17.7 x 17.5 x 3.4 cm, lying on its feet."""
    w, d, h, low = 17.7, 17.5, 3.4, 0.3
    z = low + h / 2
    shell = slab((0, 0.25, z), (w, d - 0.5, h), 0.35, p.coated, 0.1, segments=5)
    cut(shell, [slab((0, 0.4, low + h), (w - 1.6, d - 2.6, 0.09), 0.5, p.coated, 0)]
        + [slab((-w / 2, -5.4 + i * 0.62, z), (0.8, 0.3, 1.9), 0.14, p.hole, 0, "X") for i in range(18)], 0.03)
    front = -d / 2
    bezel = slab((0, front + 0.25, z), (w, 0.7, h), 0.32, p.plastic, 0.12, "Y", segments=5)
    face = Face(p, (0, front - 0.1, z))
    face.opening(-4.1, 0, 7.9, 2.3, 0.25, 0.4, p.hole)
    face.usb_c(1.6, -0.35)
    face.usb_a(3.3, -0.35)
    face.usb_a(5.2, -0.35, tongue=p.blue_tongue)
    face.jack(6.65, -0.35)
    face.opening(7.75, 0.0, 0.94, 0.94, 0.46, 0.1, p.plastic)
    face.cut_from(bezel, 0.025)
    mesh_plate((-4.1, front + 0.06, z), 7.9, 2.3, 0.29, 0.108, 0.09, p.dark_steel)
    cylinder((7.75, front - 0.06, z), 0.41, 0.12, p.dark_steel, "Y", 0.03)
    face.light(7.75, 0, 0.07, p.ice)
    face.light(1.6, 0.35, 0.05, p.ice)
    for x in (-6.8, 6.8):
        for y in (-6.6, 6.6):
            cylinder((x, y, 0.17), 0.8, 0.34, p.rubber, bevel=0.06)


def ears(p, height, z, front, handles=True):
    """The rack flanges with their screws and handles."""
    for side in (-1, 1):
        x = side * 22.9
        slab((x, front + 0.35, z), (2.6, 0.3, height), 0.15, p.graphite, 0.04, "Y")
        for level in ((-1, 1) if height > 6 else (0,)):
            screw((x + side * 0.55, front + 0.15, z + level * (height / 2 - 1.1)), 0.42, p)
        if not handles:
            continue
        grip = slab((x - side * 0.35, front - 1.5, z), (0.8, 3.4, height * 0.62), 0.4, p.bright, 0.18, "X", segments=5)
        cut(grip, [slab((x - side * 0.35, front - 1.0, z), (2, 2.9, height * 0.62 - 1.5), 0.35, p.bright, 0, "X")], 0.1)


def server(p):
    """A 4 U storage server with 24 bays for 3.5 inch drives: 43.7 x 17.6 cm."""
    w, h, d, z = 43.7, 17.6, 40, 9.3
    slab((0, d / 2, z), (w, d, h), 0.12, p.steel, 0.05)
    frame = slab((0, -0.2, z), (w, 0.8, h), 0.12, p.graphite, 0.05, "Y")
    pitch_x, pitch_z = 10.72, 2.72
    tray_w, tray_h = 10.5, 2.52
    places = [(-16.08 + column * pitch_x, z - 7.0 + row * pitch_z) for column in range(4) for row in range(6)]
    cut(frame, [box((x, -0.4, level), (tray_w + 0.1, 1.2, tray_h + 0.1), p.hole, 0) for x, level in places], 0.02)
    tray = None
    for index, (x, level) in enumerate(places):
        at = (x, -0.35, level)
        if tray is None:
            tray = slab(at, (tray_w, 0.9, tray_h), 0.12, p.plastic, 0.05, "Y")
            cut(tray, [slab((x + 0.75, -0.8, level + 0.18), (7.5, 0.9, 1.5), 0.12, p.hole, 0, "Y"),
                       slab((x - 4.2, -0.8, level), (1.5, 0.5, 1.7), 0.2, p.plastic, 0, "Y")], 0.03)
            grille = mesh_plate((x + 0.75, -0.66, level + 0.18), 7.5, 1.5, 0.34, 0.125, 0.08, p.dark_steel)
            lever = slab((x + 0.75, -0.86, level - 0.92), (7.7, 0.24, 0.34), 0.1, p.bright, 0.05, "Y")
            latch = slab((x - 4.2, -0.74, level), (1.3, 0.3, 1.5), 0.15, p.dark_steel, 0.06, "Y")
        else:
            again(tray, at)
            again(grille, (x + 0.75, -0.66, level + 0.18))
            again(lever, (x + 0.75, -0.86, level - 0.92))
            again(latch, (x - 4.2, -0.74, level))
        cylinder((x + 4.87, -0.81, level + 0.5), 0.12, 0.04, p.blue, "Y", 0.01, sides=20)
        cylinder((x + 4.87, -0.81, level + 0.05), 0.12, 0.04, p.hole if index % 5 else p.green, "Y", 0.01, sides=20)
    ears(p, h, z, 0)
    for x in (-19, 19):
        for y in (4, d - 4):
            cylinder((x, y, 0.25), 1.3, 0.5, p.rubber, bevel=0.05)
    slab((0, 8, z + h / 2 + 0.02), (w - 0.6, 0.12, 0.05), 0.02, p.hole, 0)
    for x in (-19, 0, 19):
        screw((x, 6.5, z + h / 2), 0.36, p, "Z")


def cloud(p):
    """A 2 U node of a data centre with 24 lit bays for 2.5 inch drives: 43.7 x 8.7 cm."""
    w, h, d, z = 43.7, 8.7, 30, 4.75
    slab((0, d / 2, z), (w, d, h), 0.12, p.graphite, 0.05)
    frame = slab((0, -0.3, z), (w, 1.0, h), 0.3, p.graphite, 0.08, "Y")
    cut(frame, [slab((0, -0.6, z), (w - 1.6, 1.2, h - 1.2), 0.25, p.hole, 0, "Y")], 0.04)
    pitch = (w - 1.9) / 24
    tall = h - 1.5
    glow = rising_glow("bay light", (0.03, 0.22, 1.0), tall - 1.7, 1.0)
    first = -pitch * 11.5
    parts = []
    for i in range(24):
        x = first + i * pitch
        spots = [(x, -0.45, z), (x, -0.70, z - 0.55), (x, -0.52, z - 0.55), (x, -0.90, z + tall / 2 - 0.62)]
        if not parts:
            tray = slab(spots[0], (pitch - 0.1, 0.8, tall), 0.12, p.plastic, 0.04, "Y")
            cut(tray, [slab((x, -0.7, z - 0.55), (1.2, 0.7, tall - 1.6), 0.1, p.hole, 0, "Y")], 0.03)
            parts = [tray, mesh_plate(spots[1], 1.2, tall - 1.6, 0.3, 0.115, 0.07, p.dark_steel),
                     box(spots[2], (1.2, 0.02, tall - 1.7), glow, 0),
                     slab(spots[3], (0.7, 0.12, 0.16), 0.07, p.ice, 0.02, "Y")]
        else:
            for part, spot in zip(parts, spots):
                again(part, spot)
    ears(p, h, z, -0.2, handles=False)
    for x in (-19, 19):
        for y in (4, d - 4):
            cylinder((x, y, 0.2), 1.2, 0.4, p.rubber, bevel=0.05)
    slab((0, 6, z + h / 2 + 0.02), (w - 0.6, 0.12, 0.05), 0.02, p.hole, 0)
    for x in (-19, 0, 19):
        screw((x, 4.5, z + h / 2), 0.36, p, "Z")


def status_picture():
    """What the gateway's display shows: traffic as bars under a line of text."""
    image = Image.new("RGB", (480, 240), (3, 5, 10))
    draw = ImageDraw.Draw(image)
    bars = [22, 30, 26, 44, 60, 52, 70, 88, 76, 96, 84, 66, 74, 104, 92, 80, 98, 86, 62, 70]
    for i, bar in enumerate(bars):
        draw.rounded_rectangle((30 + i * 21, 206 - bar, 43 + i * 21, 206), 5, (40, 130, 255))
    draw.ellipse((32, 34, 60, 62), (50, 230, 120))
    draw.rounded_rectangle((78, 38, 236, 58), 9, (225, 232, 245))
    draw.rounded_rectangle((352, 38, 448, 58), 9, (110, 122, 145))
    path = f"{bpy.app.tempdir}status.png"
    image.save(path)
    return path


def gateway(p):
    """A white network gateway, 14.2 x 12.7 x 3.0 cm, with a 0.96 inch status display."""
    w, d = 14.2, 12.7
    slab((0, 0, 0.35), (w - 1.6, d - 1.6, 0.5), 2.2, p.rubber, 0.05, power=2.4)
    slab((0, 0, 0.92), (w - 0.1, d - 0.1, 0.74), 2.75, p.white, 0.2, power=2.4, segments=6)
    slab((0, 0, 1.3), (w - 0.3, d - 0.3, 0.12), 2.7, p.hole, 0, power=2.4)
    shell = slab((0, 0, 2.3), (w, d, 1.92), 2.8, p.white, 0.32, power=2.4, segments=8)
    face = Face(p, (0, -d / 2, 2.22))
    face.opening(-3.0, 0, 2.62, 1.36, 0.2, 0.12, p.gloss)
    face.opening(3.95, 0, 0.5, 0.16, 0.079, 0.1, p.white)
    face.cut_from(shell, 0.025)
    slab((-3.0, -d / 2 + 0.05, 2.22), (2.56, 0.06, 1.3), 0.18, p.gloss, 0.015, "Y")
    panel((-3.0, -d / 2 + 0.017, 2.22), 2.2, 1.1, picture("status", status_picture(), 1.6), 2, None, 0.03)
    slab((3.95, -d / 2 + 0.03, 2.22), (0.46, 0.06, 0.12), 0.059, p.blue, 0.01, "Y")
    ring((0, 0, 3.262), 1.95, 1.88, 0.012, p.steel, "Z", 0.003)
