"""The tau cannon of Raising the Bar: Redux, from its official Garry's Mod port, held by the game's own hands."""
import shutil
from pathlib import Path

import numpy as np

from tools import vpk, vtf
from tools.model import Mesh, read_bones, read_folders, read_meshes, text_at
from tools.outline import HL2
from tools.remodel import Header, strips, thinned, vertices, whole

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "run/workshop/extracted/3312364843"
MODELS = SOURCE / "models/rtbr/weapons/gauss"
SKINS = SOURCE / "materials/models/rtbr/weapons/tau"
FOLDER = "materials/models/hyperdm/tau2"
HANDS = "models/weapons/v_hands"
BIP = "ValveBiped.Bip01_"
SEQUENCE = 212
# The names that hyperdm_tau.nut starts.
NAMES = {"charged_fire": "fire2", "shake": "spinup"}
DETAIL = [(7000, 0.0), (3500, 12.0), (1500, 25.0), (700, 45.0), (400, 70.0)]
SIDES = {"taucannon": 1024, "taucannon_n": 1024, "taucannon_illum": 512}
SKIN = '''"VertexLitGeneric"
{
	"$basetexture" "models/hyperdm/tau2/taucannon"
	"$bumpmap" "models/hyperdm/tau2/taucannon_n"
	"$color2" "[ 2.6 2.6 2.6 ]"
	"$selfillum" "1"
	"$selfillummask" "models/hyperdm/tau2/taucannon_illum"
	"$phong" "1"
	"$phongexponent" "40"
	"$phongboost" "1.5"
	"$phongfresnelranges" "[0.3 0.7 1.2]"
	"$phongtint" "[0.8 0.9 1]"
	"$surfaceprop" "metal"
}
'''


def onto(way, turn, wanted):
    """A turn, bent the short way so that it takes a direction to the wanted one."""
    a, b = turn @ way / np.linalg.norm(way), wanted / np.linalg.norm(wanted)
    axis, cosine = np.cross(a, b), a @ b
    cross = np.array([[0, -axis[2], axis[1]], [axis[2], 0, -axis[0]], [-axis[1], axis[0], 0]])
    return (np.eye(3) + cross + cross @ cross / (1 + cosine)) @ turn


def hands(ours):
    """The game's hands, moved to the pose that a model with these bones was built in. The arms of the two have other axes, but the same lengths."""
    files = dict(vpk.read(HL2 / "hl2_misc_dir.vpk", lambda path: path.startswith(f"{HANDS}.")))
    mdl = files[f"{HANDS}.mdl"]
    mesh, = read_meshes(mdl, files[f"{HANDS}.vvd"], files[f"{HANDS}.dx90.vtx"], 0)
    stock = read_bones(mdl)
    theirs = {name: (spot, turn) for name, _, spot, turn in stock}
    place = {name: (i, spot, turn) for i, (name, _, spot, turn) in enumerate(ours)}
    moves = {name: place[name][2] @ turn.T for name, (_, turn) in theirs.items() if name in place}
    for side in "LR":
        for bone, tip in (("Forearm", "Hand"), ("UpperArm", "Forearm")):
            bone, tip = f"{BIP}{side}_{bone}", f"{BIP}{side}_{tip}"
            moves[bone] = onto(theirs[tip][0] - theirs[bone][0], moves[tip], place[tip][1] - place[bone][1])
    spots, normals, sides = np.zeros_like(mesh.spots), np.zeros_like(mesh.normals), np.zeros((len(mesh.spots), 3))
    weights = []
    for v, weight in enumerate(mesh.weights):
        for bone, share in weight:
            name = stock[bone][0]
            spots[v] += share * (moves[name] @ (mesh.spots[v] - theirs[name][0]) + place[name][1])
            normals[v] += share * (moves[name] @ mesh.normals[v])
            sides[v] += share * (moves[name] @ mesh.tangents[v, :3])
        weights.append([(place[stock[bone][0]][0], share) for bone, share in weight])
    normals /= np.linalg.norm(normals, axis=1, keepdims=True)
    sides /= np.maximum(np.linalg.norm(sides, axis=1, keepdims=True), 1e-6)
    return Mesh(mesh.material, spots, normals, mesh.marks, mesh.faces, weights, np.concatenate([sides, mesh.tangents[:, 3:]], 1)), read_folders(mdl)


def silence(header):
    """Renames the sequences, and drops their events: they call for sounds and sparks that players do not have."""
    count, start = header.get("2i", 188)
    for at in range(start, start + count * SEQUENCE, SEQUENCE):
        name = text_at(header.source, at + header.get("i", at + 4)[0])
        if name in NAMES:
            header.set("i", at + 4, header.add(NAMES[name]) - at)
        header.set("i", at + 24, 0)


def remake(theirs, ours, out, held):
    mdl, vvd, vtx = ((MODELS / f"{theirs}{ext}").read_bytes() for ext in (".mdl", ".vvd", ".dx90.vtx"))
    gun, = read_meshes(mdl, vvd, vtx, 0)
    folders = [FOLDER.removeprefix("materials/") + "/"]
    if held:
        arms, more = hands(read_bones(mdl))
        shapes, starts = [whole(gun), whole(arms)], [0.0]
        folders += more
    else:
        shapes, starts = [thinned(gun, [count for count, _ in DETAIL], np.ones(len(gun.spots)))], [start for _, start in DETAIL]
    header = Header(mdl, f"hyperdm/{ours}")
    checksum = header.get("i", 8)[0]
    silence(header)
    header.blank()
    header.body(shapes, folders)
    (out / f"{ours}.mdl").write_bytes(header.done())
    (out / f"{ours}.vvd").write_bytes(vertices(shapes, checksum))
    (out / f"{ours}.dx90.vtx").write_bytes(strips(shapes, starts, checksum))


def build(pack):
    out, folder = pack / "models/hyperdm", pack / FOLDER
    out.mkdir(parents=True, exist_ok=True)
    folder.mkdir(parents=True, exist_ok=True)
    remake("c_gauss", "v_tau2", out, True)
    remake("w_gauss", "w_tau2", out, False)
    shutil.copyfile(MODELS / "w_gauss.phy", out / "w_tau2.phy")
    for name, side in SIDES.items():
        shutil.copyfile(SKINS / f"{name}.vtf", folder / f"{name}.vtf")
        vtf.shrink(folder / f"{name}.vtf", side)
        # The normal map keeps its shine there; the others have nothing in it.
        if name != "taucannon_n":
            vtf.drop_alpha(folder / f"{name}.vtf")
    (folder / "taucannon.vmt").write_text(SKIN)
