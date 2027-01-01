"""Reader and editor for the client's effect collection (game/Data/Effects.package, DBPF type EA5118B0). Stdlib only.

The package holds the collection once per quality level (groups 40450200, 40450201, 40450202, 4045020B), plus empty ones.
Format ("effdir" version 4, big-endian; vectors and colours are little-endian floats):
    u16 4, then sections {i16 part type, u16 version, u32 size, u32 count, records} up to a type -1; the resource
    sections in the same form up to a type -1; u16 1, u32 count and the effects; the exports {i32 effect, u32 0,
    u32 name hash} up to an effect -1; 4 bytes FF and u32 count of imports {u32, u32 name hash}.
An effect is a list of blocks, each naming a part by type and record number. Names are stored as 32-bit FNV-1 hashes of
the lower-case name. Particles (type 1, version 2), trails (type 14, version 2) and the effects are read field by field;
every other section is kept as bytes. The layouts follow SporeModder FX (GPL-3.0, Emd4600), whose version 1
particle and trail lack what Dawngate's version 2 added: a float list and a float after rate_speed_scale in the particle
(`v2_curve`, `v2_value`) and 4 bytes in the trail's fixed tail; what these do is unknown.

Usage:
    python -I re/scripts/effects.py check <Effects.package>
    python -I re/scripts/effects.py list  <Effects.package> [--names <AssetData.snap> ...]
    python -I re/scripts/effects.py show  <Effects.package> <name | 0xhash | #number>
    python -I re/scripts/effects.py set   <Effects.package> <out.package> <part>:<number>.<field>=<value> [...]

`check` reads every copy and writes it back byte for byte. `list` prints the effects with their parts; --names
finds readable names in a .snap's entries (else the hash is shown). `show` prints one effect's blocks with the values of
its particles and trails (zero and empty fields left out). `set` changes float fields of particle and trail records in
every copy of the collection and writes a new package, e.g.
    set Effects.package out.package "particle:53.color=1,0.1,0.8" "particle:53.size=2"
For a list field one value is given to every key it has ("1,0.1,0.8"), and values separated by ";" replace the keys
("1,0,0;0,0,1"). A record can be used by several effects: `set` names them. The changed entries are stored unpacked.
"""
import math
import os
import re
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))  # -I drops the script folder
import dbpf  # noqa: E402
import props  # noqa: E402
import snap  # noqa: E402

COLLECTION = 0xEA5118B0
VERSION = 4
MAX_LIST = 1 << 20  # a longer list means the reader has lost its place

# Field lists: (name, struct format), (name, "*" + format) for a u32 count and that many items, or
# (name, field list) for a u32 count and that many structures.
SURFACE = [("flags", ">I"), ("map", ">2I"), ("bounce", ">f"), ("slide", ">f"), ("radius", ">f"), ("death", ">f"),
           ("pin_offset", ">f"), ("collide_effect", ">i"), ("death_effect", ">i"), ("points", "*<3f")]
