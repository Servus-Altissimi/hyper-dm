import re
import shutil
import struct
import tempfile
import wave
from pathlib import Path

import numpy as np

from tools import again, ak, corpse, dials, dmx, flares, footprint, gluon, hud, kick, matter, order, outline, portal, rays, shader, sign, skins, statue, tau, vpk, vtf, world

ROOT = Path(__file__).resolve().parent.parent
SOURCES = ROOT / "run/mmod/e"
BLOOD = Path.home() / "projects/games/stigma3d/assets/mods"
FOLIAGE = ROOT / "run/workshop/extracted/3833100610/files"
PACK = ROOT / "run/pack"
BUDGET = 90_000_000
GUN_LIGHT = 2.2
# Units from the viewer at which the glowing eyes start to show.
EYE_NEAR = 60
GIBS = ("brain", "heart")
HL1 = Path.home() / "projects/games/stigma3d/assets/hlds/valve"
SPLATTER = BLOOD / "realistic-blood/materials/decals"
SPLATS = range(1, 9)
SPLAT_SIZES = {"s": 0.12, "m": 0.24, "l": 0.42}
SMALL = re.compile(r"waterspike|watersplash|burning_character|energy_|bloodburst|stockrpg|randomsparks|glass")

# Player models carry HL2DM's own animations, so MMod's soldiers stay out.
SKIP = re.compile(r"models/(combine_|hunter)|materials/(logo|shadereditor|texture_samples|vgui)|effects/shaders|combineeyes|_mod2x|_subrect|v_(gauss|ar3|hand)/|/[vw]_(gauss|egon|ar3)\.|oicw|bugbait|superphys|v_stun|/[^/]*(gauss|egon|airboat)[^/]*$|\.(dx80|sw|xbox)\.vtx$")

EFFECT = "DmeParticleSystemDefinition"
# Files of effects that nothing here starts. They would only take the place of the game's own.
IDLE = [f"particles/hl2mmod_{name}.pcf" for name in ("breakables", "burning_fx", "envfire", "explosion_barrel", "explosion_remix", "impacts", "misc", "tracers", "water_effects")]

ALIASES = {
    "hl2mmod/hl2mmod_egonstuff/hl2mmod_egonstuff_tracer_2": "hl2mmod/hl2mmod_tracercombine",
    "hl2mmod/hl2mmod_combineenergy_plasma": "hl2mmod/hl2mmod_energy_flare_lensflare",
    "hl2mmod/hl2mmod_dustside_1": "hl2mmod/hl2mmod_hl2genericsmoke",
    "hl2mmod/hl2mmod_smoketendrils": "hl2mmod/hl2mmod_hl2genericsmoke",
    "hl2mmod/hl2mmod_muzzleflash_2": "hl2mmod/hl2mmod_dfmuzzles",
    "hl2mmod/hl2mmod_ae_showersparks_1": "hl2mmod/hl2mmod_ae2sparkshower",
    "vietnam/vietnam_ae_showersparks_1": "hl2mmod/hl2mmod_ae2sparkshower",
}

MUZZLES = {
    "v_357": ("357",),
    "v_irifle": ("ar2",),
    "v_pistol": ("pistol",),
    "v_shotgun": ("shotgun",),
    "v_smg1": ("smg1",),
    "v_rpg": ("rpg",),
}
# Units back and degrees up for the AK's fire animations, which are too small to see from behind the gun.
KICKS = {"fire1": (0, 0), "fire2": (0.5, 1), "fire3": (2, 3.5), "fire4": (2.5, 4.5)}
# Animations that the scripts start themselves, and that can follow themselves.
AGAIN = {"v_ak": [f"fire{i}" for i in range(1, 5)], "v_portal": ["fire"], "v_tau2": ["fire", "fire2"]}
FIRE = {"ACT_VM_PRIMARYATTACK", "ACT_VM_RECOIL1", "ACT_VM_RECOIL2", "ACT_VM_RECOIL3", "ACT_VM_SECONDARYATTACK"}
ALPHA = re.compile(r"translucent|alphatest|basealpha|basemapalpha|selfillum|decal|additive|spritecard|unlit", re.I)
CREATE_PARTICLE = b"AE_CL_CREATE_PARTICLE_EFFECT\0"
NEW_STYLE = 1 << 10
SEQUENCE, EVENT = 212, 80
EJECT_BRASS = 6001


