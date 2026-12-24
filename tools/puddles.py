"""Puddles on the floors of a map: overlays that mirror the room, seen from where each one lies.

    python3 -m tools.puddles           move those cut off by a curb in the baked maps, and write where they lie for the script
"""
import struct
from pathlib import Path

import numpy as np

from tools import vtf
from tools.vrad import bsp as b
from tools.vrad import cubemap

SHAPES = 3
SIDE = 256
MIRROR = 64
OVERLAY = np.dtype([("id", "<i4"), ("tex", "<i2"), ("count", "<u2"), ("faces", "<64i4"), ("u", "<2f4"), ("v", "<2f4"), ("corners", "<(4,3)f4"), ("at", "<3f4"), ("up", "<3f4")])
HOME = "hyperdm/world"
ROOT = Path(__file__).resolve().parent.parent
TARGET = ROOT / "addon/scripts/vscripts/hyperdm_puddles.nut"
# The part of an overlay that is under water.
WET = 0.65
# How far water stays from the edge of a floor.
EDGE = 3.0
MATERIAL = """LightmappedGeneric
{
	"$basetexture" "%s/puddle%d"
	"$translucent" "1"
	"$envmap" "%s/%s"
	"$envmaptint" "[ %.2f %.2f %.2f ]"
	"$fresnelreflection" "0.5"
	"$surfaceprop" "water"
}
"""


def shape(seed):
    """Dark water with a damp rim. The alpha is how wet the floor is."""
    rng = np.random.default_rng(seed + 11)
    y, x = np.meshgrid(*[np.linspace(-1, 1, SIDE)] * 2, indexing="ij")
    f = np.fft.fftfreq(SIDE) * SIDE
    r = np.hypot(*np.meshgrid(f, f))
    r[0, 0] = 1
    noise = np.real(np.fft.ifft2(np.fft.fft2(rng.standard_normal((SIDE, SIDE))) / r ** 1.9 * (r > 0.5)))
    level = 0.62 - np.hypot(x, y) + 0.2 * noise / noise.std()
    fade = np.clip((1 - np.maximum(abs(x), abs(y))) * 8, 0, 1)
    wet = (0.38 * np.clip((level + 0.16) / 0.2, 0, 1) + 0.5 * np.clip(level / 0.05, 0, 1)) * fade
    out = np.zeros((SIDE, SIDE, 4), np.uint8)
    out[..., :3] = 20, 22, 24
    out[..., 3] = np.clip(wet, 0, 1) * 255
    return out


# Where each shape has water, from -1 to 1.
WATER = [np.argwhere(shape(i)[2::4, 2::4, 3] > 4)[:, ::-1] * 8 / SIDE - 1 + 5 / SIDE for i in range(SHAPES)]


def textures(made):
    for i in range(SHAPES):
        path = made / f"materials/{HOME}/puddle{i}.vtf"
        if not path.exists():
            vtf.write(path, shape(i))
            vtf.clamp(path)
            vtf.compress(path)


def floors(bsp):
    """Flat floors by height: {height: [(face, outline)]}."""
    faces, tex, world = bsp.array(b.FACES, b.FACE), bsp.array(b.TEXINFO, b.TEX), bsp.array(b.MODELS, b.MODEL)[0]
    edges, surf, verts, planes = bsp.array(b.EDGES, "<2u2"), bsp.array(b.SURFEDGES, "<i4"), bsp.array(b.VERTS, "<3f4"), bsp.array(b.PLANES, b.PLANE)
    out = {}
    for i in range(world["face"], world["face"] + world["faces"]):
        f = faces[i]
        if f["disp"] >= 0 or tex[f["tex"]]["flags"] & (b.SKY | b.SKY2D | b.NODRAW | b.NOLIGHT | 0x10 | 8):
            continue
        if planes[f["plane"]]["n"][2] < 0.999:
            continue
        points = verts[[edges[abs(e)][int(e < 0)] for e in surf[f["edge"]:f["edge"] + f["edges"]]]]
        out.setdefault(round(float(points[0, 2]), 1), []).append((i, points[:, :2]))
    return out


def inside(points, outline):
    a, c = outline, np.roll(outline, -1, 0)
    side = (c[:, 0] - a[:, 0])[None] * (points[:, 1:2] - a[:, 1]) - (c[:, 1] - a[:, 1])[None] * (points[:, :1] - a[:, 0])
    return (side >= -0.01).all(1) | (side <= 0.01).all(1)


