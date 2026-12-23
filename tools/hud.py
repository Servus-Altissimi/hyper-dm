import re
import shutil
import xml.etree.ElementTree as ET
from pathlib import Path

import numpy as np
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.boundsPen import BoundsPen
from fontTools.pens.cu2quPen import Cu2QuPen
from fontTools.pens.recordingPen import RecordingPen
from fontTools.pens.transformPen import TransformPen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.svgLib.path import parse_path
from fontTools.ttLib import TTFont
from PIL import Image, ImageDraw, ImageFont

from tools import logo, shader, vpk, vtf
from tools.outline import HL2

ROOT = Path(__file__).resolve().parent.parent
# Also in hyperdm_hud.nut. Players keep what they once downloaded, so changed pictures need a new folder.
SCREEN = "hyperdm/screen3"
ART = ROOT / "art/hud"
SVG = "{http://www.w3.org/2000/svg}"
STOCK = HL2.parent / "hl2mp/hl2mp_pak_dir.vpk"
SCREENS = [(480, 719), (720, 899), (900, 1079), (1080, 1439), (1440, 2159), (2160, 6000)]

BONE = "225 215 195"
AMBER = "255 176 60"
BLOOD = "215 45 35"
PANEL = "18 15 13"
# What the layers below turn into the negative of the scene: lighter on dark, darker on bright. The other two do so in amber and red.
INK = "72 72 72 255"
FLASH = "82 56 16 255"
HURT = "80 12 9 255"

# Element: values, on the game's 480 line grid. The words are out of sight, since everything has its icon.
PLATE = {"ypos": 434, "tall": 32, "PaintBackgroundType": 1, "bgcolor_override": INK, "fgcolor_override": INK, "digit_ypos": 5, "text_xpos": 999}
LAYOUT = {
    "HudHealth": {**PLATE, "xpos": 16, "wide": 96, "Texture1": "vgui/hyperdm/plate_health", "digit_xpos": 32},
    "HudSuit": {**PLATE, "xpos": 116, "wide": 96, "Texture1": "vgui/hyperdm/plate_suit", "digit_xpos": 32},
    "HudAmmo": {**PLATE, "xpos": "r140", "wide": 124, "Texture1": "vgui/hyperdm/plate_ammo", "digit_xpos": 32, "digit2_xpos": 86, "digit2_ypos": 14},
    "HudAmmoSecondary": {**PLATE, "xpos": "r206", "wide": 62, "Texture1": "vgui/hyperdm/plate_alt", "digit_xpos": 32},
    # Running costs nothing, so its bar tells nothing.
    "HudSuitPower": {"wide": 0, "tall": 0, "PaintBackgroundType": 0},
    "HudFlashlight": {"xpos": 218, "ypos": 442, "PaintBackgroundType": 0},
    # Below the layers, or they would light up its red where the digits are.
    "HudDamageIndicator": {"zpos": -20},
    "TeamDisplay": {"xpos": 9999},
    "HudSquadStatus": {"xpos": 9999},
    "HudPosture": {"xpos": 9999},
    "HudDeathNotice": {"LineHeight": 14, "MaxDeathNotices": 5, "TextFont": "HudFeed"},
    "HudWeaponSelection": {"SmallBoxSize": 28, "LargeBoxWide": 104, "LargeBoxTall": 72, "TextYPos": 56, "BoxGap": 4},
}
# Pictures under and over the digits, by depth. See art/shaders/hud.h.
LAYERS = {"HyperUnder": ("under", -9, 0, 0, "f0", 480), "HyperOver": ("over", 8, 0, 0, "f0", 480),
          "HyperLeft": ("lift", 9, 14, 432, 200, 36), "HyperRight": ("lift", 9, "r214", 432, 200, 36),
          "HyperLeftMore": ("lift_more", 10, 14, 432, 200, 36), "HyperRightMore": ("lift_more", 10, "r214", 432, 200, 36)}
