"""Keeps the game's name and the map's name whole at the top of the custom game lobby.

The lobby's layout puts both lines into a page header of 100 px, a height that never grows with the screen, but takes its
borders (30 above, 10 below) times the screen's height / 768. At 1080 that leaves 22 px a line instead of 30 and the
letters are cut off, at 1440 12 px, at 2160 nothing. Here the borders keep their size as the header does: 30 px a line on
every screen. One word in one line of the layout changes.
"""
import patch_login_movie as plm

PATH = "UI/Scaleform/CDN/json/ui/game/custom_game_lobby_manifest.json"
AREA = b'"id":"titleArea"'
OLD = b'"borderBottom":10, "borderTop":30, "debugInstance":false, "scaleBorders":true,'
NEW = OLD.replace(b"true", b"false")


def whole_title(raw):
    """The layout's bytes with the header's borders in fixed pixels."""
    if raw.count(AREA) != 1 or raw.count(OLD) != 1 or not 0 < raw.index(OLD) - raw.index(AREA) < 200:
        raise plm.MovieError("the custom lobby's layout has no such title area: leave lobby out")
    return raw.replace(OLD, NEW)
