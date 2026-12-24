"""Health, armour, ammunition and the kill feed as a model in a player's second gun slot, for a HUD that needs nothing installed.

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
# The feed has more pictures than a dial has such steps, so its dials sink this much further and take smaller ones.
FINE = 2.5
# Half the narrowest screen, 5:4, and how far a side moves out from there, to 32:9. Also in hyperdm_dials.nut.
NARROW, REACH = 300, 554
SEQUENCE, ANIMATION, POSE = 212, 100, 20
DELTA, RAW_SPOT, BY_POSE = 0x4, 0x1, 0x4000

SHEET = (1024, 512)
DIGIT, ICON = (48, 96), 64
TOP = 434
# Counter: which side it hangs on, how far from that side, and its digits as (x from there, width, down). The icon comes with the first digit.
COUNTERS = {
    "health": (-1, 16, [(34 + i * 17, 17, 0) for i in range(3)]),
    "suit": (-1, 116, [(34 + i * 17, 17, 0) for i in range(3)]),
    "ammo": (1, 140, [(34 + i * 17, 17, 0) for i in range(3)] + [(88 + i * 10, 10, 7) for i in range(3)]),
    "alt": (1, 206, [(32, 13, 4)]),
}
# In the order of the server's steps, above the health.
TEAMS, TEAM_TOP = ["combine", "rebels"], 408
DOT, DOT_SIZE = (480, 0, 32, 32), 8
# The feed: rows of a face, what killed, and a face. FACES and KILLS are in the order of the script's.
ROWS, ROW_TOP, ROW_TALL, FACE, WEAPON = 3, 14, 28, 24, (48, 24)
FACES = [f"combine_{kind}" for kind in ("soldier", "soldier_prisonguard", "super_soldier")] + ["police"] + [f"male_0{i}" for i in range(1, 10)] + [
    f"female_0{i}" for i in (1, 2, 3, 4, 6, 7)] + ["miku", "hecu", "teto", "gordon"]
BEHIND = "#303030"
# By their letter in the game's font, by their name in art/kills (from the game's materials/sprites/640hud1), or by their letter in the pack's font.
KILLS = [("hl2mp", char) for char in ".21/034-9876!*"] + [("game", "tau"), ("game", "gluon"), ("ours", "C"), ("game", "skull")]
CELL, PORTRAIT, FACE_SHEET = (128, 64), 128, (1024, 512)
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
    for i, kill in enumerate(KILLS):
        icon = np.array(glyph(*kill))
        icon[..., :3] = light
        tall, wide = icon.shape[:2]
        page.paste(Image.fromarray(icon), (i % 8 * CELL[0] + (CELL[0] - wide) // 2, 256 + i // 8 * CELL[1] + (CELL[1] - tall) // 2))
    return np.asarray(page)


def glyph(source, char):
    """What killed, as large as its cell allows."""
    if source == "game":
        big = Image.open(hud.ROOT / f"art/kills/{char}.png")
        big = big.crop(big.point(lambda light: 255 * (light > 60)).getbbox())
        size = min((CELL[0] - 8) / big.width, (CELL[1] - 8) / big.height)
        big = big.resize((round(big.width * size), round(big.height * size)), Image.BICUBIC)
        out = Image.new("RGBA", big.size, "white")
        out.putalpha(big)
        return out
    path = hud.STOCK.parent / "resource/hl2mp.ttf" if source == "hl2mp" else hud.ROOT / "run/pack/resource/hyperdm_icons.ttf"
    big = Image.new("L", (1200, 1200))
    ImageDraw.Draw(big).text((300, 300), char, font=ImageFont.truetype(path, 400), fill=255)
    big = big.crop(big.getbbox())
    big.thumbnail((CELL[0] - 8, CELL[1] - 8), Image.LANCZOS)
    out = Image.new("RGBA", big.size, "white")
    out.putalpha(big)
    return out


def faces():
    """The portraits in art/faces, as plain squares."""
    page = Image.new("RGBA", FACE_SHEET)
    for i, name in enumerate(FACES):
        cell = Image.new("RGBA", (PORTRAIT, PORTRAIT), BEHIND)
        cell.alpha_composite(Image.open(hud.ROOT / f"art/faces/{name}.png").resize(cell.size, Image.LANCZOS))
        page.paste(cell, (i % 8 * PORTRAIT, i // 8 * PORTRAIT))
    return np.asarray(page)


def quad(x, y, wide, tall, near, cut, sheet=SHEET):
    """Corners and texture places of a picture, on the 480 line grid with its middle at 0."""
    depth = DEPTH - near
    scale = LINE * depth / DEPTH
    left, right, low, high = -x * scale, -(x + wide) * scale, (240 - y - tall) * scale, (240 - y) * scale
    u, v, across, down = cut
    return (np.array([[depth, left, low], [depth, left, high], [depth, right, high], [depth, right, low]]),
            np.array([[u, v + down], [u, v], [u + across, v], [u + across, v + down]], float) / sheet)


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
    """The meshes, the parent of every bone after the first, and the dials in order as {name: [(bone, way)]}. A dial at step 0 shows nothing."""
    parents, dials = [0, 0], {"sides": [(1, (0, REACH * LINE, 0)), (2, (0, -REACH * LINE, 0))]}
    parts = {name: [] for name in (*COUNTERS, "feed", "faces")}
    apart = USUAL - NARROW

    def dial(name, side, turn=TURN):
        parents.append({-1: 1, 1: 2, 0: 0}[side])
        dials[name] = [(len(parents), (0, 0, -turn))]
        return len(parents)

    def add(group, bone, step, shape, look=None):
        shape[0][:, 2] += step * STEP
        parts[group].append((behind(shape, *look) if look else shape, bone))

    for i, (name, (side, away, digits)) in enumerate(COUNTERS.items()):
        x = side * (NARROW - away)
        out = x + side * apart
        for k, (right, broad, down) in enumerate(digits):
            bone = dial(f"{name}_{k}", side)
            for n in range(10):
                strip = quad(x + right, TOP + down, broad, broad * 2 - 2, 0.01, (n * DIGIT[0], 0, *DIGIT))
                add(name, bone, n + 1, strip, (out + right + broad / 2, TOP - 8))
                if k == 0:
                    add(name, bone, n + 1, quad(x + 8, TOP + 6, 20, 20, 0.01, (i * ICON, DIGIT[1], ICON, ICON)), (out + 18, TOP - 8))
    # With the crosshair, which is all there is at the last step.
    left, bone, middle = COUNTERS["health"][1] + 8 - NARROW, dial("team", -1), dial("dot", 0)
    # One dial turns both, so the crosshair stays in the middle.
    dials["team"] += dials.pop("dot")
    for i in range(len(TEAMS) + 1):
        add("alt", middle, i + 1, quad(-DOT_SIZE / 2, 240 - DOT_SIZE / 2, DOT_SIZE, DOT_SIZE, 0.01, DOT), (0, 228))
        if i < len(TEAMS):
            add("alt", bone, i + 1, quad(left, TEAM_TOP, 20, 20, 0.01, ((len(COUNTERS) + i) * ICON, DIGIT[1], ICON, ICON)), (left - apart, TEAM_TOP - 8))
    for row in range(ROWS):
        top, right = ROW_TOP + row * ROW_TALL, NARROW - 16
        for name, x in (("killer", right - 2 * FACE - WEAPON[0] - 8), ("weapon", right - FACE - WEAPON[0] - 4), ("victim", right - FACE)):
            # Finer steps of the same length, for more pictures.
            bone = dial(f"{name}_{row}", 1, TURN * FINE)
            if name == "weapon":
                for n in range(len(KILLS)):
                    cut = n % 8 * CELL[0], 256 + n // 8 * CELL[1], *CELL
                    add("feed", bone, n + 1, quad(x, top, *WEAPON, 0.01, cut), (x + apart + WEAPON[0] / 2, top + FACE + 2))
            else:
                for n in range(len(FACES)):
                    cut = n % 8 * PORTRAIT, n // 8 * PORTRAIT, PORTRAIT, PORTRAIT
                    add("faces", bone, n + 1, quad(x, top, FACE, FACE, 0.01, cut, FACE_SHEET))
    wide = 2 * (NARROW + REACH) + 40
    grain = quad(-wide / 2, 0, wide, 480, 0.05, (0, 0, SHEET[0] * wide / 114, SHEET[1] * 480 / 114))
    numbers = [name for name in parts if name != "faces"]
    meshes = [mesh(f"dials2_{kind}", parts[name]) for kind in ("solid", "sheet") for name in numbers]
    meshes += [mesh(f"dials2_{kind}", parts["faces"]) for kind in ("facesolid", "faces")] + [mesh("dials2_grain", [(grain, 0)])]
    return meshes, parents, dials


def animate(mdl, dials):
    """Gives each dial a pose parameter, which moves its bones."""
    data, count = bytearray(mdl), len(dials)

    def add(body):
        data.extend(b"\0" * (-len(data) % 4))
        at = len(data)
        data.extend(body)
        return at

    bounds = struct.unpack_from("<6f", data, 104)
    names = [add(name.encode() + b"\0") for name in ("idle", *dials)]
    blank = add(b"\0")
    bones = struct.unpack_from("<i", data, 156)[0]
    weights = add(struct.pack(f"<{bones}f", *[1.0] * bones))
    # Bone 255 ends the list.
    moves = [add(struct.pack("<2Bh", 255, 0, 0))]
    for moved in dials.values():
        body = b"".join(struct.pack("<2Bh3e2x", bone, RAW_SPOT, 0 if i == len(moved) - 1 else 12, *way) for i, (bone, way) in enumerate(moved))
        moves.append(add(body))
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
    meshes, parents, dials = shapes()
    bones = [model.Bone("root", -1, np.zeros(3))] + [model.Bone(f"dial_{i}", parent, np.zeros(3)) for i, parent in enumerate(parents)]
    rows = [[m.material for m in meshes], [HURT.get(m.material, m.material) if i % (len(COUNTERS) + 1) == 0 else m.material for i, m in enumerate(meshes)]]
    path = pack / NAME
    path.parent.mkdir(parents=True, exist_ok=True)
    model.write(path.parent, path.name, meshes, model.Box(np.full(3, 2.0), np.array([DEPTH, 0, 0])), bones=bones, skins=rows)
    mdl = path.with_suffix(".mdl")
    mdl.write_bytes(animate(mdl.read_bytes(), dials))
    vtf.write(pack / f"{HOME}sheet.vtf", sheet())
    vtf.write(pack / f"{HOME}faces.vtf", faces())
    vtf.compress(pack / f"{HOME}faces.vtf")
    noise = np.random.default_rng(2).normal(127.5, GRAIN, (256, 256)).clip(0, 255).round().astype(np.uint8)
    vtf.write(pack / f"{HOME}grain.vtf", np.repeat(noise[..., None], 3, 2))
    red = " ".join(f"{b / a:.2f}" for a, b in zip((255 * part ** (1 / 2.2) for part in TURNS), rgb(hud.BLOOD)))
    red, negative = f'\t"$color2" "[{red}]"\n', NEGATIVE % "_rt_PowerOfTwoFB"
    # The solid ones come first and hold their place against a gun drawn later, the others smooth the edges.
    looks = {"solid": FLAT % ("VertexLitGeneric", "$alphatest", negative), "sheet": FLAT % ("VertexLitGeneric", "$translucent", negative),
             "hurtsolid": FLAT % ("UnlitGeneric", "$alphatest", red), "hurt": FLAT % ("UnlitGeneric", "$translucent", red), "grain": NOISE,
             **{name: FLAT.replace("dials2_sheet", "dials2_faces") % ("UnlitGeneric", kind, "") for name, kind in (("facesolid", "$alphatest"), ("faces", "$translucent"))}}
    for name, text in looks.items():
        (pack / f"{HOME}{name}.vmt").write_text(text)


if __name__ == "__main__":
    build(hud.ROOT / "run/pack")
