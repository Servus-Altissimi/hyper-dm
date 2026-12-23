"""Reads what the game ships: files in its archives, textures, materials and models."""
import re
import struct
from functools import cache

import numpy as np

from tools import vtf

ARCHIVES = ("hl2mp/hl2mp_pak", "hl2_complete/hl2_complete_misc", "hl2/hl2_textures", "hl2/hl2_misc")


class Files:
    def __init__(self, game, extra):
        self.extra = {k.lower(): v for k, v in extra.items()}
        self.where = {}
        for name in reversed(ARCHIVES):
            self.index(game / f"{name}_dir.vpk")

    def index(self, path):
        data = path.read_bytes()
        _, version, tree = struct.unpack_from("<III", data)
        start = at = 12 if version == 1 else 28

        def text():
            nonlocal at
            end = data.index(b"\0", at)
            out, at = data[at:end].decode("latin1"), end + 1
            return out

        while ext := text():
            while folder := text():
                while name := text():
                    _, preload, archive, offset, size, _ = struct.unpack_from("<IHHIIH", data, at)
                    head = data[at + 18:at + 18 + preload]
                    at += 18 + preload
                    source = path if archive == 0x7FFF else path.with_name(path.name.replace("_dir", f"_{archive:03d}"))
                    self.where[f"{folder}/{name}.{ext}".lower()] = (head, source, offset + (start + tree if archive == 0x7FFF else 0), size)

    def read(self, name):
        name = re.sub("/+", "/", name.lower().replace("\\", "/"))
        if name in self.extra:
            return self.extra[name]
        if name not in self.where:
            return None
        head, source, offset, size = self.where[name]
        with open(source, "rb") as f:
            f.seek(offset)
            return head + f.read(size)


