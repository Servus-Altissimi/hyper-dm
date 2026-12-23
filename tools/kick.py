"""Stronger kicks for a gun's fire animations: the gun and both arms swing back and up as one.

The client starts an animation about a tenth of a second in, so the kick stands from the first frame and swings back after that.
"""
import struct

import numpy as np

BONE, ANIM = 216, 100
ANIMPOS, ANIMROT, RAWPOS, RAWROT2 = 4, 8, 1, 32
# How much of the kick is left in each frame.
SWING = (1, 1, 1, 0.9, 0.6, 0.35, 0.15, 0.05)


def value(data, at, frame):
    while True:
        valid, total = data[at], data[at + 1]
        if not total:
            return 0
        if total > frame:
            return struct.unpack_from("<h", data, at + 2 + 2 * min(frame, valid - 1))[0]
        frame -= total
        at += 2 + 2 * valid


def curves(data, at, base, scale, frames):
    offsets = struct.unpack_from("<3h", data, at)
    return np.array([[base[i] + (value(data, at + offsets[i], f) * scale[i] if offsets[i] else 0) for i in range(3)] for f in range(frames)])


def early(data, at, frames):
    """The moving part of a bone's three axes, one frame sooner."""
    offsets, head, body = struct.unpack_from("<3h", data, at), [], b""
    for offset in offsets:
        head.append(6 + len(body) if offset else 0)
        if offset:
            body += struct.pack(f"<2B{frames}h", frames, frames, *(value(data, at + offset, min(f + 1, frames - 1)) for f in range(frames)))
    return head, body


def joined(a, b):
    """Two sets of axes in one entry; the offsets of each count from its own start."""
    (one, first), (two, second) = a, b
    return struct.pack("<6h", *(v + 6 if v else 0 for v in one), *(v + len(first) if v else 0 for v in two)) + first + second


def matrix(euler):
    (sx, sy, sz), (cx, cy, cz) = np.sin(euler), np.cos(euler)
    return np.array([[cy * cz, sx * sy * cz - cx * sz, cx * sy * cz + sx * sz],
                     [cy * sz, sx * sy * sz + cx * cz, cx * sy * sz - sx * cz],
                     [-sy, sx * cy, cx * cy]])


def angles(m):
    return np.array([np.arctan2(m[2, 1], m[2, 2]), np.arctan2(-m[2, 0], np.hypot(m[0, 0], m[1, 0])), np.arctan2(m[1, 0], m[0, 0])])


def turned(quat):
    x, y, z, w = quat
    return np.array([[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
                     [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
                     [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]])


def quat64(data, at):
    bits = int.from_bytes(data[at:at + 8], "little")
    xyz = [((bits >> shift & 0x1FFFFF) - 1048576) / 1048576.5 for shift in (0, 21, 42)]
    w = max(0, 1 - sum(v * v for v in xyz)) ** 0.5
    return *xyz, -w if bits >> 63 else w


def pack(rows, base, scale):
    head, body = [], b""
    for i in range(3):
        head.append(6 + len(body))
        steps = np.round((rows[:, i] - base[i]) / scale[i])
        if abs(steps).max() > 32767:
            raise ValueError(f"axis {i} moves out of range")
        body += struct.pack("<2B", len(rows), len(rows)) + steps.astype("<i2").tobytes()
    return head, body


def build(path, kicks):
    """`kicks` holds for each animation the units back and the degrees up."""
    data = bytearray(path.read_bytes())
    count, bones = struct.unpack_from("<2i", data, 156)
    total, anims = struct.unpack_from("<2i", data, 180)
    label = lambda at: data[at:data.index(b"\0", at)].decode("latin1")
    # The game reads the scales from a second table.
    second, = struct.unpack_from("<i", data, 400)
    linear = second + struct.unpack_from("<i", data, second + 16)[0]
    copied = linear + struct.unpack_from("<i", data, linear + 32)[0]
    roots = [i for i in range(count) if struct.unpack_from("<i", data, bones + i * BONE + 4)[0] < 0]
    found = {label(at + struct.unpack_from("<i", data, at + 4)[0]).lstrip("@"): at for at in range(anims, anims + total * ANIM, ANIM)}
    starts = sorted(at + struct.unpack_from("<i", data, at + 56)[0] for at in found.values())
    for name, (back, up) in kicks.items():
        desc = found[name]
        frames, = struct.unpack_from("<i", data, desc + 16)
        at = desc + struct.unpack_from("<i", data, desc + 56)[0]
        end = next((s for s in starts if s > at), len(data))
        poses, entries = {}, []
        while True:
            bone, flags, step = struct.unpack_from("<BBh", data, at)
            body = bytes(data[at + 4:at + step if step else end])
            if flags == ANIMPOS | ANIMROT:
                body = joined(early(data, at + 4, frames), early(data, at + 10, frames))
            elif flags in (ANIMROT, ANIMPOS):
                head, moves = early(data, at + 4, frames)
                body = struct.pack("<3h", *head) + moves
            entries.append((bone, flags, body))
            if bone in roots:
                if flags & RAWROT2:
                    # The arms stand still in every animation of the gun, so nothing else reads this scale.
                    for scale in (bones + bone * BONE + 84, copied + bone * 12):
                        struct.pack_into("<3f", data, scale, *[1e-4] * 3)
                rest = struct.unpack_from("<3f", data, bones + bone * BONE + 32), struct.unpack_from("<3f", data, bones + bone * BONE + 72)
                spin = struct.unpack_from("<3f", data, bones + bone * BONE + 60), struct.unpack_from("<3f", data, bones + bone * BONE + 84)
                if flags == ANIMPOS | ANIMROT:
                    later = [min(f + 1, frames - 1) for f in range(frames)]
                    turns = [matrix(e) for e in curves(data, at + 4, *spin, frames)[later]]
                    places = curves(data, at + 10, *rest, frames)[later]
                elif flags == RAWPOS | RAWROT2:
                    turns = [turned(quat64(data, at + 4))] * frames
                    places = np.tile(np.frombuffer(data, "<f2", 3, at + 12).astype(float), (frames, 1))
                else:
                    raise ValueError(f"{name}: bone {bone} has flags {flags}")
                poses[bone] = turns, places, rest, spin
            if not step:
                break
            at += step
        pivot = poses[roots[-1]][1][0]
        out = b""
        for i, (bone, flags, body) in enumerate(entries):
            if bone in poses:
                turns, places, rest, spin = poses[bone]
                swing = [SWING[f] if f < len(SWING) else 0 for f in range(frames)]
                lift = [matrix((0, -np.radians(up * s), 0)) for s in swing]
                eulers = np.unwrap([spin[0], *(angles(l @ t) for l, t in zip(lift, turns))], axis=0)[1:]
                moved = np.array([l @ (p - pivot) + pivot - (back * s, 0, 0) for l, p, s in zip(lift, places, swing)])
                body = joined(pack(eulers, *spin), pack(moved, *rest))
                flags = ANIMPOS | ANIMROT
            out += struct.pack("<BBh", bone, flags, len(body) + 4 if i < len(entries) - 1 else 0) + body
        data += b"\0" * (-len(data) % 4)
        struct.pack_into("<i", data, desc + 56, len(data) - desc)
        data += out
    data += b"\0" * (-len(data) % 4)
    struct.pack_into("<i", data, 76, len(data))
    path.write_bytes(data)
