"""The photographic setup all device pictures share: one lens, one light rig, one floor."""
import math

import bpy
import numpy as np
from mathutils import Vector

WIDTH, HEIGHT = 900, 660  # 300 x 220 pt at @3x
LENS, SENSOR = 100, 36


def softbox(location, target, width, height, power, color=(1, 1, 1)):
    """An area light that is brightest in its middle, so that reflections of it fade out like those of a real softbox."""
    bpy.ops.object.light_add(type="AREA", location=location)
    lamp = bpy.context.object
    lamp.rotation_euler = (Vector(target) - Vector(location)).to_track_quat("-Z", "Y").to_euler()
    data = lamp.data
    data.shape, data.size, data.size_y, data.energy, data.color = "RECTANGLE", width, height, power, color
    data.use_nodes = True
    nodes, links = data.node_tree.nodes, data.node_tree.links
    place = nodes.new("ShaderNodeNewGeometry")
    middle = nodes.new("ShaderNodeVectorMath")
    middle.operation, middle.inputs[1].default_value = "DISTANCE", (0.5, 0.5, 0)
    falloff = nodes.new("ShaderNodeMapRange")
    falloff.interpolation_type = "SMOOTHSTEP"
    falloff.inputs["From Min"].default_value, falloff.inputs["From Max"].default_value = 0.08, 0.62
    falloff.inputs["To Min"].default_value, falloff.inputs["To Max"].default_value = 1.7, 0.06
    links.new(place.outputs["Parametric"], middle.inputs[0])
    links.new(middle.outputs["Value"], falloff.inputs["Value"])
    links.new(falloff.outputs["Result"], nodes["Emission"].inputs["Strength"])
    return lamp


def surroundings(strength):
    """A dim studio: darker towards the floor, brighter towards the ceiling."""
    world = bpy.data.worlds.new("studio")
    bpy.context.scene.world = world
    world.use_nodes = True
    nodes, links = world.node_tree.nodes, world.node_tree.links
    place = nodes.new("ShaderNodeTexCoord")
    split = nodes.new("ShaderNodeSeparateXYZ")
    ramp = nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.interpolation = "EASE"
    ramp.color_ramp.elements[0].position, ramp.color_ramp.elements[0].color = 0.0, (0.10, 0.102, 0.108, 1)
    ramp.color_ramp.elements[1].position, ramp.color_ramp.elements[1].color = 0.75, (0.62, 0.63, 0.66, 1)
    links.new(place.outputs["Generated"], split.inputs[0])
    links.new(split.outputs["Z"], ramp.inputs["Fac"])
    links.new(ramp.outputs["Color"], nodes["Background"].inputs["Color"])
    nodes["Background"].inputs["Strength"].default_value = strength


