"""Models Orbit's device pictures and renders them with Blender's Cycles into Orbit/Assets.xcassets/Devices.

Setup: Python 3.13 with `pip install bpy==5.2.6 pillow`. No window or GPU is needed.
Usage: python scripts/devices/render.py [--draft] [--out DIR] [KIND ...]
  --draft renders small and noisy; --out writes plain PNGs there instead of the asset catalog.
"""
import argparse
import json
import math
import tempfile
from pathlib import Path

import bpy
from mathutils import Vector
from PIL import Image, ImageChops

REPO = Path(__file__).resolve().parents[2]
CATALOG = REPO / "Orbit/Assets.xcassets/Devices"
WALLPAPERS = REPO / "Orbit/Assets.xcassets/Wallpapers"
WIDTH, HEIGHT = 600, 440


def material(name, color, metallic=0.0, roughness=0.5, emission=None, strength=0.0, coat=0.0, alpha=1.0):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    shader = mat.node_tree.nodes["Principled BSDF"]
    shader.inputs["Base Color"].default_value = (*color, 1)
    shader.inputs["Metallic"].default_value = metallic
    shader.inputs["Roughness"].default_value = roughness
    shader.inputs["Coat Weight"].default_value = coat
    shader.inputs["Coat Roughness"].default_value = 0.08
    shader.inputs["Alpha"].default_value = alpha
    if emission:
        shader.inputs["Emission Color"].default_value = (*emission, 1)
        shader.inputs["Emission Strength"].default_value = strength
    return mat


def screen_material(wallpaper):
    """A lit display that shows one of Orbit's own wallpapers."""
    mat = material(f"screen-{wallpaper}", (0, 0, 0), roughness=0.12, coat=0.4)
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    image = nodes.new("ShaderNodeTexImage")
    image.image = bpy.data.images.load(str(WALLPAPERS / f"{wallpaper}.imageset/{wallpaper}.jpg"))
    shader = nodes["Principled BSDF"]
    links.new(image.outputs["Color"], shader.inputs["Emission Color"])
    shader.inputs["Emission Strength"].default_value = 1.05
    return mat


class Palette:
    def __init__(self):
        self.silver = material("silver", (0.74, 0.75, 0.78), 1, 0.3)
        self.graphite = material("graphite", (0.13, 0.14, 0.165), 0.85, 0.36)
        self.black = material("black", (0.012, 0.012, 0.016), 0, 0.3, coat=0.3)
        self.rubber = material("rubber", (0.02, 0.02, 0.025), 0, 0.75)
        self.key = material("key", (0.022, 0.023, 0.03), 0, 0.5)
        self.port = material("port", (0.004, 0.004, 0.005), 0, 0.6)
        self.steel = material("steel", (0.62, 0.64, 0.68), 1, 0.24)
        self.white = material("white", (0.72, 0.73, 0.77), 0, 0.36, coat=0.3)
        self.board = material("board", (0.015, 0.16, 0.075), 0.1, 0.38, coat=0.5)
        self.gold = material("gold", (0.9, 0.62, 0.22), 1, 0.3)
        self.blue_port = material("blue port", (0.03, 0.14, 0.5), 0, 0.4)
        self.green_light = material("green light", (0.1, 0.9, 0.4), emission=(0.04, 0.85, 0.25), strength=1.6)
        self.blue_light = material("blue light", (0.2, 0.5, 1), emission=(0.06, 0.32, 1.0), strength=1.8)
        self.accent_light = material("accent light", (0.5, 0.4, 1), emission=(0.32, 0.2, 1.0), strength=1.5)


def finish(obj, mat, bevel, segments=5):
    obj.data.materials.append(mat)
    if bevel:
        modifier = obj.modifiers.new("bevel", "BEVEL")
        modifier.width, modifier.segments, modifier.limit_method = bevel, segments, "ANGLE"
    for polygon in obj.data.polygons:
        polygon.use_smooth = True
    obj.modifiers.new("normals", "WEIGHTED_NORMAL")
    return obj


def box(center, size, mat, bevel=0.01, parent=None):
    bpy.ops.mesh.primitive_cube_add(size=1, location=center)
    obj = bpy.context.object
    obj.scale = size
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    obj.parent = parent
    return finish(obj, mat, bevel)


