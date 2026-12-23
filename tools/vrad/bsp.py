"""Compiled Source maps, version 20: lumps, entities and the files packed inside."""
import io
import re
import struct
import zipfile

import numpy as np

ENTITIES, PLANES, TEXDATA, VERTS, NODES, TEXINFO, FACES, LIGHTING, LEAVES = 0, 1, 2, 3, 5, 6, 7, 8, 10
EDGES, SURFEDGES, MODELS, WORLDLIGHTS, LEAFBRUSHES, BRUSHES, SIDES = 12, 13, 14, 15, 17, 18, 19
DISPS, FACE_NORMALS, FACE_NORMAL_AT, DISP_VERTS, GAME, PAK, CUBEMAPS, NAMES, NAME_AT = 26, 30, 31, 33, 35, 40, 42, 43, 44
AMBIENT_AT_HDR, AMBIENT_AT, LIGHTING_HDR, WORLDLIGHTS_HDR, AMBIENT_HDR, AMBIENT, FACES_HDR = 51, 52, 53, 54, 55, 56, 58
OVERLAYS, FADES = 45, 60

PLANE = np.dtype([("n", "<3f4"), ("d", "<f4"), ("type", "<i4")])
FACE = np.dtype([("plane", "<u2"), ("side", "u1"), ("on_node", "u1"), ("edge", "<i4"), ("edges", "<i2"), ("tex", "<i2"), ("disp", "<i2"), ("fog", "<i2"),
                 ("styles", "4u1"), ("light", "<i4"), ("area", "<f4"), ("mins", "<2i4"), ("size", "<2i4"), ("orig", "<i4"), ("prims", "<u2"),
                 ("prim", "<u2"), ("smooth", "<u4")])
TEX = np.dtype([("uv", "<(2,4)f4"), ("lm", "<(2,4)f4"), ("flags", "<i4"), ("data", "<i4")])
DATA = np.dtype([("reflect", "<3f4"), ("name", "<i4"), ("w", "<i4"), ("h", "<i4"), ("vw", "<i4"), ("vh", "<i4")])
NODE = np.dtype([("plane", "<i4"), ("kids", "<2i4"), ("rest", "20u1")])
LEAF = np.dtype([("contents", "<i4"), ("cluster", "<i2"), ("area", "<i2"), ("mins", "<3i2"), ("maxs", "<3i2"), ("face", "<u2"), ("faces", "<u2"),
                 ("brush", "<u2"), ("brushes", "<u2"), ("water", "<i2"), ("pad", "<i2")])
MODEL = np.dtype([("mins", "<3f4"), ("maxs", "<3f4"), ("origin", "<3f4"), ("head", "<i4"), ("face", "<i4"), ("faces", "<i4")])
BRUSH = np.dtype([("side", "<i4"), ("sides", "<i4"), ("contents", "<i4")])
SIDE = np.dtype([("plane", "<u2"), ("tex", "<i2"), ("disp", "<i2"), ("bevel", "<i2")])
DISP = np.dtype([("start", "<3f4"), ("vert", "<i4"), ("tri", "<i4"), ("power", "<i4"), ("rest", "152u1")])
DISP_VERT = np.dtype([("dir", "<3f4"), ("dist", "<f4"), ("alpha", "<f4")])
WORLDLIGHT = np.dtype([("at", "<3f4"), ("color", "<3f4"), ("to", "<3f4"), ("cluster", "<i4"), ("type", "<i4"), ("style", "<i4"), ("inner", "<f4"),
                       ("outer", "<f4"), ("exponent", "<f4"), ("radius", "<f4"), ("c", "<f4"), ("l", "<f4"), ("q", "<f4"), ("flags", "<i4"),
                       ("tex", "<i4"), ("owner", "<i4")])
AMBIENT_CUBE = np.dtype([("cube", "(6,4)u1"), ("at", "3u1"), ("pad", "u1")])
AMBIENT_INDEX = np.dtype([("count", "<u2"), ("first", "<u2")])
CUBEMAP = np.dtype([("at", "<3i4"), ("size", "u1"), ("pad", "3u1")])
PROP = np.dtype([("at", "<3f4"), ("angles", "<3f4"), ("type", "<u2"), ("leaf", "<u2"), ("leaves", "<u2"), ("solid", "u1"), ("flags", "u1"),
                 ("skin", "<i4"), ("fade", "<2f4"), ("light", "<3f4"), ("scale", "<f4"), ("dx", "<2u2")])

SKY2D, SKY, TRIGGER, NODRAW, HINT, SKIP, NOLIGHT, BUMP = 2, 4, 0x40, 0x80, 0x100, 0x200, 0x400, 0x800


