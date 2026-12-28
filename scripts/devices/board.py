"""A single-board computer with the measures of the Raspberry Pi 5's public mechanical drawing."""
import random

import bpy
from PIL import Image, ImageDraw, ImageFont

from materials import material
from shapes import Face, again, box, cut, cylinder, finish, link, outline, prism, slab

LENGTH, DEPTH = 85.0, 56.0  # mm
TOP = 1.0  # cm, the upper side of the board above the desk
HOLES = [(3.5, 3.5), (61.5, 3.5), (3.5, 52.5), (61.5, 52.5)]


def artwork():
    """The board's upper side: solder mask over copper, gold pads and white print. Returns the colours and the bare metal."""
    scale = 34
    size = (int(LENGTH * scale), int(DEPTH * scale))
    color, metal = Image.new("RGB", size, (3, 56, 30)), Image.new("L", size, 0)
    draw, bare = ImageDraw.Draw(color), ImageDraw.Draw(metal)
    chance = random.Random(5)
    trace, gold, print_white = (38, 146, 84), (205, 160, 88), (244, 248, 244)

    def at(x, y):
        return x * scale, (DEPTH - y) * scale

    def rect(target, x, y, w, h, fill):
        (left, bottom), (right, top) = at(x - w / 2, y - h / 2), at(x + w / 2, y + h / 2)
        target.rectangle((left, top, right, bottom), fill)

    def bundle(x, y, turns, count, pitch=0.32, width=0.19):
        """Parallel traces that follow the same turns of (dx, dy)."""
        for i in range(count):
            shift = i * pitch
            path, px, py = [], x, y
            path.append(at(px + shift * (turns[0][0] == 0), py + shift * (turns[0][1] == 0)))
            for dx, dy in turns:
                px, py = px + dx, py + dy
                path.append(at(px + shift * 0.7, py + shift * 0.7))
            draw.line(path, trace, int(width * scale), joint="curve")
            for end in (path[0], path[-1]):
                r = 0.17 * scale
                draw.ellipse((end[0] - r, end[1] - r, end[0] + r, end[1] + r), (44, 128, 84))
                draw.ellipse((end[0] - r / 2, end[1] - r / 2, end[0] + r / 2, end[1] + r / 2), (8, 40, 26))

    for x, y, turns, count in (
            (27, 31, [(0, 3.5)], 40), (42, 18, [(4, 0), (4, 4), (0, 9), (3, 3)], 14), (64, 31, [(3, 0), (3, -3), (3, 0)], 6),
            (64, 38, [(3, 0), (4, 4)], 6), (56, 41, [(0, 4), (-3, 3), (0, 3)], 12), (26, 14, [(0, -4), (-1, -3)], 8),
            (36, 14, [(0, -4), (2, -3)], 8), (24, 26, [(-5, 0), (-4, 4), (-9, 0)], 8), (17, 40, [(5, 0), (4, 7)], 8),
            (24, 20, [(-6, 0), (-3, -3)], 7), (60, 29, [(0, -5), (3, -3), (0, -8)], 5), (42, 26, [(5, 0), (0, 0)], 12),
            (46, 17, [(0, 5), (3, 3), (0, 14)], 7), (20, 48, [(24, 0)], 5), (8, 33, [(0, -8), (3, -3)], 6)):
        bundle(x, y, turns, count)
    for _ in range(520):  # stitching vias
        x, y, r = chance.uniform(1, 84), chance.uniform(1, 55), 0.2 * scale
        px, py = at(x, y)
        draw.ellipse((px - r, py - r, px + r, py + r), (30, 112, 70))
        draw.ellipse((px - r / 2, py - r / 2, px + r / 2, py + r / 2), (6, 36, 24))
    for x, y in HOLES:
        px, py = at(x, y)
        r = 3.0 * scale
        for target, fill in ((draw, gold), (bare, 255)):
            target.ellipse((px - r, py - r, px + r, py + r), fill)
    font = ImageFont.load_default(int(1.8 * scale))
    small = ImageFont.load_default(int(1.2 * scale))

    def frame(x, y, w, h):
        (left, bottom), (right, top) = at(x - w / 2, y - h / 2), at(x + w / 2, y + h / 2)
        draw.rectangle((left, top, right, bottom), outline=print_white, width=int(0.24 * scale))

    frame(32.5, 52.5, 51.6, 5.8)
    frame(33.05, 22.9, 18.4, 18.4)
    frame(33.1, 39.1, 15.8, 11.2)
    frame(58.4, 35, 13.2, 13.2)
    frame(11.2, 15.2, 7.6, 7.2)
    frame(48.8, 8.4, 4.2, 16.4)
    frame(55, 8.4, 4.2, 16.4)
    for text, x, y in (("J8", 5.6, 48.0), ("USB 2", 63.0, 47.0), ("USB 3", 63.6, 17.6), ("CAM/DISP 0", 44.6, 17.6), ("CAM/DISP 1", 52.0, 19.4),
                       ("PWR IN", 7.8, 8.4), ("VIDEO 0", 22.6, 9.4), ("VIDEO 1", 36.2, 9.4), ("PCIe", 5.0, 30.0), ("8 GB", 43.0, 46.6),
                       ("FAN", 59.8, 44.6), ("UART", 30.2, 7.2)):
        draw.text(at(x, y), text, print_white, font)
    for i in range(70):
        draw.text(at(chance.uniform(4, 64), chance.uniform(5, 48)), f"{chance.choice('RCLU')}{chance.randint(1, 99)}",
                  (205, 220, 208), small)
    paths = f"{bpy.app.tempdir}board-color.png", f"{bpy.app.tempdir}board-metal.png"
    color.save(paths[0])
    metal.save(paths[1])
    return paths


