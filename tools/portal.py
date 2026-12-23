"""The portal gun, from the Portal 2 version of the Aperture Science Handheld Portal Device addon, and the portals it opens."""
import shutil
import struct
import tempfile
import wave
from pathlib import Path

import numpy as np

from tools import vtf
from tools.model import Box, Mesh, read_meshes, write
from tools.outline import TANGENT, VERTEX

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "run/workshop/extracted/1493389032"
MODELS = SOURCE / "models/weapons/portalgun"
SKINS = {"v_models/v_portalgun": ("v_portalgun", "v_portalgun_normal", "v_portalgun_exponent", "v_portalgun_glass", "v_portalgun_lightwarp"),
         "w_models/portalgun": ("w_portalgun", "w_portalgun_normal", "w_portalgun_exponent")}
FOLDERS = tuple(f"materials/models/weapons/{folder}" for folder in SKINS)
LIGHT = 1.1
GLASS = 0.9
GRAIN = 0.7
SOUNDS = {"shoot_blue": "portalgun_shoot_blue1", "shoot_orange": "portalgun_shoot_red1", "invalid": "portal_invalid_surface3", "open": "portal_open1", "close": "portal_close1",
          "enter": "portal_enter1"}
# Half the size of a portal: the hole in hyperdm_portal.nut, and the glow around it.
WIDE, TALL, RIM = 32, 56, 1.15
SIDE = 256
TURN = 40
# The widest the camera at the exit sees: the first of Fovs in hyperdm_portal.nut.
FOV = 110
# From the middle of a standing player to the eyes.
EYE = 28
EDGES = 48
COLORS = {"blue": (30, 130, 255), "orange": (255, 125, 15)}
# Waves around the rim: how many, how strong, where they start.
WAVES = ((3, 0.5, 0.4), (5, 0.35, 2.1), (8, 0.3, 4.4), (13, 0.25, 1.3))


def without_potato(mdl, vvd, vtx):
    """Drops the second body part, a talking potato that is never shown, along with its half of the vertices."""
    count, bodies = struct.unpack_from("<2i", mdl, 232)
    models = bodies + struct.unpack_from("<i", mdl, bodies + 12)[0]
    keep = struct.unpack_from("<i", mdl, models + 80)[0]
    fixups, _, start, tangents = struct.unpack_from("<4i", vvd, 48)
    assert count == 2 and fixups == 0
    mdl, vtx = bytearray(mdl), bytearray(vtx)
    struct.pack_into("<i", mdl, 232, 1)
    struct.pack_into("<i", vtx, 28, 1)
    head = bytearray(vvd[:start])
    struct.pack_into("<8i", head, 16, *[keep] * 8)
    struct.pack_into("<i", head, 60, start + keep * VERTEX)
    return bytes(mdl), bytes(head) + vvd[start:start + keep * VERTEX] + vvd[tangents:tangents + keep * TANGENT], bytes(vtx)


def gun(pack):
    out = pack / "models/hyperdm"
    out.mkdir(parents=True, exist_ok=True)
    for ours, theirs in (("v_portal", "v_portalgun"), ("w_portal", "w_portalgun_hl2")):
        files = [(MODELS / f"{theirs}{ext}").read_bytes() for ext in (".mdl", ".vvd", ".dx90.vtx")]
        if ours == "v_portal":
            files = without_potato(*files)
            files = glow(files[0]), *files[1:]
        for ext, body in zip((".mdl", ".vvd", ".dx90.vtx"), files):
            (out / f"{ours}{ext}").write_bytes(body)
    for folder, names in SKINS.items():
        to = pack / "materials/models/weapons" / folder
        to.mkdir(parents=True, exist_ok=True)
        for name in names:
            for ext in (".vtf", ".vmt"):
                path = SOURCE / "materials/models/weapons" / folder / f"{name}{ext}"
                if path.exists():
                    shutil.copyfile(path, to / path.name)
        if folder.startswith("v_"):
            for color, rgb in COLORS.items():
                shade = " ".join(f"{part / 255 * GLASS:.2f}" for part in rgb)
                (to / f"v_portalgun_{color}.vmt").write_text(f'''"UnlitGeneric"
{{
	"$basetexture" "hyperdm/portal_glow"
	"$color2" "[{shade}]"
	"$additive" "1"
	"$model" "1"
	"Proxies"
	{{
		"TextureScroll" {{ "textureScrollVar" "$basetexturetransform" "textureScrollRate" "0.3" "textureScrollAngle" "90" }}
	}}
}}
''')
        for vmt in to.glob("*portalgun.vmt"):
            vmt.write_text(vmt.read_text().replace("{", f'{{\n$color2 "[ {LIGHT} {LIGHT} {LIGHT} ]"', 1))


def glow(mdl):
    """Makes the gun's other two skins colour its glass, where the addon has them stripe its shell."""
    mdl = bytearray(mdl)
    count, _, _, _, refs, families, at = struct.unpack_from("<7i", mdl, 204)
    assert (count, refs, families) == (5, 5, 3)
    struct.pack_into("<15h", mdl, at, *(0, 1, 2, 3, 4), *(0, 3, 2, 3, 4), *(0, 4, 2, 3, 4))
    return bytes(mdl)


