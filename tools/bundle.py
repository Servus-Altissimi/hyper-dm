"""Puts files inside a map. A player then downloads one file, where the game would ask for hundreds one after another."""
import io
import re
import struct
import zipfile

HEADER, LUMP, PAK = 8, 16, 40
# What guns and models reflect. The game looks for these under the name of the map.
CUBEMAP = re.compile(r"materials/maps/[^/]+/(c-?\d+_-?\d+_-?\d+(?:\.hdr)?\.vtf|cubemapdefault(?:\.hdr)?\.vtf)", re.I)


def pak_of(bsp):
    offset, length = struct.unpack_from("<2i", bsp, HEADER + LUMP * PAK)
    return offset, length


def bundle(bsp, name, files):
    """The map under a new name, with these files (path in the game: bytes) in its own archive in place of those it has under the same path."""
    offset, length = pak_of(bsp)
    out = io.BytesIO()
    ours = {path.lower(): data for path, data in files.items()}
    # The game reads only stored files, and LZMA ones that zipfile cannot copy as they are.
    with zipfile.ZipFile(io.BytesIO(bsp[offset:offset + length])) as old, zipfile.ZipFile(out, "w", zipfile.ZIP_STORED) as new:
        kept = {info.filename: old.read(info) for info in old.infolist() if info.filename.lower() not in ours}
        seen = {f"materials/maps/{name}/{found[1].lower()}": data for path, data in kept.items() if (found := CUBEMAP.fullmatch(path))}
        for path, data in sorted((kept | seen | ours).items()):
            new.writestr(zipfile.ZipInfo(path), data)
    body = bytearray(bsp[:offset] if offset + length >= len(bsp) - 4 else bsp)
    body += bytes(-len(body) % 4)
    struct.pack_into("<3i4x", body, HEADER + LUMP * PAK, len(body), out.tell(), 0)
    return bytes(body) + out.getvalue()
