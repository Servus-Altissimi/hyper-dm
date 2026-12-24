"""The mod's logo as paint on a wall, for hyperdm_sign.nut.

    python3 -m tools.sign         write it into run/pack
"""
import xml.etree.ElementTree as ET

import numpy as np

from tools import hud, logo, model, vtf

NAME = "models/hyperdm/sign"
HOME = "materials/hyperdm/sign"
PICTURE = (1024, 256)
WIDE, TALL = 200.0, 50.0
# Off the wall, so that it does not flicker.
AWAY = 0.4
PAINT = """"VertexLitGeneric"
{
	"$basetexture" "hyperdm/sign"
	"$model" "1"
	"$translucent" "1"
	"$alpha" "0.9"
}
"""


def build(pack):
    path = pack / NAME
    path.parent.mkdir(parents=True, exist_ok=True)
    y, z = WIDE / 2, TALL / 2
    # Read from the front, which is x.
    spots = np.array([[AWAY, -y, -z], [AWAY, -y, z], [AWAY, y, z], [AWAY, y, -z]])
    marks = np.array([[0, 1], [0, 0], [1, 0], [1, 1]], float)
    face = model.Mesh("sign", spots, np.tile([1.0, 0, 0], (4, 1)), marks, np.array([[0, 1, 2], [0, 2, 3]]))
    model.write(path.parent, path.name, [face], model.Box(np.array([1.0, y, z]), np.zeros(3)))
    picture = pack / f"{HOME}.vtf"
    vtf.write(picture, np.asarray(logo.draw(ET.parse(logo.LOGO).getroot(), *PICTURE)))
    vtf.compress(picture)
    (pack / f"{HOME}.vmt").write_text(PAINT)


if __name__ == "__main__":
    build(hud.ROOT / "run/pack")