def text(data, at):
    return data[at:data.index(b"\0", at)].decode("latin1")


def add_events(path, wanted):
    """Gives the sequences of each wanted activity our particle events, in place of the stock muzzle flash."""
    data = bytearray(path.read_bytes())
    count, start = struct.unpack_from("<ii", data, 188)
    done = 0
    for i in range(count):
        seq = start + i * SEQUENCE
        activity = text(data, seq + struct.unpack_from("<i", data, seq + 8)[0])
        if activity not in wanted:
            continue
        old_count, old_at = struct.unpack_from("<ii", data, seq + 24)
        data += b"\0" * (-len(data) % 4)
        block = len(data)
        count_out = 0
        for k in range(old_count):
            at = seq + old_at + k * EVENT
            event = bytearray(data[at:at + EVENT])
            name = struct.unpack_from("<i", event, 76)[0]
            if name and text(data, at + name) == "AE_MUZZLEFLASH":
                continue
            if name:
                struct.pack_into("<i", event, 76, at + name - len(data))
            data += event
            count_out += 1
        names = len(data) + len(wanted[activity]) * EVENT
        for options in wanted[activity]:
            assert len(options) < 64, options
            data += struct.pack("<fii64si", 0.0, 0, NEW_STYLE, options.encode(), names - len(data))
            count_out += 1
        data += CREATE_PARTICLE
        struct.pack_into("<ii", data, seq + 24, count_out, block - seq)
        done += 1
    data += b"\0" * (-len(data) % 4)
    struct.pack_into("<i", data, 76, len(data))
    path.write_bytes(data)
    return done


def fix_shells(path):
    """MMod ejects a fourth kind of shell; stock reads past its list of three and throws a muzzle flash sprite."""
    data = bytearray(path.read_bytes())
    count, start = struct.unpack_from("<ii", data, 188)
    for seq in range(start, start + count * SEQUENCE, SEQUENCE):
        events, at = struct.unpack_from("<ii", data, seq + 24)
        for event in range(seq + at, seq + at + events * EVENT, EVENT):
            if struct.unpack_from("<i", data, event + 4)[0] == EJECT_BRASS and text(data, event + 12) not in ("0", "1", "2"):
                data[event + 12:event + 14] = b"1\0"
    path.write_bytes(data)


def copy_mmod():
    count = 0
    for base in ("Art", "Misc"):
        for path in (SOURCES / base).rglob("*"):
            rel = path.relative_to(SOURCES / base).as_posix().lower()
            if not path.is_file() or not rel.startswith(("materials/", "models/", "particles/hl2mmod")) or SKIP.search(rel) or rel in IDLE:
                continue
            out = PACK / rel
            out.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(path, out)
            count += 1
    for name, target in ALIASES.items():
        out = PACK / f"materials/effects/{name}.vmt"
        out.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(PACK / f"materials/effects/{target}.vmt", out)
    return count


def muzzles():
    for model in (PACK / "models/weapons").glob("*.mdl"):
        fix_shells(model)
    for model, names in MUZZLES.items():
        effects = [f"hl2mmod_muzzleflash_{name} follow_attachment muzzle" for name in names]
        n = add_events(PACK / f"models/weapons/{model}.mdl", dict.fromkeys(FIRE, effects))
        print(f"{model}: {n} fire sequences", flush=True)


def systems():
    return sorted(p.relative_to(PACK).as_posix() for p in (PACK / "particles").glob("*.pcf"))


def rename_effects():
    """Names of our own for effects that share one with the game's. A game keeps the last it read until it closes, on any server."""
    def names(path):
        return {e["name"].lower() for e in dmx.parse(path) if e["type"] == EFFECT}

    taken = set()
    with tempfile.TemporaryDirectory() as folder:
        for archive in (hud.HL2 / "hl2_misc_dir.vpk", hud.STOCK):
            for _, body in vpk.read(archive, lambda name: name.startswith("particles/") and name.endswith(".pcf")):
                path = Path(folder) / "stock.pcf"
                path.write_bytes(body)
                taken |= names(path)
    for pcf in systems():
        if names(PACK / pcf) & taken:
            dmx.rename(PACK / pcf, lambda kind, name: f"hyperdm_{name}" if kind == EFFECT and name.lower() in taken else name)