LAYER = '''	%s
	{
		"ControlName" "ImagePanel"
		"fieldName" "%s"
		"visible" "1"
		"enabled" "1"
		"xpos" "%s"
		"ypos" "%s"
		"zpos" "%s"
		"wide" "%s"
		"tall" "%s"
		"image" "hyperdm/%s"
		"scaleImage" "1"
	}
'''
# Times this much; the material doubles by itself.
LIFTS = {"lift": 1.0, "lift_more": 0.75}
RAISE = '"Modulate"\n{\n\t"$basetexture" "vgui/hyperdm/%s"\n\t"$mod2x" "1"\n\t"$ignorez" "1"\n\t"$nofog" "1"\n}\n'
# It starts below the win screen's title. The game centres it, so its frame is the whole height and clear, with a picture behind the list.
BOARD = {"scores": {"ypos": 0, "wide": 476, "tall": 480}, "ServerName": {"visible": 0}, "PlayerList": {"xpos": 4, "ypos": 98, "wide": 468, "tall": 332, "linespacing": 11}}
BACKDROP = ("board", -1, 0, 94, 476, 338)
PLATES = ("hudhealth", "hudsuit", "hudammo", "hudammosecondary")
FIXED = (*PLATES, "hudsuitpower")

COLORS = {
    "Orange": f"{AMBER} 255", "OrangeDim": f"{AMBER} 120", "LightOrange": f"{AMBER} 110",
    "FgColor": f"{BONE} 255", "Panel.FgColor": f"{BONE} 255", "BgColor": f"{PANEL} 150", "Panel.BgColor": f"{PANEL} 150",
    "BrightFg": f"{AMBER} 255", "DamagedBg": HURT, "DamagedFg": f"{BLOOD} 255", "BrightDamagedFg": f"{BLOOD} 255",
    "SelectionNumberFg": f"{AMBER} 255", "SelectionTextFg": f"{BONE} 255", "SelectionEmptyBoxBg": f"{PANEL} 130", "SelectionBoxBg": f"{PANEL} 130",
    "SelectionSelectedBoxBg": f"{PANEL} 215", "ZoomReticleColor": f"{AMBER} 255", "Yellowish": f"{BONE} 255", "Normal": f"{BONE} 255", "Caution": f"{BLOOD} 255",
    "TransparentBlack": f"{PANEL} 220",
    "SectionedListPanel.BgColor": "0 0 0 0", "SectionedListPanel.HeaderTextColor": f"{BONE} 255", "SectionedListPanel.DividerColor": f"{BONE} 60",
    "SectionedListPanel.OutOfFocusSelectedBgColor": f"{BONE} 28", "SectionedListPanel.SelectedBgColor": f"{BONE} 28",
}

# Font: height on the 480 line grid, whether the game scales it to the screen by itself, and extra keys.
FONTS = {
    "HudNumbers": (27, True, ""),
    "HudNumbersGlow": (27, True, '"blur" "3" "additive" "1"'),
    "HudNumbersSmall": (14, True, ""),
    "HudSelectionText": (8, True, ""),
    "HudFeed": (12, True, ""),
    "TargetID": (12, True, ""),
    "Trebuchet24": (14, False, ""),
}
FACE = "Poppins"
ICON_FACE = "HyperIcons"
# Icon font key: the stock font whose size and glow it takes, and that font's face.
ICON_FONTS = {"HyperIcons": ("WeaponIcons", "HalfLife2"), "HyperIconsSelected": ("WeaponIconsSelected", "HalfLife2"),
              "HyperIconsSmall": ("WeaponIconsSmall", "HalfLife2"), "HyperKills": ("HL2MPTypeDeath", "HL2MP")}
# Character: its drawing, and the box it fills in the stock icon fonts' units, (largest width, bottom, top). A kill has the solid shape, facing the victim's name.
ICONS = {"a": ("gun_tau", (1480, 160, 720)), "b": ("gun_gluon", (1480, 160, 720)), "c": ("gun_matter", (1480, 160, 720)), "d": ("gun_portal", (1480, 160, 720)), "e": ("gun_ak", (1480, 160, 720)),
         "C": ("gun_ak", (1480, 400, 980), True), "A": ("kill_tau", (1480, 400, 980)), "B": ("gun_gluon", (1480, 380, 990), True)}
# The styles of a line drawing, turned into its silhouette with the lines cut out.
SOLID = ".part { fill: #000; stroke-width: 6 } .line { stroke: #fff; stroke-width: 9 } .rod { stroke-width: 20 } .core { stroke: none }"
# What the game calls the weapon behind a kill.
KILLS = {"annabelle": "A", "cubemap": "B", "basehlcombatweapon": "C"}
GREAT = [f"weapon_{name}" for name in ("annabelle", "cubemap", "hl2mp_base", "bugbait")]