def plain():
    """The gun in the world in little detail, for its outline: vertices less than a unit apart become one."""
    [mesh] = read_meshes(*((MODELS / f"w_portalgun_hl2{ext}").read_bytes() for ext in (".mdl", ".vvd", ".dx90.vtx")), 0)
    _, home = np.unique(np.round(mesh.spots / GRAIN).astype(int), axis=0, return_inverse=True)
    home = home.ravel()
    share = np.bincount(home)[:, None]
    middle = lambda values: np.stack([np.bincount(home, column) for column in values.T], 1) / share
    normals = middle(mesh.normals)
    normals /= np.maximum(np.linalg.norm(normals, axis=1, keepdims=True), 1e-6)
    faces = home[mesh.faces]
    faces = faces[(faces[:, 0] != faces[:, 1]) & (faces[:, 1] != faces[:, 2]) & (faces[:, 0] != faces[:, 2])]
    with tempfile.TemporaryDirectory() as folder:
        write(Path(folder), "plain", [Mesh("plain", middle(mesh.spots), normals, np.zeros((len(share), 2)), np.unique(faces, axis=0))], Box(np.ones(3)))
        return {ext: (Path(folder) / f"plain{ext}").read_bytes() for ext in (".mdl", ".vvd", ".dx90.vtx")}


