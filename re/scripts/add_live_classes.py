#!/usr/bin/env python3
"""Adds classes of ours to the movies a client copy really shows, whatever archive they come from.

The setup patches a movie of the player's own archives and writes it into an added archive (zz_CollectionItems.snap,
zz_ItemShop.snap). When several archives hold the same path, the game shows the one whose archive name sorts last. A copy
with a later archive of its own (zz_zzChatLevel.snap in release 1.1.8 has the front end's, the shop's and other movies)
never shows the setup's. This script starts from the movie the copy does show and writes the result into one archive that
sorts after every other one:

    profile   ProfilePage, LeaderboardPage, RankBadge, HelpPage and BugReport (the Profile, Leaderboard and Help pages, the
              top bar's rank badge, the Bug Report window) into
              UI/Scaleform/CDN/swf/code/UIRuntime.gfx, and the badges' pictures (client_ui/menu/ranks) to UI/Scaleform/Menu/ranks/
    guides    CollectionGuides (a Shaper's Guides tab) into the same movie, and its textures (client_ui/collection/guides)
              to UI/Scaleform/Collection/guides/
              Either of the two also puts the repo's HudInfoPing (client_ui/hudping, the HUD's chat pings) and LobbyReady
              (client_ui/lobby, the custom lobby) in place of the ones the movie has, so that a change to them ships
              without a new zz_zzChatLevel.snap.
    shop      ShopGuides and ShopBrowse (the shop rework) into UI/Scaleform/HUD/ItemShopUI.gfx
    hud       HudBar, HudTeam, HudMap, HudShaper and HudScore (the HUD rework) into the panels of
              UI/Scaleform/CDN/swf/art/HUD_001_Source.gfx and HUD_002_Source.gfx, HudScore also into
              UI/Scaleform/HUD/ScorePanel.gfx, and the HUD's settings file UI/Scaleform/HUD/dghud.json
    social    no class: the friends, chat room and mail windows of UI/Scaleform/Global/Chat.gfx get a nearly solid
              background, so that their text stays readable over a full Home page
    menu      no class: the main menu's plus beside the Waypoints shows only while the server allows a top-up
              (menu_topup.py)
    loadouts  the repo's LoadoutShare (client_ui/hudping, the code bar of the lobby's Loadouts screen) in place of the one
              UI/Scaleform/Battlegrounds/Perks.gfx has
    loadoutguides  LoadoutGuides (the Loadouts screen's Guides tab) into the same movie, and the guides' textures
    select    ShaperSelectLoadout (client_ui/hudping), which UI/Scaleform/Battlegrounds/ShaperSelect.gfx already has: its new
              code takes the place of the old in the same tag. Its pictures (client_ui/hudping/select) go to
              UI/Scaleform/Battlegrounds/dg/. And VanquishOption into UI/Scaleform/Options/Options_GameSettings.gfx
    options   PointerOption (the Game tab's "Modern Pointer" and "Large Pointer") into UI/Scaleform/Options/Options_GameSettings.gfx
              and ClickLevelOption ("Level Up on Click or Key Press") into the same movie
    camps     no class: the minimap dots of the buff camps in their buff's color (camp_dots.py)
    keys      KeyBindPage (the Options menu's Key Bindings tab) into UI/Scaleform/Options/Options_KeyBinding.gfx, in place
              of the search field (KeyBindSearch) of release 1.1.8, and its pictures (client_ui/options/keys) to
              UI/Scaleform/Options/keys/
    pings     no class: voice lines for the danger and on my way pings of the Shapers without one (ping_voices.py)

Nothing of the copy is changed: one file is added, and deleting it takes everything back. A class id, a depth or a class
that a movie already has stops the script before it writes. Build it again after each change to one of those movies: it
holds a copy of them. dgweb.json (the web root ProfilePage reads) must be in one of the copy's archives; the setup's
zz_AfterActionReview.snap has it.

    python -I re/scripts/add_live_classes.py "<copy>/game/Data" --list             # which archive shows each movie
    python -I re/scripts/add_live_classes.py "<copy>/game/Data" profile            # writes zz_zzzProfile.snap there
    python -I re/scripts/add_live_classes.py "<copy>/game/Data" profile guides shop hud social --out zz_zzzProfile.snap
"""
import argparse
import os
import struct
import sys
import zlib

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import camp_dots  # noqa: E402
import menu_topup  # noqa: E402
import patch_login_movie as plm  # noqa: E402
import ping_voices  # noqa: E402
import snap  # noqa: E402

