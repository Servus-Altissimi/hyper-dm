"""The skins of the two teams: Kasane Teto and Hatsune Miku, from the Garry's Mod player models by dewobedil, made light and moved by the game's own animations."""
import re
import struct
from dataclasses import dataclass
from functools import cache
from pathlib import Path

import numpy as np
from PIL import Image

from tools import vpk, vtf
from tools.model import read_bones, read_meshes, text_at
from tools.outline import HL2
from tools.remodel import Header, join, strips, thinned, vertices

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "run/workshop/extracted"
FOLDER = "materials/models/hyperdm/skins"
# Triangles in each level of detail, and the engine's measure of distance at which it starts.
DETAIL = [(14000, 0.0), (7500, 10.0), (4000, 20.0), (2200, 35.0), (1300, 60.0)]
# How much more the head keeps of its triangles and its skin.
HEAD_WORTH, HEAD_SHARP, EYE_SHARP = 30.0, 1.6, 6.0
SIDE = 2048
# Pixels of skin around each patch, so that small copies of the texture do not bleed.
GAP = 6
# A female citizen has the same build, and lends the animations and the points that things attach to.
CITIZEN = "models/humans/group03/female_02"
MOVES = [f"models/humans/female_{part}.mdl" for part in ("shared", "ss", "gestures", "postures")]
BIP = "ValveBiped.Bip01_"
HEAD, HAND = f"{BIP}Head1", f"{BIP}R_Hand"
HITBOX, ATTACHMENT = 68, 92
# What the engine lets fall in one body, and how much heavier than its maker it should be.
SOLIDS, WEIGHT = 24, 3.0
HELD = {"ValveBiped.Anim_Attachment_RH": HAND, "ValveBiped.Anim_Attachment_LH": f"{BIP}L_Hand", "ValveBiped.forward": HEAD}
LIMBS = {"L_Toe0": 6, "R_Toe0": 7}

SKIN = '''"VertexLitGeneric"
{
	"$basetexture" "models/hyperdm/skins/NAME"
	"$bumpmap" "models/hyperdm/skins/flat"
	"$lightwarptexture" "models/hyperdm/skins/warp"
	"$phong" "1"
	"$phongexponent" "12"
	"$phongboost" "0.6"
	"$phongalbedotint" "1"
	"$phongfresnelranges" "[0 0.3 1]"
	"$rimlight" "1"
	"$rimlightexponent" "4"
	"$rimlightboost" "1.2"
	"$nocull" "1"
	"$surfaceprop" "flesh"
}
'''


@dataclass
class Look:
    model: str
    skins: str
    # The middle of the eyes, in the model's own space.
    eyes: tuple
    # Faces it can pull, which only show while it does, and glassy layers over the face.
    masks: set
    # Teto's is clear around the iris, with white behind it.
    eye: str
    # The skin of the arms, and how far out along them the sleeves hide it.
    arms: tuple = None


LOOKS = {
    "teto": Look("1546962892/models/vocaloid/kasane_teto_v1.02/kasane_teto_v1_02_player", "1546962892/materials/models/vocaloid/kasane_teto_v1.02",
                 (0, -3.2, 59.0), {"tear", "hachume", "negative", "highlight", "face shadow"}, "eye"),
    "miku": Look("1529164892/models/vocaloid/hatsune_miku_v3/hatsune_miku_v3_player_no_transparent", "1529164892/materials/models/vocaloid/hatsune_miku_v3",
                 (0, -2.4, 60.6), {"mt_shy", "mt_eyelight", "mt_eyeshadow"}, "mt_eye", ("mt_nail", 9.0, 16.0)),
}


def picture(path, clear=False):
    data = path.read_bytes()
    wide, tall = struct.unpack_from("<HH", data, 16)
    fmt = struct.unpack_from("<i", data, 52)[0]
    raw = data[-vtf.mip_size(fmt, wide, tall):]
    if fmt in vtf.BLOCK:
        image = Image.frombytes("RGBA", (wide, tall), raw, "bcn", {14: 2, 15: 3}.get(fmt, 1))
    else:
        image = Image.fromarray(np.frombuffer(raw, np.uint8).reshape(tall, wide, -1)[..., vtf.CHANNELS[fmt]])
    return Image.alpha_composite(Image.new("RGBA", image.size, "white"), image).convert("RGB") if clear else image.convert("RGB")


