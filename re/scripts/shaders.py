"""Reader and editor for the client's shader pieces (game/Data/CompiledMaterials.package, DBPF type 0469A3F7).
Stdlib only.

The game's shaders are put together from named pieces of HLSL text. Two tables of the package are read (big-endian):
  * group 40212002, the pieces: u32 version 1, then 1,023 vertex and 1,024 pixel slots. A slot is u32 input mask,
    u32 output mask, its counts (3 bytes for vertex, 2 for pixel), u32 flags (1 used, 2 named), the main and the
    declaration text (u32 length + text), the uniforms (u32 count, each a name and 12 bytes), for pixel pieces 40 bytes of
    texture and filter settings, and the name when flag 2 is set.
  * group 40212004, the compiled shaders, version 7: the standard shaders, the material shaders (per pass, the vertex and
    pixel pieces with the conditions that pick them) and the ready-made vertex and pixel programs, each with the
    numbers of its pieces (32 x u16, 0 = none). A vertex piece's number is its slot + 1, a pixel piece's its slot.
The layouts follow SporeModder FX (GPL-3.0, Emd4600); Dawngate's differ in the 16-bit piece numbers and in a
fourth texture address per pixel piece.

Usage:
    python -I re/scripts/shaders.py check     <CompiledMaterials.package>
    python -I re/scripts/shaders.py pieces    <CompiledMaterials.package> [part of the name]
    python -I re/scripts/shaders.py materials <CompiledMaterials.package> [part of the name]
    python -I re/scripts/shaders.py export    <CompiledMaterials.package> <out dir>
    python -I re/scripts/shaders.py replace   <CompiledMaterials.package> <out.package> <vertex|pixel> <piece>
                                              [--main <file>] [--declare <file>]

`check` reads both tables to the last byte, writes the pieces back byte for byte and looks for every parameter of the
ready-made programs in the text of their pieces. `pieces` lists the pieces with the number of ready-made programs
that hold them, `materials` the material shaders with their passes and pieces (a condition is shown as "?"). `export` writes
each piece's text to <slot>_<name>.<vertex|pixel>.hlsl (and .declare.hlsl). `replace` puts a changed text in place of a piece's
main or declaration text and writes a new package. It doesn't compile anything: a ready-made program keeps its old code,
and `replace` says how many hold the piece. The new package holds the two tables only. DON'T SHIP IT YET: tested in
the game on a test copy, a changed piece shows when CompiledMaterials.package itself is changed, but the game did not take
the tables, text or ready-made programs, from an added package whose name sorts first (AA_...). A name that sorts last is
not tested. The launcher puts a changed original back before the game opens, so no way to ship a shader is proven.
The exported text is copyrighted game data: write it outside the repository and never commit it.
"""
import argparse
import os
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))  # -I drops the script folder
import dbpf  # noqa: E402

TYPE = 0x0469A3F7
PIECES, COMPILED = 0x40212002, 0x40212004  # groups
SLOTS = {"vertex": 1023, "pixel": 1024}
FIRST = {"vertex": 1, "pixel": 0}          # the number of slot 0 in the compiled shaders
USED, NAMED = 1, 2                         # a piece's flags
SHADER_NAMED = 0x10
MAX_COUNT = 1 << 20


class ShaderError(ValueError):
    pass


class Reader:
    def __init__(self, d):
        self.d, self.pos = d, 0

    def take(self, n):
        start = self.pos
        if n < 0 or start + n > len(self.d):
            raise ShaderError(f"read of {n} bytes at {start:#x} past the end ({len(self.d):#x})")
        self.pos += n
        return self.d[start:self.pos]

    def unpack(self, fmt):
        return struct.unpack(fmt, self.take(struct.calcsize(fmt)))

    def u32(self):
        return self.unpack(">I")[0]

    def count(self):
        n = self.u32()
        if n > MAX_COUNT:
            raise ShaderError(f"{n} items at {self.pos - 4:#x}")
        return n

    def blob(self):
        return self.take(self.u32())

    def text(self):
        return self.blob().decode("latin-1")

    def end(self, what):
        if self.pos != len(self.d):
            raise ShaderError(f"{what}: {len(self.d) - self.pos} bytes left at {self.pos:#x}")


