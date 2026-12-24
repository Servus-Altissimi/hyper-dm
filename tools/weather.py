"""Large stains and streaks in the baked light of walls and floors, so that repeats of a picture do not look alike."""
import numpy as np
from scipy import ndimage

from tools.vrad import bsp as b

SIDE = 64
# Units from one blotch to the next, up walls and along the floor, and how much of the light each layer takes at most.
LAYERS = [((420, 420, 520), 0.26), ((150, 150, 210), 0.16), ((70, 70, 460), 0.12)]
CUBES = [ndimage.gaussian_filter(np.random.default_rng(i).standard_normal((SIDE,) * 3), 0.6, mode="wrap") for i in range(len(LAYERS))]


def dirt(points):
    """How much light is left at each point, from about half to all of it."""
    left = np.ones(len(points))
    for cube, (size, most) in zip(CUBES, LAYERS):
        level = ndimage.map_coordinates(cube, (points / size).T, order=1, mode="grid-wrap") / cube.std()
        left *= 1 - most * np.clip(level * 0.5 + 0.35, 0, 1)
    return left


def stain(bsp):
    """Dims the light of every flat surface but the sky and water, in place. LDR and HDR light are the same here."""
    faces, tex, planes = bsp.array(b.FACES_HDR, b.FACE), bsp.array(b.TEXINFO, b.TEX), bsp.array(b.PLANES, b.PLANE)
    light = np.frombuffer(bsp.lumps[b.LIGHTING_HDR], np.uint8).reshape(-1, 4).copy()
    done = np.zeros(len(light), bool)
    for f in faces:
        info = tex[f["tex"]]
        if f["light"] < 0 or f["disp"] >= 0 or info["flags"] & (b.SKY | b.SKY2D | b.NODRAW | b.NOLIGHT):
            continue
        w, h = f["size"] + 1
        plane = planes[f["plane"]]
        s, t = np.meshgrid(np.arange(w), np.arange(h))
        at = np.stack([s.ravel() + f["mins"][0] - info["lm"][0, 3], t.ravel() + f["mins"][1] - info["lm"][1, 3], np.full(w * h, plane["d"])], 1)
        left = dirt(at @ np.linalg.inv(np.stack([info["lm"][0, :3], info["lm"][1, :3], plane["n"]])).T)
        sets = (f["styles"] != 255).sum() * (4 if info["flags"] & b.BUMP else 1)
        rows = slice(f["light"] // 4, f["light"] // 4 + w * h * sets)
        if done[rows].any():
            continue
        done[rows] = True
        light[rows, :3] = np.round(light[rows, :3] * np.tile(left, sets)[:, None])
    for lump in (b.LIGHTING, b.LIGHTING_HDR):
        bsp.lumps[lump] = light.tobytes()
    return done.mean()