def mask_material():
    mat = material("solder mask", (0, 0.1, 0.05), 0, 0.38, coat=0.12)
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    shader = nodes["Principled BSDF"]
    for path, target in zip(artwork(), ("Base Color", "Metallic")):
        image = nodes.new("ShaderNodeTexImage")
        image.image = bpy.data.images.load(str(path))
        links.new(image.outputs["Color"], shader.inputs[target])
        if target == "Metallic":
            image.image.colorspace_settings.name = "Non-Color"
        else:
            height = nodes.new("ShaderNodeBump")
            height.inputs["Distance"].default_value = 0.004
            links.new(image.outputs["Color"], height.inputs["Height"])
            links.new(height.outputs["Normal"], shader.inputs["Normal"])
    return mat


def spot(x, y, z=0.0):
    """Millimetres on the board, from its lower left corner, to the scene."""
    return ((x - LENGTH / 2) / 10, (y - DEPTH / 2) / 10, TOP + z / 10)


def part(x, y, w, d, h, mat, bevel=0.01, lift=0.0, radius=None):
    center, size = spot(x, y, lift + h / 2), (w / 10, d / 10, h / 10)
    if radius:
        return slab(center, size, radius / 10, mat, bevel)
    return box(center, size, mat, bevel)


def passive(p, x, y, long=1.0, wide=0.5, turned=False, body=None):
    """A chip capacitor or resistor with its two soldered ends."""
    w, d = (wide, long) if turned else (long, wide)
    part(x, y, w * 0.98, d * 0.98, wide * 0.9, body or p.ceramic, 0.005)
    for side in (-1, 1):
        dx, dy = (0, side * long * 0.4) if turned else (side * long * 0.4, 0)
        part(x + dx, y + dy, wide * 1.06 if turned else long * 0.26, long * 0.26 if turned else wide * 1.06, wide * 0.96, p.tin, 0.008)


def usb_stack(p, y):
    """Two stacked USB sockets in one shell, 13.1 mm wide and 16 mm high, open to the right."""
    center = spot(79.4, y, 8.0)
    shell = box(center, (1.72, 1.31, 1.58), p.nickel, 0.03)
    face = Face(p, (center[0] + 0.86, center[1], center[2]), 90)
    tongue = p.blue_tongue if y < 40 else p.plastic
    for level in (-0.37, 0.37):
        face.opening(0, level, 1.16, 0.52, 0.03, 1.4)
        box((0, 0.55, level + 0.09), (0.98, 0.95, 0.17), tongue, 0.015, face.frame)
        for i in range(4):
            box((-0.33 + i * 0.22, 0.5, level - 0.005), (0.09, 0.8, 0.02), p.gold, 0, face.frame)
    face.cut_from(shell, 0.012)
    # The flared lips and the spring tabs pressed out of the shell.
    for level in (-0.76, 0.0, 0.76):
        box((center[0] + 0.87, center[1], center[2] + level), (0.06, 1.36, 0.05), p.nickel, 0.015)
    for side in (-1, 1):
        box((center[0] + 0.87, center[1] + side * 0.645, center[2]), (0.06, 0.05, 1.56), p.nickel, 0.015)
    for dy in (-0.3, 0.3):
        slab((center[0] + 0.35, center[1] + dy, center[2] + 0.79), (0.55, 0.26, 0.025), 0.05, p.nickel, 0.008)
        box((center[0] + 0.05, center[1] + dy, center[2] + 0.792), (0.06, 0.3, 0.012), p.hole, 0)
    for level in (-0.37, 0.37):
        slab((center[0] + 0.3, center[1] - 0.655, center[2] + level), (0.6, 0.025, 0.24), 0.05, p.nickel, 0.008, "Y")
        box((center[0] - 0.03, center[1] - 0.66, center[2] + level), (0.05, 0.012, 0.28), p.hole, 0)


