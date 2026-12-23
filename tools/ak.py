"""The AK47 of the Half-Life 2 beta, from Improved HL2 Beta Weapons."""
import shutil
import wave
from pathlib import Path

import numpy as np

from tools import vtf

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "run/workshop/extracted/3044279242"
FOLDERS = ("materials/models/beta/weapons/v_ar1", "materials/models/beta/weapons/w_ar1")
SOUNDS = {"ak_fire": "ar1_fire1", "ak_out": "magout", "ak_in": "magin"}
LIGHT = 1.3
VIEW = f'''"VertexLitGeneric"
{{
	"$basetexture" "models/beta/weapons/v_ar1/texture1"
	"$bumpmap" "models/beta/weapons/v_ar1/texture1_normal"
	"$color2" "[ {LIGHT} {LIGHT} {LIGHT} ]"
	"$nocull" "1"
	"$phong" "1"
	"$phongexponent" "45"
	"$phongboost" "2"
	"$phongfresnelranges" "[.2 1 4]"
}}
'''


def mono(path, out):
    """Sounds with two channels do not fade with distance."""
    with wave.open(str(path)) as f:
        channels, rate = f.getnchannels(), f.getframerate()
        sound = np.frombuffer(f.readframes(f.getnframes()), "<i2").reshape(-1, channels).mean(1)
    with wave.open(str(out), "wb") as f:
        f.setparams((1, 2, rate, 0, "NONE", ""))
        f.writeframes(sound.astype("<i2").tobytes())


def bumps(path, out):
    """Its normal map comes raw and without smaller copies, so nothing later could shrink it."""
    raw = np.frombuffer(path.read_bytes()[-(1024 * 1024 * 4):], np.uint8).reshape(256, 4, 256, 4, 4)
    vtf.write(out, raw.mean((1, 3))[..., [2, 1, 0, 3]].astype(np.uint8))


def build(pack):
    models, sounds = pack / "models/hyperdm", pack / "sound/weapons/hyperdm"
    for folder in (models, sounds, *(pack / name for name in FOLDERS)):
        folder.mkdir(parents=True, exist_ok=True)
    for ours, theirs in (("v_ak", "v_ar1"), ("w_ak", "w_ar1")):
        for path in (SOURCE / "models/beta/weapons").glob(f"{theirs}.*"):
            if path.name.endswith((".mdl", ".vvd", ".phy", ".dx90.vtx")):
                shutil.copyfile(path, models / path.name.replace(theirs, ours))
    for path in ("v_ar1/texture1.vtf", "w_ar1/w_ar1.vtf", "w_ar1/w_ar1.vmt"):
        shutil.copyfile(SOURCE / "materials/models/beta/weapons" / path, pack / "materials/models/beta/weapons" / path)
    bumps(SOURCE / FOLDERS[0] / "texture1_normal.vtf", pack / FOLDERS[0] / "texture1_normal.vtf")
    (pack / FOLDERS[0] / "texture1.vmt").write_text(VIEW)
    for ours, theirs in SOUNDS.items():
        mono(SOURCE / f"sound/weapons/beta/ar1/{theirs}.wav", sounds / f"{ours}.wav")
