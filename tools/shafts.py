"""Light shafts through the openings of a map, the way Valve sets them: one of its own models at every window, widening
into the room and hardly brighter than the air. The server places them, so nobody has to download a map again.

    python3 -m tools.shafts            write the list for the script
"""
import numpy as np
from scipy import ndimage

from tools import light
from tools.puddles import floors, inside
from tools.vrad import bsp as b
from tools.vrad import game, lights, scene

TARGET = light.ROOT / "addon/scripts/vscripts/hyperdm_windows.nut"
STEP = 8
CELL = 128
REACH = 1000
# The openings whose light looked right in the game, seen by eye. The search also finds gaps between beams and other places in the open.
GOOD = {
    "lockdown": [(-2712, 1663, 165), (-2712, 2431, 165), (-2712, 2751, 165)],
    "powerhouse": [(558, 292, 253), (555, -148, 246), (556, -511, 224), (555, 3, 251), (557, 443, 243), (1101, -926, 264), (1099, -785, 266)],
    "steamlab": [(-1587, 1719, 1264), (-1588, 1912, 1303), (-1586, 2039, 1244)],
}
# Cells of the grid that a patch of sun has at least and at most.
SMALL, LARGE = 20, 6000
# How far the edge of an opening may be off a plane, and the space between two openings.
FLAT, NEAR = 14, 56
WIDEST = 360
OUTSIDE = 24
# A shaft may be this much wider than its window to come closer to the floor.
STRETCH = 1.4
# Widths at the window and lengths of the models that the game ships.
MODELS = [(64, 128), (64, 256), (128, 128), (128, 256), (128, 384), (128, 512), (256, 384), (256, 512)]


def meets(points, way, tris):
    """How far along way each point meets a triangle, or infinity. All rays are parallel, so triangles are sorted by where the rays pass."""
    x = scene.unit(np.cross(way, (0, 0, 1) if abs(way[2]) < 0.9 else (1, 0, 0)))
    y = np.cross(way, x)
    flat, deep = tris @ np.stack([x, y], 1), tris @ way
    p, d = points @ np.stack([x, y], 1), points @ way
    low, high = np.floor(flat.min(1) / CELL).astype(int), np.floor(flat.max(1) / CELL).astype(int)
    cells = np.floor(p / CELL).astype(int)
    out = np.full(len(points), np.inf)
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
        out[mine] = np.where((u >= 0) & (v >= 0) & (u + v <= 1) & (far > 1), far, np.inf).min(1, initial=np.inf)
    return out


def solid(world):
    v, kind = (np.concatenate([t[k] for t in world.tris]) for k in (0, 1))
    flags = np.array([int(r["flags"]) for r in world.rows])[kind]
    return v[flags & scene.SOLID > 0].astype(float)


def openings(bsp, world, towards):
    """Where sun that reaches a roofed floor comes in: [(points on the opening, how far they are from the floor)]."""
    points = set()
    for z, group in floors(bsp).items():
        for _, outline in group:
            low, high = (np.ceil(k / STEP).astype(int) for k in (outline.min(0), outline.max(0)))
            s, t = np.meshgrid(np.arange(low[0], high[0] + 1), np.arange(low[1], high[1] + 1))
            grid = np.stack([s.ravel(), t.ravel()], 1) * STEP
            points |= {(x, y, z) for x, y in grid[inside(grid, outline)]}
    at, tris, up = np.array(sorted(points), float) + [0, 0, 2], solid(world), np.array([0, 0, 1.0])
    at = at[hits(at, up, tris)]
    at = at[~hits(at, -towards, tris)]
    # Walks each ray up to where nothing covers it any more.
    far, inner = np.full(len(at), np.inf), np.ones(len(at), bool)
    for d in np.arange(STRIDE, REACH, STRIDE):
        rows = np.flatnonzero(inner)
        if not len(rows):
            break
        out = rows[~hits(at[rows] - towards * d, up, tris)]
        far[out], inner[out] = d, False
    at, far = at[~inner], far[~inner]
    gates, left, found = at - towards * far[:, None], set(range(len(at))), []
    while left:
        queue, group = [left.pop()], []
        while queue:
            i = queue.pop()
            group.append(i)
            rest = np.array(sorted(left), int)
            near = rest[np.linalg.norm(gates[rest] - gates[i], axis=1) < 2.2 * STEP] if len(rest) else rest
            left -= set(near.tolist())
            queue += near.tolist()
        found.append((gates[group], far[group]))
    return found


def frame(points):
    """The flat opening whose edge the points are on: (centre, normal), or None when they are not on one."""
    for _ in range(4):
        middle = np.median(points, 0)
        _, _, axes = np.linalg.svd(points - points.mean(0), full_matrices=False)
        off = abs((points - middle) @ axes[2])
        if off.max() < FLAT:
            break
        points = points[off <= max(FLAT, np.quantile(off, 0.8))]
        if len(points) < 8:
            return None
    else:
        return None
    flat = (points - middle) @ axes[:2].T
    sides = np.unique(np.floor(np.degrees(np.arctan2(*flat.T)) / 45))
    return ((points.min(0) + points.max(0)) / 2, axes[2]) if len(sides) >= 5 else None


