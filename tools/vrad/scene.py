"""Turns a compiled map into what bake.cpp reads, and puts the baked light back in the map."""
import math
import re
import struct

import numpy as np

from tools.vrad import bsp as b
from tools.vrad import game

SKY, SOLID, ALPHA, EMIT, SHOWN = 1, 2, 4, 8, 16
BUMPED, CUBE = 1, 2
POINT, SPOT, SUN = 0, 1, 2
WIDEST = 32
AXES = np.array([[1, 0, 0], [-1, 0, 0], [0, 1, 0], [0, -1, 0], [0, 0, 1], [0, 0, -1]], np.float32)
BUMPS = np.array([[math.sqrt(2 / 3), 0, math.sqrt(1 / 3)], [-math.sqrt(1 / 6), math.sqrt(1 / 2), math.sqrt(1 / 3)],
                  [-math.sqrt(1 / 6), -math.sqrt(1 / 2), math.sqrt(1 / 3)]])
# Brush entities that stay where they are. Doors and glass throw no baked shadow.
FIXED = ("func_brush", "func_wall", "func_lod")

MATERIAL = np.dtype([("flags", "<i4"), ("tex", "<i4"), ("w", "<i4"), ("h", "<i4"), ("rgb", "<3f4"), ("glow", "<f4")])
LIGHT = np.dtype([("type", "<i4"), ("pad", "<i4"), ("at", "<3f4"), ("to", "<3f4"), ("color", "<3f4"), ("inner", "<f4"), ("outer", "<f4"),
                  ("exponent", "<f4"), ("c", "<f4"), ("l", "<f4"), ("q", "<f4"), ("size", "<f4")])
CAMERA = np.dtype([("at", "<3f4"), ("ahead", "<3f4"), ("right", "<3f4"), ("up", "<3f4"), ("w", "<i4"), ("h", "<i4"), ("samples", "<i4"), ("pad", "<i4")])


def unit(v):
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-9)


def turn(angles):
    """Rows are forward, left and up of pitch, yaw and roll."""
    p, y, r = np.radians(np.asarray(angles, float))
    sp, cp, sy, cy, sr, cr = np.sin(p), np.cos(p), np.sin(y), np.cos(y), np.sin(r), np.cos(r)
    return np.array([[cp * cy, cp * sy, -sp], [sr * sp * cy - cr * sy, sr * sp * sy + cr * cy, sr * cp], [cr * sp * cy + sr * sy, cr * sp * sy - sr * cy, cr * cp]])


def vector(text):
    return np.array([float(v) for v in text.split()[:3]])


def write(path, arrays):
    with open(path, "wb") as f:
        for name, value in arrays.items():
            f.write(struct.pack("<16sq", name.encode(), value.nbytes))
            f.write(value.tobytes())


def refine(bsp, luxel):
    """Gives flat faces a finer light grid, down to luxel units, as far as the game's largest face allows."""
    faces, tex = bsp.array(b.FACES, b.FACE), list(bsp.array(b.TEXINFO, b.TEX))
    edges, surf, verts = bsp.array(b.EDGES, "<2u2"), bsp.array(b.SURFEDGES, "<i4"), bsp.array(b.VERTS, "<3f4")
    made = {}
    for f in faces:
        t = tex[f["tex"]]
        if t["flags"] & (b.SKY | b.SKY2D | b.NOLIGHT | b.NODRAW):
            continue
        wide = 1 / max(np.linalg.norm(t["lm"][0, :3]), 1e-6)
        if f["disp"] >= 0:
            scale = min(max(1, wide / luxel), 124 / max(f["size"]))
            f["size"] = np.maximum(1, np.floor(f["size"] * scale))
            continue
        points = verts[[edges[abs(e)][int(e < 0)] for e in surf[f["edge"]:f["edge"] + f["edges"]]]]
        for scale in (4, 2):
            if wide / scale < luxel * 0.99:
                continue
            at = (points @ t["lm"][:, :3].T + t["lm"][:, 3]) * scale
            low = np.floor(at.min(0) + 1e-3)
            size = np.ceil(at.max(0) - 1e-3) - low
            if size.max() > WIDEST:
                continue
            key = int(f["tex"]), scale
            if key not in made:
                new = t.copy()
                new["lm"] *= scale
                made[key] = len(tex)
                tex.append(new)
            f["tex"], f["mins"], f["size"] = made[key], low, size
            break
    assert len(tex) < 32768
    bsp.lumps[b.FACES], bsp.lumps[b.TEXINFO] = faces.tobytes(), np.array(tex, b.TEX).tobytes()


