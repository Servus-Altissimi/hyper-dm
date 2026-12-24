"""Relights the stock maps: python3 -m tools.light [map ...] [--fast]

Each map gets the lights of its row in LOOKS, a painted sky, and light baked by tools/vrad. The result is run/maps/dm_<name>.bsp,
which the build takes in place of the stock map and gives its own name.
Needs g++ and embree 4. One bake takes well under a gigabyte."""
import argparse
import bz2
import os
import re
import subprocess
import sys
import time
from dataclasses import dataclass, field
from collections import Counter
from pathlib import Path

import numpy as np

from tools import cones, pack, puddles, relief, weather
from tools.vrad import bsp as b
from tools.vrad import cubemap, game, heaven, lights, scene

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "run/maps"
WORK = ROOT / "run/light"
HIDDEN = 10
MADE = ROOT / "run/relief"
GAME = Path(os.environ.get("HL2DM", Path.home() / "servers/hl2dm"))
CLIENT = Path(os.environ.get("HL2DM_CLIENT", Path.home() / ".steam/steam/steamapps/common/Half-Life 2 Deathmatch"))

TEAL, ICE, MINT, SODIUM, AMBER, EMBER, RED = (105, 205, 230), (150, 215, 255), (190, 255, 232), (255, 172, 92), (255, 200, 130), (255, 110, 55), (255, 45, 25)


@dataclass
class Lamp:
    """Light for fixtures the map left dark. every picks one in so many; skin is the model's lit one."""
    color: tuple
    bright: float
    # From the middle of the fixture: straight down, and along its own axes.
    down: float = 14
    arm: tuple = (0, 0, 0)
    skin: int | None = None
    every: int = 1
    style: int = 0
    glow: float = 0


@dataclass
class Look:
    # Where the light of the sun or moon goes, and its colour and strength.
    aim: tuple
    sun: tuple
    level: float
    # Colours of the sky overhead and at the horizon, and how strongly it lights the map.
    top: tuple
    low: tuple
    air: float
    fog: tuple
    haze: tuple
    # What becomes of the map's own lamps, by the kind of colour they had: new colour and gain.
    warm: tuple = (SODIUM, 1.0)
    cool: tuple = (TEAL, 1.0)
    mint: tuple = (MINT, 1.0)
    white: tuple = (ICE, 1.0)
    red: tuple = (RED, 1.0)
    lamps: dict = field(default_factory=dict)
    # Extra lights: place, colour, strength, and any key of a light entity.
    add: tuple = ()
    # Lowest light anywhere, so that a dark corner still shows a player.
    floor: tuple = (0.007, 0.012, 0.015)
    spread: float = 0.012
    stars: float = 0.0
    cover: float = 0.5
    clouds: tuple = (0.02, 0.05, 0.06)
    disk: float = 0.02
    glow: dict = field(default_factory=dict)
    puddles: int = 0
    cones: int = 24


NIGHT = dict(top=(0.004, 0.018, 0.035), low=(0.03, 0.12, 0.15), stars=0.9, clouds=(0.012, 0.035, 0.045))
# Clouds with gaps, for a map where it rains.
RAIN = dict(stars=0.0, cover=0.8, clouds=(0.03, 0.06, 0.07))

