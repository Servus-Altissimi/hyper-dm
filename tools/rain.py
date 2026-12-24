"""Rain as particles: streaks that fall to the ground, and a crown and a ring where they land. It falls only where a map is open to the sky.

    python3 -m tools.rain              write where it falls for the script
"""
import tempfile
from pathlib import Path

import numpy as np

from tools import dmx, light, shafts, vtf
from tools.vrad import bsp as b
from tools.vrad import game, scene

MAPS = ("overwatch",)
TARGET = light.ROOT / "addon/scripts/vscripts/hyperdm_showers.nut"
SYSTEMS = "particles/hyperdm_rain.pcf"
HOME = "particle/hyperdm"
STEP = 32
# Widths of the squares it falls in, in steps, and how uneven the ground of one may be.
SQUARES = {8: 24, 4: 28, 3: 36}
# How far from where players come it still rains, and the highest ground it reaches.
AROUND, ROOF = 800, 560
TALL, SPEED = 620.0, 1150.0
# Drops and splashes a second on a square of 256 units.
DROPS, SPLASHES = 130.0, 90.0
FAR = 1700.0
# The game draws no trails with a SpriteCard, so the streak has a plain material.
MATERIAL = """%s
{
	"$basetexture" "%s/%s"
	"$additive" "1"
	"$vertexcolor" "1"
	"$vertexalpha" "1"
}
"""


def pictures():
    """The streak, the crown of drops that jumps up and the ring that spreads, as brightness."""
    y, x = np.meshgrid(np.linspace(-1, 1, 64), np.linspace(-1, 1, 64), indexing="ij")
    streak = np.exp(-(x / 0.28) ** 2) * np.clip(1 - y ** 2, 0, 1)
    ring = np.exp(-((np.hypot(x, y) - 0.72) / 0.10) ** 2)
    crown = np.zeros_like(x)
    for lean, high in ((-0.75, 0.55), (-0.4, 0.95), (0.05, 1.25), (0.45, 0.85), (0.8, 0.5)):
        up = np.clip((0.9 - y) / high, 0, 1)
        crown = np.maximum(crown, np.exp(-((x - lean * up) / 0.09) ** 2) * (up < 1) * (y < 0.9) * (1 - 0.5 * up))
        crown = np.maximum(crown, np.exp(-((x - lean) ** 2 + (y - 0.9 + high) ** 2) / 0.006))
    return {"rain_streak": streak, "rain_ring": ring, "rain_crown": crown}


def system(out, name, material, count, rate, life, box, radius, alpha, move=(), render=None, far=FAR):
    """Adds a particle system to the elements in out. Returns its index."""
    def add(function, **keys):
        out.append({"type": "DmeParticleOperator", "name": function, "attrs": {"functionName": function} | {k.replace("_", " ") if k in SPACED else k: v for k, v in keys.items()}})
        return len(out) - 1

    low, high = box
    attrs = {"renderers": [add(*render[:1], **render[1])], "operators": [add("Lifespan Decay"), add("Movement Basic", drag=0.0, gravity=(0.0, 0.0, 0.0)), *(add(f, **k) for f, k in move)],
             "initializers": [add("Position Within Box Random", min=low, max=high), add("Lifetime Random", lifetime_min=life[0], lifetime_max=life[1]),
                              add("Radius Random", radius_min=radius[0], radius_max=radius[1]), add("Alpha Random", alpha_min=alpha[0], alpha_max=alpha[1]),
                              add("Color Random", color1=(170, 205, 225, 255), color2=(205, 225, 235, 255))],
             "emitters": [add("emit_continuously", emission_rate=rate)], "children": [], "forces": [], "constraints": [],
             "max_particles": count, "material": f"{HOME}/{material}.vmt", "bounding_box_min": low, "bounding_box_max": high, "maximum draw distance": far, "batch particle systems": True}
    out.append({"type": "DmeParticleSystemDefinition", "name": name, "attrs": attrs})
    return len(out) - 1


SPACED = {"max_length", "min_length", "length_fade_in_time"}


