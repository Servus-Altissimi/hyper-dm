"""Health, armour and ammunition as a model in a player's second gun slot, for a HUD that needs nothing installed.

    python3 -m tools.dials         write it into run/pack

Every digit is a strip on a bone of its own, and the server turns that bone with a pose parameter.
"""
import struct
import xml.etree.ElementTree as ET

import numpy as np
from PIL import Image, ImageDraw, ImageFont

from tools import hud, logo, model, vtf

NAME = "models/hyperdm/dials2"
HOME = "materials/hyperdm/dials2_"
# Closer than any gun reaches, or the gun would cover it.
DEPTH = 1.25
# The game's 480 lines at that depth.
LINE = 11.25 / 480 * DEPTH / 10
# How far a bone sinks from 0 to 1; a half float holds it exactly. A step is a tenth of 250/255, and longer than the screen is tall.
TURN = 16.0
STEP = TURN * 25 / 255
# Half the narrowest screen, 5:4, and how far a side moves out from there, to 32:9. Also in hyperdm_dials.nut.
NARROW, REACH = 300, 554
SEQUENCE, ANIMATION, POSE = 212, 100, 20
DELTA, RAW_SPOT, BY_POSE = 0x4, 0x1, 0x4000

SHEET = (512, 256)
DIGIT, ICON = (48, 96), 64
TOP = 434
# Counter: which side it hangs on, how far from that side, and its digits as (x from there, width, down).
COUNTERS = {
    "health": (-1, 16, [(34 + i * 17, 17, 0) for i in range(3)]),
    "suit": (-1, 116, [(34 + i * 17, 17, 0) for i in range(3)]),
    "ammo": (1, 140, [(34 + i * 17, 17, 0) for i in range(3)] + [(88 + i * 10, 10, 7) for i in range(3)]),
    "alt": (1, 206, [(32 + i * 13, 13, 4) for i in range(2)]),
}
# In the order of the server's steps, above the health.
TEAMS, TEAM_TOP = ["combine", "rebels"], 408
DOT, DOT_SIZE = (480, 0, 32, 32), 8
GRAIN = 5.0
# Half of a 16:9 screen, where the digits look at the screen behind them, and how much of it one sheet covers.
USUAL, LOOK = 426.7, 1 / 32
# How bright the red, green and blue behind may be before the digits' own turns dark, and how sharply it does.
# Red goes first, or teal floors would turn it into the red of low health.
# So steep that the light of the room, which this shader insists on, makes no difference.
TURNS, GAIN = (0.1, 0.28, 0.28), 30
# The first counter, the health, turns red.
HURT = {"dials2_solid": "dials2_hurtsolid", "dials2_sheet": "dials2_hurt"}
FLAT = '''"%s"
{
	"$basetexture" "hyperdm/dials2_sheet"
	"$model" "1"
	"%s" "1"
	"$nocull" "1"
	"$nofog" "1"
%s}
'''
NEGATIVE = f'''	"$detail" "%s"
	"$detailscale" "{LOOK}"
	"$detailblendmode" "1"
	"$detailblendfactor" "-1"
	"$color2" "[{GAIN} {GAIN} {GAIN}]"
'''
NOISE = '''"Modulate"
{
	"$basetexture" "hyperdm/dials2_grain"
	"$model" "1"
	"$mod2x" "1"
	"$nocull" "1"
	"$nofog" "1"
	"$x" "0.0"
	"$y" "0.0"
	"$spot" "[0 0]"
	"Proxies"
	{
		"UniformNoise" { "minVal" "0.0" "maxVal" "1.0" "resultVar" "$spot[0]" }
		"UniformNoise" { "minVal" "0.0" "maxVal" "1.0" "resultVar" "$spot[1]" }
		"TextureTransform" { "translateVar" "$spot" "resultVar" "$basetexturetransform" }
	}
}
'''


def rgb(color):
    return tuple(map(int, color.split()))