def patches(mesh):
    """The separate pieces of a mesh's skin. Returns the piece of every corner, and moves pieces that lie past the edge back onto the texture."""
    root = list(range(len(mesh.spots)))

    def find(i):
        while root[i] != i:
            root[i] = root[root[i]]
            i = root[i]
        return i

    same = {}
    for v, key in enumerate(zip(map(tuple, np.round(mesh.spots, 3)), map(tuple, np.round(mesh.marks, 4)))):
        root[find(v)] = find(same.setdefault(key, v))
    for a, b, c in mesh.faces:
        root[find(a)] = root[find(b)] = find(c)
    piece = np.array([find(v) for v in range(len(root))])
    for p in np.unique(piece):
        own = piece == p
        mesh.marks[own] -= np.floor(mesh.marks[own].min(0) + 1e-3)
    return piece


def overlap(a, b):
    return a[0] < b[2] and b[0] < a[2] and a[1] < b[3] and b[1] < a[3]


def boxes(mesh, piece, size):
    """Pieces that share pixels go into one box. Returns [(x, y, right, bottom in pixels, pieces)]."""
    out = []
    for p in np.unique(piece):
        marks = mesh.marks[piece == p] * size
        box, names = (*marks.min(0), *marks.max(0)), {p}
        while hit := next((other for other in out if overlap(box, other[0])), None):
            out.remove(hit)
            box = (*np.minimum(box[:2], hit[0][:2]), *np.maximum(box[2:], hit[0][2:]))
            names |= hit[1]
        out.append((box, names))
    return out


def sharpness(mesh, own, size):
    """Pixels of the texture for each unit of the surface."""
    faces = mesh.faces[own[mesh.faces[:, 0]]]
    a, b, c = (mesh.spots[faces[:, i]] for i in range(3))
    area = np.linalg.norm(np.cross(b - a, c - a), axis=1).sum()
    u, v, w = (mesh.marks[faces[:, i]] * size for i in range(3))
    flat = np.abs((v - u)[:, 0] * (w - u)[:, 1] - (v - u)[:, 1] * (w - u)[:, 0]).sum()
    return max(1e-3, np.sqrt(flat / max(area, 1e-9)))


def lay(sizes):
    """Lays boxes on the texture, largest first, each in the tightest gap that is left. Returns their corners, or None when they do not fit."""
    spots = [None] * len(sizes)
    gaps = [(0, 0, SIDE, SIDE)]
    for i in sorted(range(len(sizes)), key=lambda i: -max(sizes[i])):
        wide, tall = sizes[i]
        fits = [(min(g[2] - g[0] - wide, g[3] - g[1] - tall), g) for g in gaps if g[2] - g[0] >= wide and g[3] - g[1] >= tall]
        if not fits:
            return None
        x, y = min(fits)[1][:2]
        spots[i] = (x, y)
        box = (x, y, x + wide, y + tall)
        left = [g for g in gaps if not overlap(g, box)]
        for g in gaps:
            if overlap(g, box):
                left += [(g[0], g[1], box[0], g[3]), (box[2], g[1], g[2], g[3]), (g[0], g[1], g[2], box[1]), (g[0], box[3], g[2], g[3])]
        left = {g for g in left if g[0] < g[2] and g[1] < g[3]}
        gaps = [g for g in left if not any(o != g and o[0] <= g[0] and o[1] <= g[1] and o[2] >= g[2] and o[3] >= g[3] for o in left)]
    return spots


