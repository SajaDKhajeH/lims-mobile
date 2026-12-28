"""Turns a tenant's launcher icon into the one iOS needs: 1024x1024 PNG without transparency.

Apple refuses an app icon with an alpha channel. Standard library only, like build_tenant.py,
so it works the same on every machine and needs no image tool on the CI runner.
"""

from __future__ import annotations

import struct
import zlib
from pathlib import Path

SIZE = 1024
SIGNATURE = b"\x89PNG\r\n\x1a\n"
# PNG colour type -> channels: grey, RGB, palette, grey + alpha, RGBA.
CHANNELS = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}


class IconError(Exception):
    pass


def png_size(path: Path) -> tuple[int, int]:
    head = path.read_bytes()[:24]
    if len(head) < 24 or head[:8] != SIGNATURE or head[12:16] != b"IHDR":
        raise IconError("not a PNG file")
    return struct.unpack(">II", head[16:24])


def _read_chunks(data: bytes) -> tuple[dict[bytes, bytes], bytes]:
    chunks: dict[bytes, bytes] = {}
    pixels = b""
    position = 8
    while position + 8 <= len(data):
        length, kind = struct.unpack(">I4s", data[position:position + 8])
        body = data[position + 8:position + 8 + length]
        if kind == b"IDAT":
            pixels += body
        else:
            chunks.setdefault(kind, body)
        position += 12 + length
    return chunks, pixels


def _unfilter(raw: bytes, height: int, stride: int, step: int) -> list[bytearray]:
    rows: list[bytearray] = []
    previous = bytearray(stride)
    for y in range(height):
        start = y * (stride + 1)
        kind = raw[start]
        row = bytearray(raw[start + 1:start + 1 + stride])
        if kind == 1:
            for i in range(step, stride):
                row[i] = (row[i] + row[i - step]) & 255
        elif kind == 2:
            for i in range(stride):
                row[i] = (row[i] + previous[i]) & 255
        elif kind == 3:
            for i in range(stride):
                left = row[i - step] if i >= step else 0
                row[i] = (row[i] + (left + previous[i]) // 2) & 255
        elif kind == 4:
            for i in range(stride):
                left = row[i - step] if i >= step else 0
                up = previous[i]
                corner = previous[i - step] if i >= step else 0
                guess = left + up - corner
                a, b, c = abs(guess - left), abs(guess - up), abs(guess - corner)
                row[i] = (row[i] + (left if a <= b and a <= c else up if b <= c else corner)) & 255
        elif kind != 0:
            raise IconError("damaged PNG")
        rows.append(row)
        previous = row
    return rows


def _over_white(value: int, alpha: int) -> int:
    return (value * alpha + 255 * (255 - alpha) + 127) // 255


def read_opaque(path: Path) -> tuple[int, int, list[bytes]]:
    """Width, height and one RGB row per line, with transparent parts on white."""
    data = path.read_bytes()
    width, height = png_size(path)
    depth, colour, _, _, interlace = data[24:29]
    if depth != 8 or colour not in CHANNELS or interlace:
        raise IconError("only 8-bit PNG files without interlacing are supported")
    chunks, pixels = _read_chunks(data)
    channels = CHANNELS[colour]
    try:
        raw = zlib.decompress(pixels)
    except zlib.error as exc:
        raise IconError("damaged PNG") from exc
    if len(raw) < height * (width * channels + 1):
        raise IconError("damaged PNG")
    rows = _unfilter(raw, height, width * channels, channels)

    if colour == 3:
        palette, alphas = chunks.get(b"PLTE", b""), chunks.get(b"tRNS", b"")
        colours = []
        for i in range(len(palette) // 3):
            alpha = alphas[i] if i < len(alphas) else 255
            colours.append(bytes(_over_white(v, alpha) for v in palette[i * 3:i * 3 + 3]))
        if any(max(row, default=0) >= len(colours) for row in rows):
            raise IconError("damaged PNG")
        return width, height, [b"".join([colours[v] for v in row]) for row in rows]
    if colour == 2:
        return width, height, [bytes(row) for row in rows]
    result = []
    for row in rows:
        line = bytearray()
        for i in range(0, len(row), channels):
            alpha = row[i + channels - 1] if channels in (2, 4) else 255
            values = row[i:i + 3] if channels == 4 else [row[i]] * 3
            line += bytes(_over_white(v, alpha) for v in values)
        result.append(bytes(line))
    return width, height, result


def _positions(source: int) -> list[tuple[int, int, int]]:
    """For each target pixel: the two source pixels and the weight (0-256) of the second."""
    positions = []
    for i in range(SIZE):
        place = min(max((i + 0.5) * source / SIZE - 0.5, 0), source - 1)
        first = int(place)
        positions.append((first, min(first + 1, source - 1), round((place - first) * 256)))
    return positions


def scale(width: int, height: int, rows: list[bytes]) -> list[bytes]:
    """Bilinear. Good for enlarging, which is the normal case (512 -> 1024)."""
    across = _positions(width)
    wide: dict[int, list[int]] = {}

    def widened(y: int) -> list[int]:
        if y not in wide:
            row = rows[y]
            line = []
            for a, b, weight in across:
                for channel in range(3):
                    line.append(row[a * 3 + channel] * (256 - weight) + row[b * 3 + channel] * weight)
            wide[y] = line
        return wide[y]

    result = []
    for first, second, weight in _positions(height):
        top, bottom = widened(first), widened(second)
        for y in [y for y in wide if y < first]:
            del wide[y]
        rest = 256 - weight
        result.append(bytes([(a * rest + b * weight + 32768) >> 16 for a, b in zip(top, bottom)]))
    return result


def write_rgb(path: Path, rows: list[bytes]) -> None:
    def chunk(kind: bytes, body: bytes) -> bytes:
        return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))

    header = struct.pack(">IIBBBBB", len(rows[0]) // 3, len(rows), 8, 2, 0, 0, 0)
    pixels = zlib.compress(b"".join(b"\0" + row for row in rows), 6)
    path.write_bytes(SIGNATURE + chunk(b"IHDR", header) + chunk(b"IDAT", pixels) + chunk(b"IEND", b""))


def _overview(path: Path, cells: int = 24) -> list[float]:
    """The mean colour of each cell of a coarse grid."""
    width, height, rows = read_opaque(path)
    result = []
    for y in range(cells):
        for x in range(cells):
            lines = range(y * height // cells, (y + 1) * height // cells, max(1, height // cells // 6))
            columns = range(x * width // cells, (x + 1) * width // cells, max(1, width // cells // 6))
            pixels = [rows[j][i * 3:i * 3 + 3] for j in lines for i in columns]
            result += [sum(pixel[channel] for pixel in pixels) / len(pixels) for channel in range(3)]
    return result


def difference(first: Path, second: Path) -> float:
    """0 for the same picture in another size, 255 for black against white."""
    a, b = _overview(first), _overview(second)
    return sum(abs(p - q) for p, q in zip(a, b)) / len(a)


def make_ios_icon(source: Path, target: Path) -> None:
    width, height, rows = read_opaque(source)
    if width != height:
        raise IconError(f"the icon must be square, got {width}x{height}")
    write_rgb(target, rows if width == SIZE else scale(width, height, rows))
