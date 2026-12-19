"""Build multi-size Windows .ico from apps/admin/assets/app_icon.png for desktop apps."""
from __future__ import annotations

import struct
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / "apps" / "admin" / "assets" / "app_icon.png"
APPS = ("admin", "kitchen", "hall_display")
SIZES = (16, 32, 48, 64, 128, 256)


def png_bytes(img: Image.Image, size: int) -> bytes:
    buf = __import__("io").BytesIO()
    img.resize((size, size), Image.Resampling.LANCZOS).save(buf, format="PNG")
    return buf.getvalue()


def write_ico(path: Path, images: list[tuple[int, bytes]]) -> None:
    # ICONDIR + ICONDIRENTRY*n + PNG image data (Vista+ style).
    count = len(images)
    offset = 6 + (16 * count)
    entries = bytearray()
    payload = bytearray()
    for size, data in images:
        w = 0 if size >= 256 else size
        h = 0 if size >= 256 else size
        entries += struct.pack("<BBBBHHII", w, h, 0, 0, 1, 32, len(data), offset + len(payload))
        payload += data
    header = struct.pack("<HHH", 0, 1, count)
    path.write_bytes(header + entries + payload)


def main() -> None:
    img = Image.open(SRC).convert("RGBA")
    images = [(s, png_bytes(img, s)) for s in SIZES]
    for app in APPS:
        out = ROOT / "apps" / app / "windows" / "runner" / "resources" / "app_icon.ico"
        out.parent.mkdir(parents=True, exist_ok=True)
        write_ico(out, images)
        print(f"{app}: {out} ({out.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
