"""Puts files inside a map. A player then downloads one file, where the game would ask for hundreds one after another."""
import io
import re
import struct
import zipfile

HEADER, LUMP, PAK = 8, 16, 40
ENTITIES, OCCLUSION, OFF = 0, 9, 1
# What guns and models reflect. The game looks for these under the name of the map.
CUBEMAP = re.compile(r"materials/maps/[^/]+/(c-?\d+_-?\d+_-?\d+(?:\.hdr)?\.vtf|cubemapdefault(?:\.hdr)?\.vtf)", re.I)


def pak_of(bsp):
    offset, length = struct.unpack_from("<2i", bsp, HEADER + LUMP * PAK)
    return offset, length


def unwalled(bsp):
    """The map with its hiding walls off from the start, as the server keeps them. A game that misses the word they went off hides props behind them."""
    out = bytearray(bsp)
    offset, length, version = struct.unpack_from("<3i", out, HEADER + LUMP * OCCLUSION)
    if length:
        size = 40 if version >= 2 else 36
        for i in range(struct.unpack_from("<i", out, offset)[0]):
            at = offset + 4 + i * size
            struct.pack_into("<i", out, at, struct.unpack_from("<i", out, at)[0] | OFF)
    offset, length = struct.unpack_from("<2i", out, HEADER + LUMP * ENTITIES)
    text = re.sub(rb'("classname" "func_occluder"[^}]*?"StartActive" ")1"|("StartActive" ")1"([^}]*?"classname" "func_occluder")',
                  lambda m: m[1] + b'0"' if m[1] else m[2] + b"0" + b'"' + m[3], bytes(out[offset:offset + length]))
    out[offset:offset + length] = text
    return bytes(out)


def bundle(bsp, name, files):
    """The map under a new name, with these files (path in the game: bytes) in its own archive in place of those it has under the same path."""
    bsp = unwalled(bsp)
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


def pictures(bsp, folder):
    """The pictures in this folder of materials that the materials in the map's archive use, by their path in the game."""
    offset, length = pak_of(bsp)
    with zipfile.ZipFile(io.BytesIO(bsp[offset:offset + length])) as pak:
        texts = [pak.read(info).decode("latin-1").lower().replace("\\", "/") for info in pak.infolist() if info.filename.lower().endswith(".vmt")]
    return {f"materials/{found}.vtf" for text in texts for found in re.findall(rf"{folder}/[^\s\"]+", text)}
