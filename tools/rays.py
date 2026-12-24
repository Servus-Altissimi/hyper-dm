"""The pictures along the beams of the great guns: a streaked glow and two strands wound around a core.

    python3 -m tools.rays         write them into run/pack
"""
import numpy as np

from tools import vtf

NAME = "materials/sprites/hyperdm_beam"
WIDE, LONG = 64, 256
MATERIAL = """Sprite
{
	"$basetexture" "%s"
	"$spriteorientation" "vp_parallel"
	"$spriteorigin" "[ 0.50 0.50 ]"
}
"""


def noise(across, along, seed):
    """Smooth noise from -1 to 1 that repeats along the beam, in patches of the given share of the picture."""
    rng = np.random.default_rng(seed)
    y, x = np.meshgrid(np.fft.fftfreq(LONG) * along * LONG, np.fft.fftfreq(WIDE) * across * WIDE, indexing="ij")
    out = np.real(np.fft.ifft2(np.fft.fft2(rng.standard_normal((LONG, WIDE))) * np.exp(-(x ** 2 + y ** 2) * 2)))
    return out / abs(out).max()


def pictures():
    y, x = np.meshgrid(np.arange(LONG) / LONG, np.linspace(-1, 1, WIDE), indexing="ij")
    edge = np.clip(1 - x ** 2, 0, 1)
    bent = x + 0.22 * noise(2, 0.12, 1)
    streaks = np.clip(noise(0.07, 0.5, 2) * 1.6, 0, 1)
    ray = edge ** 2 * (0.45 * np.exp(-(bent / 0.28) ** 2) + 0.3 * np.exp(-(x / 0.55) ** 2) + 0.9 * streaks * np.exp(-(x / 0.6) ** 2))
    coil = np.zeros_like(x)
    for strand in (0, np.pi):
        turn = y * 2 * np.pi * 3 + strand
        near = 0.5 + 0.5 * np.cos(turn)
        away = x - 0.72 * np.sin(turn)
        # Seen from the side, a strand is steep where it passes the core and thin at the turns.
        slope = np.hypot(1, 1.6 * np.cos(turn))
        coil += (0.25 + 0.75 * near) * (np.exp(-(away / slope / 0.055) ** 2) + 0.3 * np.exp(-(away / slope / 0.16) ** 2))
    return {"ray": ray, "coil": coil * np.clip(edge * 4, 0, 1)}


def build(pack):
    for name, picture in pictures().items():
        image = np.full((LONG, WIDE, 4), 255, np.uint8)
        image[..., :3] = (np.clip(picture, 0, 1) * 255)[..., None]
        path = pack / f"{NAME}_{name}"
        path.parent.mkdir(parents=True, exist_ok=True)
        vtf.write(path.with_suffix(".vtf"), image)
        path.with_suffix(".vmt").write_text(MATERIAL % f"{NAME}_{name}".removeprefix("materials/"))


if __name__ == "__main__":
    from tools.pack import PACK
    build(PACK)