def slab(center, size, radius, mat, bevel=0.015, axis="Z", parent=None):
    """A plate with rounded corners in its plane; `axis` is the direction of its thickness, `size` its extent in x, y, z."""
    order = {"Z": (0, 1, 2), "Y": (0, 2, 1), "X": (1, 2, 0)}[axis]
    w, h, d = (size[i] for i in order)
    outline = []
    for cx, cy, start in ((w / 2 - radius, h / 2 - radius, 0), (radius - w / 2, h / 2 - radius, 90),
                          (radius - w / 2, radius - h / 2, 180), (w / 2 - radius, radius - h / 2, 270)):
        for step in range(13):
            angle = math.radians(start + step * 7.5)
            outline.append((cx + radius * math.cos(angle), cy + radius * math.sin(angle)))
    points = []
    for depth in (-d / 2, d / 2):
        for u, v in outline:
            point = [0, 0, 0]
            point[order[0]], point[order[1]], point[order[2]] = u, v, depth
            points.append(point)
    count = len(outline)
    faces = [tuple(range(count))[::-1], tuple(range(count, 2 * count))]
    faces += [(i, (i + 1) % count, (i + 1) % count + count, i + count) for i in range(count)]
    mesh = bpy.data.meshes.new("slab")
    mesh.from_pydata(points, [], faces)
    obj = bpy.data.objects.new("slab", mesh)
    bpy.context.collection.objects.link(obj)
    obj.location = center
    obj.parent = parent
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.normals_make_consistent(inside=False)
    bpy.ops.object.mode_set(mode="OBJECT")
    return finish(obj, mat, bevel, 4)


def cylinder(center, radius, depth, mat, axis="Z", bevel=0.004, parent=None):
    rotation = {"Z": (0, 0, 0), "Y": (math.pi / 2, 0, 0), "X": (0, math.pi / 2, 0)}[axis]
    bpy.ops.mesh.primitive_cylinder_add(radius=radius, depth=depth, location=center, rotation=rotation, vertices=48)
    obj = bpy.context.object
    obj.parent = parent
    return finish(obj, mat, bevel, 3)


def display(center, width, height, mat, image_aspect, parent=None):
    """An upright picture plane facing -y, cropped to fill like the wallpaper on a screen."""
    w, h = width / 2, height / 2
    mesh = bpy.data.meshes.new("display")
    mesh.from_pydata([(-w, 0, -h), (w, 0, -h), (w, 0, h), (-w, 0, h)], [], [(0, 1, 2, 3)])
    aspect = width / height
    u = min(1, aspect / image_aspect) / 2
    v = min(1, image_aspect / aspect) / 2
    layer = mesh.uv_layers.new()
    for loop, uv in zip(layer.data, ((0.5 - u, 0.5 - v), (0.5 + u, 0.5 - v), (0.5 + u, 0.5 + v), (0.5 - u, 0.5 + v))):
        loop.uv = uv
    obj = bpy.data.objects.new("display", mesh)
    bpy.context.collection.objects.link(obj)
    obj.location = center
    obj.parent = parent
    obj.data.materials.append(mat)
    return obj


def pivot(center, rotation):
    bpy.ops.object.empty_add(location=center)
    obj = bpy.context.object
    obj.rotation_euler = [math.radians(angle) for angle in rotation]
    return obj


INNER = 1000 / 704  # aspect of the wide wallpapers


def laptop(p):
    slab((0, 0, 0.055), (3.1, 2.1, 0.11), 0.14, p.graphite, 0.03)
    slab((0, 0.24, 0.111), (2.74, 1.02, 0.012), 0.05, p.port, 0.003)
    for row in range(5):
        for column in range(14):
            if row == 4 and 4 <= column <= 8:
                continue
            box((-1.27 + column * 0.1954, 0.64 - row * 0.196, 0.122), (0.165, 0.162, 0.022), p.key, 0.012)
    box((-0.098, 0.64 - 4 * 0.196, 0.122), (0.945, 0.162, 0.022), p.key, 0.012)
    slab((0, -0.66, 0.111), (1.12, 0.62, 0.008), 0.05, p.graphite, 0.003)
    lid = pivot((0, 1.0, 0.12), (-14, 0, 0))
    cylinder((0, 1.0, 0.11), 0.05, 2.5, p.black, "X")
    slab((0, 0.02, 1.02), (3.1, 0.07, 2.0), 0.12, p.graphite, 0.02, "Y", lid)
    slab((0, -0.018, 1.02), (3.03, 0.012, 1.93), 0.09, p.black, 0.004, "Y", lid)
    display((0, -0.0255, 1.045), 2.9, 1.78, screen_material("wallpaper-dunes-inner-light"), INNER, lid)
    return 3.3