PARTICLE = [
    ("flags", ">2I"), ("life", "<2f"), ("preroll", ">f"), ("emit_delay", "<2f"), ("emit_retrigger", "<2f"),
    ("emit_direction_min", "<3f"), ("emit_direction_max", "<3f"), ("emit_speed", "<2f"), ("emit_volume_min", "<3f"),
    ("emit_volume_max", "<3f"), ("torus_width", ">f"), ("rate", "*>f"), ("rate_loop", ">f"), ("rate_cycles", ">H"),
    ("rate_speed_scale", ">f"), ("v2_curve", "*>f"), ("v2_value", ">f"), ("size", "*>f"), ("size_vary", ">f"),
    ("aspect", "*>f"), ("aspect_vary", ">f"), ("rotation_vary", ">f"), ("rotation_offset", ">f"), ("rotate", "*>f"),
    ("alpha", "*>f"), ("alpha_vary", ">f"), ("color", "*<3f"), ("color_vary", "<3f"), ("texture", "26s"),
    ("physics_type", "B"), ("override_set", "B"), ("tile_count", "2B"), ("align_mode", "B"), ("frame_start", "B"),
    ("frame_count", "B"), ("frame_random", "B"), ("frame_speed", ">f"), ("forces", "<3f"), ("wind", ">f"),
    ("gravity", ">f"), ("radial_force", ">f"), ("radial_location", "<3f"), ("drag", ">f"), ("stretch", ">f"),
    ("screw_rate", ">f"), ("wiggles", [("rate", ">f"), ("rate_direction", "<3f"), ("direction", "<3f")]),
    ("bloom", "4B"), ("loop_box_color", "*<3f"), ("loop_box_alpha", "*>f"), ("surfaces", SURFACE),
    ("map_bounce", ">f"), ("map_repulse", ">4f"), ("map_kill_height", ">f"), ("death_probability", ">f"),
    ("altitude_range", "<2f"), ("map_force", ">2I"), ("map_emit", ">2I"), ("map_emit_color", ">2I"),
    ("walk_time", "<2f"), ("walk_strength", "<2f"), ("walk_turn", ">3f"), ("walk_turn_curve", "*>f"),
    ("walk_loop", "B"), ("attractor_origin", "<3f"), ("attractor_strength", "*>f"), ("attractor_range", ">2f"),
    ("path", [("position", "<3f"), ("velocity", "<3f"), ("time", ">f")]),
]
TRAIL = [
    ("flags", ">I"), ("life", "<2f"), ("offset", "*>f"), ("width", "*>f"), ("taper", ">f"), ("fade", ">f"),
    ("alpha_decay", ">f"), ("color", "*<3f"), ("alpha", "*>f"), ("length_color", "*<3f"), ("length_alpha", "*>f"),
    ("edge_color", "*<3f"), ("edge_alpha", "*>f"), ("start_edge_alpha", "*>f"), ("end_edge_alpha", "*>f"),
    ("tail", "90s"),
]
BLOCK = [
    ("type", "B"), ("flags", ">I"), ("transform_flags", ">H"), ("scale", ">f"), ("rotation", "<9f"), ("offset", "<3f"),
    ("lod_begin", "B"), ("lod_end", "B"), ("lod_scales", "*>3f"), ("emit_scale", ">2f"), ("size_scale", ">2f"),
    ("alpha_scale", ">2f"), ("app_flags", ">2I"), ("selection", ">2H"), ("time_scale", ">f"), ("part", ">i"),
]
EFFECT = [
    ("flags", ">I"), ("app_flags_mask", ">I"), ("notify_message", ">I"), ("screen_size_range", "<2f"),
    ("cursor_distance", ">f"), ("cursor_button", "B"), ("lod_distances", "*>f"), ("lod_weights", "<3f"),
    ("seed", ">I"), ("blocks", BLOCK),
]
PART_NAMES = {0: "effect", 1: "particle", 2: "meta particle", 3: "decal", 4: "sequence", 5: "sound", 6: "shake",
              10: "light", 11: "game", 12: "fast particle", 14: "trail", 47: "text"}
FIELDS = {1: (2, PARTICLE), 14: (2, TRAIL)}  # part type -> (version, field list)
PART_TYPES = {"particle": 1, "trail": 14}    # the parts `set` can change


class EffectsError(ValueError):
    pass


def unpack(fmt, d, pos):
    try:
        return struct.unpack_from(fmt, d, pos), pos + struct.calcsize(fmt)
    except struct.error:
        raise EffectsError(f"data cut short at {pos:#x}") from None


def read_fields(fields, d, pos):
    """One structure: ({name: tuple, or list for a list field}, end)."""
    out = {}
    for name, kind in fields:
        if isinstance(kind, str) and kind[0] != "*":
            out[name], pos = unpack(kind, d, pos)
            continue
        (count,), pos = unpack(">I", d, pos)
        if count > MAX_LIST:
            raise EffectsError(f"{name}: {count} items at {pos - 4:#x}")
        items = out[name] = []
        for _ in range(count):
            item, pos = unpack(kind[1:], d, pos) if isinstance(kind, str) else read_fields(kind, d, pos)
            items.append(item)
    return out, pos


