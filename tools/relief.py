"""Relief for flat walls and floors: normal maps made from their own pictures, and materials in the map that use them."""
import re
import struct

import numpy as np

from tools import vtf, world
from tools.vrad import bsp as b
from tools.vrad import game

SIDE = 512
HOME = "hyperdm/world"
# Players keep the first file they got under a name, so relief that changes needs a new folder.
BUMPS = "hyperdm/walls"
SHADERS = ("lightmappedgeneric", "worldvertextransition")
# How deep a surface looks, and how much of that is coarse shape instead of grain.
DEPTH = {"brick": (2.6, 0.7), "tile": (1.5, 0.7), "metal": (1.6, 0.6), "metalpanel": (1.6, 0.6), "metalvent": (1.6, 0.6), "wood": (1.8, 0.5), "plaster": (1.7, 0.45),
         "dirt": (2.8, 0.5), "mud": (2.8, 0.5), "gravel": (3.0, 0.5), "grass": (2.4, 0.4)}
PLAIN = 2.2, 0.55
# Painted fronts of houses: their few marks would show the repeat, so they keep hardly more than grain.
PAINTED = ("building_template/",)
PAINT = 0.7, 0.2
# Pictures whose edges differ by this much more than their neighbouring rows get flat ones, this many pixels wide.
SEAM, MARGIN = 2.0, 10
# Fine grain over the picture, for walls seen from up close: how often it repeats per repeat of the picture, and how strong it is.
GRAIN = {"metal": (5.3, 0.6), "wood": (4.3, 0.7), "ground": (5.7, 0.8), "concrete": (3.7, 0.75)}
# Surfaces with less than this many square units in a map stay as they are.
LEAST = 40_000
# Below this much a picture of half the size does.
MUCH = 400_000


def blur(a, size):
    """Gaussian blur that wraps around, the way the texture does."""
    y, x = np.fft.fftfreq(a.shape[0])[:, None], np.fft.fftfreq(a.shape[1])[None, :]
    return np.real(np.fft.ifft2(np.fft.fft2(a) * np.exp(-2 * (np.pi * size) ** 2 * (x * x + y * y))))


def normals(picture, depth, coarse):
    """A normal map, uint8 RGB, from a colour picture: what is darker than its surroundings lies deeper."""
    grey = blur(picture[..., :3].astype(float) @ [0.299, 0.587, 0.114] / 255, 0.6)
    fine, wide = grey - blur(grey, 3), blur(grey, 1.5) - blur(grey, 24)
    fine, wide = (np.tanh(a / max(a.std() * 2.5, 0.012)) * min(1, a.std() / 0.02) for a in (fine, wide))
    height = depth * ((1 - coarse) * fine + coarse * 2 * wide)
    for axis in (0, 1):
        step = abs(np.diff(grey, axis=axis, append=grey.take([0], axis)))
        if step.take(-1, axis).mean() > SEAM * step.mean():
            from_edge = np.minimum(np.arange(grey.shape[axis]), np.arange(grey.shape[axis])[::-1]) / MARGIN
            height *= np.clip(from_edge, 0, 1).reshape((-1, 1) if axis == 0 else (1, -1))
    slope = [(np.roll(height, 1, k) - np.roll(height, -1, k)) / 2 for k in (1, 0)]
    out = np.stack([*slope, np.ones_like(height)], -1)
    out /= np.linalg.norm(out, axis=-1, keepdims=True)
    return np.clip(out * 127.5 + 128, 0, 255).astype(np.uint8)


def fit(picture, side):
    while max(picture.shape[:2]) > side:
        h, w = picture.shape[:2]
        picture = picture.astype(np.float32).reshape(h // 2, 2, w // 2, 2, -1).mean((1, 3))
    return picture


def wide(path):
    return max(struct.unpack_from("<HH", path.read_bytes(), 16))


def build(files, picture, surface, out, side):
    data = files.read(f"materials/{picture}.vtf")
    image = data and game.texture(data, 4096)
    if image is None or min(image.shape[:2]) < 32:
        return False
    vtf.write(out, normals(fit(image, side), *(PAINT if picture.lower().startswith(PAINTED) else DEPTH.get(surface, PLAIN))))
    vtf.compress(out)
    return True


def grains(made):
    for name in GRAIN:
        path = made / f"materials/{HOME}/grain_{name}.vtf"
        if not path.exists():
            vtf.write(path, np.repeat(world.detail("ground" if name == "concrete" else name)[..., None], 3, 2), world.FADE)
            vtf.compress(path)


def dress(bsp, files, made):
    """Gives the map's flat materials relief. Returns its new materials; made is the folder with the normal maps, which the maps share."""
    faces, tex, data, names = bsp.array(b.FACES, b.FACE), bsp.array(b.TEXINFO, b.TEX), bsp.array(b.TEXDATA, b.DATA), bsp.names()
    look, out = game.Materials(files), {}
    lit = (tex["flags"][faces["tex"]] & (b.SKY | b.SKY2D | b.NODRAW | b.NOLIGHT)) == 0
    area = np.bincount(data["name"][tex["data"][faces["tex"][lit]]], faces["area"][lit], len(names))
    new = list(names)
    for i in np.flatnonzero(area > LEAST):
        name = names[i].lower().replace("\\", "/")
        shader, keys = look.read(name)
        if shader not in SHADERS or keys.keys() & {"$bumpmap", "$envmap", "$ssbump"} or "1" in (keys.get("$translucent"), keys.get("$alphatest"), keys.get("$selfillum")):
            continue
        own = {}
        for key, bump in (("$basetexture", "$bumpmap"), ("$basetexture2", "$bumpmap2")):
            if key in keys:
                picture = re.sub("/+", "/", keys[key].removesuffix(".vtf").replace("\\", "/"))
                path = f"{BUMPS}/{picture.replace('/', '_')}_n"
                target = made / f"materials/{path}.vtf"
                side = SIDE if area[i] > MUCH else SIDE // 2
                if target.exists() and wide(target) >= side or build(files, picture, keys.get("$surfaceprop"), target, side):
                    own[bump] = path
        if "$bumpmap" not in own:
            continue
        grain = world.SURFACES.get(keys.get("$surfaceprop"), "concrete").replace("tile", "concrete")
        scale, blend = GRAIN[grain]
        own |= {"$detail": f"{HOME}/grain_{grain}", "$detailscale": scale, "$detailblendfactor": blend, "$detailblendmode": 0}
        new[i] = f"{HOME}/{name}"
        out[f"materials/{new[i]}.vmt"] = ('patch\n{\n\tinclude "materials/%s.vmt"\n\tinsert\n\t{\n%s\t}\n}\n' % (name, "".join(f'\t\t"{k}" "{v}"\n' for k, v in own.items()))).encode()
    dressed = np.array([a != c for a, c in zip(names, new)])
    tex["flags"][dressed[data["name"][tex["data"]]] & ((tex["flags"] & b.NOLIGHT) == 0)] |= b.BUMP
    bsp.lumps[b.TEXINFO] = tex.tobytes()
    bsp.set_names(new)
    return out
