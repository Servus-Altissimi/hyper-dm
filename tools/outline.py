import struct
from collections import defaultdict
from pathlib import Path

from tools import vpk

HL2 = Path.home() / "servers/hl2dm/hl2"
SHAPES = {
    "male": "models/humans/group03/male_07",
    "female": "models/humans/group03/female_02",
    "combine_soldier": "models/combine_soldier",
    "combine_soldier_prisonguard": "models/combine_soldier_prisonguard",
    "combine_super_soldier": "models/combine_super_soldier",
    "police": "models/police",
    "canister": "models/props_combine/headcrabcannister01b",
}
# Skin order; hyperdm_clarity.nut picks a skin by this index.
# The ally line is white, and the server tints it by health.
# Violet is green by now: the models players already have go by the name.
SKINS = {"ally": (1.0, 1.0, 1.0), "gold": (1.0, 0.8, 0.0), "white": (1.0, 1.0, 1.0), "violet": (0.3, 1.0, 0.0), "teal": (0.1, 1.0, 0.7)}
# Seen by both teams, and in plain view as well.
OPEN = ("gold", "white", "violet", "teal")
# The great guns, and the pack's model that the outline follows; the others come from the game and from build().
GUNS = {"tau": "w_tau2", "gluon": "w_gluon", "portal": None, "matter": None}
THINGS = ("canister", *GUNS)
# Also in hyperdm_clarity.nut. Players keep what they once downloaded, so changed shapes need a new name.
SHAPE = "outline2_"
# The pack's own player models, from skins.py.
SKINNED = ("teto", "miku", "gordon", "hecu")
# LineBands in hyperdm_clarity.nut is the number of these.
# (distance it starts at, units the line sticks out, model detail), so the line stays about as thick on screen.
# The first starts far enough out to hide your own outline in first person.
BANDS = [(100, 0.5, 2), (450, 1.5, 4), (900, 2.8, 4), (1800, 5.0, 4)]
FAR = 100000
# (distance it starts at, units, detail) of the layer that wipes the line off whatever is in view. It sticks out
# further than the line, so a player's own weapon does not count as cover.
ERASERS = [(100, 6.0, 4), (900, 9.0, 5)]
# How far that layer reaches around the hands, to cover the weapon they hold.
GRIP = 18.0
MASK_LOD = 2
# Render bounds wide enough to reach a leaf the viewer can see from anywhere on the map.
REACH = 8192.0
EIGHT_BIT_ALPHA = 0x2000
BODY_PART, MODEL, MESH, TEXTURE = 16, 148, 116, 64
VERTEX, TANGENT, BONE = 48, 16, 216
FORCE_OPAQUE, TWO_PASS, STATIC = 0x4, 0x8, 0x10
VTX_LOD, VTX_MESH, VTX_GROUP, VTX_STRIP, VTX_VERTEX, VTX_BONE = 12, 9, 25, 27, 9, 8


def proxies(frame, near, far, team_only):
    """Shows the texture's second frame to those who may see it between near and far, and its empty first one otherwise."""
    match = '"PlayerTeamMatch" { "resultVar" "$mate" }' if team_only else ""
    return f'''	"$away" "0.0"
	"$near" "{near / 100:.2f}"
	"$far" "{far / 100:.2f}"
	"$mate" "1"
	"$none" "0"
	"$past" "0"
	"Proxies"
	{{
		{match}
		"PlayerProximity" {{ "scale" "0.01" "resultVar" "$away" }}
		"LessOrEqual" {{ "srcVar1" "$away" "srcVar2" "$near" "lessEqualVar" "$none" "greaterVar" "$mate" "resultVar" "$past" }}
		"LessOrEqual" {{ "srcVar1" "$away" "srcVar2" "$far" "lessEqualVar" "$past" "greaterVar" "$none" "resultVar" "{frame}" }}
	}}'''


