"""Convert raw VGA BIOS font dumps into font ROM images for the character generator.

Input:  data/fonts/source/<NAME>.F<height>  (256 glyphs, one byte per scan line, bit 7 = leftmost pixel)
Output: data/fonts/<name>.png               (8-bit greyscale, 16 x 16 glyphs in code page 437 order,
                                             128 pixels wide, 16 x height pixels tall; 255 = lit)

Usage (Windows):  py -3 tools\\convert_font.py
"""

from __future__ import annotations

import struct
import sys
import zlib
from pathlib import Path

PROJECT_ROOT = Path(__file__).resolve().parent.parent
SOURCE_DIRECTORY = PROJECT_ROOT / "data" / "fonts" / "source"
OUTPUT_DIRECTORY = PROJECT_ROOT / "data" / "fonts"

FONTS = [
    ("VGA8.F16", "font_rom_vga_8x16.png", 16),
    ("MDA9.F14", "font_rom_mda_9x14.png", 14),
]


def write_greyscale_png(path: Path, width: int, height: int, pixels: bytes) -> None:
    def chunk(kind: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)

    rows = b"".join(b"\x00" + pixels[y * width:(y + 1) * width] for y in range(height))
    header = struct.pack(">IIBBBBB", width, height, 8, 0, 0, 0, 0)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(rows, 9)) + chunk(b"IEND", b"")
    path.write_bytes(png)


def convert(source: Path, output: Path, glyph_height: int) -> None:
    data = source.read_bytes()
    if len(data) != 256 * glyph_height:
        raise ValueError(f"{source.name}: expected {256 * glyph_height} bytes, found {len(data)}")
    width = 16 * 8
    height = 16 * glyph_height
    pixels = bytearray(width * height)
    for code in range(256):
        origin_x = (code % 16) * 8
        origin_y = (code // 16) * glyph_height
        for line in range(glyph_height):
            bits = data[code * glyph_height + line]
            for column in range(8):
                if bits & (0x80 >> column):
                    pixels[(origin_y + line) * width + origin_x + column] = 255
    write_greyscale_png(output, width, height, bytes(pixels))
    print(f"{source.name} -> {output.name} ({width} x {height})")


def main() -> int:
    for source_name, output_name, glyph_height in FONTS:
        convert(SOURCE_DIRECTORY / source_name, OUTPUT_DIRECTORY / output_name, glyph_height)
    return 0


if __name__ == "__main__":
    sys.exit(main())
