"""Reader and editor for the client's effect collection (game/Data/Effects.package, DBPF type EA5118B0). Stdlib only.

The package holds the collection once per quality level (groups 40450200, 40450201, 40450202, 4045020B), plus empty
ones.
Format ("effdir" version 4, big-endian; vectors and colours are little-endian floats):
    u16 4, then sections {i16 part type, u16 version, u32 size, u32 count, records} up to a type -1; the resource
    sections in the same form up to a type -1; u16 1, u32 count and the effects; the exports {i32 effect, u32 0,
    u32 name hash} up to an effect -1; 4 bytes FF and u32 count of imports {u32, u32 name hash}.
An effect is a list of blocks, each naming a part by type and record number. Names are stored as 32-bit FNV-1 hashes of
the lower-case name. The effects and the part types in FIELDS are read field by field; every other section is kept as
bytes. The layouts follow SporeModder FX (GPL-3.0, Emd4600), whose version 1 particle and trail lack what Dawngate's
version 2 added: a float list and a float after rate_speed_scale in the particle (`v2_curve`, `v2_value`) and 4 bytes
in the trail's `tail`; what these do is unknown. The spawner, the model part, the materials, the trail's texture and
the way `copy` works (append a copy of an effect with everything under it, move nothing) come from OpenDawngateServer's
skins package by Aisora (AGPL-3.0, commit 4b13cf3, server/internal/setup/skins/fire.go), rewritten here in Python.

Usage:
    python -I re/scripts/effects.py check <Effects.package>
    python -I re/scripts/effects.py list  <Effects.package> [--names <AssetData.snap> ...]
    python -I re/scripts/effects.py show  <Effects.package> <name | 0xhash | #number>
    python -I re/scripts/effects.py set   <Effects.package> <out.package> <part>:<number>.<field>=<value> [...]
    python -I re/scripts/effects.py copy  <from.package> <into.package> <out.package> <new name>=<old name> [...]
        [--hue <degrees> | --turn <degrees>] [--texture <old>=<new> ...] [--model <old>=<new> ...]

`check` reads every copy, writes it back byte for byte and looks for links to parts that don't exist. `list` prints the
effects with their parts; --names finds readable names in a .snap's entries (else the hash is shown). `show` prints one
effect's blocks with the values of its parts (zero and empty fields left out). `set` changes float fields of part
records in every copy of the collection and writes a new package, e.g.
    set Effects.package AA_MyEffects.package "particle:53.color=1,0.1,0.8" "particle:53.size=2"
For a list field one value is given to every key it has ("1,0.1,0.8"), and values separated by ";" replace the keys
("1,0,0;0,0,1"). A record can be used by several effects: `set` names them.

What `set` and `copy` write is a package to add to game/Data, never one to put in an original's place: the launcher puts
a changed original back before the game opens. It holds the changed collections only, and its name has to sort before
that of the package it was made from (AA_MyEffects.package before Effects.package). Only one added package per
collection counts, so make a further change from the added one.

`copy` gives an effect of <from> a new name in <into>'s collection, with its own copy of every part, nested effect and
material under it, so changing the copy leaves the original alone. <from> and <into> can be the same package. The
client takes a collection (group and instance) from the first package by name that has it, and keeps its own 0xC1195706
apart from the small 0x4CF9B596 of our added effects. Today two packages have the small one: AA_Freia_Effects.package,
which the client takes, and AA_Weaver_Effects.package, whose effects are all in the first too. So new effects belong in
the first, and a package before it has to hold all of its effects, as `copy` makes sure:
    copy Effects.package AA_Freia_Effects.package new/AA_Freia_Effects.package my_new_hit=some_old_hit --hue 280
--hue gives every coloured key that hue (0 red, 120 green, 240 blue), --turn turns each key's own hue; brightness and
saturation stay, and so do white, grey and black. Colours painted into a texture stay too: --texture gives the copy
another one (a path or 0xkey), --model another .bmdl; `copy` prints what the copy uses. A part type that isn't in
FIELDS can only be shared, so an effect with one can be copied within its own package only. Seen in
the game: our own small collection, and a changed particle colour on a test copy, both in a changed Effects.package
and in an added package beside it. Not yet: a copied effect.
"""
import colorsys
import copy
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

