"""Cones of light one can see under lamps."""
import numpy as np

from tools.vrad import lights, scene


def add(entities, most):
    """A visible cone for lamps that shine down and have none."""
    have = [scene.vector(e["origin"]) for e in entities if e["classname"] == "point_spotlight"]
    out = []
    for e in sorted((e for e in entities if e["classname"] == "light_spot"), key=lambda e: -float(e["_light"].split()[3])):
        at = scene.vector(e["origin"])
        if len(out) == most or lights.aim(e)[2] > -0.8 or any(np.linalg.norm(at - h) < 160 for h in have):
            continue
        have.append(at)
        out.append({"classname": "point_spotlight", "origin": e["origin"], "angles": "90 0 0", "spawnflags": "3", "spotlightlength": "260", "spotlightwidth": "60",
                    "rendercolor": " ".join(e["_light"].split()[:3]), "renderamt": "110", "HDRColorScale": ".5"})
    return out
