"""Light shafts through the openings of a map, the way Valve sets them: one of its own models at every window, widening
into the room and hardly brighter than the air. The server places them, so nobody has to download a map again.

    python3 -m tools.shafts            write the list for the script
"""
import numpy as np

from tools import light
from tools.puddles import floors, inside
from tools.vrad import bsp as b
from tools.vrad import game, lights, scene

TARGET = light.ROOT / "addon/scripts/vscripts/hyperdm_windows.nut"
STEP, STRIDE = 16, 12
CELL = 128
REACH = 1000
# A shaft may be this much wider than its window to come closer to the floor.
STRETCH = 1.4
# Widths at the window and lengths of the models that the game ships.
MODELS = [(64, 128), (64, 256), (128, 128), (128, 256), (128, 384), (128, 512), (256, 384), (256, 512)]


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


def solid(world):
    v, kind = (np.concatenate([t[k] for t in world.tris]) for k in (0, 1))
    flags = np.array([int(r["flags"]) for r in world.rows])[kind]
    return v[flags & scene.SOLID > 0].astype(float)


def place(found, towards):
    """Shafts for the openings that are windows: [(model, scale, origin)]. An opening as wide as a street is the edge of a roof."""
    side, out = scene.unit(np.cross(towards, (0, 0, 1.0))), []
    for gate, far in found:
        across = gate @ side
        wide, long = np.ptp(across) + STEP, float(np.median(far))
        if len(gate) < 6 or wide > 420 or long < 90:
            continue
        for part in np.array_split(np.argsort(across), max(1, round(wide / 150))):
            width = np.ptp(across[part]) + STEP
            _, scale, model = min((abs(np.log(length * width / w / long)) + abs(np.log(width / w)) / 2, width / w * np.clip(long * w / length / width, 1, STRETCH), f"{w}x{length}") for w, length in MODELS)
            out.append((model, scale, gate[part].mean(0)))
    return out


def main():
    lines = []
    for name, look in light.LOOKS.items():
        bsp = b.Bsp(light.GAME / f"hl2mp/maps/dm_{name}.bsp")
        world = scene.Scene(bsp, game.Files(light.CLIENT, bsp.pak()), look.glow)
        towards = lights.aim({"pitch": look.aim[0], "angles": f"0 {look.aim[1]} 0"})
        found = openings(bsp, world, towards)
        shafts = place(found, towards)
        print(f"{name}: {len(found)} openings, {len(shafts)} shafts", flush=True)
        if not shafts:
            continue
        up = -towards
        angles = f"QAngle({np.degrees(np.arccos(up[2])):.1f}, {np.degrees(np.arctan2(up[1], up[0])):.1f}, 0)"
        rows = ",\n".join(f"\t\t\t[\"{model}\", {scale:.2f}, Vector({at[0]:.0f}, {at[1]:.0f}, {at[2]:.0f})]" for model, scale, at in shafts)
        lines.append(f"\t{name} = {{\n\t\tangles = {angles},\n\t\tcolor = [{', '.join(str(c) for c in look.sun)}],\n\t\tplaces = [\n{rows}\n\t\t]\n\t}}")
    TARGET.write_text("// Written by python3 -m tools.shafts.\n::HyperWindows <- {\n" + ",\n".join(lines) + "\n};\n")


if __name__ == "__main__":
    main()