# Field lists: (name, struct format), (name, "*" + format) for a u32 count and that many items, (name, field list) for a
# u32 count and that many structures, or (name, "z") for a text with a 0 byte at its end.
SURFACE = [("flags", ">I"), ("map", ">2I"), ("bounce", ">f"), ("slide", ">f"), ("radius", ">f"), ("death", ">f"),
           ("pin_offset", ">f"), ("collide_effect", ">i"), ("death_effect", ">i"), ("points", "*<3f")]
WIGGLES = ("wiggles", [("rate", ">f"), ("rate_direction", "<3f"), ("direction", "<3f")])
WALK = [("time", "<2f"), ("strength", "<2f"), ("turn", ">3f"), ("turn_curve", "*>f"), ("loop", "B")]
ATTRACTOR = [("attractor_origin", "<3f"), ("attractor_strength", "*>f"), ("attractor_range", ">2f")]
PATH = ("path", [("position", "<3f"), ("velocity", "<3f"), ("time", ">f")])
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
    ("screw_rate", ">f"), WIGGLES,
    ("bloom", "4B"), ("loop_box_color", "*<3f"), ("loop_box_alpha", "*>f"), ("surfaces", SURFACE),
    ("map_bounce", ">f"), ("map_repulse", ">4f"), ("map_kill_height", ">f"), ("death_probability", ">f"),
    ("altitude_range", "<2f"), ("map_force", ">2I"), ("map_emit", ">2I"), ("map_emit_color", ">2I"),
    *[(f"walk_{name}", kind) for name, kind in WALK], *ATTRACTOR, PATH,
]
TRAIL = [
    ("flags", ">I"), ("life", "<2f"), ("offset", "*>f"), ("width", "*>f"), ("taper", ">f"), ("fade", ">f"),
    ("alpha_decay", ">f"), ("color", "*<3f"), ("alpha", "*>f"), ("length_color", "*<3f"), ("length_alpha", "*>f"),
    ("edge_color", "*<3f"), ("edge_alpha", "*>f"), ("start_edge_alpha", "*>f"), ("end_edge_alpha", "*>f"),
    ("fixed", "8s"), ("texture", "26s"), ("tail", "56s"),
]
SPAWNER = [  # starts other parts or whole effects: `part` of type `part_type`, -1 none
    *PARTICLE[:11], ("rate", "*>f"), ("rate_loop", ">f"), ("rate_speed_scale", ">f"), ("size", "*>f"),
    ("size_vary", ">f"), ("pitch", "*>f"), ("roll", "*>f"), ("yaw", "*>f"), ("rotation_vary", ">3f"),
    ("rotation_offset", ">3f"), ("color", "*<3f"), ("color_vary", "<3f"), ("alpha", "*>f"), ("alpha_vary", ">f"),
    ("part", ">i"), ("part_type", ">I"), ("fixed", "61s"), WIGGLES, ("bloom", "4B"), ("loop_box_color", "*<3f"),
    ("loop_box_alpha", "*>f"), ("surfaces", SURFACE), ("fixed2", "60s"),
    *[(f"walk{n}_{name}", kind) for n in "12" for name, kind in WALK],
    ("walk_direction", "<3f"), ("align", ">3f"), *ATTRACTOR, PATH, ("tractor_reset_speed", ">f"),
]
DECAL = [
    ("flags", ">I"), ("decal_type", "B"), ("life_type", "B"), ("texture", "26s"), ("life", ">f"),
    ("rotation", "*>f"), ("size", "*>f"), ("alpha", "*>f"), ("color", "*<3f"), ("aspect", "*>f"), ("tail", "32s"),
]
SEQUENCE = [("effects", [("time", "<2f"), ("effect", ">i")]), ("flags", ">I")]
SOUND = [("flags", ">I"), ("unknown", "4s"), ("event", ">I"), ("unknown2", "12s"), ("event2", ">I"), ("tail", "21s")]
SHAKE = [("flags", ">I"), ("life", ">f"), ("fade", ">f"), ("strength", "*>f"), ("frequency", "*>f"), ("aspect", ">f"),
         ("table", "B"), ("falloff", ">f")]
LIGHT = [("flags", ">I"), ("light_type", "B"), ("life", ">f"), ("loop", ">H"), ("color", "*<3f"), ("strength", "*>f"),
         ("size", "*>f"), ("tail", "81s")]