def blocks(data, w, h, fmt):
    """DXT1, DXT3 and DXT5 to RGBA bytes."""
    rows, cols = max(1, (h + 3) // 4), max(1, (w + 3) // 4)
    raw = np.frombuffer(data, np.uint8).reshape(rows * cols, -1)
    ends = raw[:, -8:-4].copy().view("<u2").astype(np.int32)
    rgb = np.stack([(ends >> 11) * 255 // 31, (ends >> 5 & 63) * 255 // 63, (ends & 31) * 255 // 31], -1)
    a, b = rgb[:, 0], rgb[:, 1]
    four = (ends[:, 0] > ends[:, 1])[:, None] | (fmt in (14, 15))
    table = np.stack([a, b, np.where(four, (2 * a + b) // 3, (a + b) // 2), np.where(four, (a + 2 * b) // 3, 0)], 1)
    bits = raw[:, -4:].copy().view("<u4")
    pick = (bits >> (2 * np.arange(16, dtype=np.uint32))) & 3
    out = np.full((rows * cols, 16, 4), 255, np.int32)
    out[..., :3] = np.take_along_axis(table, pick[..., None].astype(np.int64), 1)
    if fmt == 14:
        out[..., 3] = ((raw[:, :8, None] >> np.array([0, 4])) & 15).reshape(-1, 16) * 17
    elif fmt == 15:
        p, q = raw[:, 0].astype(np.int32), raw[:, 1].astype(np.int32)
        steps = [p, q] + [np.where(p > q, ((7 - i) * p + i * q) // 7, ((5 - i) * p + i * q) // 5 if i < 5 else (0 if i == 5 else 255)) for i in range(1, 7)]
        wide = np.zeros((rows * cols, 8), np.uint8)
        wide[:, :6] = raw[:, 2:8]
        pick = (wide.view("<u8") >> (3 * np.arange(16, dtype=np.uint64))) & np.uint64(7)
        out[..., 3] = np.take_along_axis(np.stack(steps, 1), pick.astype(np.int64), 1)
    else:
        out[..., 3] = np.where((pick == 3) & ~four, 0, 255)
    image = out.reshape(rows, cols, 4, 4, 4).transpose(0, 2, 1, 3, 4).reshape(rows * 4, cols * 4, 4)
    return image[:h, :w].astype(np.uint8)


def texture(data, limit=128):
    """The largest mip of a VTF within limit, first frame and side, as RGBA bytes, or None for a format the maps do not need."""
    w, h = struct.unpack_from("<HH", data, 16)
    flags, frames = struct.unpack_from("<IH", data, 20)
    fmt, mips = struct.unpack_from("<iB", data, 52)
    at = struct.unpack_from("<I", data, 12)[0]
    low_format, low_w, low_h = struct.unpack_from("<iBB", data, 57)
    sides = 6 if flags & 0x4000 else 1
    if struct.unpack_from("<I", data, 8)[0] >= 3:
        for i in range(struct.unpack_from("<I", data, 68)[0]):
            tag, offset = struct.unpack_from("<II", data, 80 + 8 * i)
            if tag & 0xFFFFFF == 0x30:
                at = offset
    elif low_w and low_format >= 0:
        at += vtf.mip_size(low_format, low_w, low_h)
    if fmt not in (0, 2, 3, 12, 13, 14, 15, 16, 20):
        return None
    for mip in range(mips - 1, -1, -1):
        mw, mh = max(1, w >> mip), max(1, h >> mip)
        size = vtf.mip_size(fmt, mw, mh)
        if mip == 0 or max(w >> (mip - 1), h >> (mip - 1)) > limit:
            break
        at += size * frames * sides
    body = data[at:at + size]
    if fmt in vtf.BLOCK:
        return blocks(body, mw, mh, fmt)
    raw = np.frombuffer(body, np.uint8).reshape(mh, mw, -1)
    out = np.full((mh, mw, 4), 255, np.uint8)
    out[..., :3] = raw[..., :3] if fmt in (0, 2) else raw[..., 2::-1]
    if fmt in (0, 12):
        out[..., 3] = raw[..., 3]
    return out


class Materials:
    def __init__(self, files):
        self.files = files
        self.read = cache(self.read)
        self.image = cache(self.image)

    def read(self, name):
        """Shader and settings of a material, with patches applied, all in lower case."""
        data = self.files.read(f"materials/{name}.vmt")
        if data is None:
            return "", {}
        text = re.sub(r"//[^\n]*", "", data.decode("latin1"))
        words = [a or b for a, b in re.findall(r'"([^"]*)"|([^\s"{}]+|[{}])', text)]
        shader, keys, depth, i = words[0].lower() if words else "", {}, 0, 1
        while i < len(words):
            if words[i] in "{}" and words[i]:
                depth += 1 if words[i] == "{" else -1
                i += 1
            elif i + 1 < len(words) and words[i + 1] == "{":
                # Fallback blocks for old cards and proxies say nothing about the look.
                if words[i].lower() not in ("insert", "replace"):
                    level, i = 0, i + 1
                    while i < len(words):
                        level += (words[i] == "{") - (words[i] == "}")
                        i += 1
                        if not level:
                            break
                else:
                    i += 1
            else:
                if i + 1 < len(words):
                    keys[words[i].lower()] = words[i + 1].lower()
                i += 2
        if shader == "patch" and "include" in keys:
            base, more = self.read(re.sub(r"^materials/|\.vmt$", "", keys["include"].replace("\\", "/")))
            return base, more | keys
        return shader, keys

    def image(self, name):
        data = self.files.read(f"materials/{name}.vtf")
        return None if data is None else texture(data)


class Model:
    """A static prop's triangles, and which vertex each entry of its light file is."""

    def __init__(self, files, path):
        stem = path[:-4]
        mdl, vvd = files.read(path), files.read(stem + ".vvd")
        vtx = files.read(stem + ".dx90.vtx") or files.read(stem + ".dx80.vtx")
        self.good = bool(mdl and vvd and vtx)
        if not self.good:
            return
        ints = lambda data, at, n=1: struct.unpack_from(f"<{n}i", data, at)
        word = lambda at: mdl[at:mdl.index(b"\0", at)].decode("latin1")
        count, at = ints(mdl, 204, 2)
        names = [word(at + i * 64 + ints(mdl, at + i * 64)[0]) for i in range(count)]
        count, at = ints(mdl, 212, 2)
        folders = [word(ints(mdl, at + 4 * i)[0]) for i in range(count)]
        self.materials = []
        for name in names:
            paths = [re.sub("/+", "/", f"{f}/{name}".replace("\\", "/")).strip("/").lower() for f in folders]
            self.materials.append(next((p for p in paths if files.read(f"materials/{p}.vmt") is not None), paths[0] if paths else name))
        wide, tall, at = ints(mdl, 220, 3)
        self.skins = np.frombuffer(mdl, "<i2", wide * tall, at).reshape(tall, wide)
        fixes, fix_at, vert_at = ints(vvd, 48, 3)
        total = ints(vvd, 16)[0]
        raw = np.frombuffer(vvd, np.uint8, total * 48, vert_at).reshape(-1, 48)
        if fixes:
            raw = np.concatenate([raw[s:s + n] for _, s, n in (ints(vvd, fix_at + 12 * i, 3) for i in range(fixes))])
        floats = raw[:, 16:48].copy().view("<f4")
        self.verts, self.normals, self.uv = floats[:, :3], floats[:, 3:6], floats[:, 6:8]
        # Vertices split for texture seams get one light.
        keys = np.round(np.concatenate([self.verts * 8, self.normals * 32], 1)).astype(int)
        _, self.one, same = np.unique(keys, axis=0, return_index=True, return_inverse=True)
        self.same = same.ravel()
        faces, kinds, self.order = [], [], []
        parts, part_at = ints(mdl, 232, 2)
        lods, vtx_parts = ints(vtx, 20)[0], ints(vtx, 32)[0]
        for p in range(parts):
            part, strips = part_at + 16 * p, vtx_parts + 8 * p
            models, model_at = ints(mdl, part + 4)[0], ints(mdl, part + 12)[0]
            for m in range(models):
                model, group_model = part + model_at + 148 * m, strips + ints(vtx, strips + 4)[0] + 8 * m
                meshes, mesh_at, _, first = ints(mdl, model + 72, 4)
                for lod in range(lods):
                    detail = group_model + ints(vtx, group_model + 4)[0] + 12 * lod
                    for k in range(meshes):
                        mesh, table = model + mesh_at + 116 * k, detail + ints(vtx, detail + 4)[0] + 9 * k
                        base = first // 48 + ints(mdl, mesh + 12)[0]
                        groups, group_at = ints(vtx, table, 2)
                        for g in range(groups):
                            head = table + group_at + 25 * g
                            verts, v_at, indices, i_at = ints(vtx, head, 4)
                            body = np.frombuffer(vtx, np.uint8, verts * 9, head + v_at).reshape(-1, 9)
                            ids = base + body[:, 4:6].copy().view("<u2").ravel().astype(np.int32)
                            self.order.append((lod, ids))
                            if lod == 0 and m == 0 and indices:
                                # The game turns its triangles the other way round.
                                tri = ids[np.frombuffer(vtx, "<u2", indices, head + i_at)].reshape(-1, 3)[:, ::-1]
                                faces.append(tri)
                                kinds.append(np.full(len(tri), ints(mdl, mesh)[0]))
        self.faces = np.concatenate(faces) if faces else np.zeros((0, 3), int)
        self.kinds = np.concatenate(kinds) if kinds else np.zeros(0, int)