def atlas(meshes, look):
    """One texture for all meshes, with their marks moved to it."""
    pictures = {name: picture(SOURCE / look.skins / f"{name}.vtf", name == look.eye) for name in {mesh.material for mesh in meshes}}
    parts = []
    for mesh in meshes:
        size = np.array(pictures[mesh.material].size)
        piece = patches(mesh)
        for box, names in boxes(mesh, piece, size):
            own = np.isin(piece, list(names))
            worth = EYE_SHARP if mesh.material == look.eye else HEAD_SHARP if mesh.spots[own][:, 2].mean() > 56 else 1.0
            parts.append((mesh, own, box, sharpness(mesh, own, size) / worth))

    def sizes(sharp):
        return [tuple(max(1, int(np.ceil((box[i + 2] - box[i]) * min(1.0, sharp / had)))) + 2 * GAP for i in range(2)) for _, _, box, had in parts]

    low, high = 1.0, 400.0
    for _ in range(20):
        middle = (low + high) / 2
        low, high = (middle, high) if lay(sizes(middle)) else (low, middle)
    out = Image.new("RGB", (SIDE, SIDE))
    marks = {id(mesh): mesh.marks.copy() for mesh in meshes}
    for (mesh, own, box, _), (wide, tall), (x, y) in zip(parts, sizes(low), lay(sizes(low))):
        source = pictures[mesh.material]
        origin, reach = np.array(box[:2]), np.array(box[2:]) - box[:2]
        scale = np.maximum(reach, 1e-3) / (np.array([wide, tall]) - 2 * GAP)
        left, top = origin - GAP * scale
        whole = np.floor([left, top]).astype(int)
        span = np.ceil([left + wide * scale[0], top + tall * scale[1]]).astype(int) - whole + 1
        # Past its edge a texture starts again.
        raw = np.asarray(source)
        cut = raw[np.arange(whole[1], whole[1] + span[1])[:, None] % raw.shape[0], np.arange(whole[0], whole[0] + span[0])[None] % raw.shape[1]]
        start = np.array([left, top]) - whole
        out.paste(Image.fromarray(cut).resize((wide, tall), Image.LANCZOS, (*start, *(start + np.array([wide, tall]) * scale))), (x, y))
        marks[id(mesh)][own] = ((mesh.marks[own] * source.size - origin) / scale + GAP + (x, y)) / SIDE
    for mesh in meshes:
        mesh.marks = marks[id(mesh)]
    return np.asarray(out)


def bare(meshes, skin, near, far):
    """Takes away the arms inside the sleeves, which would stick out where there is little detail."""
    arms = next(mesh for mesh in meshes if mesh.material == skin)
    out = np.abs(arms.spots[:, 0])[arms.faces]
    arms.faces = arms.faces[~((out > near) & (out < far)).all(1)]


@cache
def citizen():
    return next(body for _, body in vpk.read(HL2 / "hl2_misc_dir.vpk", lambda path: path == f"{CITIZEN}.mdl"))


def frame(turn, spot):
    return np.vstack([np.column_stack([turn, spot]), [0, 0, 0, 1]])


def points(bones, eyes):
    """The points on a citizen that things attach to, moved to our own bones. Returns [(name, bone, matrix)]."""
    stock = citizen()
    theirs = read_bones(stock)
    ours = {name: (i, frame(turn, spot)) for i, (name, _, spot, turn) in enumerate(bones)}
    places = {name: frame(turn, spot) for name, _, spot, turn in theirs}
    count, at = struct.unpack_from("<2i", stock, 240)
    out = []
    for i in range(at, at + count * ATTACHMENT, ATTACHMENT):
        name, _, bone = struct.unpack_from("<iIi", stock, i)
        label = theirs[bone][0]
        spot = places[label] @ np.vstack([np.array(struct.unpack_from("<12f", stock, i + 12)).reshape(3, 4), [0, 0, 0, 1]])
        holder = HELD.get(label, label)
        if text_at(stock, i + name) in ("eyes", "mouth", "forward"):
            spot[:3, 3] = eyes if text_at(stock, i + name) != "mouth" else np.array(eyes) - (0, 0, 2.5)
            local = np.linalg.inv(ours[holder][1]) @ spot
        else:
            local = np.linalg.inv(places[holder]) @ spot
        out.append((text_at(stock, i + name), ours[holder][0], local[:3]))
    return out


