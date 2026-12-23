"""Gives an existing model other meshes and keeps its bones, animations and checksum."""
import struct
from dataclasses import dataclass

import numpy as np

from tools import thin
from tools.model import Mesh
from tools.outline import BODY_PART, MESH, MODEL, TANGENT, TEXTURE, VERTEX, VTX_GROUP, VTX_LOD, VTX_MESH, VTX_STRIP

# The graphics card holds this many bones at once.
PALETTE = 53
# A bone that any level of detail draws with.
DRAWN_FAR = 0x3FC00
BONE = 216
# Header fields: faces it can pull, rules for them, mouths, their sliders, and a second copy of the bones.
FACES = (260, 268, 276, 292, 384, 408 + 16)


@dataclass
class Shape:
    """A mesh in several levels of detail. Its corners are ordered so that each level uses the first ones only."""
    mesh: Mesh
    levels: list
    counts: list


def whole(mesh):
    return Shape(mesh, [mesh.faces], [len(mesh.spots)])


def join(meshes, material=""):
    starts = np.cumsum([0, *(len(mesh.spots) for mesh in meshes)])
    glue = lambda key: np.concatenate([getattr(mesh, key) for mesh in meshes])
    return Mesh(material, glue("spots"), glue("normals"), glue("marks"), np.concatenate([mesh.faces + start for mesh, start in zip(meshes, starts)]),
                sum((mesh.weights for mesh in meshes), []), glue("tangents"))


def thinned(mesh, triangles, worth):
    """A shape with these numbers of triangles. worth says how much each corner matters."""
    levels = thin.levels(mesh.spots, mesh.normals, mesh.marks, mesh.faces, worth, triangles)
    order, counts, seen = [], [], set()
    for faces in reversed(levels):
        new = sorted(set(faces.ravel()) - seen)
        order += new
        seen.update(new)
        counts.append(len(order))
    place = np.full(len(mesh.spots), -1)
    place[order] = np.arange(len(order))
    kept = Mesh(mesh.material, mesh.spots[order], mesh.normals[order], mesh.marks[order], None, [mesh.weights[v] for v in order], mesh.tangents[order])
    return Shape(kept, [place[faces] for faces in levels], counts[::-1])


def totals(shapes):
    counts = [sum(level) for level in zip(*(shape.counts for shape in shapes))]
    return counts + counts[-1:] * (8 - len(counts))


def vertices(shapes, checksum):
    # Without a table that says otherwise, each level has to start at the first corner.
    assert len(shapes) == 1 or all(len(shape.levels) == 1 for shape in shapes)
    counts = totals(shapes)
    out = bytearray(struct.pack("<4s3i8i4i", b"IDSV", 4, checksum, len(shapes[0].levels), *counts, 0, 64, 64, 64 + counts[0] * VERTEX))
    for shape in shapes:
        mesh = shape.mesh
        for spot, normal, mark, weight in zip(mesh.spots, mesh.normals, mesh.marks, mesh.weights):
            bones, shares = zip(*(*weight, *[(0, 0.0)] * (3 - len(weight))))
            out += struct.pack("<3f4B8f", *shares, *bones, len(weight), *spot, *normal, *mark)
    return bytes(out) + b"".join(shape.mesh.tangents.astype("<f4").tobytes() for shape in shapes)


def batches(faces, bones):
    """Triangles in groups that need no more bones than the graphics card holds. Returns [(faces, bones)]."""
    needs = [frozenset().union(*(bones[v] for v in face)) for face in faces]
    left = sorted(range(len(faces)), key=lambda f: sorted(needs[f]))
    out = []
    while left:
        held = set()
        taken, rest = [], []
        for f in left:
            if len(held | needs[f]) <= PALETTE:
                held |= needs[f]
                taken.append(f)
            else:
                rest.append(f)
        out.append((faces[taken], sorted(held)))
        left = rest
    return out


def strips(shapes, starts, checksum):
    """The triangles. starts is the engine's measure of distance at which each level takes over."""
    out = bytearray(struct.pack("<2i2H6i", 7, 24, PALETTE, 9, 3, checksum, len(starts), 36, 1, 36 + 8 * len(starts)) + bytes(8 * len(starts)))

    def add(data):
        at = len(out)
        out.extend(data)
        return at

    part, model, table = add(bytes(8)), add(bytes(8)), add(bytes(VTX_LOD * len(starts)))
    struct.pack_into("<2i", out, part, 1, model - part)
    struct.pack_into("<2i", out, model, len(starts), table - model)
    for level, start in enumerate(starts):
        lod, slots = table + level * VTX_LOD, add(bytes(VTX_MESH * len(shapes)))
        struct.pack_into("<2if", out, lod, len(shapes), slots - lod, start)
        for k, shape in enumerate(shapes):
            group = write_group(add, out, shape.levels[level], shape.mesh.weights)
            struct.pack_into("<2iB", out, slots + k * VTX_MESH, 1, group - slots - k * VTX_MESH, 0)
    return bytes(out)