def network_socket(p):
    center = spot(77.4, 10.2, 6.75)
    shell = box(center, (2.12, 1.59, 1.35), p.nickel, 0.03)
    face = Face(p, (center[0] + 1.06, center[1], center[2]), 90)
    face.opening(0, -0.02, 1.36, 1.12, 0.03, 0.12, p.plastic)
    inner = box((0, 0.6, -0.02), (1.34, 1.0, 1.1), p.plastic, 0.01, face.frame)
    face.cut_from(shell, 0.012)
    throat = Face(p, (0, 0.1, 0), 0, face.frame)
    throat.network(0, -0.05, lights=False)
    throat.cut_from(inner, 0.01)
    for side, light in ((-0.52, p.green), (0.52, p.amber)):
        box((side, 0.09, 0.44), (0.2, 0.03, 0.12), light, 0.01, face.frame)
    slab((center[0], center[1] - 0.8, center[2] - 0.1), (0.9, 0.025, 0.3), 0.05, p.nickel, 0.008, "Y")
    slab((center[0] - 0.1, center[1], center[2] + 0.677), (1.0, 0.7, 0.012), 0.05, p.nickel, 0.004)


def edge_socket(p, x, width, height, depth, radius, tongue):
    """A USB-C or micro video socket at the front edge."""
    center = spot(x, depth / 2 - 1.3, height / 2 + 0.1)
    shell = slab(center, (width / 10, depth / 10, height / 10), radius / 10, p.nickel, 0.012, "Y")
    face = Face(p, (center[0], center[1] - depth / 20, center[2]))
    face.opening(0, 0, width / 10 - 0.07, height / 10 - 0.07, max(radius / 10 - 0.035, 0.02), depth / 10 - 0.1)
    face.cut_from(shell, 0.008)
    box((0, 0.3, 0), (tongue / 10, 0.5, 0.07), p.plastic, 0.01, face.frame)
    for side in (-1, 1):
        part(x + side * (width / 2 + 0.3), 3.2, 1.0, 1.6, 0.4, p.tin, 0.015)


def flat_cable_socket(p, x, y, w, d, height=2.6):
    part(x, y, w, d, height, p.cream, 0.015)
    if d > w:
        part(x - w * 0.22, y, w * 0.42, d * 1.04, height + 0.5, p.plastic, 0.015)
        for i in range(int(d / 0.8)):
            part(x + w * 0.58, y - d / 2 + 0.8 + i * 0.8 * 0.95, 0.7, 0.3, 0.3, p.tin, 0)


def header(p, x, y, columns, rows, tall=8.5):
    pitch = 2.54
    part(x, y, columns * pitch, rows * pitch, 2.5, p.plastic, 0.02)
    pin = None
    for column in range(columns):
        for row in range(rows):
            px, py = x + (column - (columns - 1) / 2) * pitch, y + (row - (rows - 1) / 2) * pitch
            if pin is None:
                pin = part(px, py, 0.64, 0.64, tall, p.gold, 0.018)
            else:
                again(pin, spot(px, py, tall / 2))