LOOKS = {
    "lockdown": Look(
        puddles=15, aim=(-24, 200), sun=(150, 215, 255), level=420, air=1.5, fog=(300, 4200, 0.55), haze=(16, 46, 56), **NIGHT,
        warm=(SODIUM, 1.4), cool=(TEAL, 1.3), mint=(MINT, 0.9), white=(AMBER, 1.0),
        lamps={"prison_flourescentlight001b": Lamp(MINT, 130, skin=1, every=3), "prison_flourescentlight001a": Lamp(MINT, 130, skin=1, every=3),
               "prison_cagedlight001a": Lamp(EMBER, 90, every=2)}),
    "overwatch": Look(
        puddles=18, aim=(-36, 50), sun=(150, 210, 255), level=560, air=3.0, fog=(600, 7000, 0.75), haze=(18, 50, 62), **(NIGHT | RAIN),
        warm=(SODIUM, 1.6), mint=(MINT, 1.8), lamps={"lamppost03a_off": Lamp(SODIUM, 3600, down=20, arm=(0, 95, 435), glow=0.9)}),
    "powerhouse": Look(
        puddles=15, aim=(-20, 225), sun=(255, 160, 80), level=1500, air=0.55, top=(0.05, 0.16, 0.24), low=(0.9, 0.42, 0.16), clouds=(0.10, 0.10, 0.13),
        fog=(400, 4200, 0.5), haze=(40, 52, 56), warm=(SODIUM, 1.15), cool=(TEAL, 1.35), mint=(MINT, 1.3)),
    "resistance": Look(
        puddles=9, aim=(-32, 140), sun=(120, 210, 255), level=300, air=1.8, fog=(300, 4500, 0.7), haze=(14, 44, 54), **NIGHT,
        warm=(SODIUM, 1.5), cool=(TEAL, 1.4), mint=(MINT, 1.3)),
    "runoff": Look(
        aim=(-31, 207), sun=(255, 160, 80), level=1300, air=1.7, top=(0.035, 0.15, 0.24), low=(0.75, 0.42, 0.24), clouds=(0.10, 0.13, 0.17),
        fog=(700, 11000, 0.7), haze=(120, 92, 72), warm=(SODIUM, 1.6), mint=(MINT, 1.6), red=(RED, 1.5), floor=(0.012, 0.018, 0.022)),
    "steamlab": Look(
        puddles=15, aim=(-24, 199), sun=(255, 150, 60), level=1700, air=0.8, top=(0.05, 0.16, 0.24), low=(0.8, 0.42, 0.18), clouds=(0.10, 0.10, 0.13),
        fog=(400, 4000, 0.5), haze=(26, 48, 50), warm=(SODIUM, 1.9), cool=(TEAL, 2.0), mint=(MINT, 1.9), white=(AMBER, 1.6),
        lamps={"prison_flourescentlight001a": Lamp(MINT, 160, skin=1, every=2), "lab_flourescentlight001b": Lamp(MINT, 160, every=2)}),
    "underpass": Look(
        puddles=15, aim=(-58, 145), sun=(255, 224, 170), level=1150, air=1.0, top=(0.05, 0.19, 0.34), low=(0.46, 0.60, 0.64), clouds=(0.32, 0.36, 0.40),
        fog=(600, 8000, 0.5), haze=(112, 136, 138), warm=(SODIUM, 1.9), cool=(TEAL, 2.0), mint=(MINT, 1.8), white=(AMBER, 1.8), red=(RED, 1.5)),
}


def kind(color):
    r, g, blue = color
    if r > 1.6 * blue and g < 0.55 * r:
        return "red"
    if r > 1.2 * blue:
        return "warm"
    if g > 1.08 * r and g > 1.02 * blue:
        return "mint"
    return "cool" if blue > 1.08 * r else "white"


def text(values):
    return " ".join(f"{v:g}" for v in values)


def retint(old, look):
    """A light in its new colour, as bright to the eye as before, times the gain."""
    values = [float(v) for v in old.split()]
    color, gain = getattr(look, kind(values[:3]))
    weigh = np.array([0.2126, 0.7152, 0.0722])
    before, after = lights.color(text(values[:3])) @ weigh, lights.color(text(color)) @ weigh
    return color, (values[3] if len(values) > 3 else 255) * gain * before / after


def pooled(e, bright, near=170):
    """Light that hardly fades with distance fills a room evenly. This makes it fade, and leaves it as bright at near units."""
    c, l, q = (float(e.get(f"_{k}_attn") or 0) for k in ("constant", "linear", "quadratic"))
    if c < 1000 or not q:
        return bright
    e["_constant_attn"], e["_linear_attn"], e["_quadratic_attn"] = "0", "0", "1"
    return bright * (c + 1e4 * q) / (c + near * near * q) * near * near / 1e4


