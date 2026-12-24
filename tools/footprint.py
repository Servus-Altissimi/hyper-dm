"""The wet print of a boot, drawn on the floor as a sprite.

    python3 -m tools.footprint         write it into run/pack
"""
import numpy as np

from tools import vtf

NAME = "materials/sprites/hyperdm_print"
WIDE, TALL = 32, 64
MATERIAL = """Sprite
{
	"$basetexture" "sprites/hyperdm_print"
	"$spriteorientation" "oriented"
	"$spriteorigin" "[ 0.50 0.50 ]"
	"$translucent" "1"
}
"""


def shape():
    """A sole with a waist and a heel apart from it, with a few bars across."""
    y, x = np.meshgrid(np.linspace(-1, 1, TALL), np.linspace(-1, 1, WIDE), indexing="ij")
    sole, heel = np.hypot(x / 0.72, (y + 0.32) / 0.6), np.hypot(x / 0.56, (y - 0.66) / 0.28)
    wet = np.clip((1 - np.minimum(sole, heel)) * 6, 0, 1)
    return wet * np.where(np.sin(y * 26) > 0.75, 0.45, 1)


def build(pack):
    image = np.zeros((TALL, WIDE, 4), np.uint8)
    image[..., 3] = shape() * 200
    vtf.write(pack / f"{NAME}.vtf", image)
    (pack / f"{NAME}.vmt").write_text(MATERIAL)


if __name__ == "__main__":
    from tools.pack import PACK
    build(PACK)
