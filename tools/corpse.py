"""Builds the bodies the gravity gun holds: limp models that the client animates, and the pieces they break into."""

from collections import defaultdict
from pathlib import PurePosixPath

import numpy as np

from tools import vpk
from tools.model import Bone, Box, Mesh, read_bones, read_folders, read_meshes, side_vectors, write
from tools.outline import HL2, SKINNED

PLAYERS = ([f"models/humans/group03/male_0{i}" for i in range(1, 10)] + [f"models/humans/group03/female_0{i}" for i in (1, 2, 3, 4, 6, 7)]
           + ["models/combine_soldier", "models/combine_soldier_prisonguard", "models/combine_super_soldier", "models/police"])
# Citizens wear the same clothes, so they share everything below the neck.
SHARED = {"male_": "male_07", "female_": "female_02"}
BODY_LOD, PIECE_LOD = 3, 3
# The pack's own player models have more to lose.
SKINNED_LOD = 2
FADE = 10

# The limp skeleton hangs from the chest. Each bone takes over the stock bones that start with one of these names.
ORDER = ["Chest", "Hips", "Head", "L_Arm", "L_Fore", "R_Arm", "R_Fore", "L_Thigh", "L_Shin", "R_Thigh", "R_Shin"]
TAKES = {"Head1": "Head", "Neck": "Head", "L_UpperArm": "L_Arm", "L_Forearm": "L_Fore", "R_UpperArm": "R_Arm", "R_Forearm": "R_Fore",
         "L_Thigh": "L_Thigh", "L_Calf": "L_Shin", "R_Thigh": "R_Thigh", "R_Calf": "R_Shin", "Spine2": "Chest", "Spine4": "Chest",
         "Spine1": "Chest", "Spine": "Hips", "Pelvis": "Hips"}
# (parent, joint, stock bone or point it reaches to, stiffness, damping, bend)
JOINTS = {
    "Hips": ("Chest", "Spine1", "Pelvis", 90.0, 5.0, 0.6),
    "Head": ("Chest", "Neck1", (0, 0, 14), 6.0, 3.0, 1.0),
    "L_Arm": ("Chest", "L_UpperArm", "L_Forearm", 0.0, 2.0, 1.9),
    "L_Fore": ("L_Arm", "L_Forearm", "L_Hand", 4.0, 2.0, 1.4),
    "R_Arm": ("Chest", "R_UpperArm", "R_Forearm", 0.0, 2.0, 1.9),
    "R_Fore": ("R_Arm", "R_Forearm", "R_Hand", 4.0, 2.0, 1.4),
    "L_Thigh": ("Hips", "L_Thigh", "L_Calf", 0.0, 2.0, 1.5),
    "L_Shin": ("L_Thigh", "L_Calf", "L_Foot", 4.0, 2.0, 1.3),
    "R_Thigh": ("Hips", "R_Thigh", "R_Calf", 0.0, 2.0, 1.5),
    "R_Shin": ("R_Thigh", "R_Calf", "R_Foot", 4.0, 2.0, 1.3),
}
PULL = 700.0
PIECES = {"head": ["Head"], "torso": ["Chest", "Hips"], "larm": ["L_Arm", "L_Fore"], "rarm": ["R_Arm", "R_Fore"],
          "lleg": ["L_Thigh", "L_Shin"], "rleg": ["R_Thigh", "R_Shin"]}
MASS = {"head": 5.0, "torso": 30.0, "larm": 4.0, "rarm": 4.0, "lleg": 10.0, "rleg": 10.0}
# A body on its back: half its thickness, width and length, and how far below the chest its middle is.
# The gravity gun refuses anything made of plain flesh.
BODY = Box(np.array([6.0, 13.0, 20.0]), np.array([0.0, 0.0, -8.0]), mass=60.0, surface="armorflesh")
# The hands hold the body upright, facing the player.
CARRY = '"physgun_interactions"\n{\n"preferred_carryangles" "0 180 0"\n}\n'