def desktop(p):
    tower = (0.86, 0.1)
    slab((*tower, 1.17), (1.02, 2.2, 2.3), 0.09, p.graphite, 0.03)
    for x in (-0.4, 0.4):
        for y in (-0.9, 0.9):
            cylinder((tower[0] + x, tower[1] + y, 0.02), 0.07, 0.05, p.rubber)
    front = tower[1] - 1.1
    slab((tower[0], front - 0.012, 1.17), (0.9, 0.03, 2.16), 0.07, p.black, 0.01, "Y")
    for i in range(21):
        box((tower[0], front - 0.034, 0.3 + i * 0.066), (0.72, 0.022, 0.026), p.graphite, 0.008)
    slab((tower[0], front - 0.03, 1.72), (0.72, 0.012, 0.022), 0.01, p.accent_light, 0.002, "Y")
    cylinder((tower[0] - 0.28, front - 0.03, 2.02), 0.055, 0.02, p.steel, "Y")
    for i in range(2):
        slab((tower[0] + 0.02 + i * 0.17, front - 0.03, 2.02), (0.11, 0.012, 0.045), 0.012, p.port, 0.002, "Y")
    slab((-0.85, -0.05, 0.035), (0.95, 0.68, 0.05), 0.08, p.silver, 0.016)
    box((-0.85, 0.14, 0.55), (0.24, 0.07, 1.05), p.silver, 0.02)
    slab((-0.85, 0.02, 1.42), (2.5, 0.09, 1.5), 0.07, p.silver, 0.02, "Y")
    slab((-0.85, -0.03, 1.42), (2.46, 0.014, 1.46), 0.055, p.black, 0.004, "Y")
    display((-0.85, -0.0385, 1.42), 2.37, 1.37, screen_material("wallpaper-aurora-inner-night"), INNER)
    return 4.05


def mini(p):
    slab((0, 0, 0.42), (2.0, 2.0, 0.72), 0.3, p.silver, 0.05)
    slab((0, 0, 0.04), (1.74, 1.74, 0.1), 0.24, p.rubber, 0.02)
    slab((0, 0, 0.783), (1.5, 1.5, 0.008), 0.18, p.silver, 0.003)
    for i in range(9):
        slab((-0.4 + i * 0.1, 0.42, 0.79), (0.045, 0.5, 0.006), 0.02, p.port, 0.001)
    y = -1.003
    for x in (-0.6, -0.42):
        slab((x, y, 0.42), (0.055, 0.012, 0.17), 0.026, p.port, 0.002, "Y")
    slab((-0.12, y, 0.42), (0.28, 0.012, 0.1), 0.016, p.port, 0.002, "Y")
    box((-0.12, y - 0.003, 0.405), (0.22, 0.01, 0.03), p.blue_port, 0.003)
    cylinder((0.2, y, 0.42), 0.038, 0.012, p.port, "Y")
    cylinder((0.6, y - 0.004, 0.42), 0.06, 0.02, p.steel, "Y")
    cylinder((0.6, y - 0.016, 0.42), 0.018, 0.01, p.green_light, "Y", 0.001)
    return 2.95