class Piece:
    """One slot. `head` is the masks and counts, `uniforms` [(name, 12 bytes)], `sampler` a pixel piece's settings."""

    def __init__(self, r, kind, slot):
        self.kind, self.slot = kind, slot
        self.head = r.take(11 if kind == "vertex" else 10)
        self.flags = r.u32()
        self.main, self.declare = r.blob(), r.blob()
        self.uniforms = [(r.blob(), r.take(12)) for _ in range(r.count())]
        self.sampler = r.take(40) if kind == "pixel" else b""
        self.name = r.text() if self.flags & NAMED else ""

    @property
    def number(self):
        return self.slot + FIRST[self.kind]

    def __bytes__(self):
        def blob(b):
            return struct.pack(">I", len(b)) + b
        return b"".join([self.head, struct.pack(">I", self.flags), blob(self.main), blob(self.declare),
                         struct.pack(">I", len(self.uniforms)), *(blob(n) + rest for n, rest in self.uniforms),
                         self.sampler, blob(self.name.encode("latin-1")) if self.flags & NAMED else b""])


class Pieces:
    """The piece table; bytes() lays it out again."""

    def __init__(self, d):
        r = Reader(d)
        version = r.u32()
        if version != 1:
            raise ShaderError(f"piece table version {version}, expected 1")
        self.slots = {kind: [Piece(r, kind, i) for i in range(n)] for kind, n in SLOTS.items()}
        r.end("piece table")

    def __bytes__(self):
        return struct.pack(">I", 1) + b"".join(bytes(p) for k in SLOTS for p in self.slots[k])

    def used(self):
        return [p for kind in SLOTS for p in self.slots[kind] if p.flags & USED]

    def find(self, kind, name):
        found = [p for p in self.slots[kind] if name and p.name == name]
        if len(found) != 1:
            raise ShaderError(f"{len(found)} {kind} pieces are named {name!r}")
        return found[0]

    def name(self, kind, number):
        if number == 0:
            return "none"  # pixel slot 0 is empty
        slot = number - FIRST[kind]
        if not 0 <= slot < SLOTS[kind]:
            raise ShaderError(f"no {kind} piece {number}")
        return self.slots[kind][slot].name or f"{kind}-{number}"


class Compiled:
    """The compiled shader table. `standard` [(id, name)]; `materials` [(id, name, {pass: {kind: [(number, always)]}})];
    `programs` {kind: [([piece numbers], bytecode)]}."""

    def __init__(self, d):
        r = Reader(d)
        version = r.u32()
        if version != 7:
            raise ShaderError(f"compiled shader version {version}, expected 7")
        self.standard, self.materials, self.programs = [], [], {}
        for _ in range(r.count()):
            self.standard.append(self._head(r))
            while r.unpack("B")[0] != 0xFF:
                r.blob(), r.blob()
                for _ in range(2):
                    r.take(12 * r.count())
        for _ in range(r.count()):
            sid, name = self._head(r)
            passes = {}
            while True:
                index, = r.unpack("B")
                if index == 0xFF:
                    break
                passes[index] = {kind: [self._selector(r) for _ in range(r.count())] for kind in SLOTS}
            self.materials.append((sid, name, passes))
        for kind in SLOTS:
            r.u32()  # 0 in the shipped file
            programs = self.programs[kind] = []
            for _ in range(r.count()):
                numbers = [n for n in r.unpack(">32H") if n]
                code = r.blob()
                r.take(16 * r.count() + 4)  # uniforms and their registers, flags
                programs.append((numbers, code))
        self.name = r.text()
        r.end("compiled shaders")

    @staticmethod
    def _head(r):
        sid = r.u32()
        r.take(20)
        return sid, r.text() if r.u32() & SHADER_NAMED else ""

    @staticmethod
    def _selector(r):
        check, *_, usage, required, excluded, _, _, number = r.unpack(">B3h4IBH")
        return number, not (check or usage or required or excluded)

    def holding(self, kind, number):
        return sum(number in numbers for numbers, _ in self.programs[kind])


def parameters(code):
    """The parameter names in a Direct3D 9 program's constant table (its CTAB comment)."""
    at = code.find(b"CTAB") + 4
    if at < 4:
        return []
    try:
        count, table = struct.unpack_from("<2I", code, at + 12)
        names = []
        for i in range(count):
            start = at + struct.unpack_from("<I", code, at + table + 20 * i)[0]
            names.append(code[start:code.index(b"\0", start)])
        return names
    except (struct.error, ValueError):
        raise ShaderError("a program's constant table is broken") from None


def entry(pkg, group):
    found = [e for e in pkg.entries if e.type == TYPE and e.group == group]
    if len(found) != 1:
        raise ShaderError(f"{pkg.path}: {len(found)} entries of group {group:08X}, expected 1")
    return found[0]


def load(path):
    """(package, Pieces, Compiled)"""
    pkg = dbpf.Package(path)
    return pkg, Pieces(pkg.read(entry(pkg, PIECES))), Compiled(pkg.read(entry(pkg, COMPILED)))


