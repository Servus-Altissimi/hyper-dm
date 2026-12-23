"""Twins of gun animations. The client starts an animation only when its number changes, so one that follows itself needs a second number."""
import struct

SEQUENCE = 212
# Places in a sequence that hold a distance from its own start.
POINTERS = (4, 8, 28, 60, 64, 152, 156, 160, 168, 172, 180, 184)


def text(data, at):
    return data[at:data.index(b"\0", at)].decode("latin1")


def build(path, names):
    data = bytearray(path.read_bytes())
    count, start = struct.unpack_from("<2i", data, 188)
    table = [bytearray(data[at:at + SEQUENCE]) for at in range(start, start + count * SEQUENCE, SEQUENCE)]
    origin = [start + i * SEQUENCE for i in range(count)]
    label = [text(data, at + struct.unpack_from("<i", data, at + 4)[0]) for at in origin]
    data += b"\0" * (-len(data) % 4)
    first = len(data)
    table += [bytearray(table[label.index(name)]) for name in names]
    origin += [origin[label.index(name)] for name in names]
    strings = b"\0"
    for i, seq in enumerate(table):
        at = first + i * SEQUENCE
        for place in POINTERS:
            distance = struct.unpack_from("<i", seq, place)[0]
            if distance:
                struct.pack_into("<i", seq, place, origin[i] + distance - at)
        struct.pack_into("<i", seq, 0, -at)
        if i >= count:
            end = first + len(table) * SEQUENCE
            # No activity, so the game never picks a twin by itself.
            struct.pack_into("<2i", seq, 4, end + len(strings) - at, end - at)
            struct.pack_into("<2i", seq, 16, -1, 0)
            strings += f"{names[i - count]}_again".encode() + b"\0"
        data += seq
    data += strings
    data += b"\0" * (-len(data) % 4)
    struct.pack_into("<2i", data, 188, len(table), first)
    struct.pack_into("<i", data, 76, len(data))
    path.write_bytes(data)