def soften(e, core=32):
    """Without a core a wall next to a lamp burns out white. The light 100 units away stays the same."""
    if float(e.get("_quadratic_attn") or 0) and float(e.get("_constant_attn") or 0) < core * core:
        e["_constant_attn"] = str(int(core * core * float(e["_quadratic_attn"])))


def calm(entities, gain=0.75):
    """Orange burns out to yellow sooner than the other colours, so its lamps are dimmer and have a wider core."""
    for e in entities:
        if e["classname"] not in ("light", "light_spot"):
            continue
        *color, bright = (float(v) for v in e["_light"].split())
        if tuple(color) in (SODIUM, AMBER, EMBER):
            e["_light"] = text((*color, round(bright * gain, 1)))
            soften(e, 48)


def deepen(files, names):
    """Water that only had a faint cubemap mirrors what is around it instead."""
    out = {}
    for name in names:
        path = f"materials/{name.lower()}.vmt"
        shader, keys = game.Materials(files).read(name.lower())
        if shader == "water" and "$envmap" in keys and "$reflecttexture" not in keys:
            body = files.read(path).decode("latin1").rstrip()
            more = {"$reflecttexture": "_rt_WaterReflection", "$reflectamount": "0.7", "$reflecttint": "[ 1 0.95 0.9 ]", "$reflectentities": "1"}
            out[path] = (body.removesuffix("}") + '\t"insert"\n\t{\n' + "".join(f'\t\t"{k}" "{v}"\n' for k, v in more.items()) + "\t}\n}\n").encode("latin1")
    return out


def relight(entities, look):
    lamps = []
    for e in entities:
        name = e["classname"]
        if name == "light_environment":
            e |= {"_light": text((*look.sun, look.level)), "pitch": str(look.aim[0]), "angles": f"0 {look.aim[1]} 0"}
        elif name in ("light", "light_spot"):
            color, bright = retint(e["_light"], look)
            e["_light"] = text((*color, round(pooled(e, bright), 1)))
            soften(e)
            lamps.append((scene.vector(e["origin"]), color))
        elif name == "water_lod_control":
            e |= {"cheapwaterstartdistance": "3000", "cheapwaterenddistance": "4000"}
        elif name == "env_sun":
            e |= {"pitch": str(look.aim[0]), "angles": f"0 {look.aim[1]} 0", "rendercolor": text(look.sun), "overlaycolor": text(look.sun)}
        elif name in ("env_fog_controller", "sky_camera"):
            start, end, dense = look.fog
            grow = float(e.get("scale") or 1) if name == "sky_camera" else 1
            e |= {"fogenable": "1", "fogblend": "0", "fogcolor": text(look.haze), "fogstart": f"{start * grow:g}", "fogend": f"{end * grow:g}", "fogmaxdensity": str(dense)}
        elif name == "shadow_control":
            e |= {"color": "20 30 36", "angles": f"{max(45, -look.aim[0])} {look.aim[1]} 0"}
    for e in entities:
        # Glows and beams take the colour of the lamp they belong to.
        if e["classname"] in ("env_sprite", "point_spotlight", "env_lightglow") and lamps and "origin" in e:
            far, color = min(((np.linalg.norm(at - scene.vector(e["origin"])), c) for at, c in lamps), key=lambda x: x[0])
            if far < 160:
                e["rendercolor"] = text(color)
    return entities


