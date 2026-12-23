"""The mod's logo: in the welcome window instead of the game's own, and as the title of the menu."""
import re
import subprocess
import xml.etree.ElementTree as ET
from io import BytesIO
from pathlib import Path

import numpy as np
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.cu2quPen import Cu2QuPen
from fontTools.pens.transformPen import TransformPen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.svgLib.path import parse_path
from PIL import Image

from tools import vtf

LOGO = Path(__file__).resolve().parent.parent / "art/logo/hyperdm_logo.svg"
SVG = "{http://www.w3.org/2000/svg}"
FACE = "HyperTitle"
# The menu writes gameinfo's title, HALF+LIFE', in this font. A font's letter can be 256 dots wide at most, so the letters that come once in it share the logo.
SLOTS = {"H": ["girl"], "A": ["name-0", "name-1", "kind-0", "kind-1", "kind-2"], "+": ["name-2", "name-3", "kind-3", "kind-4", "kind-5"],
         "I": ["name-4", "kind-6", "kind-7", "kind-8", "kind-9"], "E": ["name-6", "name-7"], "'": ["name-8", "name-9"]}
EMPTY = "LFdeathmc"
# One colour only: the girl's hair is what stays open inside her outline.
INK = "path { fill: #000 !important; stroke: none !important } #rim { stroke: #000 !important } #hair { fill: #fff !important }"
SCALE = 3


def draw(root, wide, tall):
    out = subprocess.run(["rsvg-convert", "-w", str(wide), "-h", str(tall)], input=ET.tostring(root), capture_output=True, check=True).stdout
    return Image.open(BytesIO(out)).convert("RGBA")


def trace(drawn):
    """The outlines of a drawing's black, seen as printed on white, as SVG path data."""
    page = Image.new("RGBA", drawn.size, "white")
    page.alpha_composite(drawn)
    bitmap = BytesIO()
    page.convert("L").point(lambda v: v > 127 and 255).convert("1").save(bitmap, "PPM")
    traced = subprocess.run(["potrace", "-s", "-o", "-", "-"], input=bitmap.getvalue(), capture_output=True, check=True).stdout
    return [path.get("d") for path in ET.fromstring(traced).iter(f"{SVG}path")]


def shapes(parts):
    root = ET.parse(LOGO).getroot()
    for group in root.findall(f"{SVG}g"):
        for path in group.findall(f"{SVG}path"):
            if group.get("id") not in parts and path.get("id") not in parts:
                group.remove(path)
    ET.SubElement(root, f"{SVG}style").text = INK
    _, _, wide, tall = map(float, root.get("viewBox").split())
    drawn = draw(root, round(wide * SCALE), round(tall * SCALE))
    return trace(drawn), drawn.getbbox(), drawn.height


def font(path):
    glyphs = {".notdef": TTGlyphPen(None).glyph(), "none": TTGlyphPen(None).glyph()}
    widths = {".notdef": (0, 0), "none": (0, 0)}
    parts = {char: shapes(names) for char, names in SLOTS.items()}
    starts = [box[0] for _, box, _ in parts.values()] + [max(box[2] for _, box, _ in parts.values())]
    for i, (char, (paths, box, tall)) in enumerate(parts.items()):
        # potrace counts tenths of a dot.
        size = 1000 / tall
        pen = TTGlyphPen(None)
        for d in paths:
            parse_path(d, TransformPen(Cu2QuPen(pen, 1.0, reverse_direction=True), (size / 10, 0, 0, size / 10, -starts[i] * size, 0)))
        name = f"part{i}"
        glyphs[name] = pen.glyph()
        widths[name] = (round((starts[i + 1] - starts[i]) * size), 0)
    build = FontBuilder(1000, isTTF=True)
    build.setupGlyphOrder(list(glyphs))
    build.setupCharacterMap({ord(char): f"part{i}" for i, char in enumerate(SLOTS)} | {ord(char): "none" for char in EMPTY})
    build.setupGlyf(glyphs)
    build.setupHorizontalMetrics(widths)
    build.setupHorizontalHeader(ascent=1000, descent=0)
    build.setupNameTable({"familyName": FACE, "styleName": "Regular", "fullName": FACE, "psName": FACE})
    build.setupOS2(sTypoAscender=1000, sTypoDescender=0, usWinAscent=1000, usWinDescent=0)
    build.setupPost()
    build.save(path)


def picture(folder):
    root = ET.parse(LOGO).getroot()
    _, _, wide, tall = map(float, root.get("viewBox").split())
    root.set("preserveAspectRatio", "none")
    path = folder / "logo.vtf"
    vtf.write(path, np.asarray(draw(root, 1024, 256), np.uint8), mips=False)
    vtf.compress(path)
    vtf.clamp(path)
    (folder / "logo.vmt").write_text('"UnlitGeneric"\n{\n\t"$basetexture" "vgui/hyperdm/logo"\n\t"$translucent" "1"\n\t"$vertexcolor" "1"\n\t"$vertexalpha" "1"\n\t"$ignorez" "1"\n}\n')
    return wide / tall


def window(text, shape):
    """The welcome window with the logo in its top."""
    tall = 62
    panel = f'''
	"HyperLogo"
	{{
		"ControlName"		"ImagePanel"
		"fieldName"		"HyperLogo"
		"xpos"			"22"
		"ypos"			"16"
		"wide"			"{round(tall * shape)}"
		"tall"			"{tall}"
		"visible"		"1"
		"enabled"		"1"
		"scaleImage"		"1"
		"image"			"hyperdm/logo"
	}}
'''
    head, sep, tail = text.rpartition("}")
    return head + panel + sep + tail


def scheme(text):
    """The menu's title in the logo's font."""
    text, count = re.subn(r'(ClientTitleFont\s*{\s*"1"\s*{\s*"name"\s*)"[^"]*"(\s*"tall"\s*)"\d+"', rf'\1"{FACE}"\2"64"', text)
    assert count == 1
    text, count = re.subn(r'("Main\.Title1\.Y"\s*)"\d+"', r'\1"168"', text)
    assert count == 1
    return text