# Where a hit came from: the arc drawn in art/hud/arcs.svg, and how to mirror it.
ARCS = {"front": ("front", 1, 1), "frontright": ("frontright", 1, 1), "right": ("right", 1, 1), "backright": ("frontright", 1, -1), "back": ("front", 1, -1),
        "backleft": ("frontright", -1, -1), "left": ("right", -1, 1), "frontleft": ("frontright", -1, 1)}
# How much larger than a mark the drawing and the screen are, across; down it is half as much. Only the part a mark fills is stored.
MARKS = {"hit": (12, 22), "hit_head": (12, 22), "kill": (10, 18)}
MARK_SIDE = 128
SHEET = 512

# Seconds a mark stays and then fades, once it has popped in.
STAY = {"hit": (0.13, 0.1), "hit_head": (0.18, 0.12), "kill": (0.3, 0.18)}
# A mark or arc comes in this much too large and settles, in this many seconds.
POP, OVERSIZE = 0.12, 0.25
# A picture out of sight for longer than this starts again. Marks take turns that fast; the title would never show on a slow computer.
GONE, TITLE_GONE = 0.07, 1.5

# Whole numbers would make integers of the variables, and of the time in them.
# The clock starts whenever the material was out of sight, so showing it is all the server has to do. Time goes back at a new map, hence Abs.
OVERLAY = '''"UnlitGeneric"
{
	"$basetexture" "%(folder)s/hud_%(base)s"
	"$basetexturetransform" "center .5 .5 scale %(x)s %(y)s rotate 0 translate 0 0"
	"$additive" "1"
	"$ignorez" "1"
	"$nofog" "1"
%(detail)s	"$color2" "[1 1 1]"
	"$zero" "0.0" "$one" "1.0" "$gone" "%(gone)s" "$pop" "%(pop)s" "$big" "%(big)s" "$stay" "%(stay)s" "$fade" "%(fade)s"
	"$x" "%(px)s" "$y" "%(py)s" "$half" "[0.5 %(middle)s]" "$size" "[1 1]"
	"$time" "0.0" "$last" "-10.0" "$start" "0.0" "$gap" "0.0" "$age" "0.0" "$in" "0.0" "$out" "0.0" "$scale" "1.0" "$light" "0.0"
	"Proxies"
	{
		"CurrentTime" { "resultVar" "$time" }
		"Subtract" { "srcVar1" "$time" "srcVar2" "$last" "resultVar" "$gap" }
		"Abs" { "srcVar1" "$gap" "resultVar" "$gap" }
		"LessOrEqual" { "srcVar1" "$gap" "srcVar2" "$gone" "lessEqualVar" "$start" "greaterVar" "$time" "resultVar" "$start" }
		"Equals" { "srcVar1" "$time" "resultVar" "$last" }
		"Subtract" { "srcVar1" "$time" "srcVar2" "$start" "resultVar" "$age" }
		"Divide" { "srcVar1" "$age" "srcVar2" "$pop" "resultVar" "$in" }
		"Clamp" { "min" "0" "max" "1" "srcVar1" "$in" "resultVar" "$in" }
		"Subtract" { "srcVar1" "$one" "srcVar2" "$in" "resultVar" "$scale" }
		"Multiply" { "srcVar1" "$scale" "srcVar2" "$scale" "resultVar" "$scale" }
		"Multiply" { "srcVar1" "$scale" "srcVar2" "$big" "resultVar" "$scale" }
		"Add" { "srcVar1" "$scale" "srcVar2" "$one" "resultVar" "$scale" }
		"Divide" { "srcVar1" "$x" "srcVar2" "$scale" "resultVar" "$size[0]" }
		"Divide" { "srcVar1" "$y" "srcVar2" "$scale" "resultVar" "$size[1]" }
		"TextureTransform" { "centerVar" "$half" "scaleVar" "$size" "resultVar" "%(moves)s" }
		"Subtract" { "srcVar1" "$age" "srcVar2" "$stay" "resultVar" "$out" }
		"Divide" { "srcVar1" "$out" "srcVar2" "$fade" "resultVar" "$out" }
		"Clamp" { "min" "0" "max" "1" "srcVar1" "$out" "resultVar" "$out" }
		"Subtract" { "srcVar1" "$one" "srcVar2" "$out" "resultVar" "$light" }
%(lift)s%(lights)s	}
}
'''
# Marks fade in as they settle. Arcs are at full strength at once, so that rapid fire does not make them flicker.
LIFT = '\t\t"Multiply" { "srcVar1" "$light" "srcVar2" "$in" "resultVar" "$light" }\n'
LIT = "".join(f'\t\t"Equals" {{ "srcVar1" "$light" "resultVar" "$color2[{i}]" }}\n' for i in range(3))
DETAIL = '''	"$detail" "%s/hud_%s"
	"$detailscale" "1"
	"$detailblendmode" "1"
	"$detailblendfactor" "1"
	"$detailtexturetransform" "center .5 .5 scale %s %s rotate 0 translate 0 0"
'''
DETAIL_LIT = '\t\t"Equals" { "srcVar1" "$light" "resultVar" "$detailblendfactor" }\n'
# The winner's name: text, colour.
TITLES = {"combine": ("COMBINE WINS", (89, 199, 255)), "resistance": ("RESISTANCE WINS", (255, 107, 36)), "draw": ("DRAW", (224, 214, 194))}
TITLE_WIDE, TITLE_TALL = 1024, 128
# Of the picture: where the middle of the title is, how tall its texture is drawn, and how bright it is.
TITLE_AT, TITLE_SIZE, TITLE_LIGHT = 0.14, 0.1, 0.55
PANEL_VMT = '''"UnlitGeneric"
{
	"$basetexture" "vgui/hyperdm/%s"
	"$translucent" "1"
	"$vertexcolor" "1"
	"$vertexalpha" "1"
	"$ignorez" "1"
	"$no_fullbright" "1"
}
'''


