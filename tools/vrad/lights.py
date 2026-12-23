"""Light entities as the baker's lights and as the game's own list, which lights players and props that move."""
import numpy as np

from tools.vrad import bsp as b
from tools.vrad import scene

STEP = 1e-4


def color(text, scale=1.0):
    r = [float(v) for v in text.split()]
    r = r + [r[0]] * 2 if len(r) == 1 else r
    return (np.array(r[:3]) / 255) ** 2.2 * (r[3] / 255 if len(r) > 3 else 1) * scale


def number(entity, key, default=0.0):
    return float(entity.get(key) or default)


def aim(entity):
    """Where a spot or the sun shines. pitch, when set, stands in for the angle and counts upwards."""
    angles = scene.vector(entity.get("angles", "0 0 0"))
    pitch = number(entity, "pitch") or -angles[0]
    yaw = number(entity, "angle") or angles[1]
    p, y = np.radians(pitch), np.radians(yaw)
    return np.array([np.cos(y) * np.cos(p), np.sin(y) * np.cos(p), np.sin(p)])


def falloff(entity):
    """Constant, linear and quadratic parts, and what they do to the brightness, which is meant for 100 units away."""
    half, none = number(entity, "_fifty_percent_distance"), number(entity, "_zero_percent_distance")
    if half:
        # Twice as dim at half, 256 times at none, and 1 at the lamp.
        none = max(none, half * 1.01)
        q = (255 / none - 1 / half) / (none - half)
        return 1.0, max(1 / half - q * half, 0), max(q, 0), 1.0
    c, l, q = (number(entity, f"_{k}_attn") for k in ("constant", "linear", "quadratic"))
    if max(c, l, q) < STEP:
        c = 1.0
    return c, l, q, c + 100 * l + 10000 * q


def read(entities, size=3.0):
    """Every light by style: {style: rows of the baker}."""
    out = {0: []}
    for e in entities:
        kind = e["classname"]
        if kind not in ("light", "light_spot"):
            continue
        row = np.zeros((), scene.LIGHT)
        c, l, q, more = falloff(e)
        row["at"], row["c"], row["l"], row["q"], row["size"] = scene.vector(e["origin"]), c, l, q, number(e, "size", size)
        row["color"] = color(e["_light"]) * more
        if kind == "light_spot":
            inner, outer = number(e, "_inner_cone") or 10, number(e, "_cone")
            row["type"], row["to"], row["exponent"] = scene.SPOT, aim(e), number(e, "_exponent")
            row["inner"], row["outer"] = np.cos(np.radians(min(inner, 90))), np.cos(np.radians(min(max(outer, inner), 90)))
        out.setdefault(int(number(e, "style")), []).append(row)
    return {style: np.array(rows, scene.LIGHT) for style, rows in out.items()}


def sun(direction, shade, spread=0.01):
    row = np.zeros((), scene.LIGHT)
    row["type"], row["to"], row["color"], row["size"] = scene.SUN, direction, shade, spread
    return row


def world(bsp, layers, ambient):
    """The list the game itself reads. ambient is the mean light of the sky."""
    planes, nodes, leaves = bsp.array(b.PLANES, b.PLANE), bsp.array(b.NODES, b.NODE), bsp.array(b.LEAVES, b.LEAF)

    def cluster(at):
        n = 0
        while n >= 0:
            p = planes[nodes[n]["plane"]]
            n = int(nodes[n]["kids"][int(np.dot(p["n"], at) < p["d"])])
        return int(leaves[-1 - n]["cluster"])

    rows = []
    for style, lights in layers.items():
        for l in lights:
            row = np.zeros((), b.WORLDLIGHT)
            row["at"], row["color"], row["to"], row["style"] = l["at"], l["color"], l["to"], style
            row["type"] = {scene.POINT: 1, scene.SPOT: 2, scene.SUN: 3}[int(l["type"])]
            row["inner"], row["outer"], row["exponent"] = l["inner"], l["outer"], l["exponent"]
            row["c"], row["l"], row["q"] = l["c"], l["l"], l["q"]
            row["cluster"] = cluster(l["at"]) if l["type"] != scene.SUN else 0
            rows.append(row)
    row = np.zeros((), b.WORLDLIGHT)
    row["type"], row["color"] = 5, ambient
    return np.array([*rows, row], b.WORLDLIGHT)


def sky(shade, side=64):
    """Light of the sky as six squares: shade(directions) gives it for unit vectors."""
    k = (np.arange(side) + 0.5) / side * 2 - 1
    t, s = np.meshgrid(k, k, indexing="ij")
    one = np.ones_like(s)
    faces = [(one, s, t), (-one, s, t), (s, one, t), (s, -one, t), (s, t, one), (s, t, -one)]
    return np.stack([shade(scene.unit(np.stack(f, -1))) for f in faces])