def sheet():
    light = tuple(round(255 * part ** (1 / 2.2)) for part in TURNS)
    page = Image.new("RGBA", SHEET, (*light, 0))
    pen = ImageDraw.Draw(page)
    face = ImageFont.truetype(hud.ROOT / "client/resource/Poppins-700.ttf", 66)
    for i in range(10):
        pen.text((DIGIT[0] * (i + 0.5), DIGIT[1] / 2), str(i), font=face, fill=(*light, 255), anchor="mm")
    for i, name in enumerate([*COUNTERS, *TEAMS]):
        icon = np.array(logo.draw(ET.parse(hud.ART / f"icon_{name}.svg").getroot(), ICON, ICON))
        icon[..., :3] = light
        page.paste(Image.fromarray(icon), (i * ICON, DIGIT[1]))
    dot = logo.draw(ET.parse(hud.ART / "dot.svg").getroot(), *DOT[2:])
    dot = np.array(dot)
    dot[..., :3] = light
    page.paste(Image.fromarray(dot), DOT[:2])
    return np.asarray(page)


def quad(x, y, wide, tall, near, cut):
    """Corners and texture places of a picture, on the 480 line grid with its middle at 0."""
    depth = DEPTH - near
    scale = LINE * depth / DEPTH
    left, right, low, high = -x * scale, -(x + wide) * scale, (240 - y - tall) * scale, (240 - y) * scale
    u, v, across, down = cut
    return (np.array([[depth, left, low], [depth, left, high], [depth, right, high], [depth, right, low]]),
            np.array([[u, v + down], [u, v], [u + across, v], [u + across, v + down]], float) / SHEET)


def behind(shape, x, y):
    """Moves the places by whole sheets, which only the look at the screen notices."""
    shape[1][:] += np.floor(np.array([0.5 + x / (2 * USUAL), y / 480]) / LOOK)
    return shape


def mesh(material, parts):
    count = len(parts)
    faces = np.concatenate([np.array([[0, 1, 2], [0, 2, 3]]) + 4 * i for i in range(count)])
    return model.Mesh(material, np.concatenate([spots for (spots, _), _ in parts]), np.tile([-1.0, 0, 0], (4 * count, 1)),
                      np.concatenate([marks for (_, marks), _ in parts]), faces, [[(bone, 1.0)] for _, bone in parts for _ in range(4)])


def shapes():
    """The meshes, and the name of every dial in order. A dial at step 0 shows nothing, an icon shows at 1 and a digit at one more than itself."""
    dials, sides = ["left", "right"], {-1: 1, 1: 2, 0: 0}
    parents = [0, 0]
    numbers = {name: [] for name in COUNTERS}

    def dial(name, side):
        dials.append(name)
        parents.append(sides[side])
        return len(dials)

    def raised(shape, steps):
        shape[0][:, 2] += steps * STEP
        return shape

    for i, (name, (side, away, digits)) in enumerate(COUNTERS.items()):
        x = side * (NARROW - away)
        bone = dial(f"{name}_icon", side)
        out = x + side * (USUAL - NARROW)
        icon = quad(x + 8, TOP + 6, 20, 20, 0.01, (i * ICON, DIGIT[1], ICON, ICON))
        numbers[name].append((raised(behind(icon, out + 18, TOP - 8), 1), bone))
        for k, (right, broad, down) in enumerate(digits):
            bone = dial(f"{name}_{k}", side)
            for n in range(10):
                strip = quad(x + right, TOP + down, broad, broad * 2 - 2, 0.01, (n * DIGIT[0], 0, *DIGIT))
                numbers[name].append((raised(behind(strip, out + right + broad / 2, TOP - 8), n + 1), bone))
    middle = -DOT_SIZE / 2
    numbers["alt"].append((raised(behind(quad(middle, 240 + middle, DOT_SIZE, DOT_SIZE, 0.01, DOT), 0, 228), 1), dial("dot", 0)))
    left, bone = -NARROW + COUNTERS["health"][1] + 8, dial("team", -1)
    for i in range(len(TEAMS)):
        icon = quad(left, TEAM_TOP, 20, 20, 0.01, ((len(COUNTERS) + i) * ICON, DIGIT[1], ICON, ICON))
        numbers["alt"].append((raised(behind(icon, left - USUAL + NARROW, TEAM_TOP - 8), i + 1), bone))
    wide = 2 * (NARROW + REACH) + 40
    grain = quad(-wide / 2, 0, wide, 480, 0.05, (0, 0, SHEET[0] * wide / 114, SHEET[1] * 480 / 114))
    meshes = [mesh(f"dials2_{kind}", numbers[name]) for kind in ("solid", "sheet") for name in COUNTERS] + [mesh("dials2_grain", [(grain, 0)])]
    return meshes, dials, parents


