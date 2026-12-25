import numpy as np

from tools import vtf
from tools.model import Box, Mesh, write

# These match Thick, Width, Step and Looks in hyperdm_matter.nut.
RADIUS = 10.0
WIDTH = 112.0
STEP = 32.0
LOOKS = 4
OVERLAP = 6.0
# How far a slab's ends tuck into its neighbours.
REACH = 9.0
SPLINTERS = 3
BURST = 5
# No pattern anywhere: the texture is a row of plain shades, and every facet takes one by the way it faces.
SIDE = 16
SHADES = np.linspace(0.3, 1.0, SIDE)
LIGHT = np.array([0.72, 0.45, 0.53])
# Alpha is how much of it glows by itself, so it reads in the dark.
COLORS = {"combine": (120, 178, 200), "rebels": (206, 138, 96)}
GLOW = 40

LIVE = '''"VertexLitGeneric"
{
	"$basetexture" "hyperdm/matter_%s"
	"$selfillum" "1"
	"$surfaceprop" "glass"
}
'''
HOT = '''"VertexLitGeneric"
{
	"$basetexture" "hyperdm/matter_%s"
	"$selfillum" "1"
	"$selfillumtint" "[1.6 1.6 1.6]"
	"$surfaceprop" "glass"
}
'''
SPENT = '''"VertexLitGeneric"
{
	"$basetexture" "hyperdm/matter_%s"
	"$color2" "[0.45 0.45 0.47]"
	"$surfaceprop" "glass"
}
'''
# The order of the skins; Look in hyperdm_matter.nut picks by it.
STAGES = {"live": LIVE, "hot": HOT, "spent": SPENT}


def shades(color):
    row = np.minimum(SHADES[:, None] * color, 255)
    return np.repeat(np.column_stack([row, np.full(SIDE, GLOW)]).astype(np.uint8)[None], SIDE, 0)


def textures(folder):
    for team, color in COLORS.items():
        vtf.write(folder / f"matter_{team}.vtf", shades(color))
        vtf.compress(folder / f"matter_{team}.vtf")
        for stage, body in STAGES.items():
            (folder / f"matter_{team}_{stage}.vmt").write_text(body % team)


class Facets:
    """Triangles with corners of their own, so the light breaks on every edge."""

    # Facets of a slab lean only a little, so the lean counts more than it is.
    def __init__(self, lean=(1, 3, 3)):
        self.lean = lean
        self.spots, self.normals, self.marks = [], [], []

    def add(self, corners, middle):
        a, b, c = corners
        normal = np.cross(b - a, c - a)
        if np.linalg.norm(normal) < 1e-6:
            return
        normal /= np.linalg.norm(normal)
        # Source draws the clockwise side.
        if normal @ ((a + b + c) / 3 - middle) > 0:
            corners = (a, c, b)
        else:
            normal = -normal
        self.spots += corners
        self.normals += [normal] * 3
        lean = normal * self.lean
        shade = int(np.clip((lean / np.linalg.norm(lean) @ LIGHT + 1) / 2 * SIDE, 0, SIDE - 1))
        self.marks += [((shade + 0.5) / SIDE, 0.5)] * 3

    def mesh(self):
        rows = [[f"matter_{team}_{stage}"] for stage in STAGES for team in COLORS]
        faces = np.arange(len(self.spots)).reshape(-1, 3)
        return [Mesh(rows[0][0], np.array(self.spots), np.array(self.normals), np.array(self.marks), faces)], rows


def slab(look):
    """x is the thickness, with the side people walk on up, y the width, z the way the ribbon goes.

    Only the middle of the faces is rough; both ends are the same on every look, so slabs join without a seam.
    """
    rng = np.random.default_rng(100 + look)
    facets = Facets()
    half = WIDTH / 2
    across = (-0.9, -0.5, 0, 0.5, 0.9)
    around = [(1, y) for y in across] + [(0.4, 1), (-0.4, 1)] + [(-1, -y) for y in across] + [(-0.4, -1), (0.4, -1)]
    inner = {1, 2, 3, 8, 9, 10}
    rings = []
    for z, thick, rough in ((-STEP / 2 - REACH, 0.9, 0), (-STEP / 2, 1, 0), (0, 1, 1), (STEP / 2, 1, 0), (STEP / 2 + REACH, 0.9, 0)):
        ring = [np.array([x * RADIUS * thick, y * half * (0.99 if thick < 1 else 1), z]) for x, y in around]
        if rough:
            for i in inner:
                ring[i] += rng.uniform(-1, 1, 3) * (2.2, 8, 7)
        rings.append(ring)
    n = len(around)
    for low, high in zip(rings, rings[1:]):
        for i in range(n):
            k = (i + 1) % n
            a, b, c, d = low[i], low[k], high[k], high[i]
            middle = np.array([0, sum(p[1] for p in (a, b, c, d)) / 4 * 0.8, 0])
            for corners in ((a, b, c), (a, c, d)) if i % 2 else ((a, b, d), (b, c, d)):
                facets.add(corners, middle)
    for ring in (rings[0], rings[-1]):
        middle = np.mean(ring, 0)
        for i in range(n):
            facets.add((middle, ring[i], ring[(i + 1) % n]), np.zeros(3))
    return facets.mesh()


def shard(look):
    """A flat broken corner of a slab."""
    rng = np.random.default_rng(50 + look)
    size = 6 + 2.5 * look
    corners = [np.array([0, np.cos(a) * size, np.sin(a) * size]) * rng.uniform(0.7, 1.1) for a in np.linspace(0, 2 * np.pi, 5)[:4]]
    facets = Facets()
    top, bottom = ([c + (x, 0, 0) for c in corners] for x in (2.5, -2.5))
    for face in (top, bottom):
        for tri in ((0, 1, 2), (0, 2, 3)):
            facets.add(tuple(face[i] for i in tri), np.zeros(3))
    for i in range(4):
        k = (i + 1) % 4
        facets.add((top[i], top[k], bottom[k]), np.zeros(3))
        facets.add((top[i], bottom[k], bottom[i]), np.zeros(3))
    return *facets.mesh(), size


def build(pack):
    models, materials = pack / "models/hyperdm", pack / "materials/hyperdm"
    models.mkdir(parents=True, exist_ok=True)
    for old in [*models.glob("matter*"), *materials.glob("matter*")]:
        old.unlink()
    for i in range(SPLINTERS):
        meshes, skins, size = shard(i)
        write(models, f"matter_splinter{i}", meshes, Box(np.array([2.5, size * 0.6, size * 0.6]), mass=2.0, surface="glass"), skins=skins)
    for look in range(LOOKS):
        rng = np.random.default_rng(look)
        pieces = [(f"matter_splinter{i % SPLINTERS}", (rng.uniform(-4, 4), y, rng.uniform(-10, 10)), 1) for i, y in enumerate(np.linspace(-44, 44, BURST))]
        meshes, skins = slab(look)
        write(models, f"matter{look}", meshes,
              Box(np.array([RADIUS, WIDTH / 2, STEP / 2 + OVERLAP]), mass=60.0, surface="glass", pieces=pieces, burst=120, shot=True), skins=skins)
    textures(materials)
