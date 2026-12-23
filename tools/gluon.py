"""The gluon gun: MMod Classic's view model, and a world model with the pack on the back and the gun in the hand."""
import shutil
import struct
from pathlib import Path

import numpy as np

from tools import vpk
from tools.outline import BONE, HL2, VERTEX

ROOT = Path(__file__).resolve().parent.parent
GLUON = ROOT / "run/gluon/mmod/MMod_Usable_Gluon_Annabelle_Alyxgun/3 - Gluon Gun Only"
TAU = ROOT / "run/tau/models/w_gauss_suit.mdl"
SKINS = ("v_egon/v_egon_reference", "v_egon/v_egon_reference_normal", "w_egon/w_egon_reference")
FOLDERS = ("materials/models/weapons/v_egon", "materials/models/weapons/w_egon")
SCALE = 0.7
# Its skin is far darker than those of the other guns.
LIGHT = 8.0
# Where the header points at the bones in order of their names, and at a second copy of all bones.
NAMES, LINEAR = 364, 408 + 16
HAND, BACK = "ValveBiped.Bip01_R_Hand", "ValveBiped.Bip01_Spine2"
# From the model's own space to that of the tau cannon, whose hand bone holds it, and to that of a player.
TO_HAND = np.array([[0, -1, 0, -17], [1, 0, 0, 5], [0, 0, 1, -3]], float)
TO_BACK = np.array([[1, 0, 0, 0], [0, 1, 0, 11], [0, 0, 1, 36]], float)


def square(m):
    return np.vstack([m, [0, 0, 0, 1]])


def bone(mdl, wanted):
    """The matrix that takes a vertex into a bone's space."""
    count, at = struct.unpack_from("<2i", mdl, 156)
    for start in range(at, at + count * BONE, BONE):
        name = start + struct.unpack_from("<i", mdl, start)[0]
        if mdl[name:mdl.index(b"\0", name)].decode() == wanted:
            return square(np.array(struct.unpack_from("<12f", mdl, start + 96)).reshape(3, 4))
    raise KeyError(wanted)


def quaternion(m):
    w = np.sqrt(max(0, 1 + m[0, 0] + m[1, 1] + m[2, 2])) / 2
    if w > 0.01:
        return ((m[2, 1] - m[1, 2]) / (4 * w), (m[0, 2] - m[2, 0]) / (4 * w), (m[1, 0] - m[0, 1]) / (4 * w), w)
    values, vectors = np.linalg.eigh(m[:3, :3] + m[:3, :3].T)
    return (*vectors[:, np.argmax(values)], 0.0)


def angles(m):
    return np.arctan2(m[2, 1], m[2, 2]), -np.arcsin(np.clip(m[2, 0], -1, 1)), np.arctan2(m[1, 0], m[0, 0])


def pieces(spots, faces):
    """The piece each vertex belongs to, where vertices on the same spot belong together."""
    ids = {}
    home = [ids.setdefault(tuple(np.round(p, 3)), len(ids)) for p in spots]
    root = list(range(len(ids)))

    def find(i):
        while root[i] != i:
            i = root[i]
        return i

    for a, b, c in faces:
        root[find(home[a])] = root[find(home[b])] = find(home[c])
    return np.array([find(h) for h in home])


def triangles(vtx):
    faces = []
    at = 0
    for step in (28, 0, 0):
        at += struct.unpack_from("<i", vtx, at + step + 4)[0] if step else struct.unpack_from("<i", vtx, at + 4)[0]
    count, meshes = struct.unpack_from("<2i", vtx, at)
    assert count == 1
    mesh = at + meshes
    groups, groups_at = struct.unpack_from("<2i", vtx, mesh)
    for group in range(mesh + groups_at, mesh + groups_at + groups * 25, 25):
        verts, verts_at, indices, indices_at = struct.unpack_from("<4i", vtx, group)
        ids = [struct.unpack_from("<H", vtx, group + verts_at + v * 9 + 4)[0] for v in range(verts)]
        order = struct.unpack_from(f"<{indices}H", vtx, group + indices_at)
        faces += [[ids[i] for i in order[k:k + 3]] for k in range(0, indices, 3)]
    return faces


def on_the_back(spots, vtx):
    """How much of each vertex follows the back: all of the pack, none of the gun, and the hose from one to the other."""
    piece = pieces(spots, triangles(vtx))
    share = np.zeros(len(spots))
    for p in set(piece):
        own = piece == p
        middle = spots[own].mean(0)
        if spots[own][:, 0].min() < -20:
            along = np.clip((spots[own][:, 1] + 26) / 26, 0, 1)
            share[own] = along * along * (3 - 2 * along)
        elif middle[1] > -14:
            share[own] = 1
    return share


def write_vertices(vvd, spots, share):
    data = bytearray(vvd)
    start = struct.unpack_from("<i", vvd, 56)[0]
    for i, (spot, back) in enumerate(zip(spots, share)):
        at = start + i * VERTEX
        weights = [(0, 1 - back), (1, back)] if 0 < back < 1 else [(int(back), 1.0)]
        weights += [(0, 0.0)] * (3 - len(weights))
        struct.pack_into("<3f4B3f", data, at, *(w for _, w in weights), *(b for b, _ in weights), 2 if 0 < back < 1 else 1, *spot * SCALE)
    return bytes(data)


