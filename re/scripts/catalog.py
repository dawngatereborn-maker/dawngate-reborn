#!/usr/bin/env python3
"""Checks and completes the list of all game records, AssetData/Binary/catalog_153.bin, over a game/Data folder.

The client loads only the records that list names, and of the archives that hold one it takes the one whose name sorts
last. Every archive of ours that adds records brings a full list of its own, so the last one has to name everything the
others add, or those records are gone from the game without a word.

    python -I re/scripts/catalog.py check "<client>/game/Data"
    python -I re/scripts/catalog.py merge "<client>/game/Data" "<new folder>"

`check` compares every list with the last one, and the last one with the record files the archives hold. It ends with 1
when a record of another list, or a record file, is missing in the last list, or is listed there differently. `merge`
writes the last archive again into another folder, its list completed with what the others add; every other file in it
and the entries it already had stay as they are. With nothing to add it writes nothing. An entry the lists disagree on
stops it: which one is right is for a person to say.

To add records (a new Shaper): put the archive with the record files and its own list (its source archive's, plus the
new entries) into a copy's Data folder, run merge, and ship both archives. Python 3.8 or newer, nothing to install.
"""
import os
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))  # -I drops the script folder
import snap  # noqa: E402

PATH = "AssetData/Binary/catalog_153.bin"
FOLDER = "assetdata/binary/"
SIZE = 0x30  # an entry's fixed bytes: +0x00 name, +0x1C source and +0x20 tags are pointers, +0x28 the number of tags


class CatalogError(ValueError):
    pass


class Record:
    """One entry: its name, its fixed bytes and its texts (name, source, tags) as they stand in the file."""

    def __init__(self, name, fixed, texts):
        self.name, self.fixed, self.texts = name, fixed, texts

    def same(self, other):
        # a pointer's value means nothing in the file, only whether there is one
        def plain(f):
            return [f[i:i + 4] if i not in (0, 0x1C, 0x20) else f[i:i + 4] != bytes(4) for i in range(0, SIZE, 4)]
        return plain(self.fixed) == plain(other.fixed) and self.texts == other.texts


def parse(data):
    """The list's entries in order. The texts follow the fixed entries: per entry the name, the source and the tags."""
    if len(data) < 8:
        raise CatalogError("too short")
    count = struct.unpack_from("<I", data, 4)[0]
    pos = 8 + count * SIZE
    if pos > len(data):
        raise CatalogError("the entries exceed the file")
    out = []

    def text():
        nonlocal pos
        end = data.find(b"\0", pos)
        if end < 0:
            raise CatalogError("a text without an end")
        start, pos = pos, end + 1
        return data[start:end].decode("latin-1")
    for i in range(count):
        fixed = data[8 + i * SIZE:8 + (i + 1) * SIZE]
        start, name = pos, ""
        if fixed[:4] != bytes(4):
            name = text()
        if fixed[0x1C:0x20] != bytes(4):
            text()
        (tags,) = struct.unpack_from("<I", fixed, 0x28)
        if tags > (len(data) - pos) // 4:
            raise CatalogError(f"{name}: its tags exceed the file")
        pointers = struct.unpack_from(f"<{tags}I", data, pos)
        pos += 4 * tags
        for p in pointers:
            if p:
                text()
        out.append(Record(name, fixed, data[start:pos]))
    if pos != len(data):
        raise CatalogError(f"{len(data) - pos} bytes after the last entry")
    return out


def add(data, records):
    """The list with the records after its own entries, which stay byte for byte."""
    count = struct.unpack_from("<I", data, 4)[0]
    at = 8 + count * SIZE
    return (data[:4] + struct.pack("<I", count + len(records)) + data[8:at] + b"".join(r.fixed for r in records)
            + data[at:] + b"".join(r.texts for r in records))


class Folder:
    def __init__(self, data_dir):
        self.lists, self.files = [], {}  # [(archive, its entries)] in the client's order; {record: archive}
        for name in sorted((n for n in os.listdir(data_dir) if n.lower().endswith(".snap")), key=str.lower):
            s = snap.Snap(os.path.join(data_dir, name))
            for e in s.entries:
                low = e.name.lower()
                if low == PATH.lower():
                    self.lists.append((name, parse(s.read(e))))
                elif low.startswith(FOLDER) and low.endswith(".bin"):
                    self.files[low[len(FOLDER):-4]] = name
        if not self.lists:
            raise CatalogError(f"no archive has {PATH}")
        self.last, entries = self.lists[-1]
        self.names = {r.name.lower(): r for r in entries}
        self.missing, self.different = {}, []  # {record: (archive, entry)}, the last archive with it counts
        for archive, other in self.lists[:-1]:
            for r in other:
                own = self.names.get(r.name.lower())
                if own is None:
                    self.missing[r.name.lower()] = (archive, r)
                elif not own.same(r):
                    self.different.append((r.name, archive))

    def report(self):
        print(f"{len(self.lists)} archives hold the list: " + ", ".join(f"{n} ({len(e)})" for n, e in self.lists))
        print(f"the client takes {self.last}'s, {len(self.names)} records")
        for archive, r in self.missing.values():
            print(f"MISSING    {r.name}: listed in {archive} only")
        for name, archive in self.different:
            print(f"DIFFERENT  {name}: {archive} lists it with other values")
        unlisted = [f for f in sorted(self.files) if f not in self.names and f not in self.missing]
        for f in unlisted:
            print(f"UNLISTED   {f}: a file in {self.files[f]} that no list names, so the client never loads it")
        for n in sorted(n for n in self.names if n not in self.files):
            print(f"note: {n} is listed, but no archive has its file")
        bad = len(self.missing) + len(self.different) + len(unlisted)
        print("complete" if not bad else f"{bad} problem(s)")
        return 1 if bad else 0


def merge(data_dir, out_dir):
    f = Folder(data_dir)
    if f.different:
        raise CatalogError(f"the lists disagree on {f.different[0][0]} ({f.different[0][1]} and {f.last}): see check")
    if os.path.exists(out_dir) and os.path.samefile(data_dir, out_dir):
        raise CatalogError("give another folder than the Data folder")
    if not f.missing:
        print(f"{f.last}'s list is complete: nothing written")
        return
    s = snap.Snap(os.path.join(data_dir, f.last))
    new = [r for _, r in f.missing.values()]
    files = [(e.name, add(s.read(e), new) if e.name.lower() == PATH.lower() else s.read(e)) for e in s.entries]
    blob = snap.pack_bytes(files, stored_ext=[e.name.lower() for e in s.entries if e.stored])  # unpacked files stay so
    os.makedirs(out_dir, exist_ok=True)
    out = os.path.join(out_dir, f.last)
    with open(out + ".tmp", "wb") as h:
        h.write(blob)
    os.replace(out + ".tmp", out)
    print(f"wrote {out}: {len(new)} record(s) added to its list: " + ", ".join(r.name for r in new))


def main(argv):
    argv = argv[1:]
    if not (len(argv) == 2 and argv[0] == "check" or len(argv) == 3 and argv[0] == "merge"):
        print(__doc__, file=sys.stderr)
        return 2
    try:
        if argv[0] == "check":
            return Folder(argv[1]).report()
        merge(argv[1], argv[2])
    except (CatalogError, snap.SnapError, OSError) as e:
        print(f"nothing written: {e}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