def art(name, group=None):
    root = ET.parse(ART / f"{name}.svg").getroot()
    for part in root.findall(f"{SVG}g"):
        if group and part.get("id") != group:
            root.remove(part)
    return root


def save(path, image, packed=True):
    vtf.write(path, np.asarray(image, np.uint8), mips=False)
    if packed:
        vtf.compress(path)
    vtf.clamp(path)


def motion(base, size, moved, stay, pop=POP, gone=GONE, big=OVERSIZE, detail="", detailed=False, lift=LIFT, middle=0.5):
    return OVERLAY % {"folder": SCREEN, "base": base, "middle": middle, "x": size[0], "y": size[1], "px": float(moved[0]), "py": float(moved[1]), "detail": detail, "pop": pop, "gone": gone, "big": float(big), "stay": float(stay[0]), "fade": float(stay[1]), "lift": lift,
                      "moves": "$detailtexturetransform" if detailed else "$basetexturetransform", "lights": DETAIL_LIT if detailed else LIT}


def overlays(folder):
    """One material for every mix of a mark and an arc, since a player sees one overlay at a time."""
    for mark, (drawn, _) in MARKS.items():
        root = art(f"mark_{mark}")
        side = 1024 / drawn
        root.set("viewBox", f"{512 - side / 2} {256 - side / 2} {side} {side}")
        root.set("preserveAspectRatio", "none")
        save(folder / f"hud_{mark}.vtf", logo.draw(root, MARK_SIDE, MARK_SIDE).convert("RGB"), packed=False)
    for arc in {arc for arc, _, _ in ARCS.values()}:
        root = art("arcs", arc)
        root.set("preserveAspectRatio", "none")
        save(folder / f"hud_{arc}.vtf", logo.draw(root, SHEET, SHEET).convert("RGB"))
    # Two of each: going from one to the other plays the animation again.
    for twin in "ab":
        for mark, (_, across) in MARKS.items():
            size = (across, across / 2)
            (folder / f"see_{mark}_{twin}.vmt").write_text(motion(mark, size, size, STAY[mark]))
            for name, (arc, *flip) in ARCS.items():
                over = DETAIL % (SCREEN, mark, *size)
                (folder / f"see_{mark}_{twin}_{name}.vmt").write_text(motion(arc, flip, size, STAY[mark], detail=over, detailed=True))
        for name, (arc, *flip) in ARCS.items():
            (folder / f"see_{name}_{twin}.vmt").write_text(motion(arc, flip, flip, (1000, 1), big=0.15, lift=""))
    for name, (arc, *flip) in ARCS.items():
        (folder / f"see_{name}_still.vmt").write_text(motion(arc, flip, flip, (1000, 1), pop=0.001, big=0, lift=""))
        (folder / f"see_{name}_out.vmt").write_text(motion(arc, flip, flip, (0, 0.25), pop=0.001, big=0, lift=""))


