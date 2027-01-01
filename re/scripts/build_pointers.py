#!/usr/bin/env python3
"""Makes game\\Data\\AA_Pointer.package: the modern and the large mouse pointers (client_ui/pointer, one PNG per picture).

    python -I re/scripts/build_pointers.py "<folder to write into>"      (needs Pillow)

The game finds a pointer by its name (cursor-<name>, FNV-1), type 0x02393756 and group 0x02393C07. Ours carry the same
names in groups of their own, so the package replaces nothing: Dawngate.exe's "pointer" piece (exepatch/pointer.go) asks
for one of them while OptionModernPointer or OptionLargePointer is on, and takes the shipped picture when one is missing.
hotspots.json has each picture's click point.
"""
import json
import os
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, HERE)
import dbpf  # noqa: E402

ART = os.path.join(REPO, "client_ui", "pointer")
NAME = "AA_Pointer.package"
TYPE, GROUP, STEP = 0x02393756, 0x02393C07, 0x10000  # exepatch/pointer.go: pointerGroup, pointerGroupStep
LOOKS = {"modern-32": 1, "classic-48": 2, "modern-48": 3, "classic-64": 4, "modern-64": 5}
# the two names the exe doesn't spell like the others, and one it never names
SPELLED = {"sizenwse": "cursor_sizenwse", "sizewe": "cursor_sizewe"}
IDS = {"grab": 0x8F553DEB}


def fnv1(text):
    h = 0x811C9DC5
    for c in text.lower().encode("ascii"):
        h = (h * 0x01000193) & 0xFFFFFFFF ^ c
    return h


def instances(name):
    """The resource ids a pointer is found under: cursor-<name>, and the exe's own spelling where it differs."""
    if name in IDS:
        return [IDS[name]]
    ids = [fnv1("cursor-" + name)]
    if name in SPELLED:
        ids.append(fnv1(SPELLED[name]))
    return ids


def cur(image, x, y):
    """A 32-bit .cur of one picture, laid out as the game's own."""
    n = image.width
    if image.size != (n, n) or not 0 < n < 256 or not (0 <= x < n and 0 <= y < n):
        raise SystemExit(f"a pointer of {image.size} with its click point at {x},{y}")
    px = image.convert("RGBA").tobytes()
    rows = [px[i * n * 4:(i + 1) * n * 4] for i in reversed(range(n))]
    color = b"".join(bytes((r[i + 2], r[i + 1], r[i], r[i + 3])) for r in rows for i in range(0, n * 4, 4))
    stride = (n + 31) // 32 * 4
    mask = b"".join(int("".join("1" if r[i * 4 + 3] == 0 else "0" for i in range(n)).ljust(stride * 8, "0"), 2)
                    .to_bytes(stride, "big") for r in rows)
    dib = struct.pack("<IiiHHIIiiII", 40, n, n * 2, 1, 32, 0, len(color) + len(mask), 0, 0, 0, 0) + color + mask
    return struct.pack("<HHHBBBBHHII", 0, 2, 1, n, n, 0, 0, x, y, len(dib), 22) + dib


def entries():
    from PIL import Image
    with open(os.path.join(ART, "hotspots.json"), encoding="ascii") as f:
        spots = json.load(f)
    out = []
    for key in sorted(spots):
        look, name, size = key.split("-")
        with Image.open(os.path.join(ART, key + ".png")) as im:
            if im.width != int(size):
                raise SystemExit(f"{key}.png is {im.width} pixels wide")
            data = cur(im, *spots[key])
        for i in instances(name):
            out.append((TYPE, GROUP + STEP * LOOKS[f"{look}-{size}"], i, data))
    return out


def main(argv):
    if len(argv) != 2:
        print(__doc__)
        return 2
    es = entries()
    path = os.path.join(argv[1], NAME)
    with open(path, "wb") as f:
        f.write(dbpf.write_package(es))
    print(f"{path}: {len(es)} pointers, {os.path.getsize(path)} bytes")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