def manifest(own=()):
    return "particles_manifest\n{\n" + "".join(f'\t"file"\t"{p}"\n' for p in (*systems(), *own)) + "}\n"


def refs(vmt):
    """Texture files a material in the pack points at."""
    out = set()
    for ref in re.findall(r'^\s*"?\$\w+"?\s+"?([^"\r\n]*[/\\][^"\r\n]*?)"?\s*$', vmt.read_text(errors="replace"), re.M):
        path = "materials/" + ref.strip().replace("\\", "/").lower().removeprefix("materials/").removesuffix(".vtf") + ".vtf"
        if (PACK / path).exists():
            out.add(path)
    return out


def wears():
    """Material names the pack's models draw with."""
    out = set()
    for model in PACK.rglob("*.mdl"):
        data = model.read_bytes()
        count, at = struct.unpack_from("<ii", data, 204)
        for i in range(count):
            entry = at + i * 64
            out.add(text(data, entry + struct.unpack_from("<i", data, entry)[0]).replace("\\", "/").lower().rsplit("/", 1)[-1])
    return out


def prune():
    """Drops materials no particle or model uses, then textures no material uses."""
    worn = wears()
    for vmt in list((PACK / "materials/models/weapons").rglob("*.vmt")):
        if "/v_" in vmt.as_posix() and vmt.stem not in worn:
            vmt.unlink()
    wanted = {f"materials/{m}.vmt" for pcf in systems() for m in dmx.materials(PACK / pcf)}
    for vmt in list((PACK / "materials/effects").rglob("*.vmt")):
        rel = vmt.relative_to(PACK).as_posix()
        if "hl2mmod" in rel and rel not in wanted:
            vmt.unlink()
    used = {f for vmt in PACK.rglob("*.vmt") for f in refs(vmt)}
    for texture in list((PACK / "materials").rglob("*.vtf")):
        rel = texture.relative_to(PACK).as_posix()
        # MMod ships these two bare: the stock tracer materials point at them.
        if rel not in used and "tracer_middle" not in rel:
            texture.unlink()


def chambers():
    """MMod lines the revolver's chambers with a bright patch of its AK47, made for its own shaders."""
    path = PACK / "materials/models/weapons/v_ar1/ak47.vmt"
    path.write_text('''"VertexLitGeneric"
{
	"$basetexture" "models/weapons/v_ar1/ak47"
	"$bumpmap" "models/weapons/v_ar1/ak47_nrm"
	"$color2" "[ .3 .3 .3 ]"
	"$phong" 1
	"$phongboost" 1
	"$phongexponent" 20
	"$phongfresnelranges" "[.2 .5 1]"
	"$halflambert" 1
}
''')


def lift():
    """MMod lights its guns through its own shaders; without them they come out nearly black."""
    for vmt in (PACK / "materials/models/weapons").glob("v_*/*.vmt"):
        body = vmt.read_text(errors="replace")
        at = body.find("{")
        if "vertexlitgeneric" in body[:at].lower() and "$color2" not in body.lower():
            vmt.write_text(f'{body[:at + 1]}\n\t"$color2" "[ {GUN_LIGHT} {GUN_LIGHT} {GUN_LIGHT} ]"{body[at + 1:]}')


def cap(rel):
    """Largest side a texture keeps, by how closely players see it."""
    if "models/hyperdm/" in rel:
        return skins.SIDE
    if re.search(r"(phong|exp|mask|_s|_height|glow|gibs/\w+_(bump|normal))\.vtf$|hyperdm/pool", rel):
        return 256
    if re.search(r"models/(beta/)?weapons/.*(normal|nrm|_n)\.vtf$|water(spike|splash)_\w+\.vtf$|decals/leaves_|sling_albedo|01a_lod[^/]*\.vtf$", rel):
        return 256
    if re.search(r"crossbow dirtmap|normal_map_composite|v_physcannon_illum|irifle_charging|w_portalgun\.vtf|_exponent\.vtf|mmod_glass|barrelsparkies|energy_impactsparks", rel):
        return 256
    if re.search(r"v_ar1/ak47|tree_deciduous_01a_branches", rel):
        return 256
    if re.search(r"portal_\w+_shut\.vtf$", rel):
        return 128
    # One flat colour.
    if "portalgun_glass" in rel:
        return 16
    if re.search(r"bloodburst_0[34]\.vtf$", rel):
        return 64
    if re.search(r"/(v_smg1_sheet|v_irifle|shotgun_spas|357_sheet|v_4pistols)\.vtf$", rel):
        return 1024
    if re.search(r"muzzlesparks|dfmuzzles_ar2|explosion_ae1|ae2explosion|hl2firehd_2", rel):
        return 512
    if "effects/hl2mmod" in rel and not SMALL.search(rel):
        return 1024
    return 512