def pi(p):
    slab((0, 0, 0.14), (2.5, 1.7, 0.05), 0.12, p.board, 0.008)
    for x in (-1.12, 0.62):
        for y in (-0.72, 0.72):
            cylinder((x, y, 0.168), 0.085, 0.006, p.gold, bevel=0.001)
            cylinder((x, y, 0.172), 0.05, 0.006, p.port, bevel=0.001)
            cylinder((x, y, 0.06), 0.06, 0.11, p.gold)
    box((-0.25, 0.72, 0.2), (1.48, 0.17, 0.07), p.black, 0.008)
    for i in range(20):
        for y in (0.68, 0.76):
            box((-0.93 + i * 0.0716, y, 0.29), (0.022, 0.022, 0.16), p.gold, 0.003)
    for y, height in ((0.5, 0.42), (-0.02, 0.42)):
        box((1.0, y, 0.165 + height / 2), (0.62, 0.42, height), p.steel, 0.015)
        for z in (0.29, 0.46):
            box((1.312, y, z), (0.012, 0.34, 0.1), p.port, 0.004)
            box((1.316, y, z + 0.015), (0.012, 0.28, 0.03), p.blue_port, 0.003)
    box((0.96, -0.56, 0.35), (0.7, 0.42, 0.36), p.steel, 0.015)
    box((1.312, -0.56, 0.33), (0.012, 0.3, 0.22), p.port, 0.004)
    slab((-0.28, 0.02, 0.19), (0.5, 0.5, 0.05), 0.02, p.steel, 0.008)
    slab((-0.28, 0.02, 0.216), (0.42, 0.42, 0.006), 0.015, p.silver, 0.001)
    slab((0.3, 0.05, 0.185), (0.34, 0.46, 0.04), 0.012, p.black, 0.006)
    slab((-0.84, 0.18, 0.183), (0.3, 0.3, 0.035), 0.012, p.steel, 0.006)
    for x, width in ((-0.92, 0.25), (-0.45, 0.2), (-0.12, 0.2)):
        box((x, -0.8, 0.21), (width, 0.2, 0.1), p.steel, 0.02)
        box((x, -0.902, 0.21), (width * 0.72, 0.012, 0.05), p.port, 0.004)
    for i in range(9):
        box((-0.72 + i * 0.135, -0.42 - 0.07 * (i % 2), 0.178), (0.06, 0.035, 0.028), p.black if i % 3 else p.gold, 0.004)
    for i in range(6):
        box((0.13 + i * 0.07, -0.4, 0.176), (0.03, 0.05, 0.02), p.gold if i % 2 else p.black, 0.003)
    cylinder((0.36, -0.68, 0.22), 0.07, 0.11, p.steel)
    box((-1.17, -0.42, 0.18), (0.05, 0.04, 0.03), p.green_light, 0.004)
    return 3.1


def rack_unit(p, z, height, lights, body):
    slab((0, 0, z), (2.7, 1.9, height), 0.05, body, 0.018)
    y = -0.95
    slab((0, y - 0.006, z), (2.6, 0.014, height - 0.09), 0.03, p.black, 0.004, "Y")
    for bay in range(4):
        x = -1.02 + bay * 0.47
        slab((x, y - 0.018, z), (0.43, 0.02, height - 0.16), 0.02, p.graphite, 0.006, "Y")
        for slot in range(6):
            box((x - 0.14 + slot * 0.045, y - 0.03, z), (0.02, 0.01, height - 0.28), p.port, 0.002)
        box((x + 0.165, y - 0.031, z), (0.024, 0.012, height - 0.26), p.steel, 0.004)
    cylinder((0.86, y - 0.016, z), 0.05, 0.02, p.steel, "Y")
    for i, light in enumerate(lights):
        cylinder((1.02 + i * 0.09, y - 0.016, z), 0.022, 0.014, light, "Y", 0.001)


def server(p):
    for x in (-1.1, 1.1):
        for y in (-0.7, 0.7):
            cylinder((x, y, 0.03), 0.09, 0.07, p.rubber)
    for i in range(3):
        rack_unit(p, 0.32 + i * 0.53, 0.49, [p.green_light, p.blue_light], p.graphite)
    return 4.7


def gateway(p):
    slab((0, 0, 0.24), (2.5, 1.5, 0.34), 0.2, p.white, 0.05)
    slab((0, 0, 0.05), (2.2, 1.24, 0.08), 0.15, p.rubber, 0.015)
    slab((0, 0.02, 0.413), (1.5, 0.78, 0.006), 0.12, p.white, 0.002)
    for i in range(13):
        slab((-0.6 + i * 0.1, 0.02, 0.416), (0.036, 0.5, 0.006), 0.016, p.port, 0.001)
    y = -0.753
    for i in range(4):
        x = -0.92 + i * 0.3
        slab((x, y, 0.235), (0.22, 0.014, 0.17), 0.018, p.steel, 0.004, "Y")
        box((x, y - 0.006, 0.23), (0.17, 0.012, 0.12), p.port, 0.004)
        for side in (-0.06, 0.06):
            box((x + side, y - 0.01, 0.303), (0.035, 0.01, 0.014), p.green_light if (i + (side > 0)) % 3 else p.gold, 0.002)
    for i in range(3):
        cylinder((0.62 + i * 0.13, y - 0.004, 0.24), 0.022, 0.012, p.green_light if i else p.blue_light, "Y", 0.001)
    for x, lean in ((-1.05, -9), (-0.35, -3), (0.35, 3), (1.05, 9)):
        mast = pivot((x, 0.72, 0.3), (-4, lean, 0))
        cylinder((0, 0, 0.05), 0.075, 0.16, p.white, parent=mast)
        slab((0, 0, 0.78), (0.15, 0.07, 1.36), 0.034, p.white, 0.02, "Y", mast)
    return 3.15