def animate(mdl, dials):
    """Gives each bone after the first a pose parameter: the sides move outward, everything else sinks."""
    data, count = bytearray(mdl), len(dials)

    def add(body):
        data.extend(b"\0" * (-len(data) % 4))
        at = len(data)
        data.extend(body)
        return at

    bounds = struct.unpack_from("<6f", data, 104)
    names = [add(name.encode() + b"\0") for name in ("idle", *dials)]
    blank = add(b"\0")
    weights = add(struct.pack(f"<{count + 1}f", *[1.0] * (count + 1)))
    # Bone 255 ends the list.
    moves = [add(struct.pack("<2Bh", 255, 0, 0))]
    for bone, name in enumerate(dials, 1):
        way = {"left": (0, REACH * LINE, 0), "right": (0, -REACH * LINE, 0)}.get(name, (0, 0, -TURN))
        moves.append(add(struct.pack("<2Bh3e", bone, RAW_SPOT, 0, *way)))
    animations = add(bytes(ANIMATION * (count + 1)))
    picks = [add(struct.pack("<h", i)) for i in range(count + 1)]
    layers = add(b"".join(struct.pack("<2hi4f", i + 1, i, BY_POSE, 0, 1, 1, 2) for i in range(count)))
    sequences = add(bytes(SEQUENCE * (count + 1)))
    for i in range(count + 1):
        flags = DELTA if i else 0
        at = animations + i * ANIMATION
        struct.pack_into("<2ifii", data, at, -at, names[i] - at, 30.0, flags, 1)
        struct.pack_into("<i", data, at + 56, moves[i] - at)
        at = sequences + i * SEQUENCE
        struct.pack_into("<6i", data, at, -at, names[i] - at, blank - at, flags, -1, 0)
        struct.pack_into("<6f2i", data, at + 32, *bounds, 1, picks[i] - at)
        struct.pack_into("<4i", data, at + 68, 1, 1, -1, -1)
        struct.pack_into("<i", data, at + 156, weights - at)
    struct.pack_into("<2i", data, sequences + 148, count, layers - sequences)
    poses = add(bytes(POSE * count))
    for i in range(count):
        at = poses + i * POSE
        struct.pack_into("<2i3f", data, at, names[i + 1] - at, 0, 0, 1, 0)
    struct.pack_into("<4i", data, 180, count + 1, animations, count + 1, sequences)
    struct.pack_into("<2i", data, 300, count, poses)
    data += b"\0" * (-len(data) % 4)
    struct.pack_into("<i", data, 76, len(data))
    return bytes(data)


def build(pack):
    meshes, dials, parents = shapes()
    bones = [model.Bone("root", -1, np.zeros(3))] + [model.Bone(f"dial_{name}", parent, np.zeros(3)) for name, parent in zip(dials, parents)]
    rows = [[m.material for m in meshes], [HURT[m.material] if i % len(COUNTERS) == 0 else m.material for i, m in enumerate(meshes[:-1])] + ["dials2_grain"]]
    path = pack / NAME
    path.parent.mkdir(parents=True, exist_ok=True)
    model.write(path.parent, path.name, meshes, model.Box(np.full(3, 2.0), np.array([DEPTH, 0, 0])), bones=bones, skins=rows)
    mdl = path.with_suffix(".mdl")
    mdl.write_bytes(animate(mdl.read_bytes(), dials))
    vtf.write(pack / f"{HOME}sheet.vtf", sheet())
    noise = np.random.default_rng(2).normal(127.5, GRAIN, (256, 256)).clip(0, 255).round().astype(np.uint8)
    vtf.write(pack / f"{HOME}grain.vtf", np.repeat(noise[..., None], 3, 2))
    red = " ".join(f"{b / a:.2f}" for a, b in zip((255 * part ** (1 / 2.2) for part in TURNS), rgb(hud.BLOOD)))
    red, negative = f'\t"$color2" "[{red}]"\n', NEGATIVE % "_rt_PowerOfTwoFB"
    # The solid ones come first and hold their place against a gun drawn later, the others smooth the edges.
    looks = {"solid": FLAT % ("VertexLitGeneric", "$alphatest", negative), "sheet": FLAT % ("VertexLitGeneric", "$translucent", negative),
             "hurtsolid": FLAT % ("UnlitGeneric", "$alphatest", red), "hurt": FLAT % ("UnlitGeneric", "$translucent", red), "grain": NOISE}
    for name, text in looks.items():
        (pack / f"{HOME}{name}.vmt").write_text(text)


if __name__ == "__main__":
    build(hud.ROOT / "run/pack")