NAME = "zz_zzzProfile.snap"
SETS = {"profile": (("collection", ("ProfilePage", "LeaderboardPage", "RankBadge", "HelpPage", "BugReport")),), "guides": (("collection", ("CollectionGuides",)),),
        "shop": (("itemshop", ("ShopGuides", "ShopBrowse")),),
        "hud": (("hudbar", ("HudBar", "HudTeam", "HudMap")), ("hudshaper", ("HudShaper", "HudScore")),
                ("hudscore", ("HudScore",))), "social": (),
        "menu": (), "loadouts": (), "loadoutguides": (("perks", ("LoadoutGuides",)),), "keys": (("keybinding", ("KeyBindPage",)),), "camps": (), "pings": (),
        "select": (("options", ("VanquishOption",)),), "options": (("options", ("PointerOption", "ClickLevelOption")),)}
SETTINGS = {"hudbar": plm.SPECS["hudbar"].extra}  # files of their own that go in with a movie
# The HUD's frames, flame and stat icons are crops of the old HUD movies' atlases, which a release 1.1.8 copy no longer
# loads (its HUD is built from CDN/swf/art). A copy of each, from the player's own archives, goes into ours at a path of
# its own, which img:// finds (HudKit.atlas tries it first). A copy without one leaves it out: HudKit then tries the HUD
# art atlas, then the old path, and draws its framed fallback if none loads.
HUD_TEXTURES = (("UI/Scaleform/HUD/MiniMap_I4.dds", "UI/Scaleform/HUD/dg/MiniMap_I4.dds"),
                ("UI/Scaleform/HUD/ItemShopUI_I12.dds", "UI/Scaleform/HUD/dg/ShopCut.dds"),
                ("UI/Scaleform/HUD/ShaperPanel_I8.dds", "UI/Scaleform/HUD/dg/ShaperPanel_I8.dds"))
# only the part our classes use goes in (0.6 of 4.1 MB): x, y, width, height in the atlas
CUTS = {"UI/Scaleform/HUD/dg/ShopCut.dds": (344, 768, 632, 232)}
# the Tab scoreboard's own picture (BoardInk.ART): the bars' fills, the Money Pigs' icon and the vim flame
BOARD_ART = os.path.join(plm.REPO, "client_ui", "hud", "board", "Board.dds")
BOARD_ART_PATH = "UI/Scaleform/HUD/dg/Board.dds"
GUIDE_ART = os.path.join(plm.REPO, "client_ui", "collection", "guides")
GUIDE_ART_PATH = "UI/Scaleform/Collection/guides/"
RANK_ART = os.path.join(plm.REPO, "client_ui", "menu", "ranks")
RANK_ART_PATH = "UI/Scaleform/Menu/ranks/"
KEY_ART = os.path.join(plm.REPO, "client_ui", "options", "keys")
KEY_ART_PATH = "UI/Scaleform/Options/keys/"
# Collection pictures of Shapers the player's own Documents\\Dawngate\\portraits.snap lacks (Rezen), in the game's format:
# an uncompressed 216 x 320 TGA with RGB rows from the top down
PORTRAIT_ART = os.path.join(plm.REPO, "client_ui", "collection", "portraits")
# a class the front end's movie has already: the name of its DoABC tag, and the compiled class that takes its place
PING_TAG = b"hudinfoping"
PING_ABC = os.path.join(plm.REPO, "client_ui", "hudping", "HudInfoPing.abc")
PERKS_MOVIE = "UI/Scaleform/Battlegrounds/Perks.gfx"
SHARE_TAG = b"loadoutshare"
SHARE_ABC = os.path.join(plm.REPO, "client_ui", "hudping", "LoadoutShare.abc")
SELECT_TAG = b"shaperselectloadout"
SELECT_MOVIE = "UI/Scaleform/Battlegrounds/ShaperSelect.gfx"
SELECT_ABC = os.path.join(plm.REPO, "client_ui", "hudping", "ShaperSelectLoadout.abc")
SELECT_ART = os.path.join(plm.REPO, "client_ui", "hudping", "select")
SELECT_ART_PATH = "UI/Scaleform/Battlegrounds/dg/"
# the same for the custom lobby's class (the lobby's ready check, the draft, fair teams), whose compiled form is hex
LOBBY_TAG = b"lobbyready"
LOBBY_ABC = os.path.join(plm.REPO, "client_ui", "lobby", "LobbyReady.abc.hex")
# the pictures of its questions on Home (FirstQuestions.as): the Shaper cards, PLAY's flame and the dark button
LOBBY_ART = os.path.join(plm.REPO, "client_ui", "lobby", "art")
LOBBY_ART_PATH = "UI/Scaleform/Battlegrounds/dg/"
CHAT_MOVIE = "UI/Scaleform/Global/Chat.gfx"
# the windows' background: a radial gradient of two blacks, ratio and RGBA each, 30% solid in the middle and 95% at the
# edge. The new one is 95% everywhere, as the bar with the player's name above it is.
SEE_THROUGH = bytes((0, 0, 0, 0, 77, 255, 0, 0, 0, 243))
SOLID = bytes((0, 0, 0, 0, 243, 255, 0, 0, 0, 243))
# The setup's own archives of the HUD's movies, which every start of the launcher writes into a player's copy. They hold the
# classes that the set hud adds, so that set starts from the game's own movies, whether the copy was ever started or not.
SETUP_HUD = tuple(os.path.basename(plm.SPECS[k].rel).lower() for k, _ in SETS["hud"])


