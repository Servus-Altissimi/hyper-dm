import struct

import numpy as np

BLOCK = {13: 8, 14: 16, 15: 16, 20: 8}
PIXEL = {0: 4, 1: 4, 2: 3, 3: 3, 4: 2, 5: 1, 6: 2, 8: 1, 11: 4, 12: 4, 16: 4, 22: 2, 24: 8, 25: 8}
I8, BGR888, BGRA8888 = 5, 3, 12


def mip_size(fmt, w, h):
    if fmt in BLOCK:
        return max(1, (w + 3) // 4) * max(1, (h + 3) // 4) * BLOCK[fmt]
    return w * h * PIXEL[fmt]


def shrink(path, limit):
    """Drops the largest mips until neither side is over limit. Mips are stored smallest first, so the tail goes."""
    data = bytearray(path.read_bytes())
    w, h = struct.unpack_from("<HH", data, 16)
    frames, fmt, mips = struct.unpack_from("<H", data, 24)[0], struct.unpack_from("<i", data, 52)[0], data[56]
    cube = 6 if struct.unpack_from("<I", data, 20)[0] & 0x4000 else 1
    if cube == 6:
        return
    while max(w, h) > limit and mips > 1:
        del data[-mip_size(fmt, w, h) * frames:]
        w, h, mips = max(1, w // 2), max(1, h // 2), mips - 1
    struct.pack_into("<HH", data, 16, w, h)
    data[56] = mips
    path.write_bytes(data)


def blocks(image):
    h, w, c = image.shape
    image = np.pad(image, ((0, -h % 4), (0, -w % 4), (0, 0)), "edge")
    h, w = image.shape[:2]
    return image.reshape(h // 4, 4, w // 4, 4, c).swapaxes(1, 2).reshape(-1, 16, c).astype(np.float32)


def dxt_color(rgb):
    """DXT1 colour blocks: endpoints on the block's main axis, nearest of four steps."""
    mean = rgb.mean(1, keepdims=True)
    offset = rgb - mean
    axis = np.linalg.eigh(np.einsum("nij,nik->njk", offset, offset))[1][:, :, 2]
    along = np.einsum("nij,nj->ni", offset, axis)
    ends = np.clip(mean + np.stack([along.max(1), along.min(1)], 1)[..., None] * axis[:, None], 0, 255)
    packed = np.round(ends / 255 * [31, 63, 31]).astype(np.uint32)
    value = packed[..., 0] << 11 | packed[..., 1] << 5 | packed[..., 2]
    value = np.stack([value.max(1), value.min(1)], 1)
    ends = np.stack([value >> 11, value >> 5 & 63, value & 31], -1) * (255 / np.array([31, 63, 31]))
    a, b = ends[:, 0], ends[:, 1]
    palette = np.stack([a, b, (2 * a + b) / 3, (a + 2 * b) / 3], 1)
    pick = ((rgb[:, :, None] - palette[:, None]) ** 2).sum(-1).argmin(-1).astype(np.uint32)
    pick[value[:, 0] == value[:, 1]] = 0
    bits = (pick << np.arange(0, 32, 2, dtype=np.uint32)).sum(1).astype("<u4")
    return np.concatenate([value.astype("<u2").view(np.uint8).reshape(-1, 4), bits.view(np.uint8).reshape(-1, 4)], 1)


def dxt_alpha(alpha):
    high, low = alpha.max(1), alpha.min(1)
    steps = np.array([7, 0, 6, 5, 4, 3, 2, 1]) / 7
    palette = low[:, None] + (high - low)[:, None] * steps
    pick = np.abs(alpha[:, :, None] - palette[:, None]).argmin(-1).astype(np.uint64)
    pick[high == low] = 0
    bits = (pick << np.arange(0, 48, 3, dtype=np.uint64)).sum(1).astype("<u8").view(np.uint8).reshape(-1, 8)[:, :6]
    return np.concatenate([high.astype(np.uint8)[:, None], low.astype(np.uint8)[:, None], bits], 1)


CHANNELS = {0: [0, 1, 2, 3], 1: [3, 2, 1, 0], 2: [0, 1, 2], 3: [2, 1, 0], 11: [1, 2, 3, 0], 12: [2, 1, 0, 3], 16: [2, 1, 0]}


def compress(path):
    """Turns an uncompressed texture into DXT1, or DXT5 when its alpha varies."""
    data = path.read_bytes()
    fmt = struct.unpack_from("<i", data, 52)[0]
    if fmt not in CHANNELS or struct.unpack_from("<H", data, 24)[0] != 1 or struct.unpack_from("<I", data, 20)[0] & 0x4000:
        return
    w, h = struct.unpack_from("<HH", data, 16)
    mips, size = data[56], PIXEL[fmt]
    sizes = [(max(1, w >> i), max(1, h >> i)) for i in reversed(range(mips))]
    start = len(data) - sum(mw * mh * size for mw, mh in sizes)
    at, levels = start, []
    for mw, mh in sizes:
        raw = np.frombuffer(data, np.uint8, mw * mh * size, at).reshape(mh, mw, size)
        levels.append(raw[..., CHANNELS[fmt]])
        at += mw * mh * size
    alpha = levels[-1].shape[2] == 4 and levels[-1][..., 3].min() < 255
    out = bytearray(data[:start])
    for level in levels:
        cells = blocks(level)
        color = dxt_color(cells[..., :3])
        out += (np.concatenate([dxt_alpha(cells[..., 3]), color], 1) if alpha else color).tobytes()
    struct.pack_into("<i", out, 52, 15 if alpha else 13)
    path.write_bytes(out)


def drop_alpha(path):
    """Turns DXT5 into DXT1 by leaving out the alpha blocks."""
    data = path.read_bytes()
    if struct.unpack_from("<i", data, 52)[0] != 15:
        return
    w, h = struct.unpack_from("<HH", data, 16)
    frames, mips = struct.unpack_from("<H", data, 24)[0], data[56]
    start = len(data) - sum(mip_size(15, max(1, w >> i), max(1, h >> i)) for i in range(mips)) * frames
    color = np.frombuffer(data, np.uint8, offset=start).reshape(-1, 16)[:, 8:].copy()
    ends, bits = color[:, :4].copy().view("<u2"), color[:, 4:].copy().view("<u4")[:, 0]
    # DXT1 reads blocks whose first colour is not the larger one as three colours plus black.
    swap = ends[:, 0] < ends[:, 1]
    ends[swap] = ends[swap][:, ::-1]
    bits[swap] ^= 0x55555555
    bits[ends[:, 0] == ends[:, 1]] = 0
    out = bytearray(data[:start]) + np.concatenate([ends.view(np.uint8), bits[:, None].view(np.uint8)], 1).tobytes()
    struct.pack_into("<i", out, 52, 13)
    path.write_bytes(out)


def write(path, image, fade=1.0, mips=True):
    """Saves a uint8 image, grey (h, w), RGB (h, w, 3) or RGBA (h, w, 4), as a tiling VTF 7.2 with mips.

    Each mip keeps fade times the contrast of the one above it, around mid grey.
    """
    fmt = I8 if image.ndim == 2 else BGRA8888 if image.shape[2] == 4 else BGR888
    levels = [image]
    while mips and max(levels[-1].shape[:2]) > 1:
        a = levels[-1].astype(np.float32)
        a = np.repeat(np.repeat(a, 1 + (a.shape[0] == 1), 0), 1 + (a.shape[1] == 1), 1)
        levels.append(((a[::2, ::2] + a[1::2, ::2] + a[::2, 1::2] + a[1::2, 1::2]) / 4 * fade + 128 * (1 - fade) + 0.5).astype(np.uint8))
    tall, wide = image.shape[:2]
    header = struct.pack("<4s3I2HI2H4x3f4xfiBiBBH", b"VTF\0", 7, 2, 80, wide, tall, 0x2010 if fmt == BGRA8888 else 0x10, 1, 0, 0.5, 0.5, 0.5, 1.0, fmt, len(levels), -1, 0, 0, 1)
    body = b"".join((level if level.ndim == 2 else level[..., [2, 1, 0, 3][:level.shape[2]]]).tobytes() for level in reversed(levels))
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(header.ljust(80, b"\0") + body)


def clamp(path):
    """Stops a texture from repeating past its edges and from being shrunk."""
    data = bytearray(path.read_bytes())
    struct.pack_into("<I", data, 20, struct.unpack_from("<I", data, 20)[0] | 0x30C)
    path.write_bytes(data)
