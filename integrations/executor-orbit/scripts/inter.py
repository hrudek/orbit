"""Generate preview metrics and compact SVG outlines from the Inter 4.1 release."""
import base64
import hashlib
import io
import json
from pathlib import Path
import sys
import zipfile
import zlib

from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.ttLib import TTFont

target = Path(__file__).resolve().parents[1] / "preview"
archive = Path(sys.argv[1]).read_bytes()
if hashlib.sha256(archive).hexdigest() != "9883fdd4a49d4fb66bd8177ba6625ef9a64aa45899767dde3d36aa425756b11e":
    sys.exit("Expected https://github.com/rsms/inter/releases/download/v4.1/Inter-4.1.zip")
release = zipfile.ZipFile(io.BytesIO(archive))
(target / "INTER-LICENSE.txt").write_bytes(release.read("LICENSE.txt"))
weights = {}
for name in ["Thin", "ExtraLight", "Light", "Regular", "Medium", "SemiBold", "Bold", "ExtraBold", "Black"]:
    font = TTFont(io.BytesIO(release.read(f"extras/ttf/Inter-{name}.ttf")))
    glyphs = font.getGlyphSet()
    paths = {}
    widths = {}
    for code, glyph in sorted(font.getBestCmap().items()):
        widths[chr(code)] = glyphs[glyph].width
        if code <= 0x17f or 0x2000 <= code <= 0x22ff:
            pen = SVGPathPen(glyphs)
            glyphs[glyph].draw(pen)
            paths[chr(code)] = pen.getCommands()
    outlines = json.dumps(paths, separators=(",", ":")).encode()
    weights[name] = dict(em=font["head"].unitsPerEm, widths=widths,
                         paths=base64.b64encode(zlib.compress(outlines, 9)).decode())
(target / "inter.json").write_text(json.dumps(weights, ensure_ascii=True, separators=(",", ":")) + "\n")
