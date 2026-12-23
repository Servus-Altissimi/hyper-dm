"""Reflections: the map's cubemaps, seen again in the new light."""
import struct

import numpy as np

from tools import vtf
from tools.vrad import bsp as b
from tools.vrad import scene

# Forward, right and up of each picture, then the quarter turns that lay it down the way the game stores it, mirrored.
VIEWS = [((1, 0, 0), (0, -1, 0), (0, 0, 1), 3), ((-1, 0, 0), (0, 1, 0), (0, 0, 1), 1), ((0, 1, 0), (1, 0, 0), (0, 0, 1), 2),
         ((0, -1, 0), (-1, 0, 0), (0, 0, 1), 0), ((0, 0, 1), (1, 0, 0), (0, -1, 0), 2), ((0, 0, -1), (1, 0, 0), (0, 1, 0), 0)]
# The game's own cubemaps are this much darker than what stands around them.
DIM = 0.7
FLOATS = 24


def cameras(at, side):
    out = []
    for ahead, right, up, _ in VIEWS:
        c = np.zeros((), scene.CAMERA)
        c["at"], c["ahead"], c["right"], c["up"], c["w"], c["h"], c["samples"] = at, ahead, right, up, side, side, 16
        out.append(c)
    return out


def shoot(bsp, pak, name, see):
    """New bodies for the cubemap textures of the map. see(cameras) returns pictures."""
    spots = bsp.array(b.CUBEMAPS, b.CUBEMAP)["at"]
    folder, out = f"materials/maps/{name}/", {}
    middle = spots[np.linalg.norm(spots - np.median(spots, 0), axis=1).argmin()] if len(spots) else None
    seen = see([c for at in spots for c in cameras(at, 32)]) if len(spots) else []
    for i, at in enumerate(spots):
        sides = [np.rot90(p[..., :3] * DIM, v[3])[:, ::-1] for p, v in zip(seen[6 * i:6 * i + 6], VIEWS)]
        stems = [f"c{at[0]}_{at[1]}_{at[2]}"] + (["cubemapdefault"] if at is middle or (at == middle).all() else [])
        for stem in stems:
            for end in (".vtf", ".hdr.vtf"):
                if folder + stem + end in pak:
                    out[folder + stem + end] = fill(pak[folder + stem + end], sides)
    return out


def fill(old, sides):
    w, h = struct.unpack_from("<HH", old, 16)
    kind, mips = struct.unpack_from("<iB", old, 52)
    sizes = [(max(1, w >> i), max(1, h >> i)) for i in range(mips)]
    count = 7
    start = len(old) - count * sum(vtf.mip_size(kind, *s) for s in sizes)
    if start != struct.unpack_from("<I", old, 12)[0]:
        count = 6
        start = len(old) - count * sum(vtf.mip_size(kind, *s) for s in sizes)
    # The seventh picture is a leftover of old cards.
    levels = [np.array([*sides, sides[4]][:count])]
    while levels[0].shape[1] > w:
        levels = [half(levels[0])]
    while len(levels) < mips:
        levels.append(half(levels[-1]))
    return old[:start] + b"".join(encode(p, kind) for level in reversed(levels) for p in level)


def half(p):
    n, h, w, c = p.shape
    return p.reshape(n, h // 2, 2, w // 2, 2, c).mean((2, 4))


def encode(p, kind):
    if kind == FLOATS:
        return np.concatenate([np.minimum(p, 60), np.ones((*p.shape[:2], 1))], 2).astype("<f2").tobytes()
    cells = vtf.blocks((np.clip(p, 0, 1) ** (1 / 2.2) * 255).astype(np.uint8))
    color = vtf.dxt_color(cells)
    if kind == 15:
        color = np.concatenate([vtf.dxt_alpha(np.full(cells.shape[:2], 255.0, np.float32)), color], 1)
    return color.tobytes()
