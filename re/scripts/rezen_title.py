"""Rezen's title in the client's own text: "The Weaver of Vengeance" becomes "The Southern Shadow".

Usage: python -I re/scripts/rezen_title.py "<client>/game/Data" "<folder to write into>"

His text is in AA_Weaver.package, which the client has twice (game/Data and game/Data/Locale/en-us). Both are written to
the output folder under the same paths; the client folder is not changed. His name, abilities and story stay. The packages
hold the game's text, so they don't belong in this repository. Ships with a client release (new signed file list).
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import dbpf

OLD, NEW = b"The Weaver of Vengeance", b"The Southern Shadow"
COUNT = 3  # the title, its second line and the heading of his story
FILES = ("AA_Weaver.package", os.path.join("Locale", "en-us", "AA_Weaver.package"))


def retitle(path):
    """The bytes of the package at `path` with the new title; stops if it isn't the text this was made for."""
    pkg = dbpf.Package(path)
    new = {e.key(): pkg.read(e) for e in pkg.entries}
    found = sum(text.count(OLD) for text in new.values())
    if found != COUNT:
        raise ValueError(f"{path}: the old title is there {found} times, not {COUNT}")
    return dbpf.rebuild(pkg, {k: t.replace(OLD, NEW) for k, t in new.items() if OLD in t})


def main(argv):
    if len(argv) != 2:
        sys.exit(__doc__)
    data, out = argv
    if os.path.realpath(data) == os.path.realpath(out):
        sys.exit("STOPPED: write into another folder, not into the client")
    try:
        made = {name: retitle(os.path.join(data, name)) for name in FILES}
    except (OSError, ValueError) as err:
        sys.exit(f"STOPPED: {err}")
    for name, blob in made.items():
        path = os.path.join(out, name)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as f:
            f.write(blob)
        print(f"wrote {path} ({len(blob)} bytes)")


if __name__ == "__main__":
    main(sys.argv[1:])
