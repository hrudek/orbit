"""Models Orbit's device pictures and renders them with Blender's Cycles into Orbit/Assets.xcassets/Devices.

Setup: Python 3.13 with `pip install bpy==5.2.6 pillow`. No window or GPU is needed.
Usage: python scripts/devices/render.py [--draft] [--out DIR] [--threads N] [KIND ...]
  --draft renders small and noisy; --out writes plain PNGs there instead of the asset catalog.

studio.py has the camera and the lights, materials.py the surfaces, shapes.py the building blocks,
computers.py, handhelds.py and board.py the devices with the sizes of the real hardware.
"""
import argparse
import json
from pathlib import Path

import numpy as np
from PIL import Image

import board
import computers
import handhelds
from materials import Palette
from studio import shoot

CATALOG = Path(__file__).resolve().parents[2] / "Orbit/Assets.xcassets/Devices"

# Each device with the camera's turn to the side and its tilt from above, in degrees.
KINDS = {
    "laptop": (computers.laptop, dict(turn=-13, tilt=17)),
    "desktop": (computers.desktop, dict(turn=-15, tilt=6, exposure=0.25)),
    "mini": (computers.mini, dict(turn=-18, tilt=14, exposure=0.1)),
    "server": (computers.server, dict(turn=-20, tilt=10, exposure=0.2)),
    "cloud": (computers.cloud, dict(turn=-20, tilt=13, exposure=0.2)),
    "gateway": (computers.gateway, dict(turn=-16, tilt=16, exposure=-0.12)),
    "pi": (board.pi, dict(turn=35, tilt=31, exposure=-0.1)),
    "phone": (handhelds.phone, dict(turn=-22, tilt=4)),
    "foldable": (handhelds.foldable, dict(turn=-14, tilt=7)),
}


def save(kind, values, out):
    picture = Image.fromarray(np.round(values * 255).astype(np.uint8), "RGBA")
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
    parser.add_argument("--threads", type=int, default=3)
    options = parser.parse_args()
    if unknown := set(options.kinds) - set(KINDS):
        parser.error(f"unknown kind: {', '.join(sorted(unknown))}")
    for kind in options.kinds or KINDS:
        build, setup = KINDS[kind]
        save(kind, shoot(build, Palette, **setup, draft=options.draft, threads=options.threads), options.out)


if __name__ == "__main__":
    main()