def cloud(p):
    """A cloud that floats over a small server: a machine that lives somewhere else."""
    bpy.ops.object.metaball_add(type="BALL", location=(0, 0, 0))
    ball = bpy.context.object
    ball.data.resolution = ball.data.render_resolution = 0.05
    ball.data.threshold = 0.35
    ball.data.elements.remove(ball.data.elements[0])
    for x, y, z, radius in ((-0.98, 0, 1.18, 0.66), (-0.42, 0.06, 1.55, 0.86), (0.34, 0.08, 1.68, 0.98), (1.02, 0, 1.24, 0.72),
                            (0.02, -0.18, 1.12, 0.8), (-0.55, -0.12, 1.05, 0.66), (0.62, -0.16, 1.08, 0.7)):
        element = ball.data.elements.new()
        element.co, element.radius = (x, y, z), radius
    bpy.ops.object.convert(target="MESH")
    mesh = bpy.context.object
    mesh.data.materials.append(material("vapor", (0.76, 0.81, 0.96), 0, 0.45, coat=0.25))
    for polygon in mesh.data.polygons:
        polygon.use_smooth = True
    slab((0, 0, 0.24), (2.1, 1.3, 0.3), 0.12, p.graphite, 0.03)
    slab((0, -0.655, 0.24), (1.98, 0.014, 0.22), 0.05, p.black, 0.004, "Y")
    for i in range(3):
        cylinder((0.58 + i * 0.12, -0.666, 0.24), 0.026, 0.012, p.blue_light if i else p.green_light, "Y", 0.001)
    for i in range(12):
        box((-0.82 + i * 0.09, -0.664, 0.24), (0.035, 0.012, 0.11), p.graphite, 0.004)
    return 3.15


def phone(p):
    """A neutral foldable, unfolded."""
    body = pivot((0, 0, 0.05), (-14, 0, 0))
    slab((0, 0, 1.12), (2.72, 0.1, 2.1), 0.24, p.silver, 0.03, "Y", body)
    slab((0, -0.045, 1.12), (2.65, 0.02, 2.03), 0.21, p.black, 0.006, "Y", body)
    # The picture has square corners, so a clip in the shape of the screen rounds it.
    screen = slab((0, -0.0575, 1.12), (2.55, 0.004, 1.93), 0.17, screen_material("wallpaper-coast-inner-light"), 0, "Y", body)
    layer = screen.data.uv_layers.new()
    for loop in screen.data.loops:
        point = screen.data.vertices[loop.vertex_index].co
        layer.data[loop.index].uv = (0.5 + point.x / 2.55 * 0.94, 0.5 + point.z / 1.93)
    box((0, -0.0605, 1.12), (0.012, 0.002, 1.93), material("crease", (0, 0, 0), roughness=0.3, alpha=0.18), 0, body)
    cylinder((1.12, -0.061, 1.93), 0.045, 0.004, p.port, "Y", 0.001, body)
    return 3.05


KINDS = {"laptop": laptop, "desktop": desktop, "mini": mini, "pi": pi, "cloud": cloud, "gateway": gateway,
         "server": server, "phone": phone}


def light(location, target, size, power, color=(1, 1, 1)):
    bpy.ops.object.light_add(type="AREA", location=location)
    lamp = bpy.context.object
    lamp.data.size, lamp.data.energy, lamp.data.color = size, power, color
    lamp.rotation_euler = (Vector(target) - Vector(location)).to_track_quat("-Z", "Y").to_euler()


