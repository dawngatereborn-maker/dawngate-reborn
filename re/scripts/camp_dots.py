"""The minimap dots of the buff camps in their buff's color (the camps set of add_live_classes.py).

The game draws a camp's dot from the minimapDefinition its spawn point's Noun names: a white picture, tinted with the
definition's ColorOverride (0xRRGGBB). All buff camps and the Money Pigs name one definition, Creep_Medium, so all are
the same orange. Here each kind gets a definition of its own. The game still decides when a dot shows (only while the
team knows the camp is up), its size and its place.

The client loads only the assets its catalog lists, and the catalog is in an archive we don't build. So the three more
definitions are listed ones that can be spared:
    Nub_Dead             no asset names it
    GenericDot_Pickable  named by the practice dummies, which take GenericDot (the same picture; it can't be pinged)
    Titan                named by the two Guardians, which take Tower (the same picture until the Guardian falls)

The assets are copyrighted: they are read from the copy's own archives and changed, never kept in the repository.
"""
import struct

BINARY = "AssetData/Binary/"
CLASS = ".minimapDefinition"
BASE = "Creep_Medium"
COLOR = 0x8C  # ColorOverride's place in the definition
OLD_COLOR = 0xFF4200
SIZE = 0xA4   # the definition's fixed part

# definition: its color, and the spawn points that name it from now on ("" and "v5_": the old map's and today's)
CAMPS = {
    "Nub_Dead": (0x58D648, ("Buff_Fish",)),               # Power
    "GenericDot_Pickable": (0x28A0FF, ("Buff_Fungus",)),  # Haste
    "Titan": (0xFF7018, ("Buff_Ugger",)),                 # Armor
    BASE: (0xFFD228, ()),                                 # Money Pigs keep the shared one
}
# the assets that named a spared definition: old name, new name, Nouns
MOVED = (("GenericDot_Pickable", "GenericDot", ("SackOfHitPoints", "SackOfHitPointsMoving", "SackOfHitPointsPacing")),
         ("Titan", "Tower", ("GuardianMortal", "GuardianSpirit", "GuardianMortal_v5", "GuardianSpirit_v5")))


def renames():
    """{Noun's path: (the definition it names, the one it gets)}"""
    out = {}
    for name, (_, camps) in CAMPS.items():
        for camp in camps:
            for age in ("", "v5_"):
                out[f"{BINARY}SpawnPoint_{age}{camp}.Noun.bin"] = (BASE, name)
    for old, new, nouns in MOVED:
        for noun in nouns:
            out[f"{BINARY}{noun}.Noun.bin"] = (old, new)
    return out


def wanted():
    """The paths of the copy's assets that build reads."""
    return set(renames()) | {f"{BINARY}{name}{CLASS}.bin" for name in CAMPS}


def rename(raw, old, new):
    """A Noun's bytes with another definition's name. The text follows the fixed part unaligned, so its length is free."""
    old, new = (b"\0" + (n + CLASS).encode() + b"\0" for n in (old, new))
    if raw.count(old) != 1:
        raise ValueError(f"names {old[1:-1].decode()} {raw.count(old)} times, not once")
    return raw.replace(old, new)


def build(assets):
    """[(path, bytes)] of the changed assets, from {path: bytes} of the copy's own."""
    missing = sorted(wanted() - set(assets))
    if missing:
        raise ValueError(f"no archive has {missing[0]}")
    base = assets[f"{BINARY}{BASE}{CLASS}.bin"]
    if len(base) != SIZE or struct.unpack_from("<I", base, COLOR)[0] != OLD_COLOR:
        raise ValueError(f"{BASE}{CLASS} is not the game's own: leave camps out")
    out = []
    for name, (color, _) in CAMPS.items():
        out.append((f"{BINARY}{name}{CLASS}.bin", base[:COLOR] + struct.pack("<I", color) + base[COLOR + 4:]))
    for path, (old, new) in renames().items():
        try:
            out.append((path, rename(assets[path], old, new)))
        except ValueError as e:
            raise ValueError(f"{path}: {e}")
    return sorted(out)
