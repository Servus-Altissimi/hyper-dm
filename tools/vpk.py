import struct


def read(directory, wanted):
    """Yields (path, bytes) for every file in a VPK that wanted(path) accepts."""
    data = directory.read_bytes()
    _, version, tree = struct.unpack_from("<III", data)
    start = 12 if version == 1 else 28
    at = start

    def string():
        nonlocal at
        end = data.index(b"\0", at)
        out = data[at:end].decode("latin1")
        at = end + 1
        return out

    while ext := string():
        while folder := string():
            while name := string():
                _, preload, archive, offset, length, _ = struct.unpack_from("<IHHIIH", data, at)
                at += 18
                body = data[at:at + preload]
                at += preload
                path = f"{folder}/{name}.{ext}".lower()
                if not wanted(path):
                    continue
                if length and archive == 0x7FFF:
                    body += data[start + tree + offset:start + tree + offset + length]
                elif length:
                    with open(directory.with_name(directory.name.replace("_dir.vpk", f"_{archive:03d}.vpk")), "rb") as f:
                        f.seek(offset)
                        body += f.read(length)
                yield path, body