def titles(folder):
    font = ImageFont.truetype(ROOT / f"client/resource/{FACE}-700.ttf", 92)
    down = 1 / TITLE_SIZE
    size = (1 / (TITLE_SIZE * TITLE_WIDE / TITLE_TALL * 9 / 16), down)
    # The point that stays where it is when the picture shrinks to the title.
    middle = (TITLE_AT * down - 0.5) / (down - 1)
    for name, (text, color) in TITLES.items():
        image = Image.new("RGB", (TITLE_WIDE, TITLE_TALL))
        ImageDraw.Draw(image).text((TITLE_WIDE / 2, TITLE_TALL / 2), text, tuple(round(c * TITLE_LIGHT) for c in color), font, anchor="mm")
        save(folder / f"hud_win_{name}.vtf", image)
        (folder / f"see_win_{name}.vmt").write_text(motion(f"win_{name}", size, size, (1000, 1), pop=0.9, gone=TITLE_GONE, big=0, middle=middle))


def plate(wide, icon):
    """Only an icon at the left; the game colours it."""
    root = ET.fromstring(f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {wide} 32" preserveAspectRatio="none"/>')
    shape = art(icon)
    shape.set("x", "9"), shape.set("y", "8.5"), shape.set("width", "16"), shape.set("height", "16")
    root.append(shape)
    image = np.array(logo.draw(root, 256, 256))
    image[..., :3] = 255
    return image


def panels(folder):
    folder.mkdir(parents=True, exist_ok=True)
    images = {"plate_health": plate(96, "icon_health"), "plate_suit": plate(96, "icon_suit"), "plate_ammo": plate(124, "icon_ammo"), "plate_alt": plate(62, "icon_alt")}
    for name, image in images.items():
        save(folder / f"{name}.vtf", image)
    save(folder / "dot.vtf", logo.draw(art("dot"), 32, 32), packed=False)
    fade = np.full((16, 8, 4), (*map(int, PANEL.split()), 0), np.uint8)
    fade[..., 3] = np.linspace(245, 215, 16)[:, None]
    save(folder / "board.vtf", fade, packed=False)
    for name in (*images, "dot", "board"):
        (folder / f"{name}.vmt").write_text(PANEL_VMT % name)
    for name in ("under", "over"):
        (folder / f"{name}.vmt").write_text(shader.material(name))
    for name, share in LIFTS.items():
        save(folder / f"{name}.vtf", np.full((8, 8, 4), (*[round(share * 255)] * 3, 255)), packed=False)
        (folder / f"{name}.vmt").write_text(RAISE % name)


def plain(body):
    return body.decode("latin1").replace("\r\n", "\n")


def write(pack, name, text):
    path = pack / name
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="latin1")


def element(text, name, values):
    """Sets values in every block called name; values it lacks are added."""
    def fill(match):
        body = match[2]
        for key, value in values.items():
            body = re.sub(rf'^[ \t]*"{key}"[ \t].*\n', "", body, flags=re.M | re.I)
            body += f'\t\t"{key}"\t"{value}"\n'
        return match[1] + body + match[3]

    text, count = re.subn(rf'(^[ \t]*"?{name}"?[ \t]*(?:\[[^\]]*\])?[ \t]*\n[ \t]*{{[^\n]*\n)([^{{}}]*?)(^[ \t]*}})', fill, text, flags=re.M)
    assert count, f"no element {name}"
    return text


def layout(body, elements=LAYOUT, layers=LAYERS):
    text = plain(body)
    for name, values in elements.items():
        text = element(text, name, values)
    pictures = "".join(LAYER % (name, name, x, y, depth, wide, tall, picture) for name, (picture, depth, x, y, wide, tall) in layers.items())
    end = text.rindex("}")
    return text[:end] + pictures + text[end:]


def board(body):
    return layout(body, BOARD, {"Backdrop": BACKDROP})


