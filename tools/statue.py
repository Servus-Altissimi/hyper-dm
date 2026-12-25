"""Builds the statues the materializer leaves of its victims: each body, frozen in one pose and cut down to the flat facets of matter."""
import numpy as np

from tools import thin, vpk
from tools.corpse import ORDER, PLAYERS, SHARED, Body, short
from tools.matter import SPLINTERS, Facets
from tools.model import Box, write
from tools.outline import HL2, SKINNED

FACETS = 420
LOD = 2
# The face and the hands keep more of their facets.
WORTH = {"Head": 5.0, "L_Fore": 2.0, "R_Fore": 2.0}
# Where each bone points, x ahead and y to the left: a step back from the beam, an arm up before the face.
POSE = {"Chest": (-0.2, 0.0, 1.0), "Hips": (0.05, 0.0, -1.0), "Head": (0.05, 0.25, 1.0),
        "L_Arm": (0.75, 0.45, -0.1), "L_Fore": (0.45, -0.55, 0.75), "R_Arm": (-0.35, -0.7, -0.6), "R_Fore": (0.35, -0.55, -0.45),
        "L_Thigh": (0.45, 0.16, -0.9), "L_Shin": (-0.1, 0.08, -1.0), "R_Thigh": (-0.2, -0.16, -1.0), "R_Shin": (-0.55, -0.1, -0.9)}
PIECES = 9


def unit(way):
    return np.array(way, float) / np.linalg.norm(way)


def between(a, b):
    """The shortest turn from one direction to another."""
    axis, cos = np.cross(a, b), a @ b
    x, y, z = axis
    skew = np.array([[0, -z, y], [z, 0, -x], [-y, x, 0]])
    return np.eye(3) + skew + skew @ skew / (1 + cos)


def moves(body):
    """(turn, shift) of every bone from the pose the model is stored in to POSE."""
    out = []
    for bone in body.bones:
        rest = np.array([0, 0, 1.0]) if bone.parent < 0 else bone.turn[:, 2]
        turn = between(rest, unit(POSE[bone.name]))
        held, shift = out[bone.parent] if bone.parent >= 0 else (np.eye(3), np.zeros(3))
        out.append((turn, held @ bone.spot + shift - turn @ bone.spot))
    return out


def posed(body):
    """All corners of a body in POSE with its feet on the floor, its triangles, and how much each corner matters."""
    move = moves(body)
    spots, normals, faces, worth = [], [], [], []
    for mesh in body.meshes(LOD):
        faces.append(mesh.faces + sum(map(len, spots)))
        spots.append(np.array([sum(share * (move[b][0] @ spot + move[b][1]) for b, share in weight) for spot, weight in zip(mesh.spots, mesh.weights)]))
        normals.append(np.array([sum(share * (move[b][0] @ normal) for b, share in weight) for normal, weight in zip(mesh.normals, mesh.weights)]))
        worth += [sum(share * WORTH.get(ORDER[b], 1.0) for b, share in weight) for weight in mesh.weights]
    spots = np.concatenate(spots)
    low, high = spots.min(0), spots.max(0)
    return spots - ((low[0] + high[0]) / 2, (low[1] + high[1]) / 2, low[2]), np.concatenate(normals), np.concatenate(faces), np.array(worth)


def carve(body):
    spots, normals, faces, worth = posed(body)
    faces, = thin.levels(spots, normals, np.zeros((len(spots), 2)), faces, worth, [FACETS])
    facets = Facets((1, 1, 1))
    for face in faces:
        a, b, c = spots[face]
        # Triangles are clockwise from outside.
        facets.add((a, b, c), (a + b + c) / 3 + np.cross(b - a, c - a))
    return *facets.mesh(), spots


def build(pack):
    wanted = {f"{path}{ext}": (short(path), ext) for path in PLAYERS for ext in (".mdl", ".vvd", ".dx90.vtx")}
    files = {wanted[path]: body for path, body in vpk.read(HL2 / "hl2_misc_dir.vpk", wanted.__contains__)}
    files |= {(name, ext): (pack / f"models/{name}{ext}").read_bytes() for name in SKINNED for ext in (".mdl", ".vvd", ".dx90.vtx")}
    models = pack / "models/hyperdm"
    for old in models.glob("statue_*"):
        old.unlink()
    # Without skin and clothes, bodies of one build look the same.
    names = [name for name in (*map(short, PLAYERS), *SKINNED) if name != "combine_soldier_prisonguard" and SHARED.get(name[:name.find("_") + 1], name) == name]
    for name in names:
        meshes, skins, spots = carve(Body(*(files[name, ext] for ext in (".mdl", ".vvd", ".dx90.vtx"))))
        rng = np.random.default_rng(len(name))
        tall = spots[:, 2].max()
        pieces = [(f"matter_splinter{i % SPLINTERS}", (rng.uniform(-6, 6), rng.uniform(-9, 9), tall * (i + 0.5) / PIECES), 1) for i in range(PIECES)]
        box = Box(np.array([11.0, 12.0, tall / 2]), np.array([0, 0, tall / 2]), mass=90.0, surface="glass", pieces=pieces, burst=140, shot=True)
        write(models, f"statue_{name}", meshes, box, skins=skins)
    return names
