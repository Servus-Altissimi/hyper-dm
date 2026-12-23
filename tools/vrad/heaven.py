"""Paints a sky: the picture the player sees, and the light that falls out of it."""
import struct

import numpy as np

from tools import vtf
from tools.vrad import scene

SIDE = 512
# Direction of a point on each picture, for s to the right and t up, the way the game draws them.
SIDES = {"rt": lambda s, t, o: (o, -s, t), "lf": lambda s, t, o: (-o, s, t), "bk": lambda s, t, o: (s, o, t),
         "ft": lambda s, t, o: (-s, -o, t), "up": lambda s, t, o: (-t, -s, o), "dn": lambda s, t, o: (t, -s, -o)}


def noise(p, seed):
    """Smooth noise from 0 to 1 at 2D points."""
    grid = np.random.default_rng(seed).random((256, 256))
    cell = np.floor(p).astype(int)
    f = p - cell
    f = f * f * (3 - 2 * f)
    x, y = cell[..., 0] & 255, cell[..., 1] & 255
    right, down = (x + 1) & 255, (y + 1) & 255
    top = grid[y, x] * (1 - f[..., 0]) + grid[y, right] * f[..., 0]
    low = grid[down, x] * (1 - f[..., 0]) + grid[down, right] * f[..., 0]
    return top * (1 - f[..., 1]) + low * f[..., 1]


def cloud(d, seed):
    """Thickness of the cloud layer, seen on a flat ceiling far above."""
    p = d[..., :2] / (np.maximum(d[..., 2:], 0) + 0.12) * 1.6
    p = p + 0.7 * np.stack([noise(p * 1.7 + 9, seed + 7), noise(p * 1.7 + 31, seed + 8)], -1)
    return sum(noise(p * 2.0 ** k + 17 * k, seed + k) / 2 ** (k + 1) for k in range(6)) / (1 - 1 / 64)


def paint(d, top, low, lamp, glow, disk=0.02, cover=0.5, clouds=(0.1, 0.1, 0.1), stars=0.0, seed=1):
    """Linear colour of the sky in direction d. lamp points at the sun or moon, whose colour is glow."""
    up = d[..., 2:]
    rise = np.clip(up, 0, 1) ** 0.45
    out = np.array(low) * (1 - rise) + np.array(top) * rise
    near = np.clip(d @ np.asarray(lamp), -1, 1)[..., None]
    halo = 0.10 * np.exp((near - 1) * 14) + 0.35 * np.exp((near - 1) * 160)
    thick = np.clip((cloud(d, seed)[..., None] - (0.62 - 0.35 * cover)) / 0.3, 0, 1) * np.clip(up * 9 + 0.35, 0, 1)
    if stars:
        rng = np.random.default_rng(seed + 50)
        spots = scene.unit(rng.normal(size=(1400, 3)))
        power = rng.random(1400) ** 5
        flat = d.reshape(-1, 3)
        shine = np.zeros(len(flat))
        for part in np.array_split(np.arange(len(flat)), max(1, len(flat) // 20000)):
            shine[part] = (np.clip((flat[part] @ spots.T - 0.999993) / 0.000007, 0, 1) * power).max(1)
        out = out + stars * shine.reshape(*d.shape[:-1], 1) * np.clip(up * 4, 0, 1) * (1 - thick)
    disc = np.clip((near - np.cos(disk)) / (1 - np.cos(disk)) * 6, 0, 1)
    lit = np.array(clouds) + np.array(glow) * (0.06 + 0.5 * np.exp((near - 1) * 9))
    # Thin edges of a cloud glow, its thick middle does not.
    lit = lit * (1.25 - 0.6 * thick)
    out = out + np.array(glow) * halo
    out = out + np.array(glow) * disc * 3
    return out * (1 - 0.92 * thick) + lit * 0.92 * thick


def files(name, look):
    """The six pictures and their materials, as files of the map."""
    out = {}
    k = (np.arange(SIDE) + 0.5) / SIDE * 2 - 1
    s, t = np.meshgrid(k, -k)
    grain = np.random.default_rng(3).random((SIDE, SIDE, 1)) - 0.5
    for end, way in SIDES.items():
        side = SIDE if end != "dn" else 16
        step = SIDE // side
        d = scene.unit(np.stack(way(s, t, np.ones_like(s)), -1))[::step, ::step]
        image = np.clip(paint(d, **look), 0, 1) ** (1 / 2.2) * 255 + grain[::step, ::step] * 2.5
        out[f"materials/skybox/{name}{end}.vtf"] = picture(np.clip(image, 0, 255).astype(np.uint8))
        out[f"materials/skybox/{name}{end}.vmt"] = (f'"UnlitGeneric"\n{{\n\t"$basetexture" "skybox/{name}{end}"\n\t"$nofog" "1"\n\t"$ignorez" "1"\n}}\n').encode()
    return out


def picture(rgb):
    """A DXT1 texture without mips, clamped at the edges."""
    h, w = rgb.shape[:2]
    # Clamped both ways, no mips, no detail levels.
    flags = 0x4 | 0x8 | 0x100 | 0x200
    head = struct.pack("<4s3I2HI2H4x3f4xfiBi2BH", b"VTF\0", 7, 2, 80, w, h, flags, 1, 0, 0.1, 0.1, 0.1, 1.0, 13, 1, -1, 0, 0, 1)
    return head.ljust(80, b"\0") + dxt1(rgb)


def dxt1(rgb):
    h, w = rgb.shape[:2]
    cells = rgb.reshape(h // 4, 4, w // 4, 4, 3).transpose(0, 2, 1, 3, 4).reshape(-1, 16, 3).astype(np.float32)
    return vtf.dxt_color(cells).tobytes()