def font(name, tall, scales, extra):
    sizes = [(tall, "")] if scales else [(round(tall * low / 480), f'"yres" "{low} {high}"') for low, high in SCREENS]
    tiers = "".join(f'\t\t\t"{i}"\n\t\t\t{{\n\t\t\t\t"name" "{FACE}" "tall" "{size}" "weight" "700" "antialias" "1" {screen} {extra}\n\t\t\t}}\n'
                    for i, (size, screen) in enumerate(sizes, 1))
    return f'\t\t"{name}"\n\t\t{{\n{tiers}\t\t}}\n'


def register(text):
    text, count = re.subn(r"(CustomFontFiles[^{]*{)", r'\1\n\t\t"90"\t\t"resource/Poppins-700.ttf"\n\t\t"91"\t\t"resource/hyperdm_icons.ttf"\n\t\t"92"\t\t"resource/hyperdm_title.ttf"', text)
    assert count == 1
    return text


def scheme(body):
    text = plain(body)
    for name, value in COLORS.items():
        text, count = re.subn(rf'^([ \t]*"?{re.escape(name)}"?[ \t]+)"[^"]*"', rf'\1"{value}"', text, flags=re.M)
        assert count, f"no colour {name} in clientscheme.res"
    for name in FONTS:
        text = re.sub(rf'^[ \t]*"?{name}"?[ \t]*\n[ \t]*{{.*?\n\t\t}}[^\n]*\n', "", text, flags=re.M | re.S)
    fonts = "".join(font(name, *spec) for name, spec in FONTS.items())
    for name, (stock, face) in ICON_FONTS.items():
        block = re.search(rf'^[ \t]*"?{stock}"?[ \t]*\n[ \t]*{{.*?\n\t\t}}[^\n]*\n', text, flags=re.M | re.S)[0]
        fonts += block.replace(stock, name, 1).replace(f'"{face}"', f'"{ICON_FACE}"')
    text, count = re.subn(r"(^[ \t]*Fonts[ \t]*\n[ \t]*{[^\n]*\n)", lambda m: m[1] + fonts, text, flags=re.M)
    assert count == 1
    return register(logo.scheme(text.replace('"GorDIN"', f'"{FACE}"')))


def ink(name, solid):
    root = ET.parse(ART / f"{name}.svg").getroot()
    if solid:
        ET.SubElement(root, f"{SVG}style").text = SOLID
    wide, tall = map(float, root.get("viewBox").split()[2:])
    return logo.trace(logo.draw(root, round(wide * 3), round(tall * 3)))


def glyph(name, box, solid=False):
    """A drawing as a glyph, scaled to fit its box and centred between bottom and top."""
    wide, bottom, top = box
    shape = RecordingPen()
    for path in ink(name, solid):
        parse_path(path, shape)
    bounds = BoundsPen(None)
    shape.replay(bounds)
    left, low, right, high = bounds.bounds
    size = min(wide / (right - left), (top - bottom) / (high - low))
    pen = TTGlyphPen(None)
    across, start = (-size, 40 + right * size) if solid else (size, 40 - left * size)
    shape.replay(TransformPen(Cu2QuPen(pen, 1.0, reverse_direction=not solid), (across, 0, 0, size, start, (bottom + top - (low + high) * size) / 2)))
    return pen.glyph(), round((right - left) * size) + 80


def icon_font(path):
    glyphs = {".notdef": (TTGlyphPen(None).glyph(), 500), "space": (TTGlyphPen(None).glyph(), 500)}
    glyphs |= {f"icon{ord(char)}": glyph(*spec) for char, spec in ICONS.items()}
    build = FontBuilder(1000, isTTF=True)
    build.setupGlyphOrder(list(glyphs))
    build.setupCharacterMap({32: "space", **{ord(char): f"icon{ord(char)}" for char in ICONS}})
    build.setupGlyf({name: shape for name, (shape, _) in glyphs.items()})
    build.setupHorizontalMetrics({name: (wide, 40) for name, (_, wide) in glyphs.items()})
    # The stock icon fonts' own, so that these sit on the same line.
    build.setupHorizontalHeader(ascent=985, descent=-226)
    build.setupNameTable({"familyName": ICON_FACE, "styleName": "Regular", "fullName": ICON_FACE, "psName": ICON_FACE})
    build.setupOS2(sTypoAscender=985, sTypoDescender=-226, usWinAscent=985, usWinDescent=144)
    build.setupPost()
    build.save(path)
    # The game sizes a font by its box, so it takes the stock font's instead of what the drawings happen to fill.
    font = TTFont(path, recalcBBoxes=False)
    font["head"].yMin, font["head"].yMax = -144, 991
    font.save(path)