FLESH = '''"VertexLitGeneric"
{
	"$basetexture" "models/gibsplat2/gibs/heart"
	"$bumpmap" "models/gibsplat2/gibs/heart_normal"
	"$phong" "1"
	"$phongexponent" "20"
	"$phongboost" "2"
	"$phongfresnelranges" "[0.4 0.8 1]"
	"$surfaceprop" "flesh"
	"$nocull" "1"
}
'''
EYE = '''"VertexLitGeneric"
{
	"$basetexture" "vgui/white"
	"$color2" "[0.55 0.53 0.5]"
	"$surfaceprop" "flesh"
}
'''
# Stock models face along -y, ours along x.
FACE = np.array([[0, -1, 0], [1, 0, 0], [0, 0, 1]], float)


def short(path):
    return PurePosixPath(path).name


def along(way):
    """Axes with z pointing along way."""
    z = way / np.linalg.norm(way)
    x = np.cross((0, 1, 0) if abs(z[1]) < 0.9 else (1, 0, 0), z)
    x /= np.linalg.norm(x)
    return np.stack([x, np.cross(z, x), z], 1)


class Body:
    """A stock player model, turned to face x, with its chest at the origin and its bones traded for the limp ones."""

    def __init__(self, mdl, vvd, vtx):
        self.files = vvd, vtx
        self.mdl = mdl
        self.folders = [*read_folders(mdl), "hyperdm/"]
        stock = read_bones(mdl)
        self.places = {name.removeprefix("ValveBiped.Bip01_"): place for name, _, place, _ in stock}
        self.chest = self.places["Spine2"]
        self.owner = []
        for name, parent, _, _ in stock:
            key = name.removeprefix("ValveBiped.Bip01_")
            found = next((ORDER.index(TAKES[start]) for start in sorted(TAKES, key=len, reverse=True) if key.startswith(start)), None)
            self.owner.append(found if found is not None else self.owner[parent] if parent >= 0 else 0)
        self.bones = [Bone("Chest", -1, np.zeros(3))]
        for name in ORDER[1:]:
            parent, joint, tip, stiff, damping, bend = JOINTS[name]
            spot = self.place(joint)
            way = (np.array(tip, float) if isinstance(tip, tuple) else self.place(tip) - spot)
            self.bones.append(Bone(name, ORDER.index(parent), spot, along(way), (float(np.linalg.norm(way)), PULL, stiff, damping, bend)))

    def place(self, name):
        return FACE @ (self.places[name] - self.chest)

    def meshes(self, lod):
        out = []
        for mesh in read_meshes(self.mdl, *self.files, lod):
            name = mesh.material.lower()
            if name.endswith("mouth") or "pupil" in name or "glint" in name:
                continue
            weights = []
            for weight in mesh.weights:
                shares = defaultdict(float)
                for bone, share in weight:
                    shares[self.owner[bone]] += share
                top = sorted(shares.items(), key=lambda w: -w[1])[:3]
                total = sum(share for _, share in top)
                weights.append([(bone, share / total) for bone, share in top])
            tangents = np.concatenate([mesh.tangents[:, :3] @ FACE.T, mesh.tangents[:, 3:]], 1)
            # The eye shader needs more than a copied mesh can give it.
            out.append(Mesh("corpse_eye" if "eyeball" in name else mesh.material, (mesh.spots - self.chest) @ FACE.T, mesh.normals @ FACE.T,
                            mesh.marks, mesh.faces, weights, tangents))
        return out


def merge(meshes):
    """One mesh for each material."""
    groups = defaultdict(list)
    for mesh in meshes:
        groups[mesh.material].append(mesh)
    out = []
    for material, parts in groups.items():
        starts = np.cumsum([0, *(len(part.spots) for part in parts)])
        join = lambda key: np.concatenate([getattr(part, key) for part in parts])
        out.append(Mesh(material, join("spots"), join("normals"), join("marks"),
                        np.concatenate([part.faces + start for part, start in zip(parts, starts)]),
                        sum((part.weights for part in parts), []) if parts[0].weights else None, join("tangents")))
    return out


