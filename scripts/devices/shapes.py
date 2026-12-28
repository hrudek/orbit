"""Building blocks of the device models. Lengths are centimetres; a device stands on z = 0 and faces -y."""
import math

import bmesh
import bpy

AXES = {"Z": (0, 1, 2), "Y": (0, 2, 1), "X": (1, 2, 0)}  # width, height and thickness of a plate


def link(name, mesh, center=(0, 0, 0), parent=None):
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    obj.location, obj.parent = center, parent
    return obj


def pivot(center, rotation=(0, 0, 0), parent=None):
    obj = link("pivot", None, center, parent)
    obj.rotation_euler = [math.radians(angle) for angle in rotation]
    return obj


def soften(obj, width, segments, name="bevel"):
    modifier = obj.modifiers.new(name, "BEVEL")
    modifier.width, modifier.segments, modifier.limit_method = width, segments, "ANGLE"
    modifier.angle_limit = math.radians(32)


def finish(obj, mat, bevel, segments=4):
    if mat:
        obj.data.materials.append(mat)
    if bevel:
        soften(obj, bevel, segments)
    for polygon in obj.data.polygons:
        polygon.use_smooth = True
    obj.modifiers.new("normals", "WEIGHTED_NORMAL").keep_sharp = True
    return obj


def outline(width, height, radius, power=2.0, steps=12):
    """A rounded rectangle; a `power` above 2 gives corners whose curvature starts softly, as on phones."""
    points = []
    for sx, sy, start in ((1, 1, 0), (-1, 1, 90), (-1, -1, 180), (1, -1, 270)):
        for step in range(steps + 1):
            angle = math.radians(start + 90 * step / steps)
            c, s = math.cos(angle), math.sin(angle)
            points.append((sx * (width / 2 - radius) + math.copysign(abs(c) ** (2 / power), c) * radius,
                           sy * (height / 2 - radius) + math.copysign(abs(s) ** (2 / power), s) * radius))
    return points


def prism(points, depth, axis="Z"):
    """The outline pulled to a plate, centred on the origin."""
    order, count = AXES[axis], len(points)
    corners = []
    for level in (-depth / 2, depth / 2):
        for u, v in points:
            corner = [0, 0, 0]
            corner[order[0]], corner[order[1]], corner[order[2]] = u, v, level
            corners.append(corner)
    faces = [tuple(range(count)), tuple(range(count, 2 * count))]
    faces += [(i, (i + 1) % count, (i + 1) % count + count, i + count) for i in range(count)]
    shape = bmesh.new()
    vertices = [shape.verts.new(corner) for corner in corners]
    for face in faces:
        shape.faces.new([vertices[i] for i in face])
    bmesh.ops.remove_doubles(shape, verts=shape.verts, dist=1e-5)
    bmesh.ops.recalc_face_normals(shape, faces=shape.faces)
    mesh = bpy.data.meshes.new("prism")
    shape.to_mesh(mesh)
    shape.free()
    return mesh


def slab(center, size, radius, mat, bevel=0.02, axis="Z", parent=None, power=2.0, segments=4):
    """A plate of `size` (x, y, z) with rounded corners; `axis` is the direction of its thickness."""
    w, h, d = (size[i] for i in AXES[axis])
    return finish(link("slab", prism(outline(w, h, radius, power), d, axis), center, parent), mat, bevel, segments)


def box(center, size, mat, bevel=0.02, parent=None, segments=3):
    w, h, d = size
    square = [(-w / 2, -h / 2), (w / 2, -h / 2), (w / 2, h / 2), (-w / 2, h / 2)]
    return finish(link("box", prism(square, d), center, parent), mat, bevel, segments)


def cylinder(center, radius, depth, mat, axis="Z", bevel=0.01, parent=None, sides=48):
    circle = [(radius * math.cos(math.tau * i / sides), radius * math.sin(math.tau * i / sides)) for i in range(sides)]
    return finish(link("cylinder", prism(circle, depth, axis), center, parent), mat, bevel, 3)


def ring(center, outer, inner, depth, mat, axis="Y", bevel=0.01, parent=None):
    obj = cylinder(center, outer, depth, mat, axis, bevel, parent, 64)
    cut(obj, [cylinder(center, inner, depth * 3, mat, axis, 0, parent, 64)], bevel)
    return obj