def shoot(build, palette, turn, tilt, exposure=0.0, fill=1.0, draft=False, threads=3):
    """Builds a device in an empty studio and returns its picture as RGBA values from 0 to 1, with the shadow in the alpha."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    build(palette())
    bpy.context.view_layer.update()
    graph = bpy.context.evaluated_depsgraph_get()
    corners = []
    for obj in scene.objects:
        if obj.type == "MESH" and not obj.hide_render:
            shape = obj.evaluated_get(graph)
            corners += [obj.matrix_world @ vertex.co for vertex in shape.data.vertices]

    turn, tilt = math.radians(turn), math.radians(tilt)
    view = Vector((math.sin(turn) * math.cos(tilt), -math.cos(turn) * math.cos(tilt), math.sin(tilt)))
    camera = bpy.data.objects.new("camera", bpy.data.cameras.new("camera"))
    scene.collection.objects.link(camera)
    camera.data.lens, camera.data.sensor_width, camera.data.clip_end = LENS, SENSOR, 10000
    camera.rotation_euler = (-view).to_track_quat("-Z", "Y").to_euler()
    turned = camera.rotation_euler.to_matrix()
    right, up = turned @ Vector((1, 0, 0)), turned @ Vector((0, 1, 0))
    middle = sum(corners, Vector()) / len(corners)
    span = max((corner - middle).length for corner in corners) * 2
    # Move the camera until the device, seen in perspective, fills the frame around its centre.
    distance = span * LENS / SENSOR
    for _ in range(8):
        points = []
        for corner in corners:
            offset = corner - middle
            scale = LENS / SENSOR / (distance - offset.dot(view))
            points.append((offset.dot(right) * scale, offset.dot(up) * scale))
        xs, ys = [x for x, _ in points], [y for _, y in points]
        size = max((max(xs) - min(xs)) / 0.90, (max(ys) - min(ys)) / 0.87 * WIDTH / HEIGHT)
        shift = distance * SENSOR / LENS
        middle += right * (max(xs) + min(xs)) / 2 * shift + up * ((max(ys) + min(ys)) / 2 - 0.012) * shift
        distance *= size
    camera.location = middle + view * distance
    scene.camera = camera

    bpy.ops.mesh.primitive_plane_add(size=span * 14)
    floor = bpy.context.object
    floor.is_shadow_catcher = True
    # The rig is laid out for a device of size 1 that looks at the camera and grows with the device.
    aim = Vector((0, 0, 0.16 * span))
    watt = span * span

    def place(x, y, z):
        c, s = math.cos(turn * 0.6), math.sin(turn * 0.6)
        return aim + Vector((x * c - y * s, x * s + y * c, z)) * span

    softbox(place(-1.0, -0.9, 1.7), aim, 1.5 * span, 1.1 * span, 30 * watt, (1, 0.985, 0.965))
    softbox(place(-1.7, -0.7, 0.5), aim, 0.4 * span, 1.5 * span, 8 * watt)
    softbox(place(1.7, -0.5, 0.7), aim, 0.5 * span, 1.7 * span, 9 * watt, (0.95, 0.975, 1))
    softbox(place(-0.3, -2.4, 0.9), aim, 1.7 * span, 1.0 * span, 20 * fill * watt)
    rim = softbox(place(0.2, 1.6, 1.3), aim, 1.9 * span, 0.6 * span, 20 * watt, (0.97, 0.985, 1))
    # A low card behind the device: flat tops mirror it as a gradient.
    card = softbox(place(-0.55, 2.0, 0.62), aim, 1.3 * span, 0.7 * span, 14 * watt)
    # The lights from behind leave the floor out, or the device would throw a shadow towards the camera.
    unlit = bpy.data.collections.new("unlit from behind")
    unlit.objects.link(floor)
    unlit.collection_objects[0].light_linking.link_state = "EXCLUDE"
    rim.light_linking.receiver_collection = card.light_linking.receiver_collection = unlit
    surroundings(0.55)

    scene.render.engine = "CYCLES"
    scene.render.threads_mode, scene.render.threads = "FIXED", threads
    cycles = scene.cycles
    cycles.device, cycles.samples = "CPU", 20 if draft else 128
    cycles.use_adaptive_sampling, cycles.adaptive_threshold = True, 0.02
    cycles.use_denoising, cycles.denoiser, cycles.max_bounces = True, "OPENIMAGEDENOISE", 7
    cycles.sample_clamp_indirect = 6
    scene.render.film_transparent = True
    scene.view_settings.view_transform = "Khronos PBR Neutral"
    scene.view_settings.exposure = exposure
    scene.render.resolution_x, scene.render.resolution_y = WIDTH, HEIGHT
    scene.render.resolution_percentage = 60 if draft else 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.image_settings.color_depth = "16"

    lit = pixels(scene)
    floor.hide_render = True
    for lamp in [obj for obj in scene.objects if obj.type == "LIGHT"]:
        bpy.data.objects.remove(lamp)
    cycles.samples, cycles.max_bounces, cycles.use_denoising = 8 if draft else 64, 0, False
    cycles.use_adaptive_sampling = False
    return composed(lit, pixels(scene)[..., 3])


def pixels(scene):
    path = f"{bpy.app.tempdir}shot.png"
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    image = bpy.data.images.load(path, check_existing=False)
    image.colorspace_settings.name = "Non-Color"
    image.alpha_mode = "CHANNEL_PACKED"
    values = np.empty(len(image.pixels), dtype=np.float32)
    image.pixels.foreach_get(values)
    values = values.reshape(image.size[1], image.size[0], 4)[::-1].copy()
    bpy.data.images.remove(image)
    return values


def composed(lit, device):
    """Separates the shadow from the device, lets it end softly before the edges and puts both together again."""
    height, width = device.shape
    whole = np.maximum(lit[..., 3], device)
    # Edge pixels mix the device with the shadow behind it, so they take the shadow from the clear pixels beside them.
    clear = (device < 0.002).astype(np.float32)
    total, count = np.zeros_like(clear), np.zeros_like(clear)
    for dy in range(-2, 3):
        for dx in range(-2, 3):
            total += np.roll(whole * clear, (dy, dx), (0, 1))
            count += np.roll(clear, (dy, dx), (0, 1))
    shadow = np.where(clear > 0, whole, total / np.maximum(count, 1))

    def ramp(size, share):
        steps = np.minimum(np.arange(size), np.arange(size)[::-1]) + 0.5
        steps = np.clip(steps / (size * share), 0, 1)
        return steps * steps * (3 - 2 * steps)

    shadow = np.clip(shadow * 1.25 - 0.045, 0, 1) * np.outer(ramp(height, 0.07), ramp(width, 0.12))
    alpha = device + (1 - device) * shadow
    # The shadow is black, so what the pixel holds of colour is the device's share alone.
    color = lit[..., :3] * (lit[..., 3] / np.maximum(alpha, 1e-3))[..., None]
    color = np.where((device > 0.002)[..., None], np.clip(color, 0, 1), 0)
    return np.concatenate([color, alpha[..., None]], axis=-1)