def write_group(add, out, faces, weights):
    parts = batches(faces, [{bone for bone, _ in weight} for weight in weights])
    group, table = add(bytes(VTX_GROUP)), add(bytes(VTX_STRIP * len(parts)))
    corners, order, states = b"", b"", []
    first = count = 0
    for i, (own, held) in enumerate(parts):
        used = np.unique(own)
        for v in used:
            slots = [held.index(bone) for bone, _ in weights[v]]
            corners += struct.pack("<4BH3B", 0, 1, 2, len(slots), v, *slots, *[0] * (3 - len(slots)))
        order += (np.searchsorted(used, own) + first).astype("<u2").tobytes()
        struct.pack_into("<4ihBi", out, table + i * VTX_STRIP, own.size, count, len(used), first, 3, 1, len(held))
        states.append(struct.pack(f"<{2 * len(held)}i", *(n for pair in enumerate(held) for n in pair)))
        first, count = first + len(used), count + own.size
    struct.pack_into("<6iB", out, group, first, add(corners) - group, count, add(order) - group, len(parts), table - group, 2)
    for i, state in enumerate(states):
        struct.pack_into("<i", out, table + i * VTX_STRIP + 23, add(state) - table - i * VTX_STRIP)
    return group


class Header:
    """A copy of a model file that can grow."""

    def __init__(self, source, name):
        self.source, self.data = source, bytearray(source)
        struct.pack_into("<i", self.data, 4, 48)
        self.data[12:76] = f"{name}.mdl".encode().ljust(64, b"\0")
        if more := struct.unpack_from("<i", source, 400)[0]:
            struct.pack_into("<i", self.data, more + 20, 0)

    def get(self, form, at):
        return struct.unpack_from(f"<{form}", self.source, at)

    def set(self, form, at, *values):
        struct.pack_into(f"<{form}", self.data, at, *values)

    def add(self, body):
        """Puts bytes at the end, or a string with its closing zero. Returns their place."""
        body = body.encode() + b"\0" if isinstance(body, str) else body
        self.data.extend(b"\0" * (-len(self.data) % 4))
        self.data.extend(body)
        return len(self.data) - len(body)

    def blank(self):
        """Wipes the old meshes and the faces it could pull; blank bytes pack to nothing."""
        # First come the parts and the names of the faces, then the limbs and the knobs, then all that the parts are made of.
        knobs, knob_at = self.get("2i", 300)
        for start, end in ((self.get("i", 236)[0], self.get("i", 288)[0]), (knob_at + knobs * 20, self.get("i", 208)[0])):
            assert start < end
            self.data[start:end] = bytes(end - start)
        for at in FACES:
            self.set("i", at, 0)

    def body(self, shapes, folders):
        """One body of these shapes, whose materials lie in folders."""
        part = self.add(bytes(BODY_PART + MODEL + MESH * len(shapes)))
        model = part + BODY_PART
        counts = totals(shapes)
        self.set("4i", part, self.add("body") - part, 1, 1, model - part)
        self.data[model:model + 4] = b"body"
        self.set("4i", model + 72, len(shapes), MODEL, counts[0], 0)
        table = self.add(bytes(TEXTURE * len(shapes)))
        first = 0
        for k, shape in enumerate(shapes):
            mesh, texture = model + MODEL + k * MESH, table + k * TEXTURE
            own = totals([shape])
            self.set("4i", mesh, k, model - mesh, own[0], first)
            self.set("i", mesh + 32, k)
            self.set("8i", mesh + 52, *own)
            self.set("i", texture, self.add(shape.mesh.material) - texture)
            first += own[0]
        paths = self.add(struct.pack(f"<{len(folders)}i", *[self.add(folder) for folder in folders]))
        skins = self.add(struct.pack(f"<{len(shapes)}h", *range(len(shapes))))
        self.set("9i", 204, len(shapes), table, len(folders), paths, len(shapes), 1, skins, 1, part)
        count, at = self.get("2i", 156)
        used = {bone for shape in shapes for weight in shape.mesh.weights for bone, _ in weight}
        for i in range(count):
            parent = i
            while i in used and parent >= 0:
                self.set("I", at + parent * BONE + 160, struct.unpack_from("<I", self.data, at + parent * BONE + 160)[0] | DRAWN_FAR)
                parent = self.get("i", at + parent * BONE + 4)[0]

    def done(self):
        self.add(b"")
        self.set("i", 76, len(self.data))
        return bytes(self.data)
