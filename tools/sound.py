"""The sounds of a hit, a hit on the head and a kill, made from decaying tones and noise."""
import wave
from pathlib import Path

import numpy as np

OUT = Path(__file__).resolve().parent.parent / "addon/sound/hyperdm"
RATE = 44100


def tone(seconds, pitch, decay, drop=0.0):
    t = np.arange(int(RATE * seconds)) / RATE
    return np.sin(2 * np.pi * (pitch * t - drop * t * t / 2)) * np.exp(-t / decay)


def click(seconds, decay, smooth):
    t = np.arange(int(RATE * seconds)) / RATE
    noise = np.random.default_rng(7).uniform(-1, 1, len(t))
    return np.convolve(noise, np.ones(smooth) / smooth, "same") * np.exp(-t / decay)


def mix(seconds, *parts):
    out = np.zeros(int(RATE * seconds))
    for at, level, part in parts:
        start = int(at * RATE)
        out[start:start + len(part)] += part[:len(out) - start] * level
    # A few samples of ramp at both ends, or the speaker clicks.
    ramp = np.minimum(1, np.minimum(np.arange(len(out)), np.arange(len(out))[::-1]) / 40)
    return out * ramp / np.abs(out).max()


SOUNDS = {
    "hit": (0.55, mix(0.09, (0, 1.0, click(0.03, 0.004, 3)), (0, 0.8, tone(0.08, 1150, 0.016, 4000)))),
    "hit_head": (0.7, mix(0.26, (0, 0.6, click(0.03, 0.004, 2)), (0, 0.8, tone(0.25, 2350, 0.05)), (0, 0.5, tone(0.25, 3530, 0.035)))),
    "kill": (0.85, mix(0.4, (0, 0.7, click(0.05, 0.007, 4)), (0, 1.0, tone(0.3, 150, 0.07, 260)), (0.02, 0.45, tone(0.35, 880, 0.09)), (0.09, 0.45, tone(0.3, 1320, 0.09)))),
}


def build():
    OUT.mkdir(parents=True, exist_ok=True)
    for name, (level, samples) in SOUNDS.items():
        with wave.open(str(OUT / f"{name}.wav"), "wb") as f:
            f.setnchannels(1)
            f.setsampwidth(2)
            f.setframerate(RATE)
            f.writeframes((samples * level * 32767).astype("<i2").tobytes())


if __name__ == "__main__":
    build()