def wake(where, static, look):
    """Lights the dark fixtures the table names. Returns the new entities and the props with their lit skins."""
    static, made = static.copy(), []
    paths, taken = where
    for pattern, lamp in look.lamps.items():
        mine = [i for i, p in enumerate(static) if re.search(pattern, paths[p["type"]]) and min(np.linalg.norm(taken - p["at"], axis=1), default=1e9) > 90]
        for i in mine[::lamp.every]:
            if lamp.skin is not None:
                static["skin"][i] = lamp.skin
            at = static["at"][i] - [0, 0, lamp.down] + np.array(lamp.arm) @ scene.turn(static["angles"][i])
            made.append({"classname": "light", "origin": text(np.round(at, 1)), "_light": text((*lamp.color, lamp.bright)), "_quadratic_attn": "1", "_constant_attn": "1000", "style": str(lamp.style)})
            if lamp.glow:
                made.append({"classname": "env_sprite", "origin": text(np.round(at, 1)), "model": "sprites/light_glow03.vmt", "rendermode": "9", "renderamt": "160",
                             "rendercolor": text(lamp.color), "scale": str(lamp.glow), "GlowProxySize": "8", "spawnflags": "1", "framerate": "10"})
    return made, static


def whole(rows, entities):
    """The entities as rows, with the outputs that the map gives more than once. Entities that are new come last."""
    out = [list(e.items()) for e in entities]
    for i, (row, e) in enumerate(zip(rows, entities)):
        many = {k for k, n in Counter(k for k, _ in row).items() if n > 1}
        # The script sets the exposure, so the map keeps its hands off.
        out[i] = [(k, v) for k, v in out[i] if k not in many] + [(k, v) for k, v in row if k in many and (v == e[k] or "tonemap" not in v)]
    return out


def program():
    out, source = WORK / "bake", Path(__file__).parent / "vrad/bake.cpp"
    if not out.exists() or out.stat().st_mtime < source.stat().st_mtime:
        subprocess.run(["g++", "-std=c++20", "-O3", "-march=native", "-o", out, source, "-lembree4", "-lpthread"], check=True)
    return out


def bake(tool, source, out, *more):
    subprocess.run(["nice", tool, source, out, *more], check=True)