def pi(p):
    mask = mask_material()
    plate = finish(link("board", prism(outline(8.5, 5.6, 0.3), 0.14), (0, 0, TOP - 0.07)), mask, 0)
    fibre = material("board edge", (0.05, 0.13, 0.06), 0, 0.55)
    plate.data.materials.append(fibre)
    layer = plate.data.uv_layers.new()
    for polygon in plate.data.polygons:
        polygon.use_smooth = False
        polygon.material_index = 0 if polygon.normal.z > 0.9 else 1
        for index in polygon.loop_indices:
            point = plate.data.vertices[plate.data.loops[index].vertex_index].co
            layer.data[index].uv = (point.x / 8.5 + 0.5, point.y / 5.6 + 0.5)
    tools = []
    for x, y in HOLES:
        cx, cy, _ = spot(x, y)
        tools.append(cylinder((cx, cy, TOP - 0.07), 0.135, 1, p.hole, bevel=0))
    cut(plate, tools, 0)
    for x, y in HOLES:  # brass standoffs
        cx, cy, _ = spot(x, y)
        cylinder((cx, cy, TOP / 2 - 0.07), 0.24, TOP - 0.15, p.brass, bevel=0.02, sides=6)

    # Processor: green carrier, metal lid.
    carrier = material("carrier", (0.02, 0.11, 0.05), 0, 0.4)
    part(33.05, 22.9, 17, 17, 1.0, carrier, 0.01)
    part(33.05, 22.9, 14.6, 14.6, 1.3, p.nickel, 0.03, 1.0, 0.8)
    part(33.05, 22.9, 12.4, 12.4, 0.35, p.nickel, 0.03, 2.2, 0.6)
    part(33.1, 39.1, 14.5, 10, 1.0, p.chip, 0.015)
    part(58.4, 35, 12, 12, 1.1, p.chip, 0.015)
    part(11.2, 15.2, 6, 6, 0.9, p.chip, 0.012)
    network_chip = part(64, 23.5, 5.6, 5.6, 0.9, p.chip, 0.012)
    network_chip.rotation_euler.z = 0.7854
    ink = material("laser marking", (0.16, 0.16, 0.165), 0, 0.6)
    for x, y, w, h in ((33.1, 39.1, 14.5, 1.0), (58.4, 35, 12, 1.1), (11.2, 15.2, 6, 0.9)):
        for line, share in enumerate((0.55, 0.42, 0.5)):
            part(x - w * (0.6 - share) * 0.5, y + w * 0.13 - line * w * 0.13, w * share, w * 0.05, 0.02, ink, 0, h)
        cx, cy, cz = spot(x - w * 0.4, y - w * 0.24, h)
        cylinder((cx, cy, cz), w * 0.004, 0.003, ink, bevel=0)
    # Radio module under its shield.
    part(12.5, 42.4, 10.6, 13.2, 1.5, p.nickel, 0.03, 0, 0.6)
    part(12.5, 42.4, 9.0, 11.6, 0.08, p.nickel, 0.01, 1.5, 0.4)

    header(p, 32.5, 52.5, 20, 2)
    header(p, 61.3, 9.6, 2, 2, 6)
    usb_stack(p, 47)
    usb_stack(p, 29.1)
    network_socket(p)
    edge_socket(p, 11.2, 8.9, 3.2, 7.4, 1.55, 6.6)
    edge_socket(p, 25.8, 6.6, 3.3, 7.8, 0.7, 4.6)
    edge_socket(p, 39.2, 6.6, 3.3, 7.8, 0.7, 4.6)
    flat_cable_socket(p, 48.8, 8.4, 3, 15.5, 3.6)
    flat_cable_socket(p, 55, 8.4, 3, 15.5, 3.6)
    flat_cable_socket(p, 2.6, 30.3, 2.8, 10.4, 2.0)
    part(67.6, 44, 4.2, 7.5, 3.4, p.cream, 0.02)
    part(67.6, 44, 2.6, 6.0, 3.45, p.hole, 0)
    part(32.3, 3.9, 5.4, 3.2, 3.0, p.cream, 0.02)
    part(32.3, 3.6, 4.2, 1.6, 3.05, p.hole, 0)
    part(19.0, 4.8, 4.0, 2.8, 3.0, p.cream, 0.02)
    # Power button and status light at the left edge.
    part(1.3, 18.4, 2.4, 4.4, 1.8, p.nickel, 0.02)
    part(-0.2, 18.4, 0.9, 2.0, 1.0, p.white, 0.02, 0.4)
    part(0.9, 13.3, 1.0, 1.8, 0.9, p.green, 0.01)
    for x, y in ((7, 22), (10, 22), (13.2, 22), (16, 22), (19, 14.5), (19, 18.5)):
        part(x, y, 2.4, 2.4, 1.5, p.dark_steel, 0.03, 0, 0.3)
    chance = random.Random(11)
    for i in range(7):  # decoupling around the large chips
        for x, y, turned in ((26 + i * 2.3, 12.9, True), (26 + i * 2.3, 32.7, True), (22.9, 16 + i * 2.2, False),
                             (43.2, 16 + i * 2.2, False), (53 + i * 1.8, 27.4, True), (53 + i * 1.8, 42.8, True),
                             (50.6, 30 + i * 1.7, False), (24.2, 35.4 + i * 1.3, False), (7 + i * 1.5, 10.6, True)):
            passive(p, x, y, chance.choice((1.0, 1.0, 1.6)), 0.6 if i % 3 else 0.8, turned, p.chip if chance.random() < 0.3 else None)
    for i in range(34):
        x, y = chance.choice(((chance.uniform(19, 23), chance.uniform(24, 47)), (chance.uniform(43, 50), chance.uniform(20, 47)),
                              (chance.uniform(5, 22), chance.uniform(24, 34)), (chance.uniform(41, 46), chance.uniform(8, 13))))
        passive(p, x, y, 1.0, 0.5, chance.random() < 0.5, p.chip if chance.random() < 0.4 else None)
    part(43.8, 12, 1.9, 2.8, 1.0, p.chip, 0.01)
