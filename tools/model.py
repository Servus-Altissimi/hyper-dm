"""Writes whole Source models: any number of bones and materials, limp bones, and one box to collide with."""

import struct
from dataclasses import dataclass, field
from functools import cache

import numpy as np

from tools import vpk
from tools.outline import (BODY_PART, BONE, HL2, MESH, MODEL, STATIC, TANGENT, TEXTURE, VERTEX, VTX_BONE, VTX_GROUP, VTX_LOD, VTX_MESH,
                           VTX_STRIP, VTX_VERTEX, lod_vertices)

# Stock files that lend their headers, and a box for the collision.
ROUND = "models/props_junk/watermelon01"
BOX = "models/props_vents/vent_small_straight002"
INCH = 0.0254
SEQUENCE = 212
HITBOX_BONE, VERTEX_BONE, PROCEDURAL, JIGGLE = 0x100, 0x400, 0x4, 5
FLEXIBLE, ANGLE_LIMIT, LENGTH_LIMIT = 0x01, 0x10, 0x20
# The physics engine has y pointing down and z along our y.
TO_IVP = np.array([[1, 0, 0], [0, 0, -1], [0, 1, 0]], float)


@dataclass
class Bone:
    name: str
    parent: int
    spot: np.ndarray
    turn: np.ndarray = field(default_factory=lambda: np.eye(3))
    # (length, pull of gravity, stiffness, damping, how far it bends in radians); its z axis points along it.
    limp: tuple = None


@dataclass
class Mesh:
    """Triangles are lists of three vertex numbers, clockwise from outside. weights holds up to three (bone, share) for each vertex."""
    material: str
    spots: np.ndarray
    normals: np.ndarray
    marks: np.ndarray
    faces: np.ndarray
    weights: list = None
    tangents: np.ndarray = None


@dataclass
class Box:
    half: np.ndarray
    centre: np.ndarray = field(default_factory=lambda: np.zeros(3))
    turn: np.ndarray = field(default_factory=lambda: np.eye(3))
    mass: float = 20.0
    surface: str = "flesh"
    # (model, offset, seconds until it fades) of what it breaks into.
    pieces: list = field(default_factory=list)
    # How hard it throws them outward.
    burst: int = 0
    # Bullets go by a box of their own, which stays the borrowed one unless this is set.
    shot: bool = False


@cache
def stock():
    wanted = [ROUND + ext for ext in (".mdl", ".vvd", ".dx90.vtx")] + [BOX + ".phy"]
    files = dict(vpk.read(HL2 / "hl2_misc_dir.vpk", wanted.__contains__))
    return [files[path] for path in wanted]


def side_vectors(normals):
    sides = np.stack([-normals[:, 1], normals[:, 0], np.zeros(len(normals))], 1)
    sides[np.linalg.norm(sides, axis=1) < 1e-3] = (0, 1, 0)
    sides /= np.linalg.norm(sides, axis=1, keepdims=True)
    return np.concatenate([sides, np.ones((len(normals), 1))], 1)


def write_vvd(meshes):
    points, tangents = [], []
    for mesh in meshes:
        n = len(mesh.spots)
        for spot, normal, mark, weight in zip(mesh.spots, mesh.normals, mesh.marks, mesh.weights or [[(0, 1.0)]] * n):
            bones, shares = zip(*(*weight, *[(0, 0.0)] * (3 - len(weight))))
            points.append(struct.pack("<3f4B8f", *shares, *bones, len(weight), *spot, *normal, *mark))
        tangents.append((side_vectors(mesh.normals) if mesh.tangents is None else mesh.tangents).astype("<f4").tobytes())
    count = len(points)
    head = bytearray(stock()[1][:64])
    struct.pack_into("<i8i4i", head, 12, 1, *[count] * 8, 0, 64, 64, 64 + count * VERTEX)
    return bytes(head) + b"".join(points) + b"".join(tangents)