def openings(bsp, world, towards):
    """Where the sun on a floor comes in: [(centre of the opening, its width, how far it is from the floor)].

    The rays that just miss a patch of sun end on the frame that shaped it.
    """
    tris, side, found = solid(world), scene.unit(np.cross(towards, (0, 0, 1.0))), []
    for z, group in floors(bsp).items():
        cells = set()
        for _, outline in group:
            low, high = (np.ceil(k / STEP).astype(int) for k in (outline.min(0), outline.max(0)))
            s, t = np.meshgrid(np.arange(low[0], high[0] + 1), np.arange(low[1], high[1] + 1))
            grid = np.stack([s.ravel(), t.ravel()], 1)
            cells |= set(map(tuple, grid[inside(grid * STEP, outline)]))
        if not cells:
            continue
        cells = np.array(sorted(cells))
        at = np.column_stack([cells * STEP, np.full(len(cells), z + 2.0)])
        far = meets(at, -towards, tris)
        corner = cells.min(0) - 3
        size = cells.max(0) - corner + 4
        lit, depth = np.zeros(size, bool), np.full(size, np.nan)
        lit[tuple((cells - corner).T)] = np.isinf(far)
        depth[tuple((cells - corner).T)] = np.where(np.isinf(far), np.nan, far)
        # The bars of a window do not part its patch.
        labels, count = ndimage.label(ndimage.binary_closing(lit, np.ones((3, 3))), np.ones((3, 3)))
        for n in range(1, count + 1):
            patch = labels == n
            if not SMALL <= patch.sum() <= LARGE:
                continue
            rim = ndimage.binary_dilation(patch, np.ones((3, 3))) & ~patch & np.isfinite(depth)
            rows = np.argwhere(rim)
            if len(rows) < 8:
                continue
            edge = np.column_stack([(rows + corner) * STEP, np.full(len(rows), z + 2.0)]) - towards * depth[rim][:, None]
            if not (flat := frame(edge)):
                continue
            middle = np.append((np.argwhere(patch).mean(0) + corner) * STEP, z)
            # Where the middle ray of the patch crosses the opening.
            slant = towards @ flat[1]
            if abs(slant) < 0.15:
                continue
            long = (middle - flat[0]) @ flat[1] / slant
            across = ((np.argwhere(patch) + corner) * STEP) @ side[:2]
            if 90 <= long <= REACH:
                found.append((middle - towards * long, np.ptp(across) + STEP, long))
    found.sort(key=lambda one: -one[1])
    # One opening can light several floors.
    return [one for i, one in enumerate(found) if all(np.linalg.norm(one[0] - other[0]) > NEAR for other in found[:i])]


def place(found, towards):
    """Shafts for the openings: [(model, scale, origin)]. Each starts a little outside, so that its end does not show."""
    out = []
    for middle, wide, long in found:
        if wide > WIDEST:
            continue
        long += OUTSIDE
        _, scale, model = min((abs(np.log(long * w / length / wide)) + abs(np.log(wide / w)) / 2, wide / w * np.clip(long * w / length / wide, 1, STRETCH), f"{w}x{length}") for w, length in MODELS)
        out.append((model, scale, middle - towards * OUTSIDE))
    return out


def main():
    lines = []
    for name, good in GOOD.items():
        look = light.LOOKS[name]
        bsp = b.Bsp(light.GAME / f"hl2mp/maps/dm_{name}.bsp")
        world = scene.Scene(bsp, game.Files(light.CLIENT, bsp.pak()), look.glow)
        towards = lights.aim({"pitch": look.aim[0], "angles": f"0 {look.aim[1]} 0"})
        found = openings(bsp, world, towards)
        shafts = place([one for one in found if any(np.linalg.norm(one[0] - at) < 4 for at in good)], towards)
        print(f"{name}: {len(found)} openings, {len(shafts)} of {len(good)} good ones", flush=True)
        up = -towards
        angles = f"QAngle({np.degrees(np.arccos(up[2])):.1f}, {np.degrees(np.arctan2(up[1], up[0])):.1f}, 0)"
        rows = ",\n".join(f"\t\t\t[\"{model}\", {scale:.2f}, Vector({at[0]:.0f}, {at[1]:.0f}, {at[2]:.0f})]" for model, scale, at in shafts)
        lines.append(f"\t{name} = {{\n\t\tangles = {angles},\n\t\tcolor = [{', '.join(str(c) for c in look.sun)}],\n\t\tplaces = [\n{rows}\n\t\t]\n\t}}")
    TARGET.write_text("// Written by python3 -m tools.shafts.\n::HyperWindows <- {\n" + ",\n".join(lines) + "\n};\n")


if __name__ == "__main__":
    main()