def make(name, fast=False):
    look, old = LOOKS[name], f"dm_{name}"
    began = time.time()

    def say(line):
        print(f"{name} {time.time() - began:5.0f}s  {line}", flush=True)

    bsp = b.Bsp(GAME / f"hl2mp/maps/{old}.bsp")
    files = game.Files(CLIENT, bsp.pak())
    made = relief.dress(bsp, files, MADE)
    files.extra |= made
    made |= deepen(files, bsp.names())
    say(f"{len(made)} materials with relief")
    if not fast:
        b_faces = len(bsp.lumps[b.TEXINFO])
        scene.refine(bsp, 8)
        say(f"finer light grid, {(len(bsp.lumps[b.TEXINFO]) - b_faces) // b.TEX.itemsize} new texture placements")
    wet = puddles.spots(bsp, look.puddles, sum(map(ord, name)))
    made |= puddles.lay(bsp, name, wet)
    world = scene.Scene(bsp, files, look.glow)
    say(f"{world.count} points in {sum(len(t[0]) for t in world.tris)} triangles")

    entities = relight(world.entities, look)
    taken = np.array([scene.vector(e["origin"]) for e in entities if e["classname"] in ("light", "light_spot")])
    more, static = wake((world.paths, taken), world.static, look)
    entities += more + [{"classname": "light_spot" if "_cone" in keys else "light", "origin": at, "_light": text((*color, bright)), "_quadratic_attn": "1", "_constant_attn": "1000"} | keys
                        for at, color, bright, keys in look.add]
    calm(entities)
    sky_name = f"hyper_{name}_"
    entities[0] |= {"skyname": sky_name}
    entities += cones.add(entities, look.cones)
    layers = lights.read(entities)
    towards = lights.aim({"pitch": look.aim[0], "angles": f"0 {look.aim[1]} 0"})
    paint = dict(top=look.top, low=look.low, lamp=-towards, glow=(np.array(look.sun) / 255) ** 2.2, disk=look.disk, cover=look.cover, clouds=look.clouds, stars=look.stars)
    layers[0] = np.append(layers[0], lights.sun(towards, lights.color(text((*look.sun, look.level))), look.spread))
    say(f"{sum(map(len, layers.values()))} lights in {len(layers)} styles")

    # The disk itself is the sun above, so the sky gives its light without it.
    sky = lights.sky(lambda d: np.minimum(heaven.paint(d, **paint | {"stars": 0}), 1.0) * look.air)
    quality = dict(samples=100, shadows=8, bounces=2) if fast else dict(samples=576, shadows=32, bounces=4)
    tool, out = program(), {}
    world.pack(WORK / f"{name}.scene", layers[0], sky, **quality)
    for style, own in layers.items():
        source = WORK / f"{name}.scene"
        if style:
            # A lamp that blinks lights little, so a rougher bake does.
            source = WORK / "style.lights"
            scene.write(source, {"lights": own, "sky": np.zeros(sky.shape, "<f4"), "dark": np.ones(1, "<i4"), "set": np.array([196, 16, 2], "<i4")})
            bake(tool, WORK / f"{name}.scene", WORK / "out.light", source)
        else:
            bake(tool, source, WORK / "out.light")
        out[style] = world.load(WORK / "out.light")
        say(f"style {style} baked")
    out[0] = np.maximum(out[0], 0) + np.array(look.floor, np.float32)
    out[0][:, 0].astype("<f4").tofile(WORK / f"{name}.light")
    scene.write(WORK / f"{name}.sky", {"sky": lights.sky(lambda d: heaven.paint(d, **paint), 512).astype("<f4")})
    if fast:
        return

    ambient = sky[[0, 1, 2, 3, 4]].mean((0, 1, 2))
    games = world.store(out, lights.world(bsp, layers, ambient))
    weather.stain(bsp)
    # Props faded out in plain sight. One that fades at nothing is hidden on purpose.
    near = static["fade"][:, 1] > HIDDEN
    static["flags"][near] &= 0xFE
    static["fade"][near] = 0
    games["sprp"][2] = games["sprp"][2][:-static.nbytes] + static.tobytes()
    bsp.set_entities(whole(bsp.entities(), entities))
    pak = world.pak | made | heaven.files(sky_name, paint)
    pak |= cubemap.shoot(bsp, pak, old, lambda cams: shots(name, cams))
    pak |= puddles.mirrors(name, wet, lambda cams: shots(name, cams))
    bsp.set_pak(pak)
    target = OUT / f"{old}.bsp"
    bsp.write(target, games)
    say(f"{target.name}: {target.stat().st_size / 1e6:.1f} MB, {len(bz2.compress(target.read_bytes())) / 1e6:.1f} MB to download")


def shots(name, cams):
    """What cameras see in a baked map: linear colour and distance per pixel."""
    scene.write(WORK / "cams", {"cams": np.array(cams, scene.CAMERA)})
    subprocess.run(["nice", program(), WORK / f"{name}.scene", WORK / "shots", WORK / f"{name}.light", WORK / "cams", WORK / f"{name}.sky"], check=True, stdout=subprocess.DEVNULL)
    all_, at, out = np.fromfile(WORK / "shots", "<f4").reshape(-1, 4), 0, []
    for c in cams:
        size = int(c["w"] * c["h"])
        out.append(all_[at:at + size].reshape(c["h"], c["w"], 4))
        at += size
    return out


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("maps", nargs="*", default=list(LOOKS), help="names without dm_")
    p.add_argument("--fast", action="store_true", help="a rough bake for looking only, no map written")
    args = p.parse_args()
    WORK.mkdir(parents=True, exist_ok=True)
    OUT.mkdir(parents=True, exist_ok=True)
    for name in args.maps:
        if name not in LOOKS:
            sys.exit(f"no map {name}; there are {', '.join(LOOKS)}")
        make(name, args.fast)
    puddles.textures(MADE)
    relief.grains(MADE)
    pack.relief()


if __name__ == "__main__":
    main()