def write_fields(fields, rec):
    out = bytearray()
    for name, kind in fields:
        value = rec[name]
        if isinstance(kind, str) and kind[0] != "*":
            out += struct.pack(kind, *value)
            continue
        out += struct.pack(">I", len(value))
        for item in value:
            out += struct.pack(kind[1:], *item) if isinstance(kind, str) else write_fields(kind, item)
    return bytes(out)


class Section:
    """A section of parts or resources: `records` for the types in FIELDS, else `data` (the bytes after the count)."""

    def __init__(self, typ, version, count, data, fields=None):
        self.type, self.version, self.count, self.data, self.fields = typ, version, count, data, fields
        self.records = None
        if fields is not None:
            self.records, pos = [], 0
            for i in range(count):
                try:
                    rec, pos = read_fields(fields, data, pos)
                except EffectsError as ex:
                    raise EffectsError(f"{PART_NAMES[typ]} {i}: {ex}") from None
                self.records.append(rec)
            if pos != len(data):
                raise EffectsError(f"{PART_NAMES[typ]} section: {len(data) - pos} bytes left after {count} records")

    def __bytes__(self):
        data = self.data if self.records is None else b"".join(write_fields(self.fields, r) for r in self.records)
        return struct.pack(">hHII", self.type, self.version, len(data) + 4, self.count) + data


class Collection:
    """One effect collection (a whole EA5118B0 entry); bytes() lays it out again."""

    def __init__(self, d):
        (version,), pos = unpack(">H", d, 0)
        if version != VERSION:
            raise EffectsError(f"effect collection version {version}, expected {VERSION}")
        self.parts, pos = self._sections(d, pos, True)
        self.resources, pos = self._sections(d, pos, False)
        (self.effects_version, count), pos = unpack(">HI", d, pos)
        self.effects = []
        for i in range(count):
            try:
                rec, pos = read_fields(EFFECT, d, pos)
            except EffectsError as ex:
                raise EffectsError(f"effect {i}: {ex}") from None
            self.effects.append(rec)
        self.exports = []  # (effect, 0, name hash)
        while True:
            (index,), pos = unpack(">i", d, pos)
            if index == -1:
                break
            (zero, name), pos = unpack(">II", d, pos)
            self.exports.append((index, zero, name))
        (_, imports), end = unpack(">iI", d, pos)
        self.tail = d[pos:]
        if len(d) != end + 8 * imports:
            raise EffectsError(f"{len(d) - end} bytes at the end for {imports} imports")

    @staticmethod
    def _sections(d, pos, parts):
        out = []
        while True:
            (typ,), pos = unpack(">h", d, pos)
            if typ == -1:
                return out, pos
            (version, size, count), start = unpack(">HII", d, pos)
            pos = start - 4 + size
            if size < 4 or pos > len(d):
                raise EffectsError(f"section type {typ}: size {size} at {start:#x}")
            want, fields = FIELDS.get(typ, (None, None)) if parts else (None, None)
            if want not in (None, version):
                raise EffectsError(f"{PART_NAMES[typ]} version {version}, expected {want}")
            out.append(Section(typ, version, count, d[start:pos], fields))

    def __bytes__(self):
        end = struct.pack(">h", -1)
        return b"".join([struct.pack(">H", VERSION), *map(bytes, self.parts), end, *map(bytes, self.resources), end,
                         struct.pack(">HI", self.effects_version, len(self.effects)),
                         *(write_fields(EFFECT, e) for e in self.effects),
                         *(struct.pack(">iII", *x) for x in self.exports), struct.pack(">i", -1), self.tail])

    def records(self, typ):
        for s in self.parts:
            if s.type == typ:
                return s.records
        return []

    def find(self, text):
        """An effect's number by name, 0xhash or #number."""
        try:
            if text.startswith("#"):
                index = int(text[1:])
                if 0 <= index < len(self.effects):
                    return index
            else:
                want = int(text, 16) if text.lower().startswith("0x") else props.fnv(text)
                for index, _, name in self.exports:
                    if name == want:
                        return index
        except ValueError:
            pass
        raise EffectsError(f"no effect {text!r}")

    def users(self, typ, number):
        """The numbers of the effects with a block that names this part."""
        return [i for i, e in enumerate(self.effects)
                if any(b["type"][0] == typ and b["part"][0] == number for b in e["blocks"])]


