import struct

ELEMENT, INT, FLOAT, BOOL, STRING, BINARY = 1, 2, 3, 4, 5, 6
FIXED = {INT: "i", FLOAT: "f", 7: "i", 8: "4B", 9: "2f", 10: "3f", 11: "4f", 12: "3f", 13: "4f", 14: "16f"}


def parse(path):
    """Elements of a binary DMX 2 particle file, as dicts with type, name and attrs."""
    data = path.read_bytes()
    at = data.index(b"\n\0") + 2
    assert b"encoding binary 2 " in data[:at], f"{path.name} is not binary DMX 2"

    def read(fmt):
        nonlocal at
        out = struct.unpack_from("<" + fmt, data, at)
        at += struct.calcsize("<" + fmt)
        return out[0] if len(out) == 1 else out

    def string():
        nonlocal at
        end = data.index(b"\0", at)
        out = data[at:end].decode("latin1")
        at = end + 1
        return out

    def value(kind):
        nonlocal at
        if kind == ELEMENT:
            return read("i")
        if kind == BOOL:
            return bool(read("B"))
        if kind == STRING:
            return string()
        if kind == BINARY:
            size = read("i")
            at += size
            return data[at - size:at]
        return read(FIXED[kind])

    names = [string() for _ in range(read("H"))]
    elements = []
    for _ in range(read("i")):
        kind = names[read("H")]
        elements.append({"type": kind, "name": string(), "attrs": {}})
        at += 16
    for element in elements:
        for _ in range(read("i")):
            name, kind = names[read("H")], read("B")
            if kind <= 14:
                element["attrs"][name] = value(kind)
            else:
                element["attrs"][name] = [value(kind - 14) for _ in range(read("i"))]
    return elements


def materials(path):
    out = set()
    for element in parse(path):
        name = element["attrs"].get("material")
        if name:
            out.add(name.replace("\\", "/").lower().removeprefix("materials/").removesuffix(".vmt"))
    return out