def write_strips(vtx, share):
    data = bytearray(vtx)
    at = 0
    for first in (28, 0, 0):
        at += struct.unpack_from("<i", vtx, at + (first or 0) + 4)[0]
    mesh = at + struct.unpack_from("<i", vtx, at + 4)[0]
    groups, groups_at = struct.unpack_from("<2i", vtx, mesh)
    for group in range(mesh + groups_at, mesh + groups_at + groups * 25, 25):
        verts, verts_at, _, _, strips, strips_at = struct.unpack_from("<6i", vtx, group)
        for v in range(group + verts_at, group + verts_at + verts * 9, 9):
            back = share[struct.unpack_from("<H", vtx, v + 4)[0]]
            bones = (0, 1, 0) if 0 < back < 1 else (int(back), 0, 0)
            struct.pack_into("<4B", data, v, 0, 1, 2, 2 if 0 < back < 1 else 1)
            struct.pack_into("<3B", data, v + 6, *bones)
        for strip in range(group + strips_at, group + strips_at + strips * 27, 27):
            struct.pack_into("<h", data, strip + 16, 2)
            changes = len(data)
            data += struct.pack("<4i", 0, 0, 1, 1)
            struct.pack_into("<2i", data, strip + 19, 2, changes - strip)
    return bytes(data)


def write_model(mdl, name):
    data = bytearray(mdl)

    def add(body):
        data.extend(b"\0" * (-len(data) % 4))
        at = len(data)
        data.extend(body)
        return at

    player = next(body for _, body in vpk.read(HL2 / "hl2_misc_dir.vpk", lambda path: path == "models/police.mdl"))
    into = [bone(TAU.read_bytes(), HAND) @ square(TO_HAND), bone(player, BACK) @ square(TO_BACK)]
    old = struct.unpack_from("<i", mdl, 160)[0]
    bones = add(mdl[old:old + BONE] * 2)
    for i, (label, matrix) in enumerate(zip((HAND, BACK), into)):
        at, rest = bones + i * BONE, np.linalg.inv(matrix)
        struct.pack_into("<2i", data, at, add(label.encode() + b"\0") - at, -1)
        struct.pack_into("<3f4f3f", data, at + 32, *rest[:3, 3], *quaternion(rest), *angles(rest))
        struct.pack_into("<12f", data, at + 96, *matrix[:3].ravel())
        # Offsets to the surface name; the bone moved.
        surface = old + struct.unpack_from("<i", mdl, old + 176)[0]
        struct.pack_into("<i", data, at + 176, surface - at)
    struct.pack_into("<2i", data, 156, 2, bones)
    struct.pack_into("<i", data, NAMES, add(bytes((0, 1))))
    struct.pack_into("<i", data, LINEAR, 0)
    # The one sequence holds still, so its bones keep the rest pose.
    sequence = struct.unpack_from("<i", mdl, 192)[0]
    struct.pack_into("<i", data, sequence + 156, add(struct.pack("<2f", 1, 1)) - sequence)
    animation = struct.unpack_from("<i", mdl, 184)[0]
    data[animation + struct.unpack_from("<i", mdl, animation + 56)[0]] = 255
    hull = np.array(struct.unpack_from("<6f", mdl, 104)) * SCALE
    struct.pack_into("<6f", data, 104, *hull)
    data[12:76] = f"hyperdm/{name}.mdl".encode().ljust(64, b"\0")
    struct.pack_into("<i", data, 76, len(data))
    return bytes(data)


def build(pack):
    out = pack / "models/hyperdm"
    out.mkdir(parents=True, exist_ok=True)
    models = GLUON / "models/weapons"
    mdl, vvd, vtx = ((models / f"w_egon{ext}").read_bytes() for ext in (".mdl", ".vvd", ".dx90.vtx"))
    first, count = struct.unpack_from("<i", vvd, 56)[0], struct.unpack_from("<i", vvd, 16)[0]
    spots = np.array([struct.unpack_from("<3f", vvd, first + i * VERTEX + 16) for i in range(count)])
    share = on_the_back(spots, vtx)
    (out / "w_gluon.mdl").write_bytes(write_model(mdl, "w_gluon"))
    (out / "w_gluon.vvd").write_bytes(write_vertices(vvd, spots, share))
    (out / "w_gluon.dx90.vtx").write_bytes(write_strips(vtx, share))
    for ext in (".mdl", ".vvd", ".dx90.vtx"):
        shutil.copyfile(models / f"v_egon{ext}", out / f"v_gluon{ext}")
    skins = pack / "materials/models/weapons"
    for name in SKINS:
        (skins / name).parent.mkdir(parents=True, exist_ok=True)
        for ext in (".vtf", ".vmt"):
            path = GLUON / "materials/models/weapons" / f"{name}{ext}"
            if path.exists():
                shutil.copyfile(path, skins / f"{name}{ext}")
    worn = skins / f"{SKINS[0]}.vmt"
    mask = '\t"$normalmapalphaenvmapmask" 1\n'
    body = worn.read_text().replace("\r\n", "\n")
    # MMod sets the mask twice, and the game complains about it.
    worn.write_text(body.replace(mask, "", 1).replace("{", f'{{\n\t"$color2" "[ {LIGHT} {LIGHT} {LIGHT} ]"', 1))