def collections(pkg):
    """[(package entry, bytes, Collection)] of the collections that hold effects."""
    out = []
    for e in pkg.entries:
        if e.type == COLLECTION:
            d = pkg.read(e)
            try:
                c = Collection(d)
            except EffectsError as ex:
                raise EffectsError(f"{e.key()}: {ex}") from None
            if c.effects:
                out.append((e, d, c))
    if not out:
        raise EffectsError(f"{pkg.path}: no effect collection")
    return out


def find_names(paths, hashes):
    """{hash: name} for the hashes whose name occurs in a text or string of the .snap archives."""
    names = {}
    for path in paths:
        s = snap.Snap(path)
        for e in s.entries:
            for m in set(re.findall(rb"[A-Za-z][A-Za-z0-9_\-]{3,79}", s.read(e))):
                text = m.decode("ascii")
                h = props.fnv(text)
                if h in hashes:
                    names.setdefault(h, text)
    return names


def part_name(block):
    typ, number = block["type"][0], block["part"][0]
    return f"{PART_NAMES.get(typ, f'type {typ}')}:{number}"


def text_of(value):
    if isinstance(value, dict):
        return "{" + ", ".join(f"{k}={text_of(v)}" for k, v in value.items()) + "}"
    if isinstance(value, list):
        return "; ".join(text_of(v) for v in value)
    return ",".join(v.hex() if isinstance(v, bytes) else f"{v:.6g}" if isinstance(v, float) else str(v) for v in value)


def print_fields(rec, indent, skip=()):
    for name, value in rec.items():
        if name not in skip and value and (isinstance(value, list) or any(
                v.strip(b"\0") if isinstance(v, bytes) else v for v in value)):
            print(f"{indent}{name} = {text_of(value)}")


def parse_change(text):
    """"particle:53.color=1,0.1,0.8" -> (type, number, field, format, is a list, [value tuples])."""
    m = re.fullmatch(r"(\w+):(\d+)\.(\w+)=(.+)", text)
    if not m or m.group(1) not in PART_TYPES:
        raise EffectsError(f"{text!r}: expected <{' | '.join(PART_TYPES)}>:<number>.<field>=<value>")
    typ, number, field = PART_TYPES[m.group(1)], int(m.group(2)), m.group(3)
    kind = dict(FIELDS[typ][1]).get(field)
    if not isinstance(kind, str) or not kind.endswith("f"):
        can = [n for n, k in FIELDS[typ][1] if isinstance(k, str) and k.endswith("f")]
        raise EffectsError(f"{text!r}: no such float field; there are {', '.join(can)}")
    fmt = kind.lstrip("*")
    want = struct.calcsize(fmt) // 4
    values = []
    for item in m.group(4).split(";"):
        try:
            value = tuple(float(v) for v in item.split(","))
            struct.pack(fmt[0] + "f" * len(value), *value)
        except (ValueError, OverflowError):
            raise EffectsError(f"{text!r}: {item!r} is not a list of numbers") from None
        if len(value) != want or not all(map(math.isfinite, value)):
            raise EffectsError(f"{text!r}: {field} takes {want} finite number(s) per key")
        values.append(value)
    if kind[0] != "*" and len(values) != 1:
        raise EffectsError(f"{text!r}: {field} is not a list")
    return typ, number, field, kind[0] == "*", values