def opaque():
    """Gun textures whose alpha no material reads."""
    plain, read = set(), set()
    for vmt in (PACK / "materials/models/weapons").rglob("*.vmt"):
        body = vmt.read_text(errors="replace")
        base = re.search(r'\$basetexture"?\s+"?([^"\r\n]+)', body, re.I)
        if base:
            path = "materials/" + base[1].strip().replace("\\", "/").lower().removesuffix(".vtf") + ".vtf"
            (read if ALPHA.search(body) else plain).add(path)
    return [PACK / path for path in plain - read if (PACK / path).exists()]


def shrink():
    for texture in opaque():
        vtf.drop_alpha(texture)
    for texture in list((PACK / "materials").rglob("*.vtf")):
        vtf.shrink(texture, cap(texture.relative_to(PACK).as_posix()))
        vtf.compress(texture)


def blood():
    out = PACK / "materials/hyperdm"
    out.mkdir(parents=True, exist_ok=True)
    for i in range(1, 4):
        shutil.copyfile(BLOOD / f"blood-pools-redux/materials/decals/pools/pool{i}.vtf", out / f"pool{i}.vtf")
        for size, scale in enumerate((0.05, 0.09, 0.13), 1):
            (out / f"pool{i}_{size}.vmt").write_text(f'"LightmappedGeneric"\n{{\n\t"$basetexture" "hyperdm/pool{i}"\n\t"$decal" 1\n\t"$translucent" 1\n'
                                                     f'\t"$decalscale" {scale}\n\t"$color" "[.45 .04 .03]"\n}}\n')
    for i in SPLATS:
        shutil.copyfile(SPLATTER / f"blood{i}.vtf", out / f"splat{i}.vtf")
        for size, scale in SPLAT_SIZES.items():
            (out / f"splat{i}_{size}.vmt").write_text(f'"DecalModulate"\n{{\n\t"$basetexture" "hyperdm/splat{i}"\n\t"$decal" 1\n\t"$translucent" 1\n'
                                                      f'\t"$decalscale" {scale}\n}}\n')


def gibs():
    source = BLOOD / "gibsplat2"
    for name in GIBS:
        for path in (source / "models/gibsplat2/gibs").glob(f"{name}.*"):
            if not SKIP.search(f"/{path.name}"):
                out = PACK / "models/gibsplat2/gibs" / path.name
                out.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(path, out)
        for path in (source / "materials/models/gibsplat2/gibs").glob(f"{name}*.v[mt][tf]"):
            out = PACK / "materials/models/gibsplat2/gibs" / path.name
            out.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(path, out)


def hums():
    out = PACK / "sound/weapons/gluon"
    out.mkdir(parents=True, exist_ok=True)
    for path in (HL1 / "sound/weapons").glob("egon_*.wav"):
        shutil.copyfile(path, out / path.name)


def eyes():
    """A glow in two frames, black then lit, so that the wearer sees none of it from inside their own head."""
    side = 32
    across = np.linspace(-1, 1, side)
    glow = np.clip(1 - np.hypot(*np.meshgrid(across, across)), 0, 1) ** 2 * 255
    lit = np.repeat(glow.astype(np.uint8)[..., None], 3, 2)
    out = PACK / "materials/sprites"
    vtf.write(out / "hyperdm_eye.vtf", lit, mips=False)
    data = bytearray((out / "hyperdm_eye.vtf").read_bytes())
    struct.pack_into("<H", data, 24, 2)
    data[80:80] = bytes(lit.size)
    (out / "hyperdm_eye.vtf").write_bytes(data)
    (out / "hyperdm_eye.vmt").write_text('"Sprite"\n{\n\t"$spriteorientation" "oriented"\n\t"$spriteorigin" "[ 0.50 0.50 ]"\n\t"$basetexture" "sprites/hyperdm_eye"\n'
                                         f'{outline.proxies("$frame", EYE_NEAR, outline.FAR, False)}\n}}\n')