def kills(body):
    text = plain(body)
    entries = "".join(f'\t\t"death_{name}"\n\t\t{{\n\t\t\t"font" "HyperKills"\n\t\t\t"character" "{char}"\n\t\t}}\n' for name, char in KILLS.items())
    text, count = re.subn(r'(^[ \t]*"death_357"[ \t]*\n)', lambda m: entries + m[1], text, flags=re.M)
    assert count == 1
    return text


def animations(body):
    lines = []
    for line in plain(body).split("\n"):
        words = line.split()
        if words[:1] == ["Animate"] and len(words) > 3:
            target = words[1].lower()
            # The game moves these around to make room; here everything keeps its place.
            if words[2].lower() in ("position", "size") and target in FIXED:
                continue
            if target in PLATES and words[2].lower() == "blur":
                line = line.replace(words[3], '"0"', 1)
            if target == "hudsuitpower":
                line = line.replace('"255 220 0 220"', f'"{AMBER} 235"').replace('"255 0 0 220"', f'"{BLOOD} 235"')
            if target in PLATES and re.fullmatch("(bg|fg|text)color", words[2], re.I) and words[3] != '"0':
                ink = HURT if re.search('Damaged|"100 0 0', line) else FLASH if "BrightFg" in line else INK
                line = re.sub(r'"[^"]*"', f'"{ink}"', line, count=1)
            # The arcs show where a hit came from.
            if target == "huddamageindicator" and re.search(r"DmgColor|DmgHighColor", line):
                line = re.sub(r'"[^"]*"', '"0 0 0 0"', line, count=1)
        lines.append(line)
    return "\n".join(lines)


def chat(body):
    return register(plain(body).replace('"Verdana"', f'"{FACE}"'))


def crosshair(text):
    dot = '"crosshair"\n\t\t{\n\t\t\t"file" "vgui/hyperdm/dot" "x" "0" "y" "0" "width" "32" "height" "32"\n\t\t}'
    return re.sub(r'"crosshair"\s*{[^}]*}', dot, text)


FILES = {"scripts/hudlayout.res": layout, "resource/clientscheme.res": scheme, "scripts/hudanimations.txt": animations, "scripts/mod_textures.txt": kills, "resource/ui/scoreboard.res": board}


def build(pack):
    write(pack, "resource/chatscheme.res", chat((HL2 / "resource/chatscheme.res").read_bytes()))
    for path in (ROOT / "client/resource").iterdir():
        shutil.copyfile(path, pack / "resource" / path.name)
    icon_font(pack / "resource/hyperdm_icons.ttf")
    logo.font(pack / "resource/hyperdm_title.ttf")
    shape = logo.picture(pack / "materials/vgui/hyperdm")
    for ours in (ROOT / "addon/scripts").glob("*.txt"):
        body = ours.read_text()
        if ours.stem in GREAT:
            # Without a clip of its own the counter shows the charge alone, and no spare magnum rounds beside it.
            body = body.replace('"clip_size"			"100"', '"clip_size"			"-1"')
        write(pack, f"scripts/{ours.name}", crosshair(body))
    weapon = re.compile(r"scripts/weapon_\w+\.txt").fullmatch
    for name, body in vpk.read(STOCK, lambda name: name in FILES or weapon(name)):
        if name in FILES:
            write(pack, name, FILES[name](body))
        elif not (ROOT / "addon" / name).exists():
            write(pack, name, crosshair(plain(body)))
    [window] = [body for _, body in vpk.read(STOCK, lambda name: name == "resource/ui/textwindow.res")]
    write(pack, "resource/ui/textwindow.res", logo.window(plain(window), shape))
    # The game puts its own logo in that window from code.
    write(pack, "materials/vgui/gfx/vgui/hl2mp_logo.vmt", '"UnlitGeneric"\n{\n\t"$basetexture" "vgui/gfx/vgui/hl2mp_logo"\n\t"$translucent" "1"\n\t"$alpha" "0"\n}\n')
    (pack / "materials" / SCREEN).mkdir(parents=True, exist_ok=True)
    overlays(pack / "materials" / SCREEN)
    titles(pack / "materials" / SCREEN)
    panels(pack / "materials/vgui/hyperdm")