def targets(header, bones):
    """What a shot can hit: the body and not the hair."""
    sets = header.get("i", 176)[0]
    _, count, at = header.get("3i", sets)
    hits = b""
    for box in range(sets + at, sets + at + count * HITBOX, HITBOX):
        bone, group = header.get("2i", box)
        if bones[bone][0].startswith(BIP):
            hits += struct.pack("<2i", bone, LIMBS.get(bones[bone][0].removeprefix(BIP), group)) + header.source[box + 8:box + 32] + bytes(HITBOX - 32)
    header.set("2i", sets + 4, len(hits) // HITBOX, header.add(hits) - sets)


def write_mdl(source, name, shape, eyes):
    header = Header(source, name)
    bones = read_bones(source)
    header.blank()
    header.data[80:128] = citizen()[80:128]
    # Flags and settings of the old meshes.
    header.set("I", 152, 0)
    header.set("i", 316, 0)
    targets(header, bones)
    spots = points(bones, eyes)
    table = header.add(bytes(ATTACHMENT * len(spots)))
    for i, (label, bone, matrix) in enumerate(spots):
        at = table + i * ATTACHMENT
        header.set("iIi12f", at, header.add(label) - at, 0, bone, *matrix.ravel())
    header.set("2i", 240, len(spots), table)
    header.body([shape], [FOLDER.removeprefix("materials/") + "/"])
    moves = header.add(bytes(8 * len(MOVES)))
    empty = header.add("")
    for i, path in enumerate(MOVES):
        at = moves + i * 8
        header.set("2i", at, empty - at, header.add(path) - at)
    header.set("2i", 336, len(MOVES), moves)
    return header.done()


def limp(phy):
    """The falling body with what the engine takes: no toes, and only the upper hair. Weighs as much as a citizen."""
    size, kind, count, checksum = struct.unpack_from("<4i", phy)
    solids, at = [], size
    for _ in range(count):
        end = at + 4 + struct.unpack_from("<i", phy, at)[0]
        solids.append(phy[at:end])
        at = end
    blocks = re.findall(r"(\w+) \{\n(.*?)\n\}", phy[at:].decode("latin1"), re.S)
    names = [re.search(r'"name" "([^"]+)"', body)[1] for sort, body in blocks if sort == "solid"]
    kept = [i for i, name in enumerate(names) if not re.search(r"Toe0$|Hair[4-9]_", name)]
    assert len(kept) <= SOLIDS, f"{len(kept)} solids"
    text, place = "", {str(old): str(new) for new, old in enumerate(kept)}
    for sort, body in blocks:
        ends = re.findall(r'"(?:index|parent|child)" "(\d+)"', body)
        if all(end in place for end in ends):
            body = re.sub(r'"(index|parent|child)" "(\d+)"', lambda m: f'"{m[1]}" "{place[m[2]]}"', body)
            body = re.sub(r'"(mass|totalmass)" "([\d.]+)"', lambda m: f'"{m[1]}" "{float(m[2]) * WEIGHT:.6f}"', body)
            text += f"{sort} {{\n{body}\n}}\n"
    return struct.pack("<4i", size, kind, len(kept), checksum) + b"".join(solids[i] for i in kept) + text.encode() + b"\0"


def build(pack):
    out, folder = pack / "models", pack / FOLDER
    out.mkdir(parents=True, exist_ok=True)
    folder.mkdir(parents=True, exist_ok=True)
    for name, look in LOOKS.items():
        mdl, vvd, vtx, phy = (Path(f"{SOURCE / look.model}{ext}").read_bytes() for ext in (".mdl", ".vvd", ".dx90.vtx", ".phy"))
        meshes = read_meshes(mdl, vvd, vtx, 0)
        for mesh in meshes:
            mesh.material = mesh.material.rsplit("/", 1)[-1].lower()
        kinds = sorted({mesh.material for mesh in meshes} - look.masks)
        meshes = [join([mesh for mesh in meshes if mesh.material == kind], kind) for kind in kinds]
        if look.arms:
            bare(meshes, *look.arms)
        vtf.write(folder / f"{name}.vtf", atlas(meshes, look))
        (folder / f"{name}.vmt").write_text(SKIN.replace("NAME", name))
        mesh = join(meshes, name)
        shape = thinned(mesh, [count for count, _ in DETAIL], np.where(mesh.spots[:, 2] > 56, HEAD_WORTH, 1.0))
        checksum = struct.unpack_from("<i", mdl, 8)[0]
        (out / f"{name}.mdl").write_bytes(write_mdl(mdl, name, shape, look.eyes))
        (out / f"{name}.vvd").write_bytes(vertices([shape], checksum))
        (out / f"{name}.dx90.vtx").write_bytes(strips([shape], [start for _, start in DETAIL], checksum))
        (out / f"{name}.phy").write_bytes(limp(phy))
        print(f"{name}: {len(mesh.faces)} triangles became {[len(faces) for faces in shape.levels]}", flush=True)
    for ours, theirs in (("flat", "normal"), ("warp", "lightwarptexture")):
        (folder / f"{ours}.vtf").write_bytes((SOURCE / LOOKS["miku"].skins / f"{theirs}.vtf").read_bytes())