class Bsp:
    def __init__(self, path):
        self.data = path.read_bytes()
        assert self.data[:4] == b"VBSP" and struct.unpack_from("<i", self.data, 4)[0] == 20
        self.table = [list(struct.unpack_from("<iii4s", self.data, 8 + 16 * i)) for i in range(64)]
        self.revision = struct.unpack_from("<i", self.data, 1032)[0]
        self.lumps = [self.data[at:at + size] for at, size, _, _ in self.table]
        # Lumps that share their bytes with another in the file: LDR and HDR light are the same here.
        self.same = {}

    def array(self, lump, kind):
        return np.frombuffer(self.lumps[lump], kind).copy()

    def names(self):
        text = self.lumps[NAMES]
        return [text[at:text.index(b"\0", at)].decode("latin1") for at in self.array(NAME_AT, "<i4")]

    def set_names(self, names):
        body, at = b"", []
        for name in names:
            at.append(len(body))
            body += name.encode("latin1") + b"\0"
        self.lumps[NAMES], self.lumps[NAME_AT] = body, np.array(at, "<i4").tobytes()

    def entities(self):
        text = self.lumps[ENTITIES].rstrip(b"\0").decode("latin1")
        return [re.findall(r'"([^"]*)"\s+"([^"]*)"', block) for block in re.findall(r"\{(.*?)\n\}", text, re.S)]

    def set_entities(self, entities):
        blocks = ("{\n" + "".join(f'"{k}" "{v}"\n' for k, v in e) + "}\n" for e in entities)
        self.lumps[ENTITIES] = "".join(blocks).encode("latin1") + b"\0"

    def pak(self):
        with zipfile.ZipFile(io.BytesIO(self.lumps[PAK])) as z:
            return {i.filename: z.read(i) for i in z.infolist()}

    def set_pak(self, files):
        body = io.BytesIO()
        with zipfile.ZipFile(body, "w", zipfile.ZIP_STORED) as z:
            for name, data in files.items():
                z.writestr(zipfile.ZipInfo(name), data)
        self.lumps[PAK] = body.getvalue()

    def games(self):
        """Game lumps by name, as [flags, version, bytes]."""
        body, out = self.lumps[GAME], {}
        for i in range(struct.unpack_from("<i", body)[0]):
            name, flags, version, at, size = struct.unpack_from("<4sHHii", body, 4 + 16 * i)
            out[name[::-1].decode()] = [flags, version, self.data[at:at + size]]
        return out

    def write(self, path, games):
        out = bytearray(1036)
        order = sorted((i for i in range(64) if self.lumps[i]), key=lambda i: (i == PAK, self.table[i][0]))
        table = [[0, 0, v, c] for _, _, v, c in self.table]
        for i in order:
            if i in self.same:
                continue
            out += b"\0" * (-len(out) % 4)
            body = self.lumps[i]
            if i == GAME:
                at = len(out) + 4 + 16 * len(games)
                body = struct.pack("<i", len(games))
                for name, (flags, version, data) in games.items():
                    body += struct.pack("<4sHHii", name[::-1].encode(), flags, version, at, len(data))
                    at += len(data)
                body += b"".join(data for _, _, data in games.values())
            table[i][:2] = len(out), len(body)
            out += body
        for i, j in self.same.items():
            table[i][:2] = table[j][:2]
        struct.pack_into("<4si", out, 0, b"VBSP", 20)
        for i, entry in enumerate(table):
            struct.pack_into("<iii4s", out, 8 + 16 * i, *entry)
        struct.pack_into("<i", out, 1032, self.revision)
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(out)


def pack_light(light):
    """Linear light as three bytes and a shared exponent, the way the game stores it."""
    light = np.maximum(np.asarray(light, np.float64), 0) * 255
    top = light.max(-1)
    power = np.where(top > 1e-9, np.floor(np.log2(np.maximum(top, 1e-9))) - 7, -128).clip(-128, 127)
    body = np.minimum(np.round(light / 2.0 ** power[..., None]), 255)
    out = np.zeros((*light.shape[:-1], 4), np.uint8)
    out[..., :3] = np.where(top[..., None] > 1e-9, body, 0)
    out[..., 3] = np.where(top > 1e-9, power, 0).astype(np.int8).view(np.uint8)
    return out


def unpack_light(data):
    data = np.frombuffer(data, np.uint8).reshape(-1, 4)
    return data[:, :3] * 2.0 ** data[:, 3].view(np.int8)[:, None] / 255
