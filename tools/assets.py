import numpy as np
from pathlib import Path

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


GRADES = {
    "clarity": dict(contrast=0.12, saturation=1.1, lift=0.02),
    "hyper": dict(contrast=0.3, saturation=1.25, lift=0.01, shadows=(-0.02, 0.02, 0.06), highlights=(0.05, 0.025, -0.02)),
    "blackout": dict(contrast=0.2, saturation=0.55, gain=0.8, shadows=(-0.02, 0.0, 0.07), highlights=(-0.03, 0.0, 0.05)),
    "citadel": dict(contrast=0.25, saturation=1.2, shadows=(0.03, 0.0, -0.03), highlights=(0.09, 0.04, -0.04)),
    "frozen": dict(contrast=0.1, saturation=0.6, lift=0.05, shadows=(-0.02, 0.03, 0.09), highlights=(0.0, 0.04, 0.1)),
}


def lut(name, settings, out_dir):
    axis = np.linspace(0.0, 1.0, SIZE)
    b, g, r = np.meshgrid(axis, axis, axis, indexing="ij")
    rgb = np.stack([r, g, b], axis=-1)
    data = (grade(rgb, **settings) * 255.0 + 0.5).astype(np.uint8)
    path = out_dir / f"hyperdm_{name}.raw"
    path.write_bytes(data.reshape(-1, 3).tobytes())
    return path


def build(only=None):
    out = ADDON / "materials/correction"
    out.mkdir(parents=True, exist_ok=True)
    made = []
    for name, settings in GRADES.items():
        if only and name not in only:
            continue
        made.append(lut(name, settings, out))
    return made


def downloads():
    files = []
    for folder in ("materials", "models", "particles", "sound"):
        base = ADDON / folder
        if base.exists():
            files += sorted(p.relative_to(ADDON).as_posix() for p in base.rglob("*") if p.is_file())
    return files


def res(files):
    body = "".join(f'\t"{f}"\t"file"\n' for f in files)
    return '"resources"\n{\n' + body + "}\n"