def clip(mesh, inside):
    """The part of a mesh where inside is above a half, cut straight through its triangles. Returns (mesh, edges of the cut)."""
    rows = np.concatenate([mesh.spots, mesh.normals, mesh.marks, mesh.tangents], 1)
    points, ids, faces, seam = [], {}, [], []

    def corner(a, b=None):
        key = (a, a) if b is None else (min(a, b), max(a, b))
        if key not in ids:
            t = 0.0 if b is None else (0.5 - inside[key[0]]) / (inside[key[1]] - inside[key[0]])
            ids[key] = len(points)
            points.append(rows[key[0]] * (1 - t) + rows[key[1]] * t)
        return ids[key]

    for face in mesh.faces:
        ring, crossed = [], []
        for a, b in zip(face, np.roll(face, -1)):
            if inside[a] > 0.5:
                ring.append(corner(a))
            if (inside[a] > 0.5) != (inside[b] > 0.5):
                ring.append(corner(a, b))
                crossed.append(ring[-1])
        faces += [(ring[0], ring[i], ring[i + 1]) for i in range(1, len(ring) - 1)]
        if crossed:
            seam.append(crossed)
    if not faces:
        return None, []
    points = np.array(points)
    spots, normals, marks, tangents = np.split(points, [3, 6, 8], 1)
    normals = normals / np.maximum(np.linalg.norm(normals, axis=1, keepdims=True), 1e-6)
    return (Mesh(mesh.material, spots, normals, marks, np.array(faces), None, np.concatenate([tangents[:, :3], np.sign(tangents[:, 3:])], 1)),
            [(tuple(np.round(spots[a], 1)), tuple(np.round(spots[b], 1))) for a, b in seam])


def largest(meshes):
    """Drops the scraps of coat and belt that a cut leaves hanging near a limb."""
    group = {}

    def find(key):
        while group.setdefault(key, key) != key:
            key = group[key]
        return key

    corners = [[tuple(k) for k in np.round(mesh.spots, 1)] for mesh in meshes]
    for keys, mesh in zip(corners, meshes):
        for a, b, c in mesh.faces:
            group[find(keys[a])] = group[find(keys[b])] = find(keys[c])
    size = defaultdict(int)
    for keys, mesh in zip(corners, meshes):
        for face in mesh.faces:
            size[find(keys[face[0]])] += 1
    most = max(size.values())
    for keys, mesh in zip(corners, meshes):
        mesh.faces = mesh.faces[[size[find(keys[face[0]])] * 8 > most for face in mesh.faces]]
    kept = {key for keys, mesh in zip(corners, meshes) for key in (keys[i] for i in np.unique(mesh.faces))}
    return [mesh for mesh in meshes if len(mesh.faces)], kept


def cap(seams, centre):
    """Raw flesh over the holes a cut leaves."""
    links = defaultdict(set)
    for a, b in seams:
        if a != b:
            links[a].add(b)
            links[b].add(a)
    spots, normals, marks, faces = [], [], [], []
    while links:
        loop = [next(iter(links))]
        while links.get(loop[-1]):
            on = links[loop[-1]].pop()
            links[on].discard(loop[-1])
            if on == loop[0]:
                break
            loop.append(on)
        for spot in loop:
            if not links.get(spot):
                links.pop(spot, None)
        if len(loop) < 4:
            continue
        ring = np.array(loop)
        middle = ring.mean(0)
        out = np.linalg.svd(ring - middle)[2][2]
        out = out if out @ (middle - centre) > 0 else -out
        flat = along(out)
        first = len(spots)
        spots += [middle + out * 1.5, *ring]
        normals += [out, *(out + 0.5 * (ring - middle) / np.maximum(np.linalg.norm(ring - middle, axis=1, keepdims=True), 1e-3))]
        marks += [((spot - middle) @ flat)[:2] / 9 + 0.5 for spot in spots[first:]]
        faces += [(first, first + 1 + i, first + 1 + (i + 1) % len(ring)) for i in range(len(ring))]
    if not faces:
        return []
    normals = np.array(normals)
    normals /= np.linalg.norm(normals, axis=1, keepdims=True)
    return [Mesh("corpse_flesh", np.array(spots), normals, np.array(marks), np.array(faces), None, side_vectors(normals))]


