"""The AK's picture in the weapon menu, for a game without the pack: drawn over the one the game has for the gun whose name it borrows.

It only counts from inside a map, whose files go before the game's.
"""
import tempfile
import xml.etree.ElementTree as ET
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter, ImageOps

from tools import hud, logo, vtf

# Where scripts/weapon_cubemap.txt of the game looks, plain and picked.
SHEET, SPOT, SIZE = 256, (128, 128), (128, 64)
SHEETS = {"w_icons1": 0, "w_icons1b": 5}


def picture(glow):
    big = Image.new("L", (SIZE[0] * 4, SIZE[1] * 4))
    drawn = logo.draw(ET.parse(hud.ART / "gun_ak.svg").getroot(), 1020, 340)
    box = drawn.getbbox()
    drawn = drawn.crop(box)
    drawn.thumbnail((big.width - 48, big.height - 48), Image.LANCZOS)
    # The drawing is ink on paper.
    page = Image.new("RGBA", drawn.size, "white")
    page.alpha_composite(drawn)
    big.paste(ImageOps.invert(page.convert("L")), ((big.width - drawn.width) // 2, (big.height - drawn.height) // 2))
    lines = big
    if glow:
        lines = Image.fromarray(np.maximum(np.asarray(big), np.asarray(big.filter(ImageFilter.GaussianBlur(glow * 4)))))
    page = Image.new("L", (SHEET, SHEET))
    page.paste(lines.resize(SIZE, Image.LANCZOS), SPOT)
    return np.asarray(page)


def files():
    out = {}
    with tempfile.TemporaryDirectory() as folder:
        for name, glow in SHEETS.items():
            path = Path(folder) / f"{name}.vtf"
            vtf.write(path, np.repeat(picture(glow)[..., None], 3, 2), mips=False)
            out[f"materials/sprites/{name}.vtf"] = path.read_bytes()
    return out