def cut(obj, tools, edge=0.02):
    """Cuts the tools out of the object, with a chamfer along the openings. The walls take the tools' material."""
    group = bpy.data.collections.new("cut")
    for tool in tools:
        for collection in tool.users_collection:
            collection.objects.unlink(tool)
        group.objects.link(tool)
        tool.hide_render = True
    bpy.context.scene.collection.children.link(group)
    normals = obj.modifiers["normals"]
    obj.modifiers.remove(normals)
    opening = obj.modifiers.new("cut", "BOOLEAN")
    opening.operand_type, opening.collection, opening.solver = "COLLECTION", group, "EXACT"
    opening.material_mode = "TRANSFER"
    if edge:
        soften(obj, edge, 2, "chamfer")
    obj.modifiers.new("normals", "WEIGHTED_NORMAL").keep_sharp = True
    return obj


def again(obj, center):
    """Another copy that shares the finished mesh, with its cuts and bevels."""
    if obj.modifiers:
        shape = obj.evaluated_get(bpy.context.evaluated_depsgraph_get())
        obj.data = bpy.data.meshes.new_from_object(shape)
        obj.modifiers.clear()
    twin = obj.copy()
    bpy.context.collection.objects.link(twin)
    twin.location = center
    return twin


def panel(center, width, height, mat, image_aspect, parent=None, radius=0.1, power=2.0):
    """A picture facing -y with rounded corners, cropped to fill."""
    aspect = width / height
    u, v = min(1, aspect / image_aspect), min(1, image_aspect / aspect)
    obj = link("panel", prism(outline(width, height, radius, power), 0.004, "Y"), center, parent)
    obj.data.materials.append(mat)
    layer = obj.data.uv_layers.new()
    for loop in obj.data.loops:
        point = obj.data.vertices[loop.vertex_index].co
        layer.data[loop.index].uv = (0.5 + point.x / width * u, 0.5 + point.z / height * v)
    return obj


def folded(profile, height, radius, mat, z, image_aspect=None, parent=None):
    """A strip along a bent `profile` of (x, y), upright and facing -y, its far corners rounded by `radius`."""
    lengths = [0.0]
    for (ax, ay), (bx, by) in zip(profile, profile[1:]):
        lengths.append(lengths[-1] + math.hypot(bx - ax, by - ay))
    width = lengths[-1]
    vertices, places = [], []
    aspect = width / height
    u, v = min(1, aspect / (image_aspect or 1)), min(1, (image_aspect or 1) / aspect)
    for (x, y), length in zip(profile, lengths):
        inset = max(0, radius - min(length, width - length))
        half = height / 2 - (radius - math.sqrt(max(0, radius * radius - inset * inset)))
        for side in (-1, 1):
            vertices.append((x, y, z + side * half))
            places.append((0.5 + (length / width - 0.5) * u, 0.5 + side * half / height * v))
    mesh = bpy.data.meshes.new("folded")
    mesh.from_pydata(vertices, [], [(i, i + 2, i + 3, i + 1) for i in range(0, len(vertices) - 2, 2)])
    layer = mesh.uv_layers.new()
    for loop in mesh.loops:
        layer.data[loop.index].uv = places[loop.vertex_index]
    for polygon in mesh.polygons:
        polygon.use_smooth = True
    mesh.materials.append(mat)
    return link("folded", mesh, parent=parent)


def mesh_plate(center, width, height, pitch, hole, thickness, mat, parent=None, axis="Y"):
    """Perforated sheet metal with staggered hexagonal holes."""
    order = AXES[axis]
    step = pitch * math.sqrt(3) / 2
    columns, rows = max(1, int(width / pitch)), max(1, int(height / step))
    dx, dy = width / (columns + 0.5), height / rows
    vertices, faces = [], []

    def add(u, v, level):
        point = [0, 0, 0]
        point[order[0]], point[order[1]], point[order[2]] = u - width / 2, v - height / 2, level
        vertices.append(point)
        return len(vertices) - 1

    for row in range(rows):
        for column in range(columns):
            cx, cy = (column + 0.5 + 0.5 * (row % 2)) * dx, (row + 0.5) * dy
            frame, rim, back = [], [], []
            for i in range(12):
                angle = math.tau * i / 12
                c, s = math.cos(angle), math.sin(angle)
                reach = min(dx / 2 / max(abs(c), 1e-6), dy / 2 / max(abs(s), 1e-6))
                frame.append(add(cx + c * reach, cy + s * reach, -thickness / 2))
                # The hexagon has its corners at every second of the twelve directions.
                r = hole if i % 2 else hole * math.cos(math.pi / 6)
                rim.append(add(cx + c * r, cy + s * r, -thickness / 2))
                back.append(add(cx + c * r, cy + s * r, thickness / 2))
            for i in range(12):
                j = (i + 1) % 12
                faces += [(frame[i], frame[j], rim[j], rim[i]), (rim[i], rim[j], back[j], back[i])]
        # The half cell that the stagger leaves at one end.
        left = 0 if row % 2 else width - dx / 2
        corners = [(left, row * dy), (left + dx / 2, row * dy), (left + dx / 2, (row + 1) * dy), (left, (row + 1) * dy)]
        faces.append(tuple(add(u, v, -thickness / 2) for u, v in corners))
    mesh = bpy.data.meshes.new("mesh plate")
    mesh.from_pydata(vertices, [], faces)
    mesh.materials.append(mat)
    return link("mesh plate", mesh, center, parent)