class Scene:
    def __init__(self, bsp, files, glow=None):
        self.bsp, self.glow = bsp, glow or {}
        self.look = game.Materials(files)
        self.files = files
        self.tris, self.recs = [], []
        self.rows, self.texels, self.texel_at, self.by_name = [], [], 0, {}
        self.polys, self.poly_v, self.poly_at = [], [], 0
        self.count = 0
        self.black = self.material(None, SOLID, (0, 0, 0))
        self.open = self.material(None, SKY, (0, 0, 0))
        self.pak = bsp.pak()
        self.entities = [dict(e) for e in bsp.entities()]
        self.faces()
        self.brushes()
        self.props()
        self.cubes()
        self.details()

    def material(self, name, flags=0, color=(0.5, 0.5, 0.5)):
        """Index of a material in the scene, or None for one that light passes through."""
        key = (name, flags)
        if key in self.by_name:
            return self.by_name[key]
        row = np.zeros((), MATERIAL)
        row["flags"], row["tex"], row["rgb"] = flags, -1, color
        if name:
            shader, keys = self.look.read(name)
            if keys.get("$translucent") == "1" or keys.get("$additive") == "1" or shader in ("refract", "water"):
                self.by_name[key] = None
                return None
            if keys.get("$alphatest") == "1":
                row["flags"] |= ALPHA
            strength = next((v for k, v in self.glow.items() if re.search(k, name)), None)
            if shader == "unlitgeneric" or keys.get("$selfillum") == "1" or strength is not None:
                row["flags"] |= EMIT | (SHOWN if keys.get("$selfillum") == "1" else 0)
                row["glow"] = 1 if strength is None else strength
            image = self.look.image(keys["$basetexture"].removesuffix(".vtf")) if "$basetexture" in keys else None
            if image is not None:
                row["tex"], (row["h"], row["w"]), row["rgb"] = self.texel_at, image.shape[:2], 1
                self.texels.append(image.tobytes())
                self.texel_at += image.size
        self.rows.append(row)
        self.by_name[key] = len(self.rows) - 1
        return self.by_name[key]

    def add_tris(self, v, material, normal, uv=None, base=-1, w=0, idx=None, luv=None):
        """Triangles as (n, 3, 3), all turned to face along normal."""
        n = len(v)
        back = np.einsum("ij,ij->i", np.cross(v[:, 1] - v[:, 0], v[:, 2] - v[:, 0]), np.broadcast_to(normal, (n, 3))) < 0

        def flip(a, shape):
            if a is None:
                return np.zeros((n, *shape))
            a = np.array(a)
            a[back] = a[back][:, [0, 2, 1]]
            return a

        # With a row width the first index is the number of rows, not a corner.
        corners = flip(idx, (3,)) if w == 0 else np.array(idx)
        self.tris.append((flip(v, ()).astype("<f4"), np.broadcast_to(material, n).astype("<i4"), np.full(n, base, "<i4"), np.full(n, w, "<i4"),
                          corners.astype("<i4"), flip(uv, (3, 2)).astype("<f4"), flip(luv, (3, 2)).astype("<f4")))

    def add_recs(self, pos, flat, normal=None, ds=None, dt=None, poly=-1, kind=0, bump=None):
        n, first = len(pos), self.count

        def wide(a, *shape):
            return np.broadcast_to(0 if a is None else a, (n, *shape)).astype("<f4")

        self.recs.append((wide(pos, 3), wide(flat, 3), wide(flat if normal is None else normal, 3), wide(ds, 3), wide(dt, 3),
                          np.full(n, poly, "<i4"), np.full(n, kind, "<i4"), wide(bump, 3, 3)))
        self.count += n
        return first

    def bumps(self, t, flat, normals):
        s, u = t["uv"][0, :3], t["uv"][1, :3]
        y = unit(np.cross(normals, s))
        x = unit(np.cross(y, normals))
        if np.dot(flat, np.cross(s, u)) < 0:
            y = -y
        return np.stack([k[0] * x + k[1] * y + k[2] * normals for k in BUMPS], 1)

    def faces(self):
        bsp = self.bsp
        faces, tex, data, names = bsp.array(b.FACES, b.FACE), bsp.array(b.TEXINFO, b.TEX), bsp.array(b.TEXDATA, b.DATA), bsp.names()
        planes, models = bsp.array(b.PLANES, b.PLANE), bsp.array(b.MODELS, b.MODEL)
        edges, surf, verts = bsp.array(b.EDGES, "<2u2"), bsp.array(b.SURFEDGES, "<i4"), bsp.array(b.VERTS, "<3f4")
        normals, normal_at = bsp.array(b.FACE_NORMALS, "<3f4"), bsp.array(b.FACE_NORMAL_AT, "<u2")
        firsts = np.concatenate([[0], np.cumsum(faces["edges"])])
        owner = {int(e["model"][1:]): e for e in self.entities if e.get("model", "").startswith("*")}
        self.first = np.full(len(faces), -1)
        terrain = []
        for m, model in enumerate(models):
            entity = owner.get(m, {})
            offset = vector(entity.get("origin", "0 0 0")) if m else np.zeros(3)
            blocks = m == 0 or entity.get("classname") in FIXED
            if m and "trigger" in entity.get("classname", "trigger"):
                continue
            for i in range(model["face"], model["face"] + model["faces"]):
                f, t = faces[i], tex[faces[i]["tex"]]
                d, flags = data[t["data"]], t["flags"]
                normal = planes[f["plane"]]["n"]
                points = verts[[edges[abs(e)][int(e < 0)] for e in surf[f["edge"]:f["edge"] + f["edges"]]]] + offset
                if flags & (b.SKY | b.SKY2D):
                    self.fan(points, normal, self.open)
                    continue
                if flags & b.NODRAW:
                    continue
                kind = self.material(names[d["name"]].lower(), SOLID if blocks else 0, tuple(d["reflect"]))
                w, h = f["size"] + 1
                if f["disp"] >= 0:
                    terrain.append((i, points, normal, kind))
                    continue
                # Lightmap coordinates know nothing of where an entity stands.
                local = points - offset
                if flags & b.NOLIGHT:
                    if blocks and kind is not None:
                        self.fan(points, normal, kind, self.uv(local, t, d))
                    continue
                into = np.linalg.inv(np.stack([t["lm"][0, :3], t["lm"][1, :3], normal]).astype(float))
                s, u = np.meshgrid(np.arange(w) + f["mins"][0] - t["lm"][0, 3], np.arange(h) + f["mins"][1] - t["lm"][1, 3])
                spots = np.stack([s, u, np.full_like(s, np.dot(normal, local[0]))], -1).reshape(-1, 3) @ into.T + offset
                corner = normals[normal_at[firsts[i]:firsts[i] + f["edges"]]]
                smooth = np.broadcast_to(normal, spots.shape)
                if (corner @ normal).min() < 0.999:
                    grid = [np.concatenate([(p - offset) @ t["lm"][:, :3].T, np.ones((len(p), 1))], 1) for p in (points, spots)]
                    smooth = unit(np.clip(grid[1] @ np.linalg.lstsq(grid[0], corner, rcond=None)[0], -1, 1))
                bump = self.bumps(t, normal, smooth) if flags & b.BUMP else None
                self.polys.append((self.poly_at, len(points)))
                self.poly_v.append(points)
                self.poly_at += len(points)
                self.first[i] = self.add_recs(spots, normal, smooth, into[:, 0], into[:, 1], len(self.polys) - 1, BUMPED if flags & b.BUMP else 0, bump)
                if blocks and kind is not None:
                    at = local @ t["lm"][:, :3].T + t["lm"][:, 3] - f["mins"]
                    self.fan(points, normal, kind, self.uv(local, t, d), at, self.first[i], w, h)
        self.terrain(terrain, faces, tex, data)

    def uv(self, points, t, d):
        return (points @ t["uv"][:, :3].T + t["uv"][:, 3]) / [max(1, d["w"]), max(1, d["h"])]

    def fan(self, points, normal, kind, uv=None, luv=None, base=-1, w=0, h=0):
        k = np.arange(1, len(points) - 1)
        pick = np.stack([np.zeros_like(k), k, k + 1], 1)
        rows = np.zeros((len(k), 3), int)
        rows[:, 0] = h
        self.add_tris(points[pick], kind, normal, None if uv is None else uv[pick], base, w, rows, None if luv is None else luv[pick])

    def terrain(self, found, faces, tex, data):
        disps, moves = self.bsp.array(b.DISPS, b.DISP), self.bsp.array(b.DISP_VERTS, b.DISP_VERT)
        grids, joined = [], {}
        for i, points, flat, kind in found:
            d = disps[faces[i]["disp"]]
            n = (1 << d["power"]) + 1
            p = np.roll(points, -np.argmin(np.linalg.norm(points - d["start"], axis=1)), 0)
            move = moves[d["vert"]:d["vert"] + n * n]
            v, u = np.meshgrid(np.linspace(0, 1, n), np.linspace(0, 1, n), indexing="ij")
            u, v = u.ravel()[:, None], v.ravel()[:, None]
            base = (p[0] * (1 - v) + p[1] * v) * (1 - u) + (p[3] * (1 - v) + p[2] * v) * u
            at = base + move["dir"] * move["dist"][:, None]
            quad = (np.arange(n - 1)[:, None] * n + np.arange(n - 1)).ravel()
            odd = (quad % 2 == 1)[:, None]
            tri = np.concatenate([np.where(odd, np.stack([quad, quad + n, quad + 1], 1), np.stack([quad, quad + n, quad + n + 1], 1)),
                                  np.where(odd, np.stack([quad + 1, quad + n, quad + n + 1], 1), np.stack([quad, quad + n + 1, quad + 1], 1))])
            side = np.cross(at[tri[:, 1]] - at[tri[:, 0]], at[tri[:, 2]] - at[tri[:, 0]])
            side *= np.where(side @ flat < 0, -1, 1)[:, None]
            total = np.zeros_like(at)
            for k in range(3):
                np.add.at(total, tri[:, k], side)
            keys = [tuple(k) for k in np.round(at).astype(int)]
            for key, value in zip(keys, total):
                joined[key] = joined.get(key, 0) + value
            grids.append((i, flat, kind, n, base, at, tri, side, u, v, keys))
        for i, flat, kind, n, base, at, tri, side, u, v, keys in grids:
            t = tex[faces[i]["tex"]]
            w, h = faces[i]["size"] + 1
            y, x = np.meshgrid(np.linspace(0, n - 1, h), np.linspace(0, n - 1, w), indexing="ij")
            x, y = x.ravel(), y.ravel()
            col, row = np.minimum(x.astype(int), n - 2), np.minimum(y.astype(int), n - 2)
            fx, fy = (x - col)[:, None], (y - row)[:, None]

            def blend(a):
                a = a.reshape(n, n, -1)
                return (a[row, col] * (1 - fx) + a[row, col + 1] * fx) * (1 - fy) + (a[row + 1, col] * (1 - fx) + a[row + 1, col + 1] * fx) * fy

            smooth = unit(blend(unit(np.array([joined[k] for k in keys]))))
            bump = self.bumps(t, flat, smooth) if t["flags"] & b.BUMP else None
            # A step up keeps the points of a bent quad above its triangles.
            self.first[i] = self.add_recs(blend(at) + smooth * 1.5, smooth, kind=0 if bump is None else BUMPED, bump=bump)
            if kind is not None:
                rows = np.zeros((len(tri), 3), int)
                rows[:, 0] = h
                luv = np.concatenate([u * (w - 1), v * (h - 1)], 1)
                self.add_tris(at[tri], kind, side, self.uv(base, t, data[t["data"]])[tri], self.first[i], w, rows, luv[tri])

    def brushes(self):
        """The solid inside of the world, half a unit behind its faces. It stops light where a face was never made."""
        bsp = self.bsp
        nodes, leaves, planes = bsp.array(b.NODES, b.NODE), bsp.array(b.LEAVES, b.LEAF), bsp.array(b.PLANES, b.PLANE)
        brushes, sides, tex, listed = bsp.array(b.BRUSHES, b.BRUSH), bsp.array(b.SIDES, b.SIDE), bsp.array(b.TEXINFO, b.TEX), bsp.array(b.LEAFBRUSHES, "<u2")
        stack, seen = [int(bsp.array(b.MODELS, b.MODEL)[0]["head"])], set()
        while stack:
            n = stack.pop()
            if n >= 0:
                stack += [int(k) for k in nodes[n]["kids"]]
            else:
                leaf = leaves[-1 - n]
                seen.update(int(i) for i in listed[leaf["brush"]:leaf["brush"] + leaf["brushes"]])
        found, normals = [], []
        for i in seen:
            brush = brushes[i]
            own = sides[brush["side"]:brush["side"] + brush["sides"]]
            if not brush["contents"] & 1 or (own["disp"] > 0).any() or any(s["tex"] >= 0 and tex[s["tex"]]["flags"] & (b.SKY | b.SKY2D) for s in own):
                continue
            own = own[own["bevel"] == 0]
            n, d = planes["n"][own["plane"]].astype(float), planes["d"][own["plane"]] - 0.5
            for k in range(len(own)):
                p = self.side(n, d, k)
                for m in range(1, len(p) - 1):
                    found.append((p[0], p[m], p[m + 1]))
                    normals.append(n[k])
        self.add_tris(np.array(found), self.black, np.array(normals))

    @staticmethod
    def side(n, d, k):
        """The outline of side k of the solid between planes."""
        x = unit(np.cross(n[k], (0, 0, 1) if abs(n[k][2]) < 0.9 else (1, 0, 0)))
        y = np.cross(n[k], x)
        p = n[k] * d[k] + np.array([x + y, x - y, -x - y, y - x]) * 20000
        for j in range(len(n)):
            if j == k or not len(p):
                continue
            far = p @ n[j] - d[j]
            if (far <= 0).all():
                continue
            out = []
            for a, c, fa, fc in zip(p, np.roll(p, -1, 0), far, np.roll(far, -1)):
                if fa <= 0:
                    out.append(a)
                if fa < 0 < fc or fc < 0 < fa:
                    out.append(a + (c - a) * (fa / (fa - fc)))
            p = np.array(out)
        return p

    def props(self):
        body = self.bsp.games()["sprp"][2]
        count = struct.unpack_from("<i", body)[0]
        self.paths = paths = [body[4 + 128 * i:132 + 128 * i].split(b"\0")[0].decode() for i in range(count)]
        at = 4 + 128 * count
        at += 4 + 2 * struct.unpack_from("<i", body, at)[0]
        self.static = np.frombuffer(body, b.PROP, struct.unpack_from("<i", body, at)[0], at + 4)
        models = {}
        self.prop_verts = []
        for prop in self.static:
            path = paths[prop["type"]]
            if path not in models:
                models[path] = game.Model(self.files, path)
                if not models[path].good:
                    print(f"  no model {path}", flush=True)
            model = models[path]
            if not model.good:
                self.prop_verts.append(None)
                continue
            spin = turn(prop["angles"])
            verts, normals = model.verts @ spin + prop["at"], unit(model.normals @ spin)
            first = self.add_recs(verts[model.one], normals[model.one])
            self.prop_verts.append((first, model))
            skin = model.skins[min(prop["skin"], len(model.skins) - 1)]
            for kind in np.unique(model.kinds):
                material = self.material(model.materials[skin[kind]])
                if material is None or prop["flags"] & 0x10:
                    continue
                tri = model.faces[model.kinds == kind]
                self.add_tris(verts[tri], material, normals[tri].sum(1), model.uv[tri], first, 0, first + model.same[tri])

    def cubes(self):
        """The light on things that move, at the same spots the map had it."""
        leaves, index, cubes = self.bsp.array(b.LEAVES, b.LEAF), self.bsp.array(b.AMBIENT_AT_HDR, b.AMBIENT_INDEX), self.bsp.array(b.AMBIENT_HDR, b.AMBIENT_CUBE)
        at = np.zeros((len(cubes), 3))
        for leaf, i in zip(leaves, index):
            # Solid leaves point at the sample of a neighbour.
            if not leaf["contents"] & 1:
                pick = slice(i["first"], i["first"] + i["count"])
                at[pick] = leaf["mins"] + cubes["at"][pick] / 255 * (leaf["maxs"].astype(int) - leaf["mins"])
        self.cube_first = self.add_recs(np.repeat(at, 6, 0), np.tile(AXES, (len(cubes), 1)), kind=CUBE)

    def details(self):
        body = self.bsp.games().get("dprp", [0, 0, b""])[2]
        self.grass = np.zeros((0, 3))
        if not body:
            return
        at = 4 + 128 * struct.unpack_from("<i", body)[0]
        at += 4 + 32 * struct.unpack_from("<i", body, at)[0]
        count = struct.unpack_from("<i", body, at)[0]
        self.grass_at = at + 4
        self.grass = np.frombuffer(body, np.uint8, count * 52, at + 4).reshape(count, 52)[:, :12].copy().view("<f4")
        self.grass_first = self.add_recs(self.grass + [0, 0, 8], (0, 0, 1))

    def pack(self, path, lights, sky, samples=576, shadows=24, bounces=4):
        """Writes the scene for the baker and lets go of it here, to leave the memory to the baker."""
        tri, rec = ([np.concatenate(a) for a in zip(*rows)] for rows in (self.tris, self.recs))
        self.tris, self.recs = [], []
        arrays = dict(zip(("tri_v", "tri_mat", "tri_base", "tri_w", "tri_idx", "tri_uv", "tri_luv"), tri))
        arrays |= dict(zip(("rec_pos", "rec_flat", "rec_n", "rec_ds", "rec_dt", "rec_poly", "rec_kind", "rec_bump"), rec))
        write(path, arrays | {"mats": np.array(self.rows, MATERIAL), "texels": np.frombuffer(b"".join(self.texels) or b"\0", np.uint8), "lights": lights,
                              "poly": np.array(self.polys, "<i4"), "poly_v": np.concatenate(self.poly_v).astype("<f4"), "sky": sky.astype("<f4"),
                              "set": np.array([samples, shadows, bounces], "<i4")})

    def load(self, path):
        raw = np.fromfile(path, "<f4", self.count * 12).reshape(-1, 4, 3)
        return self.mend(raw, np.fromfile(path, np.uint8, offset=raw.nbytes).astype(bool))

    def mend(self, light, valid):
        """Points inside something solid take their light from the nearest open ones."""
        faces = self.bsp.array(b.FACES, b.FACE)
        for i in np.flatnonzero(self.first >= 0):
            w, h = faces[i]["size"] + 1
            pick = slice(self.first[i], self.first[i] + w * h)
            good = valid[pick].reshape(h, w)
            if good.all() or not good.any():
                continue
            grid = light[pick].reshape(h, w, 12).copy()
            grid[~good] = 0
            while not good.all():
                total, count = np.zeros_like(grid), np.zeros((h, w))
                for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0)):
                    ys, yd = slice(max(0, -dy), h - max(0, dy)), slice(max(0, dy), h - max(0, -dy))
                    xs, xd = slice(max(0, -dx), w - max(0, dx)), slice(max(0, dx), w - max(0, -dx))
                    total[yd, xd] += grid[ys, xs] * good[ys, xs, None]
                    count[yd, xd] += good[ys, xs]
                new = ~good & (count > 0)
                grid[new] = total[new] / count[new][:, None]
                good = good | new
            light[pick] = grid.reshape(-1, 4, 3)
        for first, model in filter(None, self.prop_verts):
            pick = slice(first, first + len(model.one))
            good = valid[pick]
            if good.all() or not good.any():
                continue
            spots, own = model.verts[model.one], light[pick]
            bad = np.flatnonzero(~good)
            for part in np.array_split(bad, len(bad) // 256 + 1):
                own[part] = own[good][((spots[part][:, None] - spots[good][None]) ** 2).sum(-1).argmin(1)]
        return light

    def store(self, layers, lights):
        """Writes the baked light into the map and returns its game lumps. layers is {style: light of every point}."""
        bsp = self.bsp
        faces, tex = bsp.array(b.FACES, b.FACE), bsp.array(b.TEXINFO, b.TEX)
        body, at = [], 0
        for i, f in enumerate(faces):
            f["styles"], f["light"] = 255, -1
            if self.first[i] < 0:
                continue
            w, h = f["size"] + 1
            pick = slice(self.first[i], self.first[i] + w * h)
            used = [s for s in layers if s == 0 or layers[s][pick, 0].max() > 0.004][:4]
            maps = [layers[s][pick] for s in used]
            sides = 4 if tex[f["tex"]]["flags"] & b.BUMP else 1
            # The averages stand before the light itself, last style first.
            body.append(b.pack_light(np.array([m[:, 0].mean(0) for m in maps[::-1]])).tobytes())
            at += 4 * len(used)
            f["light"] = at
            f["styles"][:len(used)] = used
            for m in maps:
                body.append(b.pack_light(m[:, :sides].transpose(1, 0, 2)).tobytes())
                at += w * h * 4 * sides
        bsp.lumps[b.LIGHTING_HDR], bsp.lumps[b.FACES_HDR] = b"".join(body), faces.tobytes()
        main = layers[0]
        cubes = bsp.array(b.AMBIENT_HDR, b.AMBIENT_CUBE)
        # These are stored 255 times smaller than a lightmap.
        cubes["cube"] = b.pack_light(main[self.cube_first:self.cube_first + 6 * len(cubes), 0] / 255).reshape(-1, 6, 4)
        bsp.lumps[b.AMBIENT_HDR], bsp.lumps[b.WORLDLIGHTS_HDR] = cubes.tobytes(), lights.tobytes()
        for low, high in ((b.LIGHTING, b.LIGHTING_HDR), (b.FACES, b.FACES_HDR), (b.AMBIENT, b.AMBIENT_HDR), (b.AMBIENT_AT, b.AMBIENT_AT_HDR), (b.WORLDLIGHTS, b.WORLDLIGHTS_HDR)):
            bsp.lumps[low] = bsp.lumps[high]
            bsp.same[low] = high
        for i, entry in enumerate(self.prop_verts):
            for name in (f"sp_{i}.vhv", f"sp_hdr_{i}.vhv"):
                if name in self.pak and entry:
                    self.pak[name] = self.paint(self.pak[name], main[entry[0]:entry[0] + len(entry[1].one), 0], entry[1])
        games = bsp.games()
        if len(self.grass):
            data = bytearray(games["dprp"][2])
            rows = np.frombuffer(data, np.uint8, len(self.grass) * 52, self.grass_at).reshape(-1, 52)
            rows[:, 28:32] = b.pack_light(main[self.grass_first:self.grass_first + len(rows), 0])
            rows[:, 36] = 0
            games["dprp"][2] = bytes(data)
            for name in {"dplt", "dplh"} & games.keys():
                games[name][2] = struct.pack("<i", 0)
        return games

    @staticmethod
    def paint(old, light, model):
        # The game doubles these, in gamma space.
        shade = np.round(np.clip(light, 0, None) ** (1 / 2.2) * 0.5 * 255)
        shade = (shade * 255 / np.maximum(shade.max(-1, keepdims=True), 255)).astype(np.uint8)
        colors = np.full((len(shade), 4), 255, np.uint8)
        colors[:, :3] = shade[:, ::-1]
        out = bytearray(old)
        assert struct.unpack_from("<i", old, 20)[0] == len(model.order), "the model changed since the map was made"
        for i, (_, ids) in enumerate(model.order):
            _, count, at = struct.unpack_from("<3I", old, 40 + 28 * i)
            assert count == len(ids)
            out[at:at + 4 * count] = colors[model.same[ids]].tobytes()
        return bytes(out)