def quiet():
    # The walk key is the engine's sprint key, which beeps.
    path = PACK / "sound/player/suit_sprint.wav"
    path.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(path), "wb") as out:
        out.setparams((1, 2, 22050, 0, "NONE", ""))
        out.writeframes(bytes(200))


def foliage():
    for path in FOLIAGE.rglob("*.v[mt]*"):
        if path.is_file():
            out = PACK / path.relative_to(FOLIAGE)
            out.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(path, out)


def needs():
    """Files a client without the pack must download to see the server's particles."""
    found = set(systems())
    for pcf in systems():
        for material in dmx.materials(PACK / pcf):
            vmt = f"materials/{material}.vmt"
            if not (PACK / vmt).exists():
                continue
            found.add(vmt)
            found |= refs(PACK / vmt)
    found |= {p.relative_to(PACK).as_posix() for p in (PACK / "materials/hyperdm").rglob("*") if p.is_file() and not p.name.startswith("detail_")}
    found |= {p.relative_to(PACK).as_posix() for p in PACK.rglob("*") if "gibsplat2" in p.as_posix() and p.is_file()}
    found |= {p.relative_to(PACK).as_posix() for p in (PACK / "models/hyperdm").glob("*")}
    found |= {p.relative_to(PACK).as_posix() for name in outline.SKINNED for p in (PACK / "models").glob(f"{name}.*")}
    found |= {p.relative_to(PACK).as_posix() for p in (PACK / "sound").rglob("*.wav")}
    found |= {p.relative_to(PACK).as_posix() for guns in (tau.FOLDER, *gluon.FOLDERS, *ak.FOLDERS, *portal.FOLDERS, skins.FOLDER) for p in (PACK / guns).glob("*")} | {f"{name}.{ext}" for name in ("materials/sprites/hyperdm_eye", footprint.NAME, *(f"{rays.NAME}_{kind}" for kind in ("ray", "coil"))) for ext in ("vmt", "vtf")}
    return sorted(found)


def relief():
    """The relief of walls and floors that tools.light made, which the maps share."""
    shutil.copytree(ROOT / "run/relief", PACK, dirs_exist_ok=True)


def size(files):
    return sum((PACK / f).stat().st_size for f in files)


def build():
    if PACK.exists():
        shutil.rmtree(PACK)
    print(f"copied {copy_mmod()} files from MMod", flush=True)
    rename_effects()
    muzzles()
    chambers()
    prune()
    tau.build(PACK)
    gluon.build(PACK)
    portal.build(PACK)
    skins.build(PACK)
    ak.build(PACK)
    kick.build(PACK / "models/hyperdm/v_ak.mdl", KICKS)
    for model, names in AGAIN.items():
        again.build(PACK / f"models/hyperdm/{model}.mdl", names)
    order.build(PACK)
    lift()
    blood()
    gibs()
    hums()
    eyes()
    hud.build(PACK)
    shader.build(PACK)
    quiet()
    foliage()
    print(f"outlined {outline.build(PACK, {"portal": portal.plain()})} shapes", flush=True)
    matter.build(PACK)
    print(f"cut up {corpse.build(PACK)} bodies", flush=True)
    print(f"carved {len(statue.build(PACK))} statues", flush=True)
    print(f"sharpened {world.build(PACK)} world materials", flush=True)
    shrink()
    # Published uncompressed, so it comes after the shrinking.
    footprint.build(PACK)
    rays.build(PACK)
    dials.build(PACK)
    sign.build(PACK)
    flares.build(PACK)
    relief()
    files = needs()
    everything = [p.relative_to(PACK) for p in PACK.rglob("*") if p.is_file()]
    total = size(everything)
    print(f"pack: {len(everything)} files, {total / 1e6:.1f} MB; download for other clients: {len(files)} files, {size(files) / 1e6:.1f} MB", flush=True)
    assert total < BUDGET, "over budget"
