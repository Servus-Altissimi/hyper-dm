"""Light one can see: shafts where the sun falls through a gap with dust drifting in them, and cones under lamps."""
import numpy as np

from tools import vtf
from tools.model import Box, Mesh, write
from tools.puddles import floors, inside
from tools.vrad import bsp as b
from tools.vrad import lights, scene

HOME = "hyperdm/world"
MODEL = "sunshaft"
LENGTH, WIDTH = 384, 64
STEP = 32
CELL = 128
SIDE = 256
MATERIAL = f"""UnlitGeneric
{{
	"$basetexture" "{HOME}/shaft"
	"$detail" "{HOME}/dust"
	"$detailscale" "2"
	"$detailblendmode" "0"
	"$additive" "1"
	"$nocull" "1"
	"$model" "1"
	"$no_fullbright" "1"
	"Proxies"
	{{
		"TextureScroll" {{ "texturescrollvar" "$detailtexturetransform" "texturescrollrate" "0.012" "texturescrollangle" "60" }}
	}}
}}
"""


def build(made):
    """The one shaft every map uses: planes crossed along its length, bright where the light comes in."""
    materials, models = made / f"materials/{HOME}", made / "models/hyperdm"
    if (materials / "shaft.vtf").exists():
        return
    models.mkdir(parents=True, exist_ok=True)
    spots, normals, marks, faces = [], [], [], []
    for turn in np.arange(4) * np.pi / 4:
        across = np.array([0, np.cos(turn), np.sin(turn)]) * WIDTH / 2
        first = len(spots)
        for x, y in ((0, -1), (0, 1), (1, 1), (1, -1)):
            spots.append(np.array([x * LENGTH - 24, 0, 0]) + across * y)
            normals.append((0, -np.sin(turn), np.cos(turn)))
            marks.append(((y + 1) / 2, 1 - x))
        faces += [(first, first + 1, first + 2), (first, first + 2, first + 3)]
    mesh = Mesh("sunshaft", np.array(spots), np.array(normals), np.array(marks), np.array(faces))
    write(models, MODEL, [mesh], Box(np.array([1.0, 1.0, 1.0]), mass=1.0, surface="default"))
    rng = np.random.default_rng(5)
    x = np.linspace(-1, 1, SIDE)
    streak = np.convolve(np.pad(rng.random(SIDE), 12, "wrap"), np.hanning(25) / np.hanning(25).sum(), "valid")
    y = np.linspace(0, 1, SIDE)[:, None]
    body = np.clip(1 - x * x, 0, 1) ** 2 * (0.6 + 0.8 * streak) * np.clip(y * 4, 0, 1) * np.clip((1 - y) * 6, 0, 1) * (1 - 0.6 * y)
    vtf.write(materials / "shaft.vtf", np.repeat((np.clip(body, 0, 1) * 150).astype(np.uint8)[..., None], 3, 2))
    vtf.clamp(materials / "shaft.vtf")
    vtf.compress(materials / "shaft.vtf")
    dust = np.full((SIDE, SIDE), 0.36)
    for cy, cx, size, power in zip(*rng.integers(0, SIDE, (2, 130)), rng.uniform(0.6, 1.5, 130), rng.uniform(0.3, 1, 130)):
        dy, dx = np.ogrid[-4:5, -4:5]
        np.add.at(dust, ((cy + dy) % SIDE, (cx + dx) % SIDE), power * np.exp(-(dy * dy + dx * dx) / size ** 2))
    vtf.write(materials / "dust.vtf", np.repeat((np.clip(dust, 0, 1) * 255).astype(np.uint8)[..., None], 3, 2))
    vtf.compress(materials / "dust.vtf")
    (made / "materials/hyperdm/sunshaft.vmt").write_text(MATERIAL)


def hits(points, way, tris):
    """Whether each point sees a triangle along way. All rays are parallel, so triangles are sorted by where the rays pass."""
    x = scene.unit(np.cross(way, (0, 0, 1) if abs(way[2]) < 0.9 else (1, 0, 0)))
    y = np.cross(way, x)
    flat, deep = tris @ np.stack([x, y], 1), tris @ way
    p, d = points @ np.stack([x, y], 1), points @ way
    low, high = np.floor(flat.min(1) / CELL).astype(int), np.floor(flat.max(1) / CELL).astype(int)
    cells = np.floor(p / CELL).astype(int)
    out = np.zeros(len(points), bool)
    for cell in np.unique(cells, axis=0):
        mine = np.flatnonzero((cells == cell).all(1))
        near = np.flatnonzero(((low <= cell) & (high >= cell)).all(1))
        if not len(near):
            continue
        a, e, f = flat[near, 0], flat[near, 1] - flat[near, 0], flat[near, 2] - flat[near, 0]
        area = e[:, 0] * f[:, 1] - e[:, 1] * f[:, 0]
        good = abs(area) > 1e-6
        near, a, e, f, area = near[good], a[good], e[good], f[good], area[good]
        r = p[mine][:, None] - a
        u, v = (r[..., 0] * f[:, 1] - r[..., 1] * f[:, 0]) / area, (r[..., 1] * e[:, 0] - r[..., 0] * e[:, 1]) / area
        far = deep[near, 0] + u * (deep[near, 1] - deep[near, 0]) + v * (deep[near, 2] - deep[near, 0]) - d[mine][:, None]
        out[mine] = ((u >= 0) & (v >= 0) & (u + v <= 1) & (far > 1)).any(1)
    return out