def stage(kind, draft):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    width = KINDS[kind](Palette())
    bpy.context.view_layer.update()
    corners = [obj.matrix_world @ Vector(corner) for obj in scene.objects if obj.type == "MESH" for corner in obj.bound_box]

    # The same camera direction for every device; only the distance follows its size.
    turn, tilt = math.radians(-24), math.radians(19)
    view = Vector((math.sin(turn) * math.cos(tilt), -math.cos(turn) * math.cos(tilt), math.sin(tilt)))
    bpy.ops.object.camera_add()
    camera = bpy.context.object
    camera.data.lens, camera.data.sensor_width = 85, 36
    camera.rotation_euler = (-view).to_track_quat("-Z", "Y").to_euler()
    right = camera.rotation_euler.to_matrix() @ Vector((1, 0, 0))
    up = camera.rotation_euler.to_matrix() @ Vector((0, 1, 0))
    xs, ys = [c.dot(right) for c in corners], [c.dot(up) for c in corners]
    # Room for the shadow at the bottom.
    span = max((max(xs) - min(xs)) / 0.86, (max(ys) - min(ys)) / 0.82 * WIDTH / HEIGHT, width)
    middle = right * ((max(xs) + min(xs)) / 2) + up * ((max(ys) + min(ys)) / 2 - span * 0.012)
    camera.location = middle + view * (span * 85 / 36)
    scene.camera = camera

    bpy.ops.mesh.primitive_plane_add(size=40)
    bpy.context.object.is_shadow_catcher = True
    light((-3.4, -3.6, 6.2), (0, 0, 0.6), 3.6, 235, (1, 0.98, 0.95))
    light((4.6, -2.4, 3.2), (0, 0, 0.8), 3.0, 85, (0.86, 0.9, 1))
    light((1.5, 4.8, 4.4), (0, 0, 1), 3.4, 210, (0.93, 0.94, 1))

    world = bpy.data.worlds.new("sky")
    scene.world = world
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.62, 0.66, 0.78, 1)
    world.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.42

    scene.render.engine = "CYCLES"
    scene.render.threads_mode, scene.render.threads = "FIXED", 2
    scene.cycles.device = "CPU"
    scene.cycles.samples = 12 if draft else 64
    scene.cycles.use_denoising = True
    scene.cycles.max_bounces = 6
    scene.render.film_transparent = True
    scene.view_settings.view_transform = "Standard"
    scene.render.resolution_x, scene.render.resolution_y = WIDTH, HEIGHT
    scene.render.resolution_percentage = 50 if draft else 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"


def faded(picture):
    """The picture with its shadow, the pure black pixels, ending softly before the edges."""
    def ramp(size, share):
        steps = (min(1, (min(i, size - 1 - i) + 0.5) / (size * share)) for i in range(size))
        return [t * t * (3 - 2 * t) for t in steps]

    columns, rows = ramp(picture.width, 0.24), ramp(picture.height, 0.13)
    mask = Image.new("L", picture.size)
    mask.putdata([round(255 * x * y) for y in rows for x in columns])
    red, green, blue, alpha = picture.split()
    lit = ImageChops.lighter(ImageChops.lighter(red, green), blue).point(lambda value: min(255, value * 16))
    picture.putalpha(ImageChops.multiply(alpha, ImageChops.lighter(mask, lit)))
    return picture


def render(kind, draft, out):
    stage(kind, draft)
    with tempfile.TemporaryDirectory() as folder:
        path = Path(folder) / "render.png"
        bpy.context.scene.render.filepath = str(path)
        bpy.ops.render.render(write_still=True)
        picture = faded(Image.open(path).convert("RGBA"))
    if out:
        out.mkdir(parents=True, exist_ok=True)
        picture.save(out / f"{kind}.png")
        return
    name = f"device-{kind}"
    folder = CATALOG / f"{name}.imageset"
    folder.mkdir(parents=True, exist_ok=True)
    picture.save(folder / f"{name}.png", optimize=True)
    (folder / "Contents.json").write_text(json.dumps({
        "images": [{"filename": f"{name}.png", "idiom": "universal", "scale": "3x"}],
        "info": {"author": "xcode", "version": 1},
    }, indent=2) + "\n")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("kinds", nargs="*", metavar="KIND")
    parser.add_argument("--draft", action="store_true")
    parser.add_argument("--out", type=Path)
    options = parser.parse_args()
    if unknown := set(options.kinds) - set(KINDS):
        parser.error(f"unknown kind: {', '.join(sorted(unknown))}")
    for kind in options.kinds or KINDS:
        render(kind, options.draft, options.out)


if __name__ == "__main__":
    main()