def write_vtx(meshes, bones):
    out = bytearray(stock()[2][:36])

    def add(data):
        at = len(out)
        out.extend(data)
        return at

    materials = add(bytes(8))
    part, model, lod = add(bytes(8)), add(bytes(8)), add(bytes(VTX_LOD))
    table = add(bytes(VTX_MESH * len(meshes)))
    struct.pack_into("<4i", out, 20, 1, materials, 1, part)
    struct.pack_into("<2i", out, part, 1, model - part)
    struct.pack_into("<2i", out, model, 1, lod - model)
    struct.pack_into("<2if", out, lod, len(meshes), table - lod, 0.0)
    for k, mesh in enumerate(meshes):
        count, indices = len(mesh.spots), np.asarray(mesh.faces, "<u2").tobytes()
        group, strip = add(bytes(VTX_GROUP)), add(bytes(VTX_STRIP))
        weights = mesh.weights or [[(0, 1.0)]] * count
        points = add(b"".join(struct.pack("<4BH3B", 0, 1, 2, len(w), i, *(b for b, _ in w), *[0] * (3 - len(w))) for i, w in enumerate(weights)))
        faces = add(indices)
        states = add(b"".join(struct.pack("<2i", b, b) for b in range(bones)))
        struct.pack_into("<2iB", out, table + k * VTX_MESH, 1, group - table - k * VTX_MESH, 0)
        struct.pack_into("<6iB", out, group, count, points - group, len(indices) // 2, faces - group, 1, strip - group, 2)
        struct.pack_into("<4ihB2i", out, strip, len(indices) // 2, 0, count, 0, max(map(len, weights)), 1, bones, states - strip)
    return bytes(out)


def quaternion(m):
    w = np.sqrt(max(0.0, 1 + m[0, 0] + m[1, 1] + m[2, 2])) / 2
    x, y, z = (np.sqrt(max(0.0, 1 + 2 * m[i, i] - np.trace(m))) / 2 for i in range(3))
    return (np.copysign(x, m[2, 1] - m[1, 2]), np.copysign(y, m[0, 2] - m[2, 0]), np.copysign(z, m[1, 0] - m[0, 1]), w)


def euler(m):
    flat = np.hypot(m[0, 0], m[1, 0])
    return np.arctan2(m[2, 1], m[2, 2]), np.arctan2(-m[2, 0], flat), np.arctan2(m[1, 0], m[0, 0])


def write_mdl(name, meshes, bones, folders, skins, values, solid):
    data = bytearray(stock()[0])
    data[12:76] = f"hyperdm/{name}.mdl".encode().ljust(64, b"\0")

    def reserve(size):
        data.extend(b"\0" * (-len(data) % 4))
        at = len(data)
        data.extend(b"\0" * size)
        return at

    def text(value):
        data.extend(value.encode() + b"\0")
        return len(data) - len(value.encode()) - 1

    spots = np.concatenate([mesh.spots for mesh in meshes])
    # Limp bones reach past the pose they are drawn in.
    slack = 24.0 if any(bone.limp for bone in bones) else 1.0
    bounds = (*(spots.min(0) - slack), *(spots.max(0) + slack))
    # The server goes by the solid box, the client's culling by everything drawn.
    reach = np.abs(solid.turn) @ solid.half
    struct.pack_into("<6f", data, 104, *(solid.centre - reach), *(solid.centre + reach))
    struct.pack_into("<6f", data, 128, *bounds)
    first = struct.unpack_from("<i", data, 192)[0]
    struct.pack_into("<6f", data, first + 32, *bounds)
    weights = reserve(4 * len(bones))
    struct.pack_into(f"<{len(bones)}f", data, weights, *[1.0] * len(bones))
    struct.pack_into("<i", data, first + 156, weights - first)

    old = struct.unpack_from("<i", data, 160)[0]
    table = reserve(BONE * len(bones))
    for i, bone in enumerate(bones):
        at = table + i * BONE
        data[at:at + BONE] = data[old:old + BONE]
        up = bones[bone.parent] if bone.parent >= 0 else Bone("", -1, np.zeros(3))
        spot, turn = up.turn.T @ (bone.spot - up.spot), up.turn.T @ bone.turn
        pose = np.concatenate([bone.turn.T, (-bone.turn.T @ bone.spot)[:, None]], 1)
        struct.pack_into("<2i", data, at, text(bone.name) - at, bone.parent)
        struct.pack_into("<3f4f3f", data, at + 32, *spot, *quaternion(turn), *euler(turn))
        struct.pack_into("<12f4f", data, at + 96, *pose.ravel(), 0, 0, 0, 1)
        struct.pack_into("<4i", data, at + 160, HITBOX_BONE | VERTEX_BONE, 0, 0, 0)
        struct.pack_into("<i", data, at + 176, text(solid.surface) - at)
        if bone.limp:
            length, pull, stiff, damping, bend = bone.limp
            rule = reserve(140)
            struct.pack_into("<i9f", data, rule, FLEXIBLE | ANGLE_LIMIT | LENGTH_LIMIT, length, pull, stiff, damping, stiff, damping, 0, 0, bend)
            struct.pack_into("<3i", data, at + 160, HITBOX_BONE | VERTEX_BONE | PROCEDURAL, JIGGLE, rule - at)
    struct.pack_into("<2i", data, 156, len(bones), table)
    order = reserve(len(bones))
    data[order:order + len(bones)] = bytes(sorted(range(len(bones)), key=lambda i: bones[i].name.lower()))
    struct.pack_into("<i", data, 364, order)

    part = struct.unpack_from("<i", data, 236)[0]
    old_model = part + struct.unpack_from("<i", data, part + 12)[0]
    old_mesh = old_model + struct.unpack_from("<i", data, old_model + 76)[0]
    names = sorted({name for row in skins for name in row} | {mesh.material for mesh in meshes})
    model = reserve(MODEL)
    data[model:model + MODEL] = data[old_model:old_model + MODEL]
    struct.pack_into("<i", data, part + 12, model - part)
    mesh_table = reserve(MESH * len(meshes))
    start = 0
    for k, mesh in enumerate(meshes):
        at, count = mesh_table + k * MESH, len(mesh.spots)
        data[at:at + MESH] = data[old_mesh:old_mesh + MESH]
        struct.pack_into("<9i", data, at, k, model - at, count, start, 0, 0, 0, 0, k)
        struct.pack_into("<8i", data, at + 52, *[count] * 8)
        start += count
    struct.pack_into("<9i", data, model + 72, len(meshes), mesh_table - model, start, 0, 0, 0, 0, 0, 0)

    textures = reserve(TEXTURE * len(names))
    for i, material in enumerate(names):
        struct.pack_into("<i", data, textures + i * TEXTURE, text(material) - textures - i * TEXTURE)
    paths = [text(folder) for folder in folders]
    table = reserve(4 * len(paths))
    struct.pack_into(f"<{len(paths)}i", data, table, *paths)
    rows = skins or [[mesh.material for mesh in meshes]]
    families = reserve(2 * len(rows) * len(meshes))
    struct.pack_into(f"<{len(rows) * len(meshes)}h", data, families, *(names.index(name) for row in rows for name in row))
    struct.pack_into("<7i", data, 204, len(names), textures, len(paths), table, len(meshes), len(rows), families)

    # The melon's own settings would make it break like one.
    kept = text(values)
    struct.pack_into("<3i", data, 308, text(solid.surface), kept if values else 0, len(values) + 1 if values else 0)
    struct.pack_into("<f", data, 328, solid.mass)
    if solid.shot:
        root = bones[0]
        middle, reach = root.turn.T @ (solid.centre - root.spot), np.abs(root.turn.T @ solid.turn) @ solid.half
        boxes = struct.unpack_from("<i", data, 176)[0]
        box = boxes + struct.unpack_from("<i", data, boxes + 8)[0]
        struct.pack_into("<6f", data, box + 8, *(middle - reach), *(middle + reach))
    flags = struct.unpack_from("<I", data, 152)[0]
    if len(bones) > 1:
        struct.pack_into("<I", data, 152, flags & ~STATIC)
    data += b"\0" * (-len(data) % 4)
    struct.pack_into("<i", data, 76, len(data))
    return bytes(data)


def write_phy(solid):
    data = bytearray(stock()[3])
    size = struct.unpack_from("<i", data, 16)[0]
    struct.pack_into("<i", data, 12, struct.unpack_from("<i", stock()[0], 8)[0])
    turn = TO_IVP @ solid.turn @ TO_IVP.T
    half = np.abs(TO_IVP @ solid.half) * INCH
    centre = TO_IVP @ solid.centre * INCH
    wide = np.abs(turn) @ half
    reach = float(np.linalg.norm(half))
    surface = 20 + 28
    inertia = [(wide[1] ** 2 + wide[2] ** 2) / 3, (wide[0] ** 2 + wide[2] ** 2) / 3, (wide[0] ** 2 + wide[1] ** 2) / 3]
    struct.pack_into("<7f", data, surface, *centre, *inertia, reach)
    node = surface + struct.unpack_from("<i", data, surface + 32)[0]
    ledge = node + struct.unpack_from("<i", data, node + 4)[0]
    struct.pack_into("<4f3B", data, node + 8, *centre, reach, *(min(255, int(np.ceil(h / reach * 250)) + 1) for h in wide))
    points = ledge + struct.unpack_from("<i", data, ledge)[0]
    for at in range(points, points + 8 * 16, 16):
        corner = np.copysign(half, struct.unpack_from("<3f", data, at))
        struct.pack_into("<3f", data, at, *(turn @ corner + centre))
    volume = 8 * float(np.prod(solid.half))
    pieces = "".join(f'break {{ "model" "hyperdm/{model}" "offset" "{x:.2f} {y:.2f} {z:.2f}" "health" "0" "fadetime" "{fade}" "burst" "{solid.burst}" }}\n'
                     for model, (x, y, z), fade in solid.pieces)
    keys = f'''solid {{
"index" "0"
"name" "box"
"mass" "{solid.mass:.6f}"
"surfaceprop" "{solid.surface}"
"damping" "0.050000"
"rotdamping" "0.500000"
"inertia" "1.000000"
"volume" "{volume:.6f}"
}}
editparams {{
"rootname" ""
"totalmass" "{solid.mass:.6f}"
}}
{pieces}'''
    return bytes(data[:20 + size]) + keys.encode() + b"\0"


def write(folder, name, meshes, solid, bones=None, folders=("hyperdm/",), skins=(), values=""):
    """Writes the four files of a model. skins lists the material of every mesh for each look; empty means the meshes' own."""
    meshes = [mesh for mesh in meshes if len(mesh.faces)]
    bones = bones or [Bone("root", -1, np.zeros(3))]
    (folder / f"{name}.mdl").write_bytes(write_mdl(name, meshes, bones, folders, skins, values, solid))
    (folder / f"{name}.vvd").write_bytes(write_vvd(meshes))
    (folder / f"{name}.dx90.vtx").write_bytes(write_vtx(meshes, len(bones)))
    (folder / f"{name}.phy").write_bytes(write_phy(solid))


def text_at(data, at):
    return data[at:data.index(b"\0", at)].decode("latin1")


def read_bones(mdl):
    """(name, parent, position, axes) of every bone, in the pose the model was built in."""
    count, at = struct.unpack_from("<2i", mdl, 156)
    out = []
    for b in range(at, at + count * BONE, BONE):
        name, parent = struct.unpack_from("<2i", mdl, b)
        pose = np.array(struct.unpack_from("<12f", mdl, b + 96)).reshape(3, 4)
        out.append((text_at(mdl, b + name), parent, -pose[:, :3].T @ pose[:, 3], pose[:, :3].T))
    return out


def read_folders(mdl):
    count, at = struct.unpack_from("<2i", mdl, 212)
    return [text_at(mdl, struct.unpack_from("<i", mdl, at + 4 * i)[0]) for i in range(count)]


def read_meshes(mdl, vvd, vtx, lod):
    """The meshes of every body part's first model, at one level of detail."""
    textures, texture_at = struct.unpack_from("<2i", mdl, 204)
    names = [text_at(mdl, texture_at + i * TEXTURE + struct.unpack_from("<i", mdl, texture_at + i * TEXTURE)[0]) for i in range(textures)]
    points, tangents = lod_vertices(vvd, lod)
    parts, part_at = struct.unpack_from("<2i", mdl, 232)
    vtx_part = struct.unpack_from("<i", vtx, 32)[0]
    first, out = 0, []
    # Version 49 adds two numbers about smooth surfaces to each strip and group of strips.
    topology = 8 if struct.unpack_from("<i", mdl, 4)[0] == 49 else 0
    for p in range(parts):
        part, strips = part_at + p * BODY_PART, vtx_part + p * 8
        models, model_at = struct.unpack_from("<i4xi", mdl, part + 4)
        strips_at = struct.unpack_from("<i", vtx, strips + 4)[0]
        for m in range(models):
            model, group_model = part + model_at + m * MODEL, strips + strips_at + m * 8
            count, mesh_at = struct.unpack_from("<2i", mdl, model + 72)
            detail = group_model + struct.unpack_from("<i", vtx, group_model + 4)[0] + lod * VTX_LOD
            table = detail + struct.unpack_from("<i", vtx, detail + 4)[0]
            for k in range(count):
                mesh = model + mesh_at + k * MESH
                size = struct.unpack_from("<8i", mdl, mesh + 52)[lod]
                if m == 0 and size:
                    raw = points[first:first + size]
                    floats = np.array([struct.unpack_from("<8f", v, 16) for v in raw])
                    weights = [[(v[12 + i], struct.unpack_from("<f", v, 4 * i)[0]) for i in range(v[15])] for v in raw]
                    out.append(Mesh(names[struct.unpack_from("<i", mdl, mesh)[0]], floats[:, :3], floats[:, 3:6], floats[:, 6:],
                                    read_faces(vtx, table + k * VTX_MESH, topology), weights,
                                    np.array([struct.unpack("<4f", t) for t in tangents[first:first + size]])))
                first += size
    return out


def read_faces(vtx, mesh, topology=0):
    groups, at = struct.unpack_from("<2i", vtx, mesh)
    faces = []
    group, strip = VTX_GROUP + topology, VTX_STRIP + topology
    for g in range(mesh + at, mesh + at + groups * group, group):
        _, verts, indices, index_at, strips, strip_at = struct.unpack_from("<6i", vtx, g)
        ids = np.frombuffer(vtx, "<u2", indices, g + index_at).astype(int)
        for s in range(g + strip_at, g + strip_at + strips * strip, strip):
            length, start = struct.unpack_from("<2i", vtx, s)
            assert vtx[s + 18] & 1, "only triangle lists"
            faces += [struct.unpack_from("<H", vtx, g + verts + i * VTX_VERTEX + 4)[0] for i in ids[start:start + length]]
    return np.array(faces, int).reshape(-1, 3)