def solid(world):
    v, kind = (np.concatenate([t[k] for t in world.tris]) for k in (0, 1))
    flags = np.array([int(r["flags"]) for r in world.rows])[kind]
    return v[flags & scene.SOLID > 0].astype(float)


def beams(bsp, world, towards, color, most):
    """Shafts over patches of sun on floors that have a roof above them."""
    points = []
    for z, group in floors(bsp).items():
        for _, outline in group:
            low, high = (np.ceil(k / STEP).astype(int) for k in (outline.min(0), outline.max(0)))
            s, t = np.meshgrid(np.arange(low[0], high[0] + 1), np.arange(low[1], high[1] + 1))
            grid = np.stack([s.ravel(), t.ravel()], 1)
            grid = grid[inside(grid * STEP, outline)]
            points += [(x, y, z) for x, y in grid]
    if not points or not most:
        return []
    points = np.array(sorted(set(points)), float)
    at, tris = points * [STEP, STEP, 1] + [0, 0, 2], solid(world)
    lit = np.flatnonzero(~hits(at, -towards, tris))
    lit = lit[hits(at[lit], np.array([0, 0, 1.0]), tris)]
    left, patches = {tuple(points[i]): i for i in lit}, []
    while left:
        queue, patch = [left.popitem()], []
        while queue:
            (x, y, z), i = queue.pop()
            patch.append(at[i])
            for key in ((x + 1, y, z), (x - 1, y, z), (x, y + 1, z), (x, y - 1, z)):
                if key in left:
                    queue.append((key, left.pop(key)))
        if len(patch) >= 2:
            patches.append(np.array(patch))
    out = []
    for patch in sorted(patches, key=len, reverse=True):
        # Long patches get a shaft for every piece of about a shaft's width.
        axis = np.linalg.svd(patch - patch.mean(0), full_matrices=False)[2][0]
        along = (patch - patch.mean(0)) @ axis
        for part in np.array_split(np.argsort(along), int(np.clip(np.ptp(along) // 150, 1, 4))):
            piece = patch[part]
            wide = float(np.clip(np.linalg.norm(np.ptp(piece, 0)) + STEP, 60, 120))
            out.append((piece.mean(0), wide))
    picked = []
    for middle, wide in out:
        # Past the edge of a roof a shaft would stand in the open sky.
        along = middle - towards * LENGTH * wide / WIDTH * 0.3
        if len(picked) < most and hits(along[None], np.array([0, 0, 1.0]), tris)[0] and all(np.linalg.norm(middle - m) > 130 for m, _ in picked):
            picked.append((middle, wide))
    up = -towards
    angles = f"{-np.degrees(np.arcsin(up[2])):.1f} {np.degrees(np.arctan2(up[1], up[0])):.1f} 0"
    return [{"classname": "prop_dynamic", "model": f"models/hyperdm/{MODEL}.mdl", "origin": " ".join(f"{v:.1f}" for v in middle), "angles": angles, "modelscale": f"{wide / WIDTH:.2f}",
             "solid": "0", "disableshadows": "1", "rendermode": "5", "renderamt": "255", "rendercolor": " ".join(str(int(v)) for v in color)} for middle, wide in picked]


def cones(entities, most):
    """A visible cone for lamps that shine down and have none."""
    have = [scene.vector(e["origin"]) for e in entities if e["classname"] == "point_spotlight"]
    out = []
    for e in sorted((e for e in entities if e["classname"] == "light_spot"), key=lambda e: -float(e["_light"].split()[3])):
        at = scene.vector(e["origin"])
        if len(out) == most or lights.aim(e)[2] > -0.8 or any(np.linalg.norm(at - h) < 160 for h in have):
            continue
        have.append(at)
        out.append({"classname": "point_spotlight", "origin": e["origin"], "angles": "90 0 0", "spawnflags": "3", "spotlightlength": "260", "spotlightwidth": "60",
                    "rendercolor": " ".join(e["_light"].split()[:3]), "renderamt": "110", "HDRColorScale": ".5"})
    return out
