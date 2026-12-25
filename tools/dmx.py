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


def rename(path, name):
    """Gives every element of a type and name the name that name(type, name) returns. Nothing in the file counts bytes, so only the names move."""
    data = path.read_bytes()
    at = data.index(b"\n\0") + 2
    end = lambda at: data.index(b"\0", at)
    words, at = struct.unpack_from("<H", data, at)[0], at + 2
    kinds = []
    for _ in range(words):
        kinds.append(data[at:end(at)].decode("latin1"))
        at = end(at) + 1
    count, at = struct.unpack_from("<i", data, at)[0], at + 4
    out = [data[:at]]
    for _ in range(count):
        kind, old = data[at:at + 2], data[at + 2:end(at + 2)].decode("latin1")
        after = end(at + 2) + 17
        out += [kind, name(kinds[struct.unpack("<H", kind)[0]], old).encode("latin1") + b"\0", data[after - 16:after]]
        at = after
    path.write_bytes(b"".join(out) + data[at:])


def materials(path):
    out = set()
    for element in parse(path):
        name = element["attrs"].get("material")
        if name:
            out.add(name.replace("\\", "/").lower().removeprefix("materials/").removesuffix(".vmt"))
    return out


def kind(value):
    if isinstance(value, bool):
        return BOOL
    if isinstance(value, (int, float, str)):
        return {int: INT, float: FLOAT, str: STRING}[type(value)]
    return {3: 10, 4: 8}[len(value)]


def write(path, elements):
    """The reverse of parse, for numbers, text, colours (4 whole numbers) and vectors (3). A list holds elements, by index, and so does the attribute "child"."""
    names = list(dict.fromkeys(name for e in elements for name in (e["type"], *e["attrs"])))
    text = lambda s: s.encode("latin1") + b"\0"
    out = [b"<!-- dmx encoding binary 2 format pcf 1 -->\n\0", struct.pack("<H", len(names)), *map(text, names), struct.pack("<i", len(elements))]
    for i, e in enumerate(elements):
        out += [struct.pack("<H", names.index(e["type"])), text(e["name"]), struct.pack("<4i", 0x72616E, 0, 0, i + 1)]
    for e in elements:
        out.append(struct.pack("<i", len(e["attrs"])))
        for name, value in e["attrs"].items():
            what = ELEMENT + 14 if isinstance(value, list) else ELEMENT if name == "child" else kind(value)
            out.append(struct.pack("<HB", names.index(name), what))
            if isinstance(value, list):
                out.append(struct.pack(f"<{len(value) + 1}i", len(value), *value))
            elif what == ELEMENT:
                out.append(struct.pack("<i", value))
            elif what == BOOL:
                out.append(struct.pack("<B", value))
            elif what == STRING:
                out.append(text(value))
            else:
                out.append(struct.pack("<" + FIXED[what], *(value if isinstance(value, tuple) else (value,))))
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(b"".join(out))