class Only:
    """A spec's movie with some of its classes only (what plm.patch_movie reads of a spec)."""

    def __init__(self, what, parts):
        self.what = what
        self._parts = parts

    def parts(self):
        return self._parts


def shown(data_dir, wanted, skip=NAME, leave_out=()):
    """{path: (archive's name, its bytes)} of the archive that sorts last among those with the path, without skip and the
    archives of leave_out (lower case). An archive that can't be read is an error: it could be the one that counts."""
    out = {}
    names = [n for n in os.listdir(data_dir) if n.lower().endswith(".snap") and n.lower() not in (skip.lower(), *leave_out)]
    for name in sorted(names, key=str.lower):
        s = snap.Snap(os.path.join(data_dir, name))
        for e in s.entries:
            if e.name in wanted:
                out[e.name] = (name, s, e)
    return {p: (n, s.read(e)) for p, (n, s, e) in out.items()}


def cut_dds(raw, x, y, w, h):
    """A rectangle of an uncompressed 32-bit DDS as a DDS of its own."""
    size, _, height, width = struct.unpack_from("<4I", raw, 4)
    flags, _, bits = struct.unpack_from("<3I", raw, 80)
    if raw[:4] != b"DDS " or size != 124 or flags & 4 or bits != 32 or len(raw) < 128 + width * height * 4:
        raise plm.MovieError("an atlas is not an uncompressed 32-bit DDS")
    if x + w > width or y + h > height:
        raise plm.MovieError(f"an atlas is {width}x{height}, too small for the cut")
    head = bytearray(raw[:128])
    struct.pack_into("<3I", head, 12, h, w, w * 4)
    return bytes(head) + b"".join(raw[128 + (r * width + x) * 4:128 + (r * width + x + w) * 4] for r in range(y, y + h))


def replace_class(raw, tag_name, abc):
    """The movie's bytes with abc as the code of its one DoABC tag of that name. Every other tag stays as it is."""
    if len(raw) < 8 or raw[:3] not in (b"CFX", b"CWS"):
        raise plm.MovieError("not a compressed Scaleform movie (CFX)")
    try:
        body = zlib.decompress(raw[8:])
    except zlib.error as e:
        raise plm.MovieError(f"zlib: {e}")
    first = (5 + 4 * (body[0] >> 3) + 7) // 8 + 4
    at = [(tag, s, e) for code, tag, s, e in plm.tags_of(body, first, len(body))
          if code == 82 and body[s + 4:e].startswith(tag_name + b"\0")]
    if len(at) != 1:
        raise plm.MovieError(f"the movie has {len(at)} classes {tag_name.decode()}, not one")
    tag, s, e = at[0]
    data = body[s:s + 4 + len(tag_name) + 1] + abc
    new = body[:tag] + struct.pack("<HI", 82 << 6 | 63, len(data)) + data + body[e:]
    (length,) = struct.unpack_from("<I", raw, 4)
    return raw[:4] + struct.pack("<I", length + len(new) - len(body)) + plm.zlib_stored(new)