def ring(color, near, far, team_only):
    return f'''"UnlitGeneric"
{{
	"$basetexture" "hyperdm/outline_white"
	"$frame" "0"
	"$color2" "[{" ".join(f"{c:.2f}" for c in color)}]"
	"$translucent" "1"
	"$ignorez" "1"
	"$nofog" "1"
{proxies("$frame", near, far, team_only)}
}}
'''


def repaint(near, far, team_only, through_walls):
    """Paints the picture from before the ring back: over the whole body, or only where the player is in view.

    Even "$ignorez" "0" turns the flag on, so it is left out.
    """
    return f'''"Refract"
{{
	"$normalmap" "hyperdm/outline_flat"
	"$bumpframe" "0"
	"$refractamount" "0"
	"$bluramount" "0"
	"$refracttint" "[1 1 1]"
	"$model" "1"
	"$nofog" "1"
	{'"$ignorez" "1"' if through_walls else '"$nocull" "1"'}
{proxies("$bumpframe", near, far, team_only)}
}}
'''


def texture(color):
    """A flat 4x4 colour with all three mips, in two frames: transparent, then solid."""
    head = struct.pack("<4s3I2HI2H4x3f4xfIBIBBH", b"VTF\0", 7, 2, 80, 4, 4, EIGHT_BIT_ALPHA, 2, 0,
                       *(c / 255 for c in color), 1.0, 12, 3, 0xFFFFFFFF, 0, 0, 1)
    pixel = bytes(reversed(color))
    return head.ljust(80, b"\0") + b"".join((pixel + b"\0") * n + (pixel + b"\xff") * n for n in (1, 4, 16))


def lod_vertices(vvd, lod):
    """One LOD's vertices and tangents, in mesh order."""
    count, table, start, tangents = struct.unpack_from("<4i", vvd, 48)
    total = struct.unpack_from("<8i", vvd, 16)[lod]
    points, tans = [], []
    for last, first, length in [struct.unpack_from("<3i", vvd, table + i * 12) for i in range(count)] or [(lod, 0, total)]:
        if last >= lod:
            points += [vvd[start + k * VERTEX:start + (k + 1) * VERTEX] for k in range(first, first + length)]
            tans += [vvd[tangents + k * TANGENT:tangents + (k + 1) * TANGENT] for k in range(first, first + length)]
    return points, tans