def sounds(pack):
    out = pack / "sound/weapons/portalgun"
    out.mkdir(parents=True, exist_ok=True)
    for ours, theirs in SOUNDS.items():
        with wave.open(str(SOURCE / f"sound/weapons/portalgun/{theirs}.wav")) as source:
            channels, width, rate, count, *_ = source.getparams()
            assert width == 2
            wav = np.frombuffer(source.readframes(count), "<i2").reshape(-1, channels).mean(1)
        # Mono, so that it comes from a place in the world.
        step = 2 if rate > 30000 else 1
        wav = (wav[:len(wav) // step * step].reshape(-1, step).mean(1)).astype("<i2")
        with wave.open(str(out / f"{ours}.wav"), "wb") as made:
            made.setparams((1, 2, rate // step, 0, "NONE", ""))
            made.writeframes(wav.tobytes())


def surface(color, filled):
    """A round picture that the model stretches to an oval: a hot rim, and black within, or nothing within when not filled."""
    across = (np.arange(SIDE) + 0.5) / SIDE * 2 - 1
    x, y = np.meshgrid(across * RIM, across * RIM)
    far, turn = np.hypot(x, y), np.arctan2(y, x)
    wave = lambda shift: sum(strong * np.sin(turn * count + start * shift + far * 9) for count, strong, start in WAVES)
    rim = np.exp(-(((far - 0.93 - 0.008 * wave(1)) / (0.038 * (1 + 0.35 * wave(2)))) ** 2))
    halo = np.exp(-np.maximum(far - 0.93, 0) / (0.06 * (1 + 0.5 * wave(3)))) * (far > 0.93)
    level = rim + halo * 0.6
    white = np.clip(rim * 1.1 - 0.5, 0, 1)[..., None]
    rgb = np.clip(level, 0, 1)[..., None] * np.array(color, float)
    rgb = rgb * (1 - white) + 255 * white
    edge = np.clip(rim + halo * 0.8, 0, 1)
    alpha = (np.where(far < 0.93, 1.0, edge) if filled else edge) * np.clip((RIM - far) / 0.06, 0, 1)
    return np.dstack([rgb, alpha * 255]).clip(0, 255).astype(np.uint8)


def window():
    """The material that makes a window of the live camera at the exit. The game works out where the player's own eye is from the portal, each frame:
    $left, $up and $out are the portal's axes, sent once by hyperdm_portal.nut, and what is seen through a place on the wall depends on the eye alone."""
    steps = []

    def step(proxy, result, **keys):
        steps.append(f'\t\t"{proxy}" {{ ' + " ".join(f'"{key}" "{value}"' for key, value in keys.items()) + f' "resultVar" "{result}" }}')

    step("PlayerPosition", "$eye", scale=1)
    steps.append('\t\t"EntityOrigin" { }')
    step("Subtract", "$rel", srcVar1="$eye", srcVar2="$entityorigin")
    step("Add", "$rel", srcVar1="$rel", srcVar2="$lift")
    for axis in ("left", "up", "out"):
        step("Multiply", "$part", srcVar1="$rel", srcVar2=f"${axis}")
        # Only the inputs of a ramp can read one number of three.
        for k, number in enumerate("abc"):
            step("LinearRamp", f"${number}", rate="0.0", initialValue=f"$part[{k}]")
        step("Add", f"$to{axis}", srcVar1="$a", srcVar2="$b")
        step("Add", f"$to{axis}", srcVar1=f"$to{axis}", srcVar2="$c")
    step("Multiply", "$centre[0]", srcVar1="$toleft", srcVar2="$wide")
    step("Multiply", "$centre[1]", srcVar1="$toup", srcVar2="$tall")
    step("Clamp", "$toout", srcVar1="$toout", min="1.0", max="8192.0")
    step("Divide", "$size[0]", srcVar1="$zoom", srcVar2="$toout")
    step("Divide", "$size[1]", srcVar1="$zoom", srcVar2="$toout")
    step("Subtract", "$shift", srcVar1="$middle", srcVar2="$centre")
    step("TextureTransform", "$basetexturetransform", centerVar="$centre", scaleVar="$size", translateVar="$shift")
    share = 1 / (2 * np.tan(np.radians(FOV) / 2))
    start = {name: "[0 0 0]" for name in ("eye", "entityorigin", "rel", "part", "left", "up", "out")} | {"lift": f"[0 0 {EYE}]"}
    start |= {name: "[0.0 0.0]" for name in ("centre", "shift")} | {"size": "[1.0 1.0]", "middle": "[0.5 0.5]", "zoom": "1.0", "wide": f"{share:.6f}", "tall": f"{-share:.6f}"}
    start |= {name: "0.0" for name in ("a", "b", "c", "toleft", "toup", "toout")}
    lines = [f'\t"${name}" "{value}"' for name, value in start.items()]
    return "\n".join(['"UnlitGeneric"', "{", '\t"$basetexture" "_rt_Camera"', '\t"$model" "1"', '\t"$nocull" "1"', *lines, '\t"Proxies"', "\t{", '\t\t"MaterialModify" { }', *steps, "\t}", "}", ""])


def material(name, turns):
    spin = f'''
	"$angle" "0.0"
	"$centre" "[0.5 0.5]"
	"Proxies"
	{{
		"LinearRamp" {{ "rate" "{TURN}" "initialValue" "0.0" "resultVar" "$angle" }}
		"TextureTransform" {{ "centerVar" "$centre" "rotateVar" "$angle" "resultVar" "$basetexturetransform" }}
	}}''' if turns else ""
    return f'"UnlitGeneric"\n{{\n\t"$basetexture" "hyperdm/{name}"\n\t"$translucent" "1"\n\t"$model" "1"\n\t"$nocull" "1"{spin}\n}}\n'


def hole(pack):
    folder = pack / "materials/hyperdm"
    folder.mkdir(parents=True, exist_ok=True)
    names = [f"portal_{name}{state}" for state in ("", "_shut") for name in COLORS]
    # Bands around the gun's tube, that meet themselves at the edges.
    band = 0.45 + 0.3 * np.cos(np.arange(64) * 2 * np.pi / 64) + 0.25 * np.cos(np.arange(64) * 6 * np.pi / 64 + 1)
    vtf.write(folder / "portal_glow.vtf", np.dstack([np.tile(band[:, None] * 255, (1, 64)).clip(0, 255)] * 3).astype(np.uint8))
    for name in names:
        shut = name.endswith("_shut")
        vtf.write(folder / f"{name}.vtf", surface(COLORS[name.split("_")[1]], True))
        vtf.compress(folder / f"{name}.vtf")
        vtf.clamp(folder / f"{name}.vtf")
        (folder / f"{name}.vmt").write_text(material(name, not shut))
    for color in COLORS:
        name = f"portal_rim_{color}"
        vtf.write(folder / f"{name}.vtf", surface(COLORS[color], False))
        vtf.compress(folder / f"{name}.vtf")
        vtf.clamp(folder / f"{name}.vtf")
        (folder / f"{name}.vmt").write_text(material(name, True))
    (folder / "portal_none.vmt").write_text('"UnlitGeneric"\n{\n\t"$basetexture" "hyperdm/portal_blue_shut"\n\t"$no_draw" "1"\n\t"$model" "1"\n}\n')
    (folder / "portal_see.vmt").write_text(window())
    corners = np.array([(0.2, y * WIDE * RIM, z * TALL * RIM) for y, z in ((-1, -1), (1, -1), (1, 1), (-1, 1))], float)
    marks = np.array([(0, 1), (1, 1), (1, 0), (0, 0)], float)
    rim = Mesh(names[0], corners, np.tile([1.0, 0, 0], (4, 1)), marks, np.array([(0, 2, 1), (0, 3, 2)]))
    turn = np.arange(EDGES) * 2 * np.pi / EDGES
    edge = np.stack([np.zeros(EDGES), np.cos(turn) * WIDE * 0.95, np.sin(turn) * TALL * 0.95], 1)
    spots = np.vstack([np.zeros(3), edge])
    # The place on the wall itself, in units of the camera's picture one unit away: portal_see turns that into what is behind it.
    places = np.stack([spots[:, 1], -spots[:, 2]], 1) / (2 * np.tan(np.radians(FOV) / 2))
    fan = np.array([(0, 1 + (k + 1) % EDGES, 1 + k) for k in range(EDGES)])
    opening = Mesh("portal_none", spots, np.tile([1.0, 0, 0], (EDGES + 1, 1)), places, fan)
    skins = [["portal_none", name] for name in names] + [["portal_see", f"portal_rim_{color}"] for color in COLORS]
    write(pack / "models/hyperdm", "portal", [opening, rim], Box(np.array([1.0, WIDE, TALL])), skins=skins)


def build(pack):
    gun(pack)
    sounds(pack)
    hole(pack)
