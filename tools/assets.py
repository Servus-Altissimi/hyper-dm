import numpy as np
from pathlib import Path

from tools import vtf

ROOT = Path(__file__).resolve().parent.parent
ADDON = ROOT / "addon"
SIZE = 32


def grade(rgb, contrast=0.0, saturation=1.0, lift=0.0, gain=1.0, shadows=(0, 0, 0), highlights=(0, 0, 0)):
    out = np.clip(rgb * gain + lift, 0.0, 1.0)
    out = out + contrast * (out * out * (3.0 - 2.0 * out) - out)
    luma = out @ np.array([0.2126, 0.7152, 0.0722])
    out = luma[..., None] + (out - luma[..., None]) * saturation
    weight = luma[..., None]
    out = out + np.array(shadows) * (1.0 - weight) + np.array(highlights) * weight
    return np.clip(out, 0.0, 1.0)


def finish(rgb):
    """Lighter dark corners, softer highlights, more colour where there is little, warm lights and cool shadows, and a contrast curve."""
    weights = np.array([0.299, 0.587, 0.114])
    grey = (rgb @ weights)[..., None]
    out = rgb * (1 + 0.5 * np.clip(1 - grey * 2.2, 0, 1) ** 2)
    top = np.clip((grey - 0.6) / 0.4, 0, 1)
    out = np.clip(out * (1 - 0.18 * top * top * (3 - 2 * top)), 0, 1)
    grey = (out @ weights)[..., None]
    most, least = out.max(-1, keepdims=True), out.min(-1, keepdims=True)
    out = grey + (out - grey) * (1 + 0.14 * (1 - (most - least) / (most + 0.05)))
    warm = np.clip(grey * 1.6, 0, 1)
    out = np.clip(out + 0.1 * (np.array([-0.012, 0.004, 0.014]) * (1 - warm) + np.array([0.05, 0.02, -0.035]) * warm), 0, 1)
    return out + 0.2 * (out * out * (3 - 2 * out) - out)


GRADES = {
    # The maps have their own light, so this only ties it together.
    "lume": dict(contrast=0.12, saturation=1.04, lift=0.006, shadows=(-0.01, 0.008, 0.02), highlights=(0.02, 0.01, -0.012)),
}


def lut(name, settings, out_dir):
    axis = np.linspace(0.0, 1.0, SIZE)
    b, g, r = np.meshgrid(axis, axis, axis, indexing="ij")
    rgb = np.stack([r, g, b], axis=-1)
    data = (finish(grade(rgb, **settings)) * 255.0 + 0.5).astype(np.uint8)
    path = out_dir / f"hyperdm_{name}.raw"
    path.write_bytes(data.reshape(-1, 3).tobytes())
    return path


def vignette(out_dir):
    """The plain picture for players without the pack: only darker edges, from a shader the game has itself."""
    side = np.linspace(-0.5, 0.5, 256)
    light = 1 - 0.14 * 2 * (side[:, None] ** 2 + side[None, :] ** 2)
    noise = np.random.default_rng(1).random((256, 256)) - 0.5
    image = np.full((256, 256, 4), 255, np.uint8)
    image[..., :3] = np.clip(light * 255 + noise, 0, 255).round()[..., None]
    out_dir.mkdir(parents=True, exist_ok=True)
    vtf.write(out_dir / "picture.vtf", image, mips=False)
    vtf.clamp(out_dir / "picture.vtf")
    path = out_dir / "picture.vmt"
    path.write_text('"Modulate"\n{\n\t"$basetexture" "hyperdm/screen2/picture"\n\t"$ignorez" "1"\n\t"$nofog" "1"\n}\n')
    return path


def build(only=None):
    out = ADDON / "materials/correction"
    out.mkdir(parents=True, exist_ok=True)
    made = []
    for name, settings in GRADES.items():
        if only and name not in only:
            continue
        made.append(lut(name, settings, out))
    if not only or "vignette" in only:
        made.append(vignette(ADDON / "materials/hyperdm/screen2"))
    return made


def downloads():
    files = []
    for folder in ("materials", "models", "particles", "sound"):
        base = ADDON / folder
        if base.exists():
            files += sorted(p.relative_to(ADDON).as_posix() for p in base.rglob("*") if p.is_file())
    # Without these a stock client does not know the slots of the new guns.
    return files + sorted(p.relative_to(ADDON).as_posix() for p in (ADDON / "scripts").glob("*.txt"))


def res(files):
    """A map's list of what its players download besides the map."""
    body = "".join(f'\t"{f}"\t"file"\n' for f in files)
    return '"resources"\n{\n' + body + "}\n"