def apply_changes(pkg, texts):
    """({entry key: new bytes}, log lines) of the changes made in every collection of the package. A record must be the
    same in all of them: the number would otherwise name different things per quality level."""
    changes = [parse_change(t) for t in texts]
    found = collections(pkg)
    log = []
    for (typ, number, field, is_list, values), text in zip(changes, texts):
        recs = []
        for e, _, c in found:
            records = c.records(typ)
            if number >= len(records):
                raise EffectsError(f"{text!r}: {e.key()} has {len(records)} {PART_NAMES[typ]} records")
            recs.append(records[number])
        if any(r != recs[0] for r in recs):
            raise EffectsError(f"{text!r}: the record differs between the quality levels")
        old = recs[0][field]
        for r in recs:
            if not is_list:
                r[field] = values[0]
            elif len(values) == 1:
                r[field] = values * max(1, len(old))
            else:
                r[field] = list(values)
        c = found[0][2]
        hashes = {i: f"0x{name:08X}" for i, _, name in c.exports}
        users = [hashes.get(i, f"#{i}") for i in c.users(typ, number)]
        log.append(f"{PART_NAMES[typ]}:{number}.{field}: {text_of(old) or 'empty'} -> {text_of(recs[0][field])}"
                   f" (in {len(found)} copies; used by {', '.join(users) or 'no effect directly'})")
    return {e.key(): bytes(c) for e, _, c in found}, log


def cmd_check(path):
    bad = 0
    for e, d, c in collections(dbpf.Package(path)):
        same = bytes(c) == d
        bad += not same
        print(f"{e.key()}: {len(c.effects)} effects, {len(c.exports)} named, {len(c.records(1))} particles, "
              f"{len(c.records(14))} trails; written back {'byte for byte' if same else 'DIFFERENTLY'}")
    return 1 if bad else 0


def cmd_list(path, snaps):
    c = collections(dbpf.Package(path))[0][2]
    hashes = {i: name for i, _, name in c.exports}
    names = find_names(snaps, set(hashes.values()))
    for i, e in enumerate(c.effects):
        h = hashes.get(i)
        name = "-" if h is None else names.get(h, f"0x{h:08X}")
        print(f"#{i}\t{name}\t{' '.join(part_name(b).replace(' ', '_') for b in e['blocks'])}")


def cmd_show(path, text):
    c = collections(dbpf.Package(path))[0][2]
    i = c.find(text)
    print(f"effect #{i}")
    print_fields(c.effects[i], "  ", ("blocks",))
    for b in c.effects[i]["blocks"]:
        print(f"  {part_name(b)}")
        print_fields(b, "    block ", ("type", "part"))
        records = c.records(b["type"][0])
        if records and 0 <= b["part"][0] < len(records):
            print_fields(records[b["part"][0]], "    ")


def cmd_set(path, out, texts):
    if os.path.exists(out) and os.path.samefile(path, out):
        raise EffectsError("the new package needs another name than the old one")
    pkg = dbpf.Package(path)
    new, log = apply_changes(pkg, texts)
    data = dbpf.rebuild(pkg, new)
    with open(out, "wb") as f:
        f.write(data)
    print("\n".join(log))
    print(f"wrote {out} ({len(data)} bytes)")


def main(argv):
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    cmd, args = (argv[1], argv[2:]) if len(argv) > 1 else ("", [])
    try:
        if cmd == "check" and len(args) == 1:
            return cmd_check(args[0])
        if cmd == "list" and args and (len(args) == 1 or args[1] == "--names" and len(args) > 2):
            cmd_list(args[0], args[2:])
        elif cmd == "show" and len(args) == 2:
            cmd_show(*args)
        elif cmd == "set" and len(args) >= 3:
            cmd_set(args[0], args[1], args[2:])
        else:
            print(__doc__)
            return 2
    except (ValueError, OSError) as ex:
        print(f"error: {ex}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