def cut(meshes, part):
    """One piece, closed with flesh, around its own middle. Returns (meshes, middle)."""
    mine = {ORDER.index(name) for name in PIECES[part]}
    out, seams = [], []
    for mesh in meshes:
        inside = np.array([sum(share for bone, share in weight if bone in mine) for weight in mesh.weights])
        kept, seam = clip(mesh, np.where(abs(inside - 0.5) < 0.02, 0.52, inside))
        seams += seam
        if kept:
            out.append(kept)
    if part not in ("head", "torso"):
        out, kept = largest(out)
        seams = [(a, b) for a, b in seams if a in kept and b in kept]
    spots = np.concatenate([mesh.spots[np.unique(mesh.faces)] for mesh in out])
    centre = (spots.min(0) + spots.max(0)) / 2
    out += cap(seams, centre)
    for mesh in out:
        mesh.spots = mesh.spots - centre
    return out, centre


def hull(meshes, body, part):
    """A box along the limb, a little inside its skin so it lies flat on the floor."""
    spots = np.concatenate([mesh.spots for mesh in meshes])
    turn = np.eye(3)
    if part not in ("head", "torso"):
        first = body.bones[ORDER.index(PIECES[part][0])]
        last = body.bones[ORDER.index(PIECES[part][1])]
        turn = along(last.spot + last.turn[:, 2] * last.limp[0] - first.spot)
    local = spots @ turn
    low, high = np.percentile(local, 4, axis=0), np.percentile(local, 96, axis=0)
    return Box((high - low) / 2, turn @ ((low + high) / 2), turn, MASS[part])


def build(pack):
    wanted = {f"{path}{ext}": (short(path), ext) for path in PLAYERS for ext in (".mdl", ".vvd", ".dx90.vtx")}
    files = {wanted[path]: body for path, body in vpk.read(HL2 / "hl2_misc_dir.vpk", wanted.__contains__)}
    files |= {(name, ext): (pack / f"models/{name}{ext}").read_bytes() for name in SKINNED for ext in (".mdl", ".vvd", ".dx90.vtx")}
    models, materials = pack / "models/hyperdm", pack / "materials/hyperdm"
    for old in [*models.glob("corpse_*"), *models.glob("piece_*"), *materials.glob("corpse_*")]:
        old.unlink()
    (materials / "corpse_flesh.vmt").write_text(FLESH)
    (materials / "corpse_eye.vmt").write_text(EYE)
    places = {}
    names = [*map(short, PLAYERS), *SKINNED]
    for name in names:
        body = Body(*(files[name, ext] for ext in (".mdl", ".vvd", ".dx90.vtx")))
        shared = next((SHARED[start] for start in SHARED if name.startswith(start)), name)
        meshes = merge(body.meshes(PIECE_LOD))
        pieces = []
        for part in PIECES:
            owner = name if part == "head" else shared
            piece, centre = cut(meshes, part)
            pieces.append((f"piece_{owner}_{part}", centre, FADE))
            if owner == name:
                write(models, f"piece_{owner}_{part}", piece, hull(piece, body, part), folders=body.folders)
        box = Box(BODY.half, BODY.centre, mass=BODY.mass, surface=BODY.surface, pieces=pieces, burst=160)
        write(models, f"corpse_{name}", merge(body.meshes(SKINNED_LOD if name in SKINNED else BODY_LOD)), box, body.bones, body.folders, values=CARRY)
    return len(names)