def without_class(raw, char_id, tag_name):
    """The movie's bytes without a class of ours: its sprite, its code, its symbol and its place on the root timeline.
    A movie without that code stays as it is; one with only some of the four tags is an error."""
    try:
        body = zlib.decompress(raw[8:])
    except zlib.error as e:
        raise plm.MovieError(f"zlib: {e}")
    first = (5 + 4 * (body[0] >> 3) + 7) // 8 + 4
    tags = plm.tags_of(body, first, len(body))
    if not any(code == 82 and body[s + 4:e].startswith(tag_name + b"\0") for code, _, s, e in tags):
        return raw
    out = []
    for code, tag, s, e in tags:
        if (code == 39 and struct.unpack_from("<H", body, s)[0] == char_id or
                code == 82 and body[s + 4:e].startswith(tag_name + b"\0") or
                code == 76 and struct.unpack_from("<HH", body, s) == (1, char_id) or
                code == 70 and body[s] & 2 and struct.unpack_from("<H", body, s + 4)[0] == char_id):
            out.append((code, tag, e))
    if sorted(c for c, _, _ in out) != [39, 70, 76, 82]:
        raise plm.MovieError(f"the movie has not all four tags of {tag_name.decode()}")
    new = body
    for _, tag, e in reversed(out):
        new = new[:tag] + new[e:]
    (length,) = struct.unpack_from("<I", raw, 4)
    return raw[:4] + struct.pack("<I", length + len(new) - len(body)) + plm.zlib_stored(new)


def solid_windows(raw):
    """The chat movie's bytes with the solid background. Only the one shape (DefineShape3) that has the gradient changes."""
    if len(raw) < 8 or raw[:3] not in (b"CFX", b"CWS"):
        raise plm.MovieError("the chat movie is not a compressed Scaleform movie (CFX)")
    try:
        body = zlib.decompress(raw[8:])
    except zlib.error as e:
        raise plm.MovieError(f"the chat movie: zlib: {e}")
    first = (5 + 4 * (body[0] >> 3) + 7) // 8 + 4
    at = [s + body[s:e].index(SEE_THROUGH) for code, _, s, e in plm.tags_of(body, first, len(body))
          if code == 32 and SEE_THROUGH in body[s:e]]
    if len(at) != 1:
        raise plm.MovieError(f"the chat movie has {len(at)} see-through window backgrounds, not one: leave social out")
    body = body[:at[0]] + SOLID + body[at[0] + len(SOLID):]
    return raw[:8] + plm.zlib_stored(body)


