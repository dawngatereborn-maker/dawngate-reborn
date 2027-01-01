"""Tests of the readers and writers of the client's data files: dbpf.py, props.py, snap.py, effects.py, shaders.py and catalog.py,
of rezen_title.py, and of what the client build (add_live_classes.py) starts the HUD from.

Everything is made up here, nothing comes from the game. With the game files (client/ia_Dawngate/Dawngate, or the
folder $DAWNGATE_GAME names, the one that holds game/Data) the last class reads the real packages too, else it is skipped.

Usage: python -I re/scripts/test_game_files.py
"""
import contextlib
import io
import os
import struct
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)  # -I drops the script folder
import add_live_classes  # noqa: E402
import catalog  # noqa: E402
import dbpf  # noqa: E402
import effects  # noqa: E402
import patch_login_movie as plm  # noqa: E402
import props  # noqa: E402
import rezen_title  # noqa: E402
import shaders  # noqa: E402
import snap  # noqa: E402

GAME = os.environ.get("DAWNGATE_GAME") or os.path.join(HERE, "..", "..", "client", "ia_Dawngate", "Dawngate")
DATA = os.path.join(GAME, "game", "Data")


def run(tool, *args):
    """(exit code, stdout, stderr) of a tool's main."""
    out, err = io.TextIOWrapper(io.BytesIO(), encoding="utf-8"), io.StringIO()
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
        code = tool.main(["tool", *args])
    out.flush()
    return code, out.buffer.getvalue().decode("utf-8"), err.getvalue()