def beneath(at, half, across, kind, level):
    """The faces of a floor under a puddle, or None when water would be cut off at the edge of that floor."""
    x, y = WATER[kind].T * half[:, None] + np.sign(WATER[kind].T) * EDGE
    points = at[:2] + x[:, None] * across + y[:, None] * np.array([-across[1], across[0]])
    dry, faces = np.ones(len(points), bool), []
    low, high = points.min(0), points.max(0)
    for face, outline in level:
        if (outline.max(0) < low).any() or (outline.min(0) > high).any():
            continue
        hit = inside(points, outline)
        dry &= ~hit
        if hit.any():
            faces.append(face)
    return None if dry.any() or len(faces) > 64 else faces


def spots(bsp, count, seed, away=()):
    """Places for puddles that lie on floor almost to their edges: (middle, half width, half depth, turn, faces)."""
    rng, found, choices, levels = np.random.default_rng(seed), [], [], floors(bsp)
    for z, group in levels.items():
        for face, outline in group:
            size = np.ptp(outline, 0)
            choices.append((size.prod(), z, outline.min(0), size))
    weight = np.array([c[0] for c in choices])
    for _ in range(count * 150):
        if len(found) == count:
            break
        _, z, low, size = choices[rng.choice(len(choices), p=weight / weight.sum())]
        at, half, angle = low + rng.random(2) * size, rng.uniform(80, 180) * np.array([1, rng.uniform(0.6, 0.95)]), rng.uniform(0, 2 * np.pi)
        spot = np.array([*at, z])
        if any(np.linalg.norm(spot - f[0]) < 480 for f in found) or any(np.linalg.norm(spot - a) < 40 for a in away):
            continue
        across = np.array([np.cos(angle), np.sin(angle)])
        faces = beneath(spot, half, across, len(found) % SHAPES, levels[z])
        if faces:
            found.append((spot, half, across, faces))
    return found


def lay(bsp, name, found, tint=(1.5, 1.5, 1.5)):
    """Adds the overlays to the map. Returns their materials."""
    tex, data, names = bsp.array(b.TEXINFO, b.TEX), bsp.array(b.TEXDATA, b.DATA), bsp.names()
    old, out = np.frombuffer(bsp.lumps[b.OVERLAYS], OVERLAY), {}
    rows, more, datas = np.zeros(len(found), OVERLAY), np.zeros(len(found), b.TEX), np.zeros(len(found), b.DATA)
    first = int(old["id"].max(initial=0)) + 1000
    for i, (at, half, across, faces) in enumerate(found):
        path = f"{HOME}/wet/{name}_{i}"
        out[f"materials/{path}.vmt"] = (MATERIAL % (HOME, i % SHAPES, f"{HOME}/wet", f"{name}_{i}_see", *tint)).encode()
        datas[i] = ((0.02, 0.02, 0.02), len(names), SIDE, SIDE, SIDE, SIDE)
        names.append(path)
        more[i]["data"] = len(data) + i
        row = rows[i]
        row["id"], row["tex"], row["count"], row["faces"][:len(faces)] = first + i, len(tex) + i, len(faces), faces
        row["u"], row["v"], row["at"], row["up"] = (0, 1), (0, 1), at, (0, 0, 1)
        row["corners"][:, :2] = np.array([(-1, -1), (-1, 1), (1, 1), (1, -1)]) * half
        row["corners"][:2, 2] = across
    bsp.lumps[b.OVERLAYS] = old.tobytes() + rows.tobytes()
    if bsp.lumps[b.FADES]:
        bsp.lumps[b.FADES] += struct.pack("<2f", -1, 0) * len(found)
    bsp.lumps[b.TEXINFO], bsp.lumps[b.TEXDATA] = np.concatenate([tex, more]).tobytes(), np.concatenate([data, datas]).tobytes()
    bsp.set_names(names)
    return out


