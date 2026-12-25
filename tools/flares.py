"""The particles of the great guns and of plain shots: sparks, glows and smoke."""
import numpy as np

from tools import dmx, vtf

SYSTEMS = "particles/hyperdm_guns.pcf"
HOME = "particle/hyperdm"
FAR = 5000.0
BLUE, PALE = (70, 130, 255, 255), (190, 225, 255, 255)
ICE = (90, 200, 255, 255)
ORANGE, GOLD = (255, 120, 30, 255), (255, 215, 140, 255)
GREY, ASH = (120, 120, 125, 255), (80, 78, 76, 255)
# The game draws no trails with a SpriteCard, so sparks have a plain material.
SHADERS = {"gun_spark": ("UnlitGeneric", "$additive"), "gun_glow": ("SpriteCard", "$additive"), "gun_smoke": ("SpriteCard", "$translucent")}
MATERIAL = """%s
{
	"$basetexture" "%s/%s"
	"%s" "1"
	"$vertexcolor" "1"
	"$vertexalpha" "1"
}
"""


def pictures():
    y, x = np.meshgrid(np.linspace(-1, 1, 64), np.linspace(-1, 1, 64), indexing="ij")
    far = np.hypot(x, y)
    rng, f = np.random.default_rng(4), np.fft.fftfreq(64) * 64
    r = np.hypot(*np.meshgrid(f, f))
    r[0, 0] = 1
    noise = np.real(np.fft.ifft2(np.fft.fft2(rng.standard_normal((64, 64))) / r ** 1.6 * (r > 0.5)))
    return {"gun_spark": np.exp(-(x / 0.3) ** 2) * np.clip(1 - y ** 2, 0, 1),
            "gun_glow": np.clip(1 - far, 0, 1) ** 2.2 + 0.6 * np.exp(-(far / 0.12) ** 2),
            "gun_smoke": np.clip(1 - far, 0, 1) ** 1.2 * np.clip(0.75 + 0.3 * noise / noise.std(), 0, 1)}


class Systems:
    def __init__(self):
        self.out, self.found = [{"type": "DmElement", "name": "guns", "attrs": {}}], []

    def add(self, function, keys):
        self.out.append({"type": "DmeParticleOperator", "name": function, "attrs": {"functionName": function} | keys})
        return len(self.out) - 1

    def system(self, name, material, colors, life, radius, alpha, count=None, rate=None, speed=None, ahead=None, pull=0.0, drag=0.0, trail=None, grow=None, fade=0.3, reach=0.0, children=()):
        """count particles at once, or rate of them every second. ahead is the slowest and fastest speed in the system's own space, with x forward."""
        starts = [("Position Within Sphere Random", {"distance_max": reach} | ({"speed_min": speed[0], "speed_max": speed[1]} if speed else {})),
                  ("Lifetime Random", {"lifetime_min": life[0], "lifetime_max": life[1]}), ("Radius Random", {"radius_min": radius[0], "radius_max": radius[1]}),
                  ("Alpha Random", {"alpha_min": alpha[0], "alpha_max": alpha[1]}), ("Color Random", {"color1": colors[0], "color2": colors[1]})]
        if ahead:
            starts.append(("Velocity Random", {"speed_in_local_coordinate_system_min": ahead[0], "speed_in_local_coordinate_system_max": ahead[1]}))
        steps = [("Lifespan Decay", {}), ("Movement Basic", {"gravity": (0.0, 0.0, pull), "drag": drag}), ("Alpha Fade and Decay", {"start_alpha": 1.0, "end_alpha": 0.0, "start_fade_out_time": fade, "end_fade_out_time": 1.0})]
        if grow:
            steps.append(("Radius Scale", {"radius_start_scale": grow[0], "radius_end_scale": grow[1], "start_time": 0.0, "end_time": 1.0}))
        if trail:
            starts.append(("Trail Length Random", {"length_min": trail[0], "length_max": trail[1]}))
            render = ("render_sprite_trail", {"max length": 60.0, "min length": 1.0, "length fade in time": 0.02})
        else:
            starts.append(("Rotation Random", {"rotation_offset_max": 360.0}))
            render = ("render_animated_sprites", {})
        emit = ("emit_instantaneously", {"num_to_emit": count}) if count else ("emit_continuously", {"emission_rate": rate})
        attrs = {"renderers": [self.add(*render)], "operators": [self.add(*step) for step in steps], "initializers": [self.add(*start) for start in starts], "emitters": [self.add(*emit)],
                 "children": [], "forces": [], "constraints": [], "max_particles": count or int(rate * life[1]) + 4, "material": f"{HOME}/{material}.vmt",
                 "bounding_box_min": (-40.0, -40.0, -40.0), "bounding_box_max": (40.0, 40.0, 40.0), "maximum draw distance": FAR}
        for child in children:
            self.out.append({"type": "DmeParticleChild", "name": self.out[child]["name"], "attrs": {"child": child, "delay": 0.0}})
            attrs["children"].append(len(self.out) - 1)
        self.out.append({"type": "DmeParticleSystemDefinition", "name": f"hyperdm_{name}", "attrs": attrs})
        self.found.append(len(self.out) - 1)
        return self.found[-1]

    def elements(self):
        self.out[0]["attrs"]["particleSystemDefinitions"] = self.found
        return self.out