class TempCase(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.dir = tmp.name

    def file(self, name, data):
        path = os.path.join(self.dir, name)
        with open(path, "wb") as f:
            f.write(data)
        return path


class Containers(TempCase):
    def test_entry_outside_the_file(self):
        data = bytearray(dbpf.write_package([(1, 2, 3, b"four")]))
        at = data.rindex(struct.pack("<II", dbpf.HEADER_SIZE, 4 | 0x80000000))
        struct.pack_into("<I", data, at, len(data) - 2)
        pkg = dbpf.Package(self.file("a.package", data))
        for read in (lambda: pkg.read(pkg.entries[0]), lambda: dbpf.rebuild(pkg, {})):
            with self.assertRaisesRegex(ValueError, "outside the file"):
                read()

    def test_refpack(self):
        # size 7: one literal run of 4, a copy of 3 from 4 back, stop
        good = b"\x10\xfb\x00\x00\x07" + b"\xe0abcd" + b"\x00\x03" + b"\xfc"
        self.assertEqual(dbpf.refpack_decompress(good), b"abcdabc")
        with self.assertRaisesRegex(ValueError, "5 bytes back with 4"):
            dbpf.refpack_decompress(good.replace(b"\x00\x03\xfc", b"\x00\x04\xfc"))
        with self.assertRaisesRegex(ValueError, "cut short"):
            dbpf.refpack_decompress(good[:-2])

    def test_snappy_cut_short(self):
        good = b"\x08\x0cabcd\x01\x04"
        self.assertEqual(snap.snappy_decompress(good), b"abcdabcd")
        for n in range(len(good)):
            with self.assertRaises(snap.SnapError):
                snap.snappy_decompress(good[:n])

    def test_padded_properties(self):
        plist = [props.Prop(1, 0x20, 0, struct.pack(">4I", 7, 8, 9, 0)),
                 props.Prop(2, 0x30, 0, struct.pack("<2f", 1.5, 2) + bytes(8)),
                 props.Prop(3, 0x20, 0x10, struct.pack(">II3I", 1, 12, 7, 8, 9)), props.Prop(4, 0x01, 0, b"\1")]
        data = props.serialize(plist)
        self.assertEqual([p.id for p in props.parse(data)], [1, 2, 3, 4])
        self.assertEqual(props.serialize(props.parse(data)), data)


def blank(fields, **values):
    """A record with zero values and empty lists, but for `values`."""
    rec = {}
    for name, kind in fields:
        if kind == "z":
            rec[name] = (b"",)
        elif isinstance(kind, str) and kind[0] != "*":
            rec[name] = struct.unpack(kind, bytes(struct.calcsize(kind)))
        else:
            rec[name] = []
    rec.update(values)
    return rec


def section(typ, version, records):
    data = b"".join(records)
    return struct.pack(">hHII", typ, version, len(data) + 4, len(records)) + data


def made_up_collection(second_color=(0.25, 0.5, 1.0)):
    surface = blank(effects.SURFACE, points=[(1.0, 2.0, 3.0)])
    particles = [
        blank(effects.PARTICLE, color=[(1.0, 1.0, 1.0)], v2_curve=[(0.5,)]),
        blank(effects.PARTICLE, color=[second_color, (0.0, 0.0, 0.0)], size=[(1.0,), (2.0,)], surfaces=[surface],
              wiggles=[{"rate": (1.0,), "rate_direction": (0.0, 0.0, 1.0), "direction": (1.0, 0.0, 0.0)}]),
    ]
    trail = blank(effects.TRAIL, color=[(1.0, 0.0, 0.0)], tail=(bytes(range(56)),))
    blocks = [blank(effects.BLOCK, type=(1,), part=(1,)), blank(effects.BLOCK, type=(14,), part=(0,)),
              blank(effects.BLOCK, type=(53,), part=(0,))]
    effect = effects.write_fields(effects.EFFECT, blank(effects.EFFECT, blocks=blocks))
    return b"".join([
        struct.pack(">H", 4),
        section(1, 2, [effects.write_fields(effects.PARTICLE, p) for p in particles]),
        section(14, 2, [effects.write_fields(effects.TRAIL, trail)]),
        section(53, 1, [b"a part nobody can read yet"]), struct.pack(">h", -1),
        section(2, 0, [b"a resource"]), struct.pack(">h", -1),
        struct.pack(">HI", 1, 1), effect,
        struct.pack(">iIIi", 0, 0, props.fnv("made_up_effect"), -1), struct.pack(">iI", -1, 0)])


class Effects(TempCase):
    def package(self, *blobs, name="Effects.package"):
        return self.file(name, dbpf.write_package(
            [(effects.COLLECTION, i, 1, b) for i, b in enumerate(blobs)] + [(5, 5, 5, b"something else")]))

    def test_reads_and_writes_back(self):
        d = made_up_collection()
        c = effects.Collection(d)
        self.assertEqual(bytes(c), d)
        self.assertEqual(c.records(1)[1]["surfaces"][0]["points"], [(1.0, 2.0, 3.0)])
        self.assertEqual([c.find(x) for x in ("Made_Up_Effect", "#0", f"0x{props.fnv('made_up_effect'):x}")], [0] * 3)
        for x in ("nothing", "#1", "#x", "0xg"):
            with self.assertRaises(effects.EffectsError):
                c.find(x)

    def test_every_cut_is_refused(self):
        d = made_up_collection()
        for n in range(len(d)):
            with self.assertRaises(effects.EffectsError, msg=f"cut at {n}"):
                effects.Collection(d[:n])
        with self.assertRaises(effects.EffectsError):
            effects.Collection(d + b"\0")

    def test_other_versions_are_refused(self):
        d = bytearray(made_up_collection())
        d[5] = 1  # the particle section's version: Darkspore's
        with self.assertRaisesRegex(effects.EffectsError, "particle version 1, expected 2"):
            effects.Collection(bytes(d))

    def test_set(self):
        d = made_up_collection()
        src, out = self.package(d, d), os.path.join(self.dir, "out.package")
        code, text, err = run(effects, "set", src, out, "particle:1.color=1,0,0.5", "particle:1.size=3;4;5",
                              "trail:0.taper=2")
        self.assertEqual((code, err), (0, ""))
        self.assertIn(f"used by 0x{props.fnv('made_up_effect'):08X}", text)
        pkg = dbpf.Package(out)
        self.assertEqual(len(pkg.entries), 2)  # only what changed: a package to add
        self.assertIn("WARNING: out.package sorts after Effects.package", text)
        self.assertNotIn("WARNING", run(effects, "set", src, os.path.join(self.dir, "AA.package"), "trail:0.taper=2")[1])
        for e in pkg.entries:
            new, old = effects.Collection(pkg.read(e)), effects.Collection(d)
            self.assertEqual(new.records(1)[1]["color"], [(1.0, 0.0, 0.5)] * 2)
            self.assertEqual(new.records(1)[1]["size"], [(3.0,), (4.0,), (5.0,)])
            self.assertEqual(new.records(14)[0]["taper"], (2.0,))
            for name in ("color", "size"):  # nothing else changed
                new.records(1)[1][name] = old.records(1)[1][name]
            new.records(14)[0]["taper"] = old.records(14)[0]["taper"]
            self.assertEqual(bytes(new), d)

    def test_set_refuses(self):
        src, out = self.package(made_up_collection()), os.path.join(self.dir, "out.package")
        for change in ("particle:2.color=1,1,1", "particle:0.color=1,1", "particle:0.color=1,1,x", "particle:0.size=nan",
                       "particle:0.size=1e99", "particle:0.size_vary=1;2", "particle:0.flags=1,1", "sound:0.size=1",
                       "particle:0.surfaces=1", "particle:0"):
            code, _, err = run(effects, "set", src, out, change)
            self.assertEqual(code, 1, change)
            self.assertIn("error:", err)
            self.assertFalse(os.path.exists(out), change)
        self.assertEqual(run(effects, "set", src, src, "particle:0.size=1")[0], 1)
        differs = self.package(made_up_collection(), made_up_collection((1.0, 1.0, 1.0)), name="differs.package")
        self.assertIn("differs between", run(effects, "set", differs, out, "particle:1.size=1")[2])

    def test_list_and_show(self):
        src = self.package(made_up_collection())
        names = self.file("names.snap", snap.pack_bytes([("a.bin", b"\0\1made_up_effect\0other_name\0")]))
        self.assertIn("made_up_effect\tparticle:1 trail:0 type_53:0", run(effects, "list", src, "--names", names)[1])
        self.assertIn("color = 0.25,0.5,1; 0,0,0", run(effects, "show", src, "made_up_effect")[1])
        self.assertEqual(run(effects, "check", src)[0], 0)
        self.assertEqual(run(effects, "check", names)[0], 1)

    TEXTURE, OTHER, MATERIAL = 0x1111, 0x2222, 0x3333

    def linked_collection(self):
        """An effect (#1, "donor") over every kind of link: a nested effect, spawner, sequence, surface and material."""
        red = [(1.0, 0.0, 0.0), (0.5, 0.5, 0.5)]
        slot = lambda key: (struct.pack(">Q", key) + bytes(18),)  # noqa: E731
        block = lambda typ, n: blank(effects.BLOCK, type=(typ,), part=(n,))  # noqa: E731
        surface = blank(effects.SURFACE, collide_effect=(-1,), death_effect=(2,))
        records = {
            1: [blank(effects.PARTICLE),
                blank(effects.PARTICLE, color=red, texture=slot(self.MATERIAL), surfaces=[surface]),
                blank(effects.PARTICLE, color=red, texture=slot(self.TEXTURE))],
            2: [blank(effects.SPAWNER, part=(1,), part_type=(1,)), blank(effects.SPAWNER, part=(-1,))],
            4: [blank(effects.SEQUENCE, effects=[{"time": (0.0, 1.0), "effect": (3,)}])],
            14: [blank(effects.TRAIL, edge_color=red, texture=slot(self.TEXTURE))],
            49: [blank(effects.MODEL, color=red[0], model=(b"old.bmdl".ljust(128, b"\0"),))],
            50: [blank(effects.LOOK, name=(b"a look",), texture1=(b"look.dds",), c_color=red)],
        }
        material = struct.pack(">2QI", self.MATERIAL, 0, 3) + struct.pack(">QBH2f", 1, 3, 2, 1, 2) + struct.pack(
            ">QBQ", 2, 6, self.TEXTURE) + struct.pack(">QBB", 3, 2, 1)
        tree = [[block(1, 0)], [block(2, 0), block(2, 1), block(4, 0), block(0, 3)], [block(1, 2)],
                [block(14, 0), block(49, 0), block(50, 0)]]
        return b"".join([
            struct.pack(">H", 4),
            *(section(t, effects.FIELDS[t][0], [effects.write_fields(effects.FIELDS[t][1], r) for r in recs])
              for t, recs in records.items()), struct.pack(">h", -1),
            section(1, 0, [material]), struct.pack(">h", -1), struct.pack(">HI", 1, len(tree)),
            *(effects.write_fields(effects.EFFECT, blank(effects.EFFECT, blocks=b)) for b in tree),
            struct.pack(">iII", 1, 0, props.fnv("donor")), struct.pack(">iiI", -1, -1, 0)])

    def copied(self, src, into, *args):
        out = os.path.join(self.dir, "out.package")
        code, text, err = run(effects, "copy", src, into, out, *args)
        self.assertEqual((code, err), (0, ""))
        pkg = dbpf.Package(out)
        return effects.Collection(pkg.read(pkg.entries[0])), text

    def tree(self, c, typ, number):
        """An effect with everything under it, the links replaced by what they name."""
        rec = dict((c.effects if typ == 0 else c.records(typ))[number])
        under = [self.tree(c, t, x[f][0]) for t, x, f in effects.links(typ, rec)]
        for name in ("blocks", "part", "effects", "surfaces"):
            rec.pop(name, None)
        return typ, rec, under

    def test_copy_to_another_package(self):
        d = self.linked_collection()
        old = effects.Collection(d)
        self.assertEqual(old.broken_links(), [])
        src, small = self.package(d, d), made_up_collection()
        into = self.package(small, small, name="into.package")
        c, text = self.copied(src, into, "copied_one=donor")
        before = effects.Collection(small)
        self.assertEqual(self.tree(c, 0, c.find("copied_one")), self.tree(old, 0, 1))
        self.assertIn(self.MATERIAL, c.materials())
        self.assertIn("textures: 0x00001111, look.dds\nmodels: old.bmdl", text)
        self.assertEqual(c.effects[:1] + c.records(1)[:2] + c.records(14)[:1],
                         before.effects + before.records(1) + before.records(14))  # nothing old moved
        self.assertEqual(c.exports[0], before.exports[0])
        self.assertEqual(len(c.records(1)), 2 + 2)  # the particle nothing uses stays behind

    def test_copy_with_changes(self):
        d = self.linked_collection()
        src = self.package(d, d)
        c, text = self.copied(src, src, "blue=donor", "--hue", "240", "--texture", "0x1111=0x2222",
                              "--model", "OLD.bmdl=new.bmdl")
        old = effects.Collection(d)
        for typ in effects.FIELDS:  # the original is as it was
            self.assertEqual((c.records(typ) or [])[:len(old.records(typ))], old.records(typ))
        blue = [(0.0, 0.0, 1.0), (0.5, 0.5, 0.5)]
        self.assertEqual([r["color"] for r in c.records(1)[3:]], [blue, blue])
        self.assertEqual(c.records(14)[1]["edge_color"], blue)
        self.assertEqual(c.records(50)[1]["c_color"], blue)
        model = c.records(49)[1]
        self.assertEqual((model["color"], model["model"][0].rstrip(b"\0")), (blue[0], b"new.bmdl"))
        key = lambda r: struct.unpack_from(">Q", r["texture"][0])[0]  # noqa: E731
        self.assertEqual(key(c.records(14)[1]), self.OTHER)
        with_material = [r for r in c.records(1)[3:] if r["surfaces"]][0]
        self.assertNotIn(key(with_material), (self.MATERIAL, self.OTHER))
        materials = c.materials()
        self.assertEqual(len(materials), 2)
        data, places = materials[key(with_material)]
        self.assertEqual(struct.unpack_from(">Q", data, places[0])[0], self.OTHER)
        self.assertEqual(materials[self.MATERIAL], old.materials()[self.MATERIAL])
        self.assertNotIn("old.bmdl", text)

    def test_copy_refuses(self):
        d = self.linked_collection()
        src, into = self.package(d, d), self.package(made_up_collection(), made_up_collection(), name="into.package")
        out = os.path.join(self.dir, "out.package")
        for a, b, args, why in [
            (src, into, ["made_up_effect=donor"], "already"), (src, into, ["x=nothing"], "no effect"),
            (src, into, ["x=donor", "x=donor"], "already"), (src, into, ["x"], "expected <new>"),
            (src, into, ["--hue", "1"], "no effect to copy"), (src, into, ["x=donor", "--hue", "red"], "degrees"),
            (src, into, ["x=donor", "--hue", "1", "--turn", "2"], "give one"),
            (src, into, ["x=donor", "--hue"], "missing"),
            (src, into, ["x=donor", "--size", "1"], "no such option"),
            (src, into, ["x=donor", "--texture", "0x9=0x8"], "not used by"),
            (src, into, ["x=donor", "--model", "old.bmdl=" + "x" * 128], "127"),
            (into, src, ["x=made_up_effect"], "can't be copied to another"),
            (self.package(d, name="one.package"), into, ["x=donor"], "quality level"),
        ]:
            code, _, err = run(effects, "copy", a, b, out, *args)
            self.assertEqual(code, 1, args)
            self.assertIn(why, err)
            self.assertFalse(os.path.exists(out), args)
        self.assertEqual(run(effects, "copy", src, into, into, "x=donor")[0], 1)
        c, _ = self.copied(into, into, "x=made_up_effect")  # in its own collection the unread part is shared
        self.assertEqual(c.effects[1]["blocks"][2]["part"], (0,))

    def test_check_finds_a_broken_link(self):
        c = effects.Collection(self.linked_collection())
        c.records(2)[0]["part"] = (3,)
        code, text, _ = run(effects, "check", self.package(bytes(c)))
        self.assertEqual(code, 1)
        self.assertIn("spawner:0 names particle:3", text)


def blob(b):
    return struct.pack(">I", len(b)) + b


def piece(kind, name=b"", main=b"", declare=b"", uniforms=()):
    flags = shaders.NAMED | (shaders.USED if name else 0)
    return b"".join([bytes(11 if kind == "vertex" else 10), struct.pack(">I", flags), blob(main), blob(declare),
                     struct.pack(">I", len(uniforms)), *(blob(u) + bytes(12) for u in uniforms),
                     bytes(40) if kind == "pixel" else b"", blob(name)])


def made_up_pieces():
    used = {("vertex", 0): piece("vertex", b"moveVS", b"Out.p = mul(In.p, worldMatrix);", uniforms=[b"worldMatrix"]),
            ("vertex", 1): piece("vertex", b"otherVS", b"Out.q = 1;"),
            ("pixel", 1): piece("pixel", b"tintPS", b"c *= tint;", b"float4 tint;")}
    return struct.pack(">I", 1) + b"".join(
        used.get((kind, i)) or piece(kind) for kind, n in shaders.SLOTS.items() for i in range(n))


def program(numbers, *names):
    """A compiled program: piece numbers and a code whose constant table holds the names."""
    table, text = b"", b""
    for n in names:
        table += struct.pack("<I16x", 28 + 20 * len(names) + len(text))
        text += n + b"\0"
    code = b"\0\3\xff\xff....CTAB" + struct.pack("<7I", 28, 0, 0, len(names), 28, 0, 0) + table + text
    return struct.pack(">32H", *numbers, *[0] * (32 - len(numbers))) + blob(code) + struct.pack(">I", 1) + bytes(20)


def made_up_compiled(vertex=1, parameter=b"worldMatrix"):
    def head(name):
        return struct.pack(">6II", 9, 0, 0, 0, 0, 0, shaders.SHADER_NAMED) + blob(name)

    def selector(number, required=0):
        return struct.pack(">B3h4IBH", 0, 0, 0, 0, 0, required, 0, 0, 0, number)
    return b"".join([
        struct.pack(">II", 7, 1), head(b"std"), b"\0", blob(b"vs"), blob(b"ps"), struct.pack(">I", 1), bytes(12),
        struct.pack(">I", 0), b"\xff",
        struct.pack(">I", 1), head(b"madeUpMaterial"), b"\2", struct.pack(">I", 2), selector(1), selector(2, 4),
        struct.pack(">I", 1), selector(1), b"\xff",
        struct.pack(">II", 0, 1), program([vertex], parameter), struct.pack(">II", 0, 1), program([1], b"tint"),
        blob(b"made up")])


class Shaders(TempCase):
    def package(self, pieces=None, compiled=None):
        return self.file("Materials.package", dbpf.write_package([
            (shaders.TYPE, shaders.PIECES, 3, pieces or made_up_pieces()),
            (shaders.TYPE, shaders.COMPILED, 3, compiled or made_up_compiled()), (5, 5, 5, b"something else")]))

    def test_check(self):
        code, text, _ = run(shaders, "check", self.package())
        self.assertEqual(code, 0, text)
        self.assertIn("found in their pieces' text: 2 of 2", text)
        # a vertex piece's number is its slot + 1: number 2 is otherVS, which has no worldMatrix
        code, text, _ = run(shaders, "check", self.package(compiled=made_up_compiled(vertex=2)))
        self.assertEqual(code, 1)
        self.assertIn("1 of 2", text)

    def test_cuts_are_refused(self):
        for make, cls, step in ((made_up_compiled, shaders.Compiled, 1), (made_up_pieces, shaders.Pieces, 4999)):
            d = make()
            cls(d)
            for n in range(0, len(d), step):
                with self.assertRaises(shaders.ShaderError, msg=f"cut at {n}"):
                    cls(d[:n])
            with self.assertRaises(shaders.ShaderError):
                cls(d + b"\0")

    def test_lists(self):
        src = self.package()
        self.assertIn("vertex\t1\tmoveVS\t1\t1\n", run(shaders, "pieces", src, "MOVE")[1])
        text = run(shaders, "materials", src)[1]
        self.assertIn("madeUpMaterial\n  pass 2 vertex: moveVS otherVS?\n  pass 2 pixel: tintPS\n", text)

    def test_export_and_replace(self):
        src, out, folder = self.package(), os.path.join(self.dir, "out.package"), os.path.join(self.dir, "hlsl")
        self.assertEqual(run(shaders, "export", src, folder)[0], 0)
        self.assertEqual(sorted(os.listdir(folder)), ["0000_moveVS.vertex.hlsl", "0001_otherVS.vertex.hlsl",
                                                      "0001_tintPS.pixel.declare.hlsl", "0001_tintPS.pixel.hlsl"])
        main = os.path.join(folder, "0001_tintPS.pixel.hlsl")
        # the unchanged text gives the unchanged tables, and nothing else of the package
        self.assertEqual(run(shaders, "replace", src, out, "pixel", "tintPS", "--main", main)[0], 0)
        a, b = dbpf.Package(src), dbpf.Package(out)
        tables = [shaders.entry(a, group) for group in (shaders.PIECES, shaders.COMPILED)]
        self.assertEqual({e.key(): b.read(e) for e in b.entries}, {e.key(): a.read(e) for e in tables})
        new = self.file("new.hlsl", b"c = float4(1, 0, 0, 1);\r\n")
        code, text, _ = run(shaders, "replace", src, out, "pixel", "tintPS", "--main", new)
        self.assertEqual(code, 0)
        self.assertIn("1 ready-made pixel programs hold tintPS", text)
        _, pieces, _ = shaders.load(out)
        p = pieces.find("pixel", "tintPS")
        self.assertEqual((p.main, p.declare), (b"c = float4(1, 0, 0, 1);\r\n", b"float4 tint;"))
        p.main = b"c *= tint;"
        self.assertEqual(bytes(pieces), made_up_pieces())
        for bad in ((src, src, "pixel", "tintPS", "--main", new), (src, out, "pixel", "moveVS", "--main", new),
                    (src, out, "pixel", "tintPS")):
            self.assertEqual(run(shaders, "replace", *bad)[0], 1)


def record_list(*names, value=7):
    """A made-up catalog_153.bin: per name one entry with a source, and a tag where the name has a "+"."""
    fixed = texts = b""
    for n in names:
        tag = "+" in n
        fixed += struct.pack("<I16xIIIIIII", 1, value, 0, 1, 1 if tag else 0, 0, int(tag), 0)
        texts += n.rstrip("+").encode() + b"\0" + b"src\0" + (struct.pack("<I", 9) + b"tag\0" if tag else b"")
    return struct.pack("<II", 1, len(names)) + fixed + texts


class Catalog(TempCase):
    def folder(self, **lists):
        for name, files in lists.items():
            self.file(name + ".snap", snap.pack_bytes(
                [(catalog.PATH if n == "list" else n, d) for n, d in files], stored_ext=(".ogg",)))
        return self.dir

    def test_complete(self):
        d = self.folder(AssetData=[("list", record_list("a.Noun")), ("AssetData/Binary/a.Noun.bin", b"1")],
                        zzz_Last=[("list", record_list("a.Noun", "B.Noun+")), ("AssetData/Binary/b.Noun.bin", b"2")])
        code, text, _ = run(catalog, "check", d)
        self.assertEqual(code, 0, text)
        out = os.path.join(d, "out")
        self.assertIn("nothing written", run(catalog, "merge", d, out)[1])
        self.assertFalse(os.path.exists(out))

    def test_merge(self):
        last = record_list("a.Noun", "b.Noun+")
        d = self.folder(AssetData=[("list", record_list("a.Noun"))],
                        zz_New=[("list", record_list("a.Noun", "New.Noun+", "New2.Noun")), ("AssetData/Binary/new.Noun.bin", b"3")],
                        zzz_Last=[("x/one.ogg", b"o" * 99), ("list", last), ("x/two.txt", b"t" * 99)])
        code, text, _ = run(catalog, "check", d)
        self.assertEqual(code, 1)
        self.assertIn("MISSING    New.Noun: listed in zz_New.snap only", text)
        self.assertEqual(run(catalog, "merge", d, os.path.join(d, "out"))[0], 0)
        old, new = (snap.Snap(os.path.join(d, *p)) for p in (("zzz_Last.snap",), ("out", "zzz_Last.snap")))
        self.assertEqual([(e.name, e.stored) for e in old.entries], [(e.name, e.stored) for e in new.entries])
        self.assertEqual([new.read(e) for e in new.entries],
                         [b"o" * 99, record_list("a.Noun", "b.Noun+", "New.Noun+", "New2.Noun"), b"t" * 99])

    def test_refused(self):
        d = self.folder(AssetData=[("list", record_list("a.Noun", value=8)), ("AssetData/Binary/c.Noun.bin", b"1")],
                        zzz_Last=[("list", record_list("a.Noun"))])
        code, text, _ = run(catalog, "check", d)
        self.assertEqual(code, 1)
        self.assertIn("DIFFERENT  a.Noun", text)
        self.assertIn("UNLISTED   c.noun", text)
        self.assertEqual(run(catalog, "merge", d, os.path.join(d, "out"))[0], 1)
        good = record_list("a.Noun", "b.Noun+")
        for n in range(len(good)):
            with self.assertRaises(catalog.CatalogError, msg=f"cut at {n}"):
                catalog.parse(good[:n])


def made_up_movie(panels):
    """A movie with an empty sprite per panel name, as the HUD's art movies have them."""
    tags = b"".join(plm._tag(39, struct.pack("<HH", 10 + i, 1) + plm._tag(1, b"") + plm._tag(0, b"")) +
                    plm._tag(76, struct.pack("<HH", 1, 10 + i) + n.encode() + b"\0") for i, n in enumerate(panels))
    body = b"\0" + struct.pack("<HH", 24 << 8, 1) + tags + plm._tag(1, b"") + plm._tag(0, b"")
    return b"CFX\x0c" + struct.pack("<I", len(body) + 8) + plm.zlib_stored(body)


class AddLiveClasses(TempCase):
    def test_hud_ignores_the_setups_archives(self):
        specs = [plm.SPECS[k] for k in ("hudbar", "hudshaper", "hudscore")]
        movies = {sp: made_up_movie(sorted({n for p in sp.parts() for n in p.into})) for sp in specs}
        for i, sp in enumerate(specs):
            self.file(f"art{i}.snap", plm.pack_bytes([(sp.movie_path, movies[sp])]))
        clean, _ = add_live_classes.build(self.dir, ["hud"])
        for sp in specs:  # what the launcher writes into a copy at every start: the same movies with the classes in them
            self.file(os.path.basename(sp.rel), plm.pack_bytes(
                [(sp.movie_path, plm.patch_movie(movies[sp], plm.spec_tags(sp), sp))]))
        self.assertEqual(add_live_classes.build(self.dir, ["hud"])[0], clean)


class RezenTitle(unittest.TestCase):
    def package(self, folder, text):
        path = os.path.join(folder, "AA_Weaver.package")
        with open(path, "wb") as f:
            f.write(dbpf.write_package([(0x02FAC0B6, 0x02FABF01, 1, text), (0x02FAC0B6, 0x02FABF01, 2, b"other")]))
        return path

    def test_only_the_title_changes(self):
        text = b"1 Rezen, %s<br>Age\r\n2 %s\r\n3 %s\r\n4 Shadoweave"
        with tempfile.TemporaryDirectory() as folder:
            new = rezen_title.retitle(self.package(folder, text % ((b"The Weaver of Vengeance",) * 3)))
            path = os.path.join(folder, "new.package")
            with open(path, "wb") as f:
                f.write(new)
            pkg = dbpf.Package(path)
            self.assertEqual([pkg.read(e) for e in pkg.entries], [text % ((b"The Southern Shadow",) * 3), b"other"])

    def test_other_text_is_refused(self):
        with tempfile.TemporaryDirectory() as folder:
            with self.assertRaises(ValueError):
                rezen_title.retitle(self.package(folder, b"1 The Weaver of Vengeance"))


@unittest.skipUnless(os.path.isfile(os.path.join(DATA, "Effects.package")), "no game files")
class GameFiles(unittest.TestCase):
    def test_effects(self):
        code, text, err = run(effects, "check", os.path.join(DATA, "Effects.package"))
        self.assertEqual((code, text.count("byte for byte")), (0, 4), text + err)

    def test_shaders(self):
        code, text, err = run(shaders, "check", os.path.join(DATA, "CompiledMaterials.package"))
        self.assertEqual(code, 0, text + err)

    def test_property_lists(self):
        for name, want in (("Config_Pack.package", 6), ("Other.package", 46), ("ServerData.package", 8)):
            pkg, count = dbpf.Package(os.path.join(DATA, name)), 0
            for e in pkg.entries:
                if e.type == 0x00B1B104:
                    data = pkg.read(e)
                    self.assertEqual(props.serialize(props.parse(data)), data, e.key())
                    count += 1
            self.assertEqual(count, want, name)


if __name__ == "__main__":
    unittest.main()