def settle(bsp):
    """Moves puddles that are cut off to the nearest place where they fit, and shrinks them only as far as they must. Returns how many."""
    rows, levels, moved = np.frombuffer(bsp.lumps[b.OVERLAYS], OVERLAY).copy(), floors(bsp), 0
    steps = sorted(((x, y) for x in range(-160, 161, 8) for y in range(-160, 161, 8)), key=lambda s: np.hypot(*s))
    for i, row in enumerate(ours(bsp, rows)):
        r, level = rows[row], levels[round(float(rows[row]["at"][2]), 1)]
        half, across = abs(r["corners"][0, :2]), r["corners"][:2, 2].copy()
        tries = ((size, step) for size in (1.0, 0.85, 0.7, 0.55, 0.4) for step in steps)
        for size, step in tries:
            faces = beneath(r["at"][:2] + step, half * size, across, i % SHAPES, level)
            if faces:
                break
        else:
            raise ValueError(f"no room for the puddle at {r['at']}")
        moved += size < 1 or step != (0, 0)
        r["at"][:2] += step
        r["corners"][:, :2] *= size
        r["count"], r["faces"][:len(faces)] = len(faces), faces
    bsp.lumps[b.OVERLAYS] = rows.tobytes()
    return moved


def mirrors(name, found, see):
    """The picture each puddle reflects. see(cameras) returns pictures. The game takes these only as floats while it draws in HDR."""
    seen, out = see([c for at, *_ in found for c in cubemap.cameras(at + [0, 0, 20], MIRROR)]) if found else [], {}
    for i in range(len(found)):
        # Rounding to few digits packs the floats much smaller.
        sides = [np.rot90(rounded(p[..., :3]), v[3])[:, ::-1] for p, v in zip(seen[6 * i:6 * i + 6], cubemap.VIEWS)]
        for end, kind in ((".vtf", 13), (".hdr.vtf", cubemap.FLOATS)):
            out[f"materials/{HOME}/wet/{name}_{i}_see{end}"] = cubemap.fill(blank(kind), sides)
    return out


def rounded(a, bits=5):
    part, power = np.frexp(a)
    return np.ldexp(np.round(part * 2 ** bits) / 2 ** bits, power)


def blank(kind):
    """An empty cubemap texture."""
    mips = MIRROR.bit_length()
    head = struct.pack("<4s3I2HI2H4x3f4xfiBiBBH", b"VTF\0", 7, 2, 80, MIRROR, MIRROR, 0x400C, 1, 0, 0.5, 0.5, 0.5, 1.0, kind, mips, -1, 0, 0, 1)
    return head.ljust(80, b"\0") + bytes(7 * sum(vtf.mip_size(kind, MIRROR >> i, MIRROR >> i) for i in range(mips)))


def ours(bsp, rows):
    """Which overlays are puddles."""
    tex, data, names = bsp.array(b.TEXINFO, b.TEX), bsp.array(b.TEXDATA, b.DATA), bsp.names()
    return [i for i, r in enumerate(rows) if names[data[tex[r["tex"]]["data"]]["name"]].startswith(f"{HOME}/wet/")]


def listed(bsp):
    """The puddles in a baked map: [(middle, half width, half depth, turn in degrees)]."""
    rows = np.frombuffer(bsp.lumps[b.OVERLAYS], OVERLAY)
    rows = rows[ours(bsp, rows)]
    return [(r["at"], *(abs(r["corners"][0, :2]) * WET), np.degrees(np.arctan2(r["corners"][1, 2], r["corners"][0, 2]))) for r in rows]


def main():
    maps = {}
    for path in sorted((ROOT / "run/maps").glob("dm_*.bsp")):
        bsp = b.Bsp(path)
        if moved := settle(bsp):
            bsp.write(path, bsp.games())
        maps[path.stem[3:]] = listed(bsp)
        print(f"{path.stem}: moved {moved} of {len(maps[path.stem[3:]])}", flush=True)
    blocks = []
    for name, found in maps.items():
        rows = ",\n".join(f"\t\t[Vector({at[0]:.0f}, {at[1]:.0f}, {at[2]:.0f}), {wide:.0f}, {deep:.0f}, {turn:.0f}]" for at, wide, deep, turn in found)
        if found:
            blocks.append(f"\t{name} = [\n{rows}\n\t]")
    TARGET.write_text("// Written by python3 -m tools.puddles.\n::HyperPuddles <- {\n" + ",\n".join(blocks) + "\n}\n")


if __name__ == "__main__":
    main()
