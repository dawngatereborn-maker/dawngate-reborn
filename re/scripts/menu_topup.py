"""Takes the plus beside the Waypoints out of the main menu while the server allows no top-up.

The server switches the add-funds button off at every login (the kill switch WalletTopUp, server/internal/blaze/sysmsg.go),
but the menu only greys the button: MainMenu.draw sets mcAddFundsButton.enabled to IsWalletTopUpAllowed(). Here the same
line sets mcAddFundsButton.visible instead. One name in that one instruction changes; the button, its place and its click
stay in the movie, and a server that allows a top-up shows the plus again.
"""
import zlib

import patch_login_movie as plm

PATH = "UI/Scaleform/Battlegrounds/MainMenuUI.gfx"


def u30(b, p):
    """The number at p (AVM2's variable-length u30) and the place after it."""
    v = shift = 0
    while True:
        c = b[p]
        p += 1
        v |= (c & 0x7F) << shift
        shift += 7
        if not c & 0x80 or shift > 28:
            return v, p


def pack_u30(v):
    out = bytearray()
    while v > 0x7F:
        out.append(v & 0x7F | 0x80)
        v >>= 7
    out.append(v)
    return bytes(out)


def names_of(abc):
    """{name: its indices} of an ABC block's constant pool: the names with a fixed string that find a public property."""
    p = 4
    for _ in range(3):  # int, uint: variable length; double: 8 bytes each
        n, p = u30(abc, p)
        if _ < 2:
            for _i in range(1, n):
                _v, p = u30(abc, p)
        else:
            p += 8 * max(n - 1, 0)
    n, p = u30(abc, p)
    strings = [b""]
    for _ in range(1, n):
        size, p = u30(abc, p)
        strings.append(abc[p:p + size])
        p += size
    n, p = u30(abc, p)
    public = set()
    for i in range(1, n):
        kind = abc[p]
        name, p = u30(abc, p + 1)
        if kind == 0x16 and strings[name] == b"":
            public.add(i)
    n, p = u30(abc, p)
    sets = [False]
    for _ in range(1, n):
        size, p = u30(abc, p)
        sets.append(False)
        for _i in range(size):
            v, p = u30(abc, p)
            sets[-1] = sets[-1] or v in public
    n, p = u30(abc, p)
    out = {}
    for i in range(1, n):
        kind = abc[p]
        p += 1
        if kind in (0x07, 0x0D):  # QName, QNameA
            ns, p = u30(abc, p)
            name, p = u30(abc, p)
            if kind == 0x07 and ns in public:
                out.setdefault(strings[name], []).append(i)
        elif kind in (0x0F, 0x10, 0x1B, 0x1C):  # RTQName(A), MultinameL(A)
            _v, p = u30(abc, p)
        elif kind in (0x09, 0x0E):  # Multiname(A)
            name, p = u30(abc, p)
            ns, p = u30(abc, p)
            if kind == 0x09 and sets[ns]:
                out.setdefault(strings[name], []).append(i)
        elif kind == 0x1D:  # a generic type's name
            _v, p = u30(abc, p)
            size, p = u30(abc, p)
            for _i in range(size):
                _v, p = u30(abc, p)
        elif kind not in (0x11, 0x12):  # RTQNameL(A) have no operands
            raise plm.MovieError(f"the main menu's code has an unknown kind of name ({kind:#x})")
    return out


def hide_plus(raw):
    """The main menu's bytes with the plus shown only while a top-up is allowed."""
    if len(raw) < 8 or raw[:3] not in (b"CFX", b"CWS"):
        raise plm.MovieError("the main menu is not a compressed Scaleform movie (CFX)")
    try:
        body = zlib.decompress(raw[8:])
    except zlib.error as e:
        raise plm.MovieError(f"the main menu: zlib: {e}")
    first = (5 + 4 * (body[0] >> 3) + 7) // 8 + 4
    found = []
    for code, _, s, e in plm.tags_of(body, first, len(body)):
        if code != 82 or b"mcAddFundsButton" not in body[s:e]:
            continue
        a = body.index(b"\0", s + 4) + 1
        names = names_of(body[a:e])
        for button in names.get(b"mcAddFundsButton", ()):
            for old in names.get(b"enabled", ()):
                # getproperty mcAddFundsButton; getlocal_1; setproperty enabled
                want = b"\x66" + pack_u30(button) + b"\xd1\x61" + pack_u30(old)
                at = body.find(want, a, e)
                while at >= 0:
                    found.append((at + len(want) - len(pack_u30(old)), pack_u30(old), names.get(b"visible", [])))
                    at = body.find(want, at + 1, e)
    if len(found) != 1:
        raise plm.MovieError(f"the main menu sets the plus {len(found)} times, not once: leave menu out")
    at, old, new = found[0]
    new = [pack_u30(i) for i in new if len(pack_u30(i)) == len(old)]
    if not new:
        raise plm.MovieError("the main menu's code has no name \"visible\" of the same length: leave menu out")
    body = body[:at] + new[0] + body[at + len(old):]
    return raw[:8] + plm.zlib_stored(body)