def screw(center, radius, p, axis="Y", parent=None):
    """A countersunk screw with a hexagonal recess, its head facing the negative end of the axis."""
    sign = {"Y": (0, -1, 0), "X": (-1, 0, 0), "Z": (0, 0, 1)}[axis]
    head = cylinder(center, radius, radius * 0.5, p.steel, axis, radius * 0.12, parent)
    tip = [center[i] + sign[i] * radius * 0.25 for i in range(3)]
    cut(head, [cylinder(tip, radius * 0.5, radius * 0.5, p.hole, axis, 0, parent, 6)], radius * 0.04)
    return head


def label(text, center, size, mat, parent=None, rotation=(0, 0, 0), align="CENTER"):
    curve = bpy.data.curves.new("label", "FONT")
    curve.body, curve.size, curve.align_x, curve.align_y = text, size, align, "CENTER"
    curve.materials.append(mat)
    obj = link("label", curve, center, parent)
    obj.rotation_euler = [math.radians(angle) for angle in rotation]
    return obj


class Face:
    """Openings and parts of one side of a housing, placed in its plane: x to the right, z up, outside towards -y."""

    def __init__(self, p, center, turn=0, parent=None):
        self.p, self.frame, self.tools = p, pivot(center, (0, 0, turn), parent), []

    def opening(self, x, z, width, height, radius, depth, mat=None):
        self.tools.append(slab((x, depth / 2 - 0.05, z), (width, depth + 0.1, height), radius, mat or self.p.socket, 0,
                               "Y", self.frame))

    def usb_a(self, x, z, upright=False, tongue=None):
        w, h = (0.56, 1.32) if upright else (1.32, 0.56)
        self.opening(x, z, w, h, 0.05, 1.2)
        size, shift = ((0.2, 0.9, 1.08), (0.09, 0)) if upright else ((1.08, 0.9, 0.2), (0, 0.09))
        box((x + shift[0], 0.62, z + shift[1]), size, tongue or self.p.plastic, 0.02, self.frame)

    def usb_c(self, x, z, upright=False):
        w, h = (0.33, 0.92) if upright else (0.92, 0.33)
        self.opening(x, z, w, h, 0.16, 0.7)
        box((x, 0.42, z), (0.08, 0.6, 0.64) if upright else (0.64, 0.6, 0.08), self.p.plastic, 0.015, self.frame)

    def jack(self, x, z):
        self.tools.append(cylinder((x, 0.5, z), 0.18, 1.2, self.p.hole, "Y", 0, self.frame))
        ring((x, 0.01, z), 0.24, 0.18, 0.04, self.p.dark_steel, "Y", 0.008, self.frame)

    def network(self, x, z, lights=True):
        self.opening(x, z, 1.24, 0.92, 0.03, 1.4, self.p.hole)
        self.opening(x, z - 0.5, 0.52, 0.3, 0.02, 1.4, self.p.hole)
        for i in range(8):
            box((x - 0.36 + i * 0.103, 0.45, z + 0.32), (0.045, 0.7, 0.03), self.p.gold, 0, self.frame)
        if lights:
            for side, light in ((-0.48, self.p.green), (0.48, self.p.amber)):
                box((x + side, 0.0, z + 0.56), (0.2, 0.03, 0.09), light, 0.01, self.frame)

    def light(self, x, z, radius, light):
        cylinder((x, 0, z), radius, 0.03, light, "Y", 0.006, self.frame, 24)

    def cut_from(self, obj, edge=0.02):
        return cut(obj, self.tools, edge)