def cell(point):
    """The 3 unit cube a vertex sits in."""
    return tuple(int(c // 3) for c in struct.unpack_from("<3f", point, 16))


def hand_cells(mdl, vvd):
    """Where the hands are. Low detail bodies hang them on the forearm bones, so the full body is asked."""
    count, at = struct.unpack_from("<2i", mdl, 156)
    hands = set()
    for i in range(count):
        start = at + i * BONE + struct.unpack_from("<i", mdl, at + i * BONE)[0]
        name = mdl[start:mdl.index(b"\0", start)]
        if b"_Hand" in name or b"_Finger" in name:
            hands.add(i)
    return {cell(p) for p in lod_vertices(vvd, 0)[0] if p[12] in hands}


def fatten(points, width, hands=()):
    """Pushes the surface out as one skin: vertices that share a spot share a normal, so hard edges cannot split."""
    normals = defaultdict(set)
    grips = set()
    for p in points:
        normals[p[16:28]].add(p[28:40])
        if cell(p) in hands:
            grips.add(p[16:28])
    floor = min(struct.unpack_from("<f", p, 24)[0] for p in points)
    out = {}
    for spot, found in normals.items():
        total = [sum(axis) for axis in zip(*(struct.unpack("<3f", n) for n in found))]
        length = sum(c * c for c in total) ** 0.5 or 1.0
        reach = GRIP if spot in grips else width
        x, y, z = (a + b / length * reach for a, b in zip(struct.unpack("<3f", spot), total))
        # Kept above the soles, or the floor would hide the eraser under the feet.
        out[spot] = struct.pack("<3f", x, y, max(z, floor))
    return [p[:16] + out[p[16:28]] + p[28:] for p in points]


class Copies:
    """The meshes of the new model: the rings, the mask, then the erasers of a player."""

    def __init__(self, mdl, vvd, erase):
        self.points, self.tangents = [], []
        self.sizes = []
        parts, at = struct.unpack_from("<2i", mdl, 232)
        for part in range(at, at + parts * BODY_PART, BODY_PART):
            models, _, offset = struct.unpack_from("<3i", mdl, part + 4)
            self.sizes.append([])
            for m in range(part + offset, part + offset + models * MODEL, MODEL):
                meshes, mesh_at = struct.unpack_from("<2i", mdl, m + 72)
                self.sizes[-1].append([struct.unpack_from("<8i", mdl, m + mesh_at + k * MESH + 52) for k in range(meshes)])
        hands = hand_cells(mdl, vvd)
        rings = [self.add(vvd, lod, width) for _, width, lod in BANDS]
        mask = self.add(vvd, MASK_LOD, 0.0)
        self.all = [*rings, mask, *(self.add(vvd, lod, width, hands) for _, width, lod in ERASERS if erase)]

    def add(self, vvd, lod, width, hands=()):
        """Returns (lod, layout), where layout[part][model][mesh] is (first vertex, count, new id of each old vertex)."""
        lod = min(lod, struct.unpack_from("<i", vvd, 12)[0] - 1)
        points, tans = lod_vertices(vvd, lod)
        if width:
            points = fatten(points, width, hands)
        at, layout = 0, []
        for part in self.sizes:
            layout.append([])
            for model_sizes in part:
                layout[-1].append([])
                for size in model_sizes:
                    first, ids, seen = len(self.points), [], {}
                    for k in range(at, at + size[lod]):
                        # No layer needs texture coordinates, so the seams collapse.
                        key = points[k][:28]
                        if key not in seen:
                            seen[key] = len(self.points) - first
                            self.points.append(points[k])
                            self.tangents.append(tans[k])
                        ids.append(seen[key])
                    at += size[lod]
                    layout[-1][-1].append((first, len(seen), ids))
        return lod, layout


def write_vertices(vvd, copies):
    head = bytearray(vvd[:64])
    n = len(copies.points)
    struct.pack_into("<i8i4i", head, 12, 1, *[n] * 8, 0, 64, 64, 64 + n * VERTEX)
    return bytes(head) + b"".join(copies.points) + b"".join(copies.tangents)


def write_model(mdl, name, copies):
    data = bytearray(mdl)
    data[12:76] = f"hyperdm/{SHAPE}{name}.mdl".encode().ljust(64, b"\0")

    def reserve(size):
        data.extend(b"\0" * (-len(data) % 4))
        at = len(data)
        data.extend(b"\0" * size)
        return at

    parts, at = struct.unpack_from("<2i", data, 232)
    new_parts = reserve(len(copies.all) * parts * BODY_PART)
    mesh_id = 0
    for c, (_, layout) in enumerate(copies.all):
        for p, part_layout in enumerate(layout):
            old_part, part = at + p * BODY_PART, new_parts + (c * parts + p) * BODY_PART
            label, models, base, offset = struct.unpack_from("<4i", data, old_part)
            new_models = reserve(models * MODEL)
            struct.pack_into("<4i", data, part, old_part + label - part, models, base, new_models - part)
            for m, meshes in enumerate(part_layout):
                old_model, new_model = old_part + offset + m * MODEL, new_models + m * MODEL
                data[new_model:new_model + MODEL] = data[old_model:old_model + MODEL]
                old_meshes = old_model + struct.unpack_from("<i", data, old_model + 76)[0]
                new_meshes = reserve(len(meshes) * MESH)
                start = meshes[0][0] if meshes else 0
                for k, (first, count, _) in enumerate(meshes):
                    mesh = new_meshes + k * MESH
                    data[mesh:mesh + MESH] = data[old_meshes + k * MESH:old_meshes + (k + 1) * MESH]
                    struct.pack_into("<9i", data, mesh, c, new_model - mesh, count, first - start, 0, 0, 0, 0, mesh_id)
                    struct.pack_into("<8i", data, mesh + 52, *[count] * 8)
                    mesh_id += 1
                struct.pack_into("<9i", data, new_model + 72, len(meshes), new_meshes - new_model, sum(count for _, count, _ in meshes),
                                 start * VERTEX, start * TANGENT, 0, 0, 0, 0)

    table = [skin_materials(skin)[:len(copies.all)] for skin in SKINS]
    names = sorted({material for row in table for material in row})
    textures = reserve(TEXTURE * len(names))
    for i, material in enumerate(names):
        struct.pack_into("<i", data, textures + i * TEXTURE, len(data) - textures - i * TEXTURE)
        data += material.encode() + b"\0"
    folder = len(data)
    data += b"hyperdm/\0"
    folders = reserve(4)
    struct.pack_into("<i", data, folders, folder)
    skins = reserve(0)
    for row in table:
        data += struct.pack(f"<{len(row)}h", *map(names.index, row))
    data += b"\0" * (-len(data) % 4)
    flags = struct.unpack_from("<I", data, 152)[0]
    struct.pack_into("<I", data, 152, flags & ~(FORCE_OPAQUE | TWO_PASS | STATIC))
    struct.pack_into("<6f", data, 128, *[-REACH] * 3, *[REACH] * 3)
    struct.pack_into("<9i", data, 204, len(names), textures, 1, folders, len(copies.all), len(SKINS), skins, len(copies.all) * parts, new_parts)
    struct.pack_into("<i", data, 336, 0)
    struct.pack_into("<i", data, 76, len(data))
    return bytes(data)


def write_strips(vtx, copies):
    out = bytearray(vtx[:36])
    parts, parts_at = struct.unpack_from("<2i", vtx, 28)

    def reserve(size):
        at = len(out)
        out.extend(b"\0" * size)
        return at

    def copy(at, size):
        new = len(out)
        out.extend(vtx[at:at + size])
        return new

    materials = reserve(8)
    new_parts = reserve(len(copies.all) * parts * 8)
    struct.pack_into("<4i", out, 20, 1, materials, len(copies.all) * parts, new_parts)
    for c, (lod, layout) in enumerate(copies.all):
        for p, part_layout in enumerate(layout):
            old_part, part = parts_at + p * 8, new_parts + (c * parts + p) * 8
            models_at = struct.unpack_from("<i", vtx, old_part + 4)[0]
            new_models = reserve(len(part_layout) * 8)
            struct.pack_into("<2i", out, part, len(part_layout), new_models - part)
            for m, meshes in enumerate(part_layout):
                old_model, new_model = old_part + models_at + m * 8, new_models + m * 8
                old_lod = old_model + struct.unpack_from("<i", vtx, old_model + 4)[0] + lod * VTX_LOD
                meshes_at = struct.unpack_from("<i", vtx, old_lod + 4)[0]
                new_lod = reserve(VTX_LOD)
                struct.pack_into("<2i", out, new_model, 1, new_lod - new_model)
                new_meshes = reserve(len(meshes) * VTX_MESH)
                struct.pack_into("<2if", out, new_lod, len(meshes), new_meshes - new_lod, 0.0)
                for k, (_, _, ids) in enumerate(meshes):
                    old_mesh, mesh = old_lod + meshes_at + k * VTX_MESH, new_meshes + k * VTX_MESH
                    groups, groups_at, flags = struct.unpack_from("<2iB", vtx, old_mesh)
                    new_groups = copy(old_mesh + groups_at, groups * VTX_GROUP)
                    struct.pack_into("<2iB", out, mesh, groups, new_groups - mesh, flags)
                    for g in range(groups):
                        write_group(vtx, out, copy, old_mesh + groups_at + g * VTX_GROUP, new_groups + g * VTX_GROUP, ids)
    return bytes(out)


def write_group(vtx, out, copy, old, new, ids):
    verts, verts_at, indices, indices_at, count, strips_at = struct.unpack_from("<6i", vtx, old)
    new_verts = copy(old + verts_at, verts * VTX_VERTEX)
    for v in range(new_verts, new_verts + verts * VTX_VERTEX, VTX_VERTEX):
        struct.pack_into("<H", out, v + 4, ids[struct.unpack_from("<H", out, v + 4)[0]])
    struct.pack_into("<i", out, new + 4, new_verts - new)
    struct.pack_into("<i", out, new + 12, copy(old + indices_at, indices * 2) - new)
    new_strips = copy(old + strips_at, count * VTX_STRIP)
    struct.pack_into("<i", out, new + 20, new_strips - new)
    for s in range(count):
        old_strip, strip = old + strips_at + s * VTX_STRIP, new_strips + s * VTX_STRIP
        changes, changes_at = struct.unpack_from("<2i", vtx, old_strip + 19)
        struct.pack_into("<i", out, strip + 23, copy(old_strip + changes_at, changes * VTX_BONE) - strip)


def skin_materials(skin):
    """The material of each copy, in the order of Copies.all. The open ones keep their line in plain view."""
    seen = skin in OPEN
    return [*(f"outline_{skin}{i}" for i in range(len(BANDS))), "outline_mask_open" if seen else "outline_mask",
            *("outline_none" if seen else f"outline_eraser{i}" for i in range(len(ERASERS)))]


def spans(layers):
    """(near, far) of each layer: it ends where the next one starts."""
    starts = [layer[0] for layer in layers]
    return enumerate(zip(starts, [*starts[1:], FAR]))


def write_materials(folder):
    files = {"outline_mask": repaint(BANDS[0][0], FAR, True, True), "outline_mask_open": repaint(BANDS[0][0], FAR, False, True),
             "outline_none": '"UnlitGeneric"\n{\n\t"$no_draw" "1"\n}\n'}
    for i, (near, far) in spans(ERASERS):
        files[f"outline_eraser{i}"] = repaint(near, far, True, False)
    for i, (near, far) in spans(BANDS):
        for skin, color in SKINS.items():
            files[f"outline_{skin}{i}"] = ring(color, near, far, skin not in OPEN)
    for name, body in files.items():
        (folder / f"{name}.vmt").write_text(body)
    (folder / "outline_white.vtf").write_bytes(texture((255, 255, 255)))
    (folder / "outline_flat.vtf").write_bytes(texture((127, 127, 255)))


def build(pack, guns):
    wanted = {f"{path}{ext}": (name, ext) for name, path in (SHAPES | {"matter": "models/weapons/w_physics"}).items() for ext in (".mdl", ".vvd", ".dx90.vtx")}
    files = {wanted[path]: body for path, body in vpk.read(HL2 / "hl2_misc_dir.vpk", wanted.__contains__)}
    models, materials = pack / "models/hyperdm", pack / "materials/hyperdm"
    models.mkdir(parents=True, exist_ok=True)
    materials.mkdir(parents=True, exist_ok=True)
    for old in materials.glob("outline_*"):
        old.unlink()
    write_materials(materials)
    files |= {(gun, ext): (models / f"{path}{ext}").read_bytes() for gun, path in GUNS.items() if path for ext in (".mdl", ".vvd", ".dx90.vtx")}
    files |= {(gun, ext): body for gun, parts in guns.items() for ext, body in parts.items()}
    files |= {(name, ext): (pack / f"models/{name}{ext}").read_bytes() for name in SKINNED for ext in (".mdl", ".vvd", ".dx90.vtx")}
    shapes = (*SHAPES, *SKINNED, *GUNS)
    for name in shapes:
        mdl, vvd, vtx = (files[name, ext] for ext in (".mdl", ".vvd", ".dx90.vtx"))
        copies = Copies(mdl, vvd, name not in THINGS)
        (models / f"{SHAPE}{name}.mdl").write_bytes(write_model(mdl, name, copies))
        (models / f"{SHAPE}{name}.vvd").write_bytes(write_vertices(vvd, copies))
        (models / f"{SHAPE}{name}.dx90.vtx").write_bytes(write_strips(vtx, copies))
    return len(shapes)