def replace(pkg, pieces, kind, name, main=None, declare=None):
    """{entry key: bytes} of both tables with a piece's texts changed (None keeps one); all other bytes stay."""
    p = pieces.find(kind, name)
    if main is not None:
        p.main = main
    if declare is not None:
        p.declare = declare
    table = entry(pkg, PIECES)
    return {e.key(): bytes(pieces) if e is table else pkg.read(e) for e in (table, entry(pkg, COMPILED))}


def cmd_check(args):
    pkg, pieces, compiled = load(args.package)
    same = bytes(pieces) == pkg.read(entry(pkg, PIECES))
    print(f"pieces: {len(pieces.used())} used of {sum(SLOTS.values())}, written back "
          f"{'byte for byte' if same else 'DIFFERENTLY'}")
    missing = total = 0
    for kind, programs in compiled.programs.items():
        slots = pieces.slots[kind]
        for numbers, code in programs:
            parts = [slots[n - FIRST[kind]] for n in numbers]
            text = b"\n".join(x for p in parts for x in (p.main, p.declare, *(u for u, _ in p.uniforms)))
            for name in parameters(code):
                total += 1
                missing += name not in text
    print(f"compiled shaders: {len(compiled.standard)} standard, {len(compiled.materials)} material, "
          + ", ".join(f"{len(v)} {k} programs" for k, v in compiled.programs.items()))
    print(f"program parameters found in their pieces' text: {total - missing} of {total}")
    return 0 if same and not missing else 1


def cmd_pieces(args):
    _, pieces, compiled = load(args.package)
    print("kind\tnumber\tname\tlines\tready-made programs")
    for p in pieces.used():
        if args.part.lower() in p.name.lower():
            lines = len((p.main + b"\n" + p.declare).splitlines())
            print(f"{p.kind}\t{p.number}\t{p.name or '-'}\t{lines}\t{compiled.holding(p.kind, p.number)}")


def cmd_materials(args):
    _, pieces, compiled = load(args.package)
    for sid, name, passes in compiled.materials:
        if args.part.lower() in name.lower():
            print(f"{name or f'0x{sid:08X}'}")
            for index, kinds in sorted(passes.items()):
                for kind, selectors in kinds.items():
                    print(f"  pass {index} {kind}: "
                          + " ".join(pieces.name(kind, n) + ("" if always else "?") for n, always in selectors))


def cmd_export(args):
    _, pieces, _ = load(args.package)
    os.makedirs(args.out, exist_ok=True)
    count = 0
    for p in pieces.used():
        safe = "".join(c if c.isalnum() or c in "_-" else "_" for c in p.name)
        for ext, text in (("hlsl", p.main), ("declare.hlsl", p.declare)):
            if text:
                with open(os.path.join(args.out, f"{p.slot:04d}_{safe}.{p.kind}.{ext}"), "wb") as f:
                    f.write(text)
                count += 1
    print(f"wrote {count} files of {len(pieces.used())} pieces to {args.out}")


def cmd_replace(args):
    if os.path.exists(args.out) and os.path.samefile(args.package, args.out):
        raise ShaderError("the new package needs another name than the old one")
    if args.main is None and args.declare is None:
        raise ShaderError("nothing to replace: give --main or --declare")
    texts = []
    for path in (args.main, args.declare):
        if path is None:
            texts.append(None)
            continue
        with open(path, "rb") as f:
            texts.append(f.read())
    pkg, pieces, compiled = load(args.package)
    note = dbpf.write_added(pkg, replace(pkg, pieces, args.kind, args.piece, *texts), args.out)
    held = compiled.holding(args.kind, pieces.find(args.kind, args.piece).number)
    print(note)
    print("WARNING: the game did not take shaders from an added package named AA_... when tested, and no other way to ship "
          "them is proven (see the top of this script)")
    print(f"{held} ready-made {args.kind} programs hold {args.piece} and keep their old code" if held else
          f"no ready-made {args.kind} program holds {args.piece}")


def main(argv):
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    sub = ap.add_subparsers(dest="cmd", required=True)
    cmds = {"check": cmd_check, "pieces": cmd_pieces, "materials": cmd_materials, "export": cmd_export,
            "replace": cmd_replace}
    for name in cmds:
        p = sub.add_parser(name)
        p.add_argument("package")
        if name in ("pieces", "materials"):
            p.add_argument("part", nargs="?", default="")
        if name in ("export", "replace"):
            p.add_argument("out")
        if name == "replace":
            p.add_argument("kind", choices=list(SLOTS))
            p.add_argument("piece")
            p.add_argument("--main")
            p.add_argument("--declare")
    args = ap.parse_args(argv[1:])
    try:
        return cmds[args.cmd](args) or 0
    except (ValueError, OSError) as ex:
        print(f"error: {ex}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