TEXT = [("flags", ">I"), ("text", "*2s"), ("text_key", ">2I"), ("font_size", ">f"), ("font", ">2I"),
        ("offset", "<2f"), ("life", ">f"), ("color", "*<3f"), ("alpha", "*>f"), ("size", "*>f")]
TYPE_48 = [("flags", ">2I"), ("unknown", ">I"), ("life", ">f"), ("loop", ">H"), ("size", "*>f"), ("color", "*<3f"),
           ("alpha", "*>f"), ("fixed", "100s"), ("texture", "26s"), ("tail", "2s")]
MODEL = [("flags", ">I"), ("size", ">f"), ("color", "<3f"), ("alpha", ">f"), ("model", "128s"), ("fixed", "64s"),
         ("animations", [("length", "<2f"), ("curve", "*>f"), ("curve_vary", ">f"), ("speed_scale", ">f"),
                         ("channel", ">I"), ("mode", "B")])]
LOOK = [  # changes the look of the unit the effect is on (flash, glow, stealth); `looks` is the material it changes to
    ("name", "z"), ("material", "z"), ("hash", ">I"), ("texture1", "z"), ("slot1", ">i"), ("unknown", "B"),
    ("texture2", "z"), ("slot2", ">i"), ("flags", ">I"), ("kind", "B"), ("life", ">f"), ("unknown2", ">H"),
    ("color", "<3f"), ("alpha", ">f"), ("fixed", "66s"), ("looks", ">I"), ("fixed2", "30s"), ("a_color", "*<3f"),
    ("b", "*>f"), ("c_color", "*<3f"), ("d", "*>I"), ("e", "*<4f"), ("f", "*>I"), ("g", "*>f"), ("h", "*>f"),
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
PART_NAMES = {0: "effect", 1: "particle", 2: "spawner", 3: "decal", 4: "sequence", 5: "sound", 6: "shake",
              10: "light", 11: "game", 12: "fast particle", 14: "trail", 47: "text",
              49: "model", 50: "look"}
FIELDS = {1: (2, PARTICLE), 2: (2, SPAWNER), 3: (1, DECAL), 4: (1, SEQUENCE), 5: (2, SOUND), 6: (2, SHAKE),
          10: (4, LIGHT), 14: (2, TRAIL), 47: (1, TEXT), 48: (2, TYPE_48), 49: (2, MODEL), 50: (4, LOOK)}
PART_TYPES = {PART_NAMES.get(t, f"type_{t}"): t for t in FIELDS}  # the parts `set` can change
LOOK_TYPE = 50
MATERIALS = 1  # the resource section of the materials
MATERIAL_VALUES = {0: 4, 1: 4, 2: 1, 6: 8}  # a material parameter's size by type; 3, 4 and 5 store a count; 6 a texture


class EffectsError(ValueError):
    pass


def type_name(typ):
    return PART_NAMES.get(typ, f"type_{typ}")


def unpack(fmt, d, pos):
    try:
        return struct.unpack_from(fmt, d, pos), pos + struct.calcsize(fmt)
    except struct.error:
        raise EffectsError(f"data cut short at {pos:#x}") from None


def read_fields(fields, d, pos):
    """One structure: ({name: tuple, or list for a list field}, end)."""
    out = {}
    for name, kind in fields:
        if kind == "z":
            end = d.find(b"\0", pos)
            if end < 0:
                raise EffectsError(f"{name}: no end at {pos:#x}")
            out[name], pos = (d[pos:end],), end + 1
            continue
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
        if kind == "z":
            out += value[0] + b"\0"
            continue
        if isinstance(kind, str) and kind[0] != "*":
            out += struct.pack(kind, *value)
            continue
        out += struct.pack(">I", len(value))
        for item in value:
            out += struct.pack(kind[1:], *item) if isinstance(kind, str) else write_fields(kind, item)
    return bytes(out)


def read_material(d, pos):
    """(id, end, [positions of its texture keys]) of a material: u64 id, u64, u32 count, {u64 name, u8 type, value}."""
    (ident, _, count), pos = unpack(">2QI", d, pos)
    textures = []
    for _ in range(count):
        (_, typ), pos = unpack(">QB", d, pos)
        if typ == 6:
            textures.append(pos)
        size = MATERIAL_VALUES.get(typ)
        if size is None:
            if typ not in (3, 4, 5):
                raise EffectsError(f"material parameter type {typ} at {pos - 1:#x}")
            (n,), pos = unpack(">H", d, pos)
            size = n if typ == 5 else 4 * n
        _, pos = unpack(f"{size}s", d, pos)
    return ident, pos, textures


def links(typ, rec):
    """[(part type, structure, field)] of what an effect (type 0) or part names by number."""
    out = []
    if typ == 0:
        out = [(b["type"][0], b, "part") for b in rec["blocks"]]
    elif typ == 2:
        out = [(rec["part_type"][0], rec, "part")]
    elif typ == 4:
        out = [(0, x, "effect") for x in rec["effects"]]
    out += [(0, s, field) for s in rec.get("surfaces", ()) for field in ("collide_effect", "death_effect")]
    return [x for x in out if x[1][x[2]][0] != -1]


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
                    raise EffectsError(f"{type_name(typ)} {i}: {ex}") from None
                self.records.append(rec)
            if pos != len(data):
                raise EffectsError(f"{type_name(typ)} section: {len(data) - pos} bytes left after {count} records")

    def __bytes__(self):
        data = self.data if self.records is None else b"".join(write_fields(self.fields, r) for r in self.records)
        return struct.pack(">hHII", self.type, self.version, len(data) + 4, len(self)) + data

    def __len__(self):
        return self.count if self.records is None else len(self.records)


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
                raise EffectsError(f"{type_name(typ)} version {version}, expected {want}")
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

    def section(self, typ, version, resource=False):
        """The section of a type, made empty at its place when there is none."""
        sections = self.resources if resource else self.parts
        for s in sections:
            if s.type == typ:
                if s.version != version:
                    raise EffectsError(f"{type_name(typ)} version {s.version} and {version}")
                return s
        s = Section(typ, version, 0, b"", None if resource else FIELDS[typ][1])
        sections.append(s)
        sections.sort(key=lambda x: x.type)
        return s

    def materials(self):
        """{id: (its bytes, [positions of its texture keys in them])}"""
        out = {}
        for s in self.resources:
            if s.type == MATERIALS:
                pos = 0
                for _ in range(s.count):
                    ident, end, textures = read_material(s.data, pos)
                    out[ident] = s.data[pos:end], [t - pos for t in textures]
                    pos = end
                if pos != len(s.data):
                    raise EffectsError(f"materials: {len(s.data) - pos} bytes left")
        return out

    def broken_links(self):
        """What names a part that isn't there: the client looks a part up without a check of its number."""
        sizes = {0: len(self.effects), **{s.type: len(s) for s in self.parts}}
        owners = [(0, self.effects), *((s.type, s.records) for s in self.parts if s.records)]
        out = [f"{type_name(typ)}:{i} names {type_name(t)}:{x[field][0]}" for typ, records in owners
               for i, rec in enumerate(records) for t, x, field in links(typ, rec)
               if not 0 <= x[field][0] < sizes.get(t, 0)]
        return out + [f"the name 0x{name:08X} is of effect:{i}" for i, _, name in self.exports
                      if not 0 <= i < len(self.effects)]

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
    return f"{type_name(typ)}:{number}"


def text_of(value):
    if isinstance(value, dict):
        return "{" + ", ".join(f"{k}={text_of(v)}" for k, v in value.items()) + "}"
    if isinstance(value, list):
        return "; ".join(text_of(v) for v in value)
    return ",".join(bytes_text(v) if isinstance(v, bytes) else f"{v:.6g}" if isinstance(v, float) else str(v)
                    for v in value)


def bytes_text(b):
    text = b.rstrip(b"\0")
    return text.decode("ascii") if re.fullmatch(rb"[ -~]{3,}", text) else b.hex()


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
                raise EffectsError(f"{text!r}: {e.key()} has {len(records)} {type_name(typ)} records")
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
        log.append(f"{type_name(typ)}:{number}.{field}: {text_of(old) or 'empty'} -> {text_of(recs[0][field])}"
                   f" (in {len(found)} copies; used by {', '.join(users) or 'no effect directly'})")
    return {e.key(): bytes(c) for e, _, c in found}, log


def painter(hue=None, turn=None):
    """A colour key's new colour: with the hue (degrees), or with its own hue turned."""
    def paint(color):
        if min(color) < 0 or max(color) == min(color):
            return color
        h, s, v = colorsys.rgb_to_hsv(*color)
        return colorsys.hsv_to_rgb((hue if turn is None else h * 360 + turn) / 360 % 1, s, v)
    return paint if hue is not None or turn is not None else None


def key_of(text):
    return int(text, 16) if text.lower().startswith("0x") else props.fnv(text)


class Copier:
    """Copies effects of `src` with all that is under them to the end of `dst`'s sections (the two can be one)."""

    def __init__(self, src, dst, paint=None, textures=(), models=()):
        self.src, self.dst, self.paint = src, dst, paint
        self.textures, self.models = dict(textures), dict(models)  # {old key: new key}, {old path: new path}
        self.src_materials = src.materials()
        self.dst_materials = self.src_materials if dst is src else dst.materials()
        self.done = {}  # (type, number) -> the copy's number
        self.used_textures, self.used_models, self.swapped = set(), set(), set()

    def copy(self, typ, number):
        """The number of the copy of an effect (type 0) or part."""
        key = typ, number
        if key in self.done:
            return self.done[key]
        old = self.src.effects if typ == 0 else self.src.records(typ)
        if old is None:  # a part type nobody can read yet
            if self.src is self.dst:
                return number
            raise EffectsError(f"the effect uses {type_name(typ)}:{number}, a part that can't be copied to another"
                               f" collection yet")
        if not 0 <= number < len(old):
            raise EffectsError(f"no {type_name(typ)}:{number}")
        new = self.dst.effects if typ == 0 else self.dst.section(typ, FIELDS[typ][0]).records
        rec = copy.deepcopy(old[number])
        self.done[key] = len(new)
        new.append(rec)
        for t, x, field in links(typ, rec):
            x[field] = (self.copy(t, x[field][0]),)
        if self.paint:
            for name, value in rec.items():
                if name.endswith("color"):
                    rec[name] = [self.paint(v) for v in value] if isinstance(value, list) else self.paint(value)
        if "texture" in rec:
            slot = rec["texture"][0]
            rec["texture"] = (struct.pack(">Q", self.texture(struct.unpack_from(">Q", slot)[0])) + slot[8:],)
        if typ == LOOK_TYPE:
            self.used_textures.update(rec[f][0].decode("latin-1") for f in ("texture1", "texture2") if rec[f][0])
        if "model" in rec:
            rec["model"] = (self.model(rec["model"][0]),)
        return self.done[key]

    def model(self, field):
        path = field.split(b"\0")[0].decode("latin-1")
        new = self.models.get(path.lower())
        if new is not None:
            self.swapped.add(path.lower())
            path, field = new, new.encode("latin-1").ljust(len(field), b"\0")
        self.used_models.add(path)
        return field

    def texture(self, key):
        """What the copy names in place of a texture or material."""
        if key in self.textures:
            self.swapped.add(key)
            key = self.textures[key]
        elif key in self.src_materials:
            return self.material(key)
        self.used_textures.add(f"0x{key:08X}")
        return key

    def material(self, ident):
        data, places = self.src_materials[ident]
        new = bytearray(data)
        for at in places:
            (key,), _ = unpack(">Q", data, at)
            if key in self.textures:
                self.swapped.add(key)
                key = self.textures[key]
                struct.pack_into(">Q", new, at, key)
            self.used_textures.add(f"0x{key:08X}")
        if new != data:  # another material: an id of its own, the same for the same textures
            ident = props.fnv(f"copy_{ident:016x}_{bytes(new).hex()}")
            struct.pack_into(">Q", new, 0, ident)
        have = self.dst_materials.get(ident)
        if have is None:
            section = self.dst.section(MATERIALS, 0, resource=True)
            section.data += bytes(new)
            section.count += 1
            self.dst_materials[ident] = bytes(new), places
        elif have[0] != new:
            raise EffectsError(f"material 0x{ident:x} is another one in the two collections")
        return ident


def copy_effects(src_pkg, dst_pkg, names, paint=None, textures=(), models=()):
    """({entry key: new bytes}, log lines) of `dst_pkg` with the effects [(new name, old name)] added."""
    sources = {e.group: c for e, _, c in collections(src_pkg)}
    found = collections(dst_pkg)
    if os.path.samefile(src_pkg.path, dst_pkg.path):
        sources = {e.group: c for e, _, c in found}
    if sorted(sources) != sorted(e.group for e, _, _ in found):
        raise EffectsError("the two packages don't have one collection each per quality level")
    out = {}
    for e, _, dst in found:
        src = sources[e.group]
        copier = Copier(src, dst, paint, textures, models)
        todo = [(name, src.find(old)) for name, old in names]
        log = []
        for name, number in todo:
            h = props.fnv(name)
            if any(h == x[2] for x in (*src.exports, *dst.exports)):
                raise EffectsError(f"there is an effect {name!r} already")
            dst.exports.append((copier.copy(0, number), 0, h))
            log.append(f"{name}: a copy of effect #{number}")
        unused = {*copier.textures, *copier.models} - copier.swapped
        if unused:
            raise EffectsError("not used by these effects: "
                               + ", ".join(x if isinstance(x, str) else f"texture 0x{x:08X}" for x in unused))
        out[e.key()] = d = bytes(dst)
        broken = Collection(d).broken_links()
        if broken:
            raise EffectsError(f"{e.key()}: {broken[0]}, which isn't there")
    counts = {}
    for typ, _ in copier.done:
        counts[typ] = counts.get(typ, 0) + 1
    log.append("copied: " + ", ".join(f"{n} {type_name(t)}" for t, n in sorted(counts.items())))
    log.append("textures: " + (", ".join(sorted(copier.used_textures)) or "none"))
    log.append("models: " + (", ".join(sorted(copier.used_models)) or "none"))
    return out, log


def cmd_copy(src, dst, out, args):
    names, textures, models, colour = [], {}, {}, {}
    args = list(args)
    while args:
        option = args.pop(0) if args[0].startswith("--") else None
        if option not in (None, "--hue", "--turn", "--texture", "--model") or not args:
            raise EffectsError(f"{option}: no such option, or its value is missing")
        text = args.pop(0)
        if option in ("--hue", "--turn"):
            try:
                value = float(text)
            except ValueError:
                value = math.nan
            if colour or not math.isfinite(value):
                raise EffectsError("give one --hue or --turn, a number of degrees")
            colour[option[2:]] = value
            continue
        left, sep, right = text.partition("=")
        if not left or not sep or not right:
            raise EffectsError(f"{text!r}: expected <{'new' if option is None else 'old'}>="
                               f"<{'old' if option is None else 'new'}>")
        if option is None:
            names.append((left, right))
        elif option == "--texture":
            textures[key_of(left)] = key_of(right)
        else:
            if len(right) > 127 or not right.isascii():
                raise EffectsError(f"{right!r}: a model path has 127 plain letters at most")
            models[left.lower()] = right
    if not names:
        raise EffectsError("no effect to copy: <new name>=<old name>")
    for path in (src, dst):
        if os.path.exists(out) and os.path.samefile(path, out):
            raise EffectsError("the new package needs another name than the old ones")
    pkg = dbpf.Package(dst)
    new, log = copy_effects(dbpf.Package(src), pkg, names, painter(**colour), textures, models)
    print("\n".join([*log, dbpf.write_added(pkg, new, out)]))


def cmd_check(path):
    bad = 0
    for e, d, c in collections(dbpf.Package(path)):
        same, broken = bytes(c) == d, c.broken_links()
        c.materials()  # raises on one that can't be read
        bad += not same or bool(broken)
        print(f"{e.key()}: {len(c.effects)} effects, {len(c.exports)} named, {len(c.records(1))} particles, "
              f"{len(c.records(14))} trails; written back {'byte for byte' if same else 'DIFFERENTLY'}")
        for text in broken[:20]:
            print(f"    {text}, which isn't there")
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
    print("\n".join([*log, dbpf.write_added(pkg, new, out)]))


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
        elif cmd == "copy" and len(args) >= 4:
            cmd_copy(*args[:3], args[3:])
        else:
            print(__doc__)
            return 2
    except (ValueError, OSError) as ex:
        print(f"error: {ex}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
