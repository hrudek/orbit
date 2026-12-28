"""Surfaces of the device models. All of them are procedural or Orbit's own wallpapers; nothing is downloaded."""
from pathlib import Path

import bpy

WALLPAPERS = Path(__file__).resolve().parents[2] / "Orbit/Assets.xcassets/Wallpapers"


def material(name, color, metallic=0.0, roughness=0.5, grain=0.0, variation=0.0, coat=0.0, glow=0.0, scale=30):
    """`grain` is the height of a fine blasted texture in cm, `variation` how much the roughness wanders."""
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    shader = nodes["Principled BSDF"]
    shader.inputs["Base Color"].default_value = (*color, 1)
    shader.inputs["Metallic"].default_value = metallic
    shader.inputs["Roughness"].default_value = roughness
    shader.inputs["Coat Weight"].default_value = coat
    shader.inputs["Coat Roughness"].default_value = 0.04
    if glow:
        shader.inputs["Emission Color"].default_value = (*color, 1)
        shader.inputs["Emission Strength"].default_value = glow
    if grain or variation:
        place = nodes.new("ShaderNodeTexCoord")
    if variation:
        smudges = nodes.new("ShaderNodeTexNoise")
        smudges.inputs["Scale"].default_value = 0.35
        smudges.inputs["Detail"].default_value = 5
        spread = nodes.new("ShaderNodeMapRange")
        spread.inputs["From Min"].default_value, spread.inputs["From Max"].default_value = 0.3, 0.7
        spread.inputs["To Min"].default_value = roughness - variation
        spread.inputs["To Max"].default_value = roughness + variation
        links.new(place.outputs["Object"], smudges.inputs["Vector"])
        links.new(smudges.outputs["Fac"], spread.inputs["Value"])
        links.new(spread.outputs["Result"], shader.inputs["Roughness"])
    if grain:
        blast = nodes.new("ShaderNodeTexNoise")
        blast.inputs["Scale"].default_value = scale
        blast.inputs["Detail"].default_value = 2
        bump = nodes.new("ShaderNodeBump")
        bump.inputs["Distance"].default_value = grain
        links.new(place.outputs["Object"], blast.inputs["Vector"])
        links.new(blast.outputs["Fac"], bump.inputs["Height"])
        links.new(bump.outputs["Normal"], shader.inputs["Normal"])
    return mat


def rising_glow(name, color, height, strength):
    """Light that is strongest at the lower end of a part of this height and fades upwards."""
    mat = material(name, color, glow=strength)
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    place, split, fade = (nodes.new(f"ShaderNode{kind}") for kind in ("TexCoord", "SeparateXYZ", "MapRange"))
    fade.interpolation_type = "SMOOTHSTEP"
    fade.inputs["From Min"].default_value, fade.inputs["From Max"].default_value = -height / 2, height / 2
    fade.inputs["To Min"].default_value, fade.inputs["To Max"].default_value = strength, strength * 0.03
    links.new(place.outputs["Object"], split.inputs[0])
    links.new(split.outputs["Z"], fade.inputs["Value"])
    links.new(fade.outputs["Result"], nodes["Principled BSDF"].inputs["Emission Strength"])
    return mat


def picture(name, path, strength=1.0, roughness=0.06, coat=0.0):
    """A lit display behind glass."""
    mat = material(name, (0.004, 0.004, 0.005), roughness=roughness, coat=coat)
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    image = nodes.new("ShaderNodeTexImage")
    image.image = bpy.data.images.load(str(path))
    links.new(image.outputs["Color"], nodes["Principled BSDF"].inputs["Emission Color"])
    nodes["Principled BSDF"].inputs["Emission Strength"].default_value = strength
    return mat


def wallpaper(name, strength=0.95):
    return picture(name, WALLPAPERS / f"wallpaper-{name}.imageset/wallpaper-{name}.jpg", strength)


class Palette:
    def __init__(self):
        self.silver = material("silver aluminium", (0.63, 0.64, 0.66), 1, 0.33, grain=0.0012, variation=0.008)
        self.bright = material("polished aluminium", (0.78, 0.79, 0.81), 1, 0.16)
        self.graphite = material("graphite aluminium", (0.12, 0.125, 0.135), 1, 0.38, grain=0.0012, variation=0.01)
        self.steel = material("steel", (0.50, 0.505, 0.515), 1, 0.33, variation=0.01)
        self.nickel = material("nickel", (0.28, 0.28, 0.285), 1, 0.36, variation=0.02)
        self.brass = material("brass", (0.42, 0.29, 0.12), 1, 0.3)
        self.dark_steel = material("dark steel", (0.16, 0.165, 0.175), 1, 0.42, variation=0.015)
        self.coated = material("powder coat", (0.026, 0.027, 0.030), 0, 0.36, grain=0.004, variation=0.02, scale=14)
        self.plastic = material("black plastic", (0.016, 0.0165, 0.018), 0, 0.36, grain=0.002, variation=0.02)
        self.gloss = material("black glass", (0.004, 0.004, 0.005), 0, 0.05)
        self.rubber = material("rubber", (0.014, 0.014, 0.015), 0, 0.75)
        self.key = material("keycap", (0.016, 0.0165, 0.019), 0, 0.46, grain=0.001)
        self.legend = material("legend", (0.62, 0.63, 0.65), 0, 0.6)
        self.hole = material("hole", (0.003, 0.003, 0.0035), 0, 0.7)
        self.socket = material("socket", (0.10, 0.10, 0.105), 1, 0.35)
        self.white = material("white polycarbonate", (0.84, 0.845, 0.85), 0, 0.27, grain=0.0004, variation=0.008)
        self.gold = material("gold plating", (0.83, 0.58, 0.24), 1, 0.24)
        self.tin = material("solder", (0.66, 0.66, 0.65), 1, 0.3)
        self.blue_tongue = material("blue tongue", (0.012, 0.09, 0.42), 0, 0.4)
        self.ceramic = material("capacitor", (0.32, 0.22, 0.13), 0, 0.5)
        self.chip = material("chip", (0.018, 0.018, 0.02), 0, 0.5, grain=0.002)
        self.cream = material("connector", (0.62, 0.59, 0.5), 0, 0.5)
        self.green = material("green light", (0.08, 0.9, 0.28), glow=3)
        self.amber = material("amber light", (1.0, 0.42, 0.05), glow=2)
        self.blue = material("blue light", (0.04, 0.24, 1.0), glow=1.6)
        self.ice = material("white light", (0.72, 0.86, 1.0), glow=3)