def build(data_dir, sets, skip=NAME, ping_cuts=None):
    """The archive's bytes, and a line per movie."""
    classes = {}
    for k in sets:
        for spec, names in SETS[k]:
            classes.setdefault(spec, []).extend(names)
    textures = {src for src, _ in HUD_TEXTURES} if "hud" in sets else set()
    movies = shown(data_dir, {plm.SPECS[k].movie_path for k in classes} | {plm.WEB_ROOT_PATH, CHAT_MOVIE, menu_topup.PATH, PERKS_MOVIE, SELECT_MOVIE} | textures,
                   skip, SETUP_HUD)
    if "profile" in sets and plm.WEB_ROOT_PATH not in movies:
        raise plm.MovieError(f"no archive has {plm.WEB_ROOT_PATH}: ProfilePage would not know the server")
    files, notes = [], []
    for k, names in classes.items():
        spec = plm.SPECS[k]
        if spec.movie_path not in movies:
            raise plm.MovieError(f"no archive has {spec.movie_path}")
        archive, raw = movies[spec.movie_path]
        if k == "keybinding":
            raw = without_class(raw, 2000, b"keybindsearch")
        parts = [p for p in spec.parts() if p.class_name in names]
        tags = b"".join(plm.read_tags(p.tags) for p in parts)
        movie = plm.patch_movie(raw, tags, Only(spec.what, parts))
        if k == "perks" and "loadouts" in sets:
            with open(SHARE_ABC, "rb") as f:
                movie = replace_class(movie, SHARE_TAG, f.read())
            notes.append(f"{spec.movie_path}: LoadoutShare from the repo")
        if k == "collection":
            with open(PING_ABC, "rb") as f:
                movie = replace_class(movie, PING_TAG, f.read())
            with open(LOBBY_ABC, encoding="ascii") as f:
                movie = replace_class(movie, LOBBY_TAG, bytes.fromhex("".join(f.read().split())))
            notes.append(f"{spec.movie_path}: HudInfoPing and LobbyReady from the repo")
            for name in sorted(n for n in os.listdir(LOBBY_ART) if n.endswith(".dds")):
                with open(os.path.join(LOBBY_ART, name), "rb") as f:
                    files.append((LOBBY_ART_PATH + name, f.read()))
        files.append((spec.movie_path, movie))
        files.extend(SETTINGS.get(k, ()))
        notes.append(f"{spec.movie_path}: from {archive}, " + ", ".join(f"{p.class_name} {p.char_id}" for p in parts))
    for src, dst in HUD_TEXTURES if "hud" in sets else ():
        if src in movies:
            archive, raw = movies[src]
            files.append((dst, cut_dds(raw, *CUTS[dst]) if dst in CUTS else raw))
            notes.append(f"{dst}: {'a part' if dst in CUTS else 'a copy'} of {src} from {archive}")
        else:
            notes.append(f"{dst}: left out, no archive has {src}")
    if "hud" in sets:
        with open(BOARD_ART, "rb") as f:
            files.append((BOARD_ART_PATH, f.read()))
    if "profile" in sets:
        for name in sorted(n for n in os.listdir(RANK_ART) if n.endswith(".dds")):
            with open(os.path.join(RANK_ART, name), "rb") as f:
                files.append((RANK_ART_PATH + name, f.read()))
    if "guides" in sets or "loadoutguides" in sets:
        for name in sorted(n for n in os.listdir(GUIDE_ART) if n.endswith(".dds")):
            with open(os.path.join(GUIDE_ART, name), "rb") as f:
                files.append((GUIDE_ART_PATH + name, f.read()))
    if "guides" in sets:
        for name in sorted(n for n in os.listdir(PORTRAIT_ART) if n.endswith(".tga")):
            with open(os.path.join(PORTRAIT_ART, name), "rb") as f:
                files.append(("portraits/" + name, f.read()))
    if "keys" in sets:
        for name in sorted(n for n in os.listdir(KEY_ART) if n.endswith(".dds")):
            with open(os.path.join(KEY_ART, name), "rb") as f:
                files.append((KEY_ART_PATH + name, f.read()))
    if "social" in sets:
        if CHAT_MOVIE not in movies:
            raise plm.MovieError(f"no archive has {CHAT_MOVIE}")
        archive, raw = movies[CHAT_MOVIE]
        files.append((CHAT_MOVIE, solid_windows(raw)))
        notes.append(f"{CHAT_MOVIE}: from {archive}, solid window background")
    if "menu" in sets:
        if menu_topup.PATH not in movies:
            raise plm.MovieError(f"no archive has {menu_topup.PATH}")
        archive, raw = movies[menu_topup.PATH]
        files.append((menu_topup.PATH, menu_topup.hide_plus(raw)))
        notes.append(f"{menu_topup.PATH}: from {archive}, no plus while the server allows no top-up")
    if "select" in sets:
        if SELECT_MOVIE not in movies:
            raise plm.MovieError(f"no archive has {SELECT_MOVIE}")
        archive, raw = movies[SELECT_MOVIE]
        with open(SELECT_ABC, "rb") as f:
            files.append((SELECT_MOVIE, replace_class(raw, SELECT_TAG, f.read())))
        for name in sorted(n for n in os.listdir(SELECT_ART) if n.endswith(".dds")):
            with open(os.path.join(SELECT_ART, name), "rb") as f:
                files.append((SELECT_ART_PATH + name, f.read()))
        notes.append(f"{SELECT_MOVIE}: from {archive}, with our ShaperSelectLoadout")
    if "camps" in sets:
        found = shown(data_dir, camp_dots.wanted(), skip)
        late = sorted({n for n, _ in found.values() if n.lower() > skip.lower()})
        if late:
            raise plm.MovieError(f"{late[0]} sorts after ours and holds camp assets of its own: leave camps out")
        files.extend(camp_dots.build({p: raw for p, (_, raw) in found.items()}))
        notes.append("minimap: the buff camps' dots in their buff's color")
    if "loadouts" in sets and "perks" not in classes:
        if PERKS_MOVIE not in movies:
            raise plm.MovieError(f"no archive has {PERKS_MOVIE}")
        archive, raw = movies[PERKS_MOVIE]
        with open(SHARE_ABC, "rb") as f:
            files.append((PERKS_MOVIE, replace_class(raw, SHARE_TAG, f.read())))
        notes.append(f"{PERKS_MOVIE}: from {archive}, LoadoutShare from the repo")
    if "pings" in sets:
        cuts = ping_voices.read_cuts(ping_cuts) if ping_cuts else {}
        files.append((ping_voices.PATH, ping_voices.build(cuts)))
        notes.append(f"{ping_voices.PATH}: {len(ping_voices.VOICES)} pings get a voice line, "
                     f"{sum(map(len, cuts.values()))} lines of our own on top (--ping-cuts)")
    # two sets can bring the same picture to the same path (Shaper select's and the lobby's dark.dds and play.dds): once is
    # enough, and the same path with other bytes is a clash nobody may ship
    seen, once = {}, []
    for path, raw in files:
        if path not in seen:
            seen[path] = raw
            once.append((path, raw))
        elif seen[path] != raw:
            raise plm.MovieError(f"two sets write {path} with different contents")
    return plm.pack_bytes(once), notes


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("data", help="the client copy's game/Data folder")
    ap.add_argument("sets", nargs="*", help="what to add: " + ", ".join(SETS))
    ap.add_argument("--list", action="store_true", help="only say which archive shows each movie, and its classes of ours")
    ap.add_argument("--out", default=NAME, help=f"the file to write (default {NAME}, in the data folder)")
    ap.add_argument("--ping-cuts", metavar="FOLDER", help="wavs of our own for the set pings (see ping_voices.py)")
    a = ap.parse_args(argv)
    if any(s not in SETS for s in a.sets) or not (a.list or a.sets):
        ap.error("name one or more of " + ", ".join(SETS) + ", or --list")
    out = a.out if os.path.dirname(a.out) else os.path.join(a.data, a.out)
    try:
        if a.list:
            for path, (archive, raw) in sorted(shown(a.data, {plm.SPECS[k].movie_path for v in SETS.values() for k, _ in v} |
                                                     {plm.WEB_ROOT_PATH, CHAT_MOVIE, menu_topup.PATH, PERKS_MOVIE, SELECT_MOVIE}, os.path.basename(out)).items()):
                line = f"{path}: {archive}"
                if path.endswith(".gfx"):
                    ids, _, _, _ = plm.scan(zlib.decompress(raw[8:]))
                    line += ", ids from 2000 on: " + (", ".join(map(str, sorted(i for i in ids if 2000 <= i < 2100))) or "none")
                print(line)
            return 0
        data, notes = build(a.data, a.sets, os.path.basename(out), a.ping_cuts)
        later = [n for n in os.listdir(a.data) if n.lower().endswith(".snap") and n.lower() > os.path.basename(out).lower()]
        if later:
            print("note: these archives still sort after it:", ", ".join(sorted(later)))
        with open(out + ".tmp", "wb") as f:
            f.write(data)
        os.replace(out + ".tmp", out)
    except (plm.MovieError, ValueError, OSError) as e:
        print(f"nothing written: {e}", file=sys.stderr)
        return 1
    print("\n".join(notes))
    print(f"wrote {out} ({len(data)} bytes)")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