def effects():
    out, found = [{"type": "DmElement", "name": "rain", "attrs": {}}], []
    for square in SQUARES:
        half, part = square * STEP / 2, (square / 8) ** 2
        floor, top = ((-half, -half, 1.0), (half, half, 1.5)), ((-half, -half, TALL), (half, half, TALL + 60))
        ring = system(out, f"hyperdm_rain_ring_{square}", "rain_ring", 60, SPLASHES * part, (0.25, 0.35), floor, (4.5, 8.5), (120, 210),
                      [("Radius Scale", dict(radius_start_scale=0.15, radius_end_scale=1.0, start_time=0.0, end_time=1.0)), ("Alpha Fade and Decay", dict(start_alpha=1.0, end_alpha=0.0, start_fade_out_time=0.2, end_fade_out_time=1.0))],
                      ("render_animated_sprites", dict(orientation_type=2)), 900.0)
        crown = system(out, f"hyperdm_rain_crown_{square}", "rain_crown", 40, SPLASHES * part, (0.12, 0.2), ((-half, -half, 3.0), (half, half, 3.5)), (4.0, 7.0), (170, 255),
                       [("Radius Scale", dict(radius_start_scale=0.4, radius_end_scale=1.0, start_time=0.0, end_time=1.0)), ("Alpha Fade and Decay", dict(start_alpha=1.0, end_alpha=0.0, start_fade_out_time=0.3, end_fade_out_time=1.0))],
                       ("render_animated_sprites", dict(orientation_type=1)), 1100.0)
        fall = system(out, f"hyperdm_rain_{square}", "rain_streak", 140, DROPS * part, (TALL / SPEED, TALL / SPEED), top, (0.9, 1.5), (110, 200),
                      render=("render_sprite_trail", dict(max_length=70.0, min_length=40.0, length_fade_in_time=0.0)))
        out[fall]["attrs"]["bounding_box_min"] = (-half, -half, 0.0)
        for function, keys in (("Velocity Random", dict(speed_in_local_coordinate_system_min=(0.0, 0.0, -SPEED), speed_in_local_coordinate_system_max=(0.0, 0.0, -SPEED))),
                               ("Trail Length Random", dict(length_min=0.04, length_max=0.06))):
            out.append({"type": "DmeParticleOperator", "name": function, "attrs": {"functionName": function} | keys})
            out[fall]["attrs"]["initializers"].append(len(out) - 1)
        for child in (ring, crown):
            out.append({"type": "DmeParticleChild", "name": out[child]["name"], "attrs": {"child": child, "delay": 0.0}})
            out[fall]["attrs"]["children"].append(len(out) - 1)
        found += [ring, crown, fall]
    out[0]["attrs"]["particleSystemDefinitions"] = found
    return out


def files():
    """What a map with rain carries, by its path in the game."""
    with tempfile.TemporaryDirectory() as folder:
        folder = Path(folder)
        dmx.write(folder / SYSTEMS, effects())
        for name, picture in pictures().items():
            image = np.full((64, 64, 4), 255, np.uint8)
            image[..., 3] = np.clip(picture, 0, 1) * 255
            image[..., :3] = image[..., 3:]
            vtf.write(folder / f"materials/{HOME}/{name}.vtf", image)
            (folder / f"materials/{HOME}/{name}.vmt").write_text(MATERIAL % ("UnlitGeneric" if name == "rain_streak" else "SpriteCard", HOME, name))
        return {p.relative_to(folder).as_posix(): p.read_bytes() for p in folder.rglob("*") if p.is_file()}


def squares(ground, corner, near):
    """Covers the ground, heights by step, with squares that are even enough, the biggest first: [(steps, middle)]."""
    out, free = [], np.isfinite(ground) & (ground < ROOF)
    for size, uneven in SQUARES.items():
        for row in range(ground.shape[0] - size + 1):
            for col in range(ground.shape[1] - size + 1):
                part = np.s_[row:row + size, col:col + size]
                at = corner + (np.array([col, row]) + size / 2) * STEP
                if free[part].all() and np.ptp(ground[part]) <= uneven and near(at):
                    out.append((size, (*at, np.median(ground[part]))))
                    free[part] = False
    return out


def fall(name):
    """Where it rains on a map, seen from high above."""
    bsp = b.Bsp(light.GAME / f"hl2mp/maps/dm_{name}.bsp")
    world = scene.Scene(bsp, game.Files(light.CLIENT, bsp.pak()), light.LOOKS[name].glow)
    spots = np.array([scene.vector(e["origin"])[:2] for e in map(dict, bsp.entities()) if e["classname"].startswith(("info_player", "item_", "weapon_"))])
    wide = max(SQUARES) * STEP
    low, high = np.floor((spots.min(0) - AROUND) / wide) * wide, np.ceil((spots.max(0) + AROUND) / wide) * wide
    x, y = np.meshgrid(*(np.arange(a + STEP / 2, c, STEP) for a, c in zip(low, high)))
    tris = shafts.solid(world)
    top = tris[..., 2].max() + 8
    ground = top - shafts.meets(np.stack([x.ravel(), y.ravel(), np.full(x.size, top)], 1), np.array([0.0, 0.0, -1.0]), tris).reshape(x.shape)
    return squares(ground, low, lambda at: np.linalg.norm(spots - at, axis=1).min() < AROUND)


def main():
    lines = []
    for name in MAPS:
        found = fall(name)
        print(f"{name}: {len(found)} squares, {[sum(s == k for s, _ in found) for k in SQUARES]} by size", flush=True)
        rows = ",\n".join("\t\t" + ", ".join(f"[{s}, Vector({at[0]:.0f}, {at[1]:.0f}, {at[2]:.0f})]" for s, at in found[i:i + 4]) for i in range(0, len(found), 4))
        lines.append(f"\t{name} = [\n{rows}\n\t]")
    TARGET.write_text("// Written by python3 -m tools.rain.\n::HyperShowers <- {\n" + ",\n".join(lines) + "\n};\n")


if __name__ == "__main__":
    main()
