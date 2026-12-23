import lzma
import os
import re
import struct
from pathlib import Path

import numpy as np

from tools import vpk, vtf

GAME = Path(os.environ.get("HL2DM", Path.home() / "servers/hl2dm"))
SIDE = 512
STAIN_SIDE = 1024
# Grain with fewer waves than this per repeat shows up as a grid on a wall.
COARSE = 20
FADE = 0.6
SHADERS = re.compile(r'^\s*"?(lightmappedgeneric|worldvertextransition)"?\s*$', re.I | re.M)
KEEP = re.compile(r"^materials/(tools|decals|overlays|effects|glass|dev|models|cable)/")

# scale is how often the detail repeats per repeat of the base texture; below 1 it breaks up the base's own tiling.
DETAILS = {
    "concrete": dict(texture="stain", scale=0.37, blend=0.9),
    "tile": dict(texture="stain", scale=0.37, blend=0.5),
    "metal": dict(scale=6.1, blend=0.6),
    "wood": dict(scale=4.3, blend=0.7),
    "ground": dict(scale=6.7, blend=0.9),
}
SURFACES = {
    "tile": "tile", "metal": "metal", "metalpanel": "metal", "metalgrate": "metal", "metalvent": "metal", "wood": "wood", "wood_panel": "wood",
    "dirt": "ground", "mud": "ground", "gravel": "ground", "grass": "ground", "sand": "ground",
}
SHINE = 1.7


def noise(rng, power, stretch=(1.0, 1.0), side=SIDE, low=COARSE):
    """Tiling noise with a 1/f^power spectrum above low waves per repeat, normalised to unit deviation."""
    f = np.fft.fftfreq(side) * side
    radius = np.hypot(f[None, :] * stretch[0], f[:, None] * stretch[1])
    radius[0, 0] = 1.0
    spectrum = np.fft.fft2(rng.standard_normal((side, side))) / radius ** power
    spectrum *= 1 - np.exp(-((radius / low) ** 4))
    spectrum[0, 0] = 0.0
    out = np.real(np.fft.ifft2(spectrum))
    return out / out.std()


def relief(height):
    """Lights a height map from the upper left, so grain reads as depth."""
    slope = height - np.roll(height, (2, 2), (0, 1))
    return slope / slope.std()


def detail(name):
    rng = np.random.default_rng(sum(map(ord, name)))
    if name == "metal":
        out = 0.55 * noise(rng, 0.35, (0.12, 1.6)) + 0.5 * relief(noise(rng, 1.1)) + 0.35 * noise(rng, 1.4)
    elif name == "wood":
        out = 0.9 * noise(rng, 0.7, (2.2, 0.08)) + 0.35 * relief(noise(rng, 0.9, (1.6, 0.15)))
    elif name == "ground":
        out = 0.9 * relief(noise(rng, 1.0)) + 0.5 * noise(rng, 1.2)
    else:
        big = dict(side=STAIN_SIDE, low=1)
        out = 0.75 * noise(rng, 1.5, **big) + 0.4 * noise(rng, 1.6, (1.0, 0.25), **big) + 0.55 * relief(noise(rng, 1.0, **big))
    out -= out.mean()
    return np.clip(128 + 30 * out / out.std(), 20, 236).astype(np.uint8)


def lump(data, index):
    offset, length = struct.unpack_from("<ii", data, 8 + index * 16)
    out = data[offset:offset + length]
    if out[:4] != b"LZMA":
        return out
    size, packed = struct.unpack_from("<II", out, 4)
    return lzma.LZMADecompressor(lzma.FORMAT_ALONE).decompress(out[12:17] + struct.pack("<Q", size) + out[17:17 + packed])


def materials(maps):
    names = set()
    for path in maps:
        for raw in lump(path.read_bytes(), 43).split(b"\0"):
            name = raw.decode("latin1").lower()
            if name.startswith("maps/"):
                name = re.sub(r"(_-?\d+){3}$", "", name.split("/", 2)[2])
            if name:
                names.add(f"materials/{name}.vmt")
    return names


def brighten(match):
    tint = [min(1.0, float(v) * SHINE) for v in re.findall(r"[\d.]+", match[2])]
    return f'{match[1]}"[ {" ".join(f"{v:.2f}" for v in tint)} ]"'


def sharpen(text):
    """A world material with our detail layer and stronger reflections, or None when it should stay stock."""
    text = text.replace("\r", "")
    shader = SHADERS.search(text)
    if not shader or re.search(r"\$(translucent|alphatest|decal|selfillum)", text, re.I):
        return None
    surface = re.search(r'\$surfaceprop"?\s+"?(\w+)', text, re.I)
    name = SURFACES.get(surface[1].lower() if surface else "", "concrete")
    settings = DETAILS[name]
    text = re.sub(r'^\s*"?\$detail\w*"?\s.*\n?', "", text, flags=re.I | re.M)
    text = re.sub(r'("?\$envmaptint"?\s+)"([^"]*)"', brighten, text, flags=re.I)
    at = text.index("{", shader.end() if "{" not in shader[0] else shader.start()) + 1
    layer = f'\n\t"$detail" "hyperdm/detail_{settings.get("texture", name)}"\n\t"$detailscale" {settings["scale"]}\n\t"$detailblendfactor" {settings["blend"]}\n\t"$detailblendmode" 0'
    return text[:at] + layer + text[at:]


def build(pack):
    for name in sorted({d.get("texture", name) for name, d in DETAILS.items()}):
        out = pack / f"materials/hyperdm/detail_{name}.vtf"
        vtf.write(out, np.repeat(detail(name)[..., None], 3, 2), 1.0 if name == "stain" else FADE)
    wanted = {m for m in materials(sorted((GAME / "hl2mp/maps").glob("dm_*.bsp"))) if not KEEP.match(m)}
    done = 0
    for directory in sorted(GAME.glob("hl2*/*_dir.vpk")):
        for path, body in vpk.read(directory, wanted.__contains__):
            text = sharpen(body.decode("latin1"))
            if text is None or (pack / path).exists():
                continue
            (pack / path).parent.mkdir(parents=True, exist_ok=True)
            (pack / path).write_text(text, encoding="latin1")
            done += 1
    return done
