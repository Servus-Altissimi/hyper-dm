"""Puts the animations of a view model in the order of the game's own, since a server without the pack names them by number."""
import struct

from tools import corpse, hud, vpk

COUNT, FIRST, LENGTH, SIZE = 188, 192, 76, 212
# Where an animation points at other data, counted from its own start.
LABEL, ACTIVITY, BASE = 4, 8, 0
POINTS = [LABEL, ACTIVITY, 28, 60, 64, 152, 156, 160, 168, 172, 180, 184]
NEXT, LAYERS, LAYER_AT, LAYER_SIZE = 136, 148, 152, 24


def listed(data):
    """The name and activity of every animation."""
    count, first = struct.unpack_from("<2i", data, COUNT)

    def word(at, field):
        start = at + struct.unpack_from("<i", data, at + field)[0]
        return data[start:data.index(b"\0", start)].decode("latin1").upper()

    return [(word(at, LABEL), word(at, ACTIVITY)) for at in range(first, first + count * SIZE, SIZE)]


def pick(own, stock):
    """Which of its own animations a model needs at every number: the game's first, by activity, then the rest."""
    left, order = list(range(len(own))), []
    for name, activity in stock:
        same = [i for i in left if own[i][1] == activity]
        found = next((i for i in same if own[i][0] == name), same[0] if same else None)
        if found is None:
            # The game has one more than the pack: its last likeness again, or the idle.
            found = next((i for i in reversed(range(len(own))) if own[i][1] == activity), 0)
        else:
            left.remove(found)
        order.append(found)
    return order + left


def reorder(data, order):
    out = bytearray(data)
    first, = struct.unpack_from("<i", data, FIRST)
    out += b"\0" * (-len(out) % 16)
    start = len(out)
    for new, old in enumerate(order):
        was, now = first + old * SIZE, start + new * SIZE
        entry = bytearray(data[was:was + SIZE])
        struct.pack_into("<i", entry, BASE, -now)
        for field in POINTS:
            if (value := struct.unpack_from("<i", entry, field)[0]) != 0:
                struct.pack_into("<i", entry, field, value + was - now)
        after, = struct.unpack_from("<i", entry, NEXT)
        if after > 0:
            struct.pack_into("<i", entry, NEXT, order.index(after))
        out += entry
    for old in set(order):
        was = first + old * SIZE
        layers, at = struct.unpack_from("<2i", data, was + LAYERS)
        for i in range(layers):
            spot = was + at + i * LAYER_SIZE
            struct.pack_into("<h", out, spot, order.index(struct.unpack_from("<h", data, spot)[0]))
    struct.pack_into("<2i", out, COUNT, len(order), start)
    struct.pack_into("<i", out, LENGTH, len(out))
    return bytes(out)


def stock():
    """The game's own view models by path."""
    def view(path):
        return path.startswith("models/weapons/v_") and path.endswith(".mdl")

    return dict(vpk.read(corpse.HL2 / "hl2_misc_dir.vpk", view)) | dict(vpk.read(hud.STOCK, view))


def build(pack):
    done = 0
    for name, body in stock().items():
        path = pack / name
        if not path.exists():
            continue
        data = path.read_bytes()
        order = pick(listed(data), listed(body))
        if order != list(range(len(order))):
            path.write_bytes(reorder(data, order))
            done += 1
    return done


if __name__ == "__main__":
    print(f"put {build(hud.ROOT / 'run/pack')} guns in the game's order")