def effects():
    s = Systems()
    spark, glow, smoke = SHADERS
    for gun, tone, pale in (("gluon", BLUE, PALE), ("matter_combine", ICE, PALE), ("matter_rebels", ORANGE, GOLD)):
        boil = s.system(f"{gun}_hit_glow", glow, (tone, pale), (0.06, 0.1), (12.0, 24.0), (90, 170), rate=28.0, reach=3.0)
        haze = s.system(f"{gun}_hit_smoke", smoke, (GREY, tone), (0.5, 0.9), (5.0, 8.0), (30, 60), rate=14.0, speed=(8.0, 30.0), pull=60.0, grow=(1.0, 3.0), fade=0.1)
        s.system(f"{gun}_hit", spark, (tone, pale), (0.15, 0.45), (0.8, 1.6), (180, 255), rate=80.0, speed=(90.0, 320.0), pull=-500.0, drag=0.03, trail=(0.03, 0.06), children=(boil, haze))
        crackle = s.system(f"{gun}_muzzle_sparks", spark, (tone, pale), (0.05, 0.12), (0.3, 0.6), (150, 255), rate=30.0, speed=(40.0, 110.0), trail=(0.03, 0.06))
        s.system(f"{gun}_muzzle", glow, (tone, pale), (0.04, 0.08), (3.0, 6.0), (80, 150), rate=25.0, reach=0.5, children=(crackle,))

    flash = s.system("tau_hit_flash", glow, (ORANGE, GOLD), (0.1, 0.14), (22.0, 28.0), (220, 255), count=2, grow=(1.0, 0.3))
    puff = s.system("tau_hit_smoke", smoke, (ASH, GREY), (0.6, 1.1), (5.0, 9.0), (50, 90), count=4, ahead=((15.0, -15.0, -5.0), (60.0, 15.0, 25.0)), grow=(1.0, 2.8), fade=0.1)
    s.system("tau_hit", spark, (ORANGE, GOLD), (0.2, 0.6), (0.7, 1.4), (200, 255), count=26, ahead=((60.0, -200.0, -160.0), (380.0, 200.0, 260.0)), pull=-650.0, drag=0.03, trail=(0.03, 0.07), children=(flash, puff))
    flash = s.system("tau_blast_flash", glow, (ORANGE, GOLD), (0.16, 0.22), (60.0, 80.0), (230, 255), count=3, grow=(1.0, 0.2))
    puff = s.system("tau_blast_smoke", smoke, (ASH, GREY), (0.9, 1.7), (10.0, 18.0), (70, 120), count=9, ahead=((20.0, -60.0, -40.0), (140.0, 60.0, 70.0)), drag=0.05, grow=(1.0, 3.2), fade=0.1)
    embers = s.system("tau_blast_embers", glow, (ORANGE, GOLD), (0.6, 1.4), (0.8, 1.8), (200, 255), count=20, ahead=((40.0, -120.0, -60.0), (200.0, 120.0, 180.0)), pull=-160.0, drag=0.05)
    s.system("tau_blast", spark, (ORANGE, GOLD), (0.3, 0.9), (1.0, 2.2), (220, 255), count=60, ahead=((100.0, -420.0, -340.0), (800.0, 420.0, 480.0)), pull=-650.0, drag=0.03, trail=(0.03, 0.08), children=(flash, puff, embers))
    whirl = s.system("tau_charge_sparks", spark, (ORANGE, GOLD), (0.08, 0.16), (0.3, 0.6), (160, 255), rate=45.0, speed=(-150.0, -60.0), reach=16.0, trail=(0.04, 0.08))
    s.system("tau_charge", glow, (ORANGE, GOLD), (0.05, 0.09), (7.0, 15.0), (110, 200), rate=28.0, reach=1.0, children=(whirl,))
    s.system("tau_muzzle", glow, (ORANGE, GOLD), (0.06, 0.09), (10.0, 15.0), (160, 220), count=2, grow=(1.0, 0.3))

    flash = s.system("shot_hit_flash", glow, (ORANGE, GOLD), (0.04, 0.06), (5.0, 8.0), (140, 200), count=1)
    s.system("shot_hit", spark, (GOLD, ORANGE), (0.1, 0.3), (0.35, 0.7), (180, 255), count=9, ahead=((50.0, -120.0, -90.0), (280.0, 120.0, 170.0)), pull=-600.0, trail=(0.02, 0.05), children=(flash,))
    s.system("shot_smoke", smoke, (GREY, GREY), (0.4, 0.8), (1.5, 2.5), (18, 34), count=2, ahead=((25.0, -4.0, 4.0), (70.0, 4.0, 14.0)), drag=0.08, grow=(1.0, 4.0), fade=0.05)
    return s.elements()


def build(pack):
    dmx.write(pack / SYSTEMS, effects())
    for name, picture in pictures().items():
        image = np.full((64, 64, 4), 255, np.uint8)
        light = (np.clip(picture, 0, 1) * 255)[..., None]
        shader, blend = SHADERS[name]
        image[..., 3:] = light
        if blend == "$additive":
            image[..., :3] = light
        vtf.write(pack / f"materials/{HOME}/{name}.vtf", image)
        (pack / f"materials/{HOME}/{name}.vmt").write_text(MATERIAL % (shader, HOME, name, blend))
