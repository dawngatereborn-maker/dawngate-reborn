#!/usr/bin/env python3
"""New wording for the game's crash window (CrashRpt's language file, game/crashrpt_lang.ini).

    python -I re/scripts/crash_prompt.py "<client>/game/crashrpt_lang.ini" "<file to write>"

The old texts name Waystone Games, which is closed. The launcher passes what helps to find the fault to the team of the
server the player is on, without pictures, settings or names (server/internal/crashreport), so the window says that.
Ship it only when the server takes reports. Only the lines below change; the file keeps its
encoding (UTF-16 with a byte order mark) and line ends. A file without exactly one of each line is refused.
Python 3.8 or newer, nothing else to install.
"""
import sys

# key -> (what the old text holds, the new text); all in [MainDlg]
CONSENT = ("Send gives the server's team technical data of the crash, the end of the game's log and your notes. "
           "Pictures of your screen, settings and PC names are left out.")
TEXTS = {
    "SubHeaderText": ("send us this error report (%s)",
                      "Send this error report (%s) to the Dawngate Reborn team to help fix the problem."),
    "YourEmail": ("Waystone Games",
                  "(Optional) Your Discord name, if the team may ask you about this crash.  (%u/%u char limit)"),
    "MyConsent": ("I confirm that I am familiar", CONSENT),
    "MyConsent2": ("I confirm that I am familiar", CONSENT),
}


def change(raw):
    if raw[:2] != b"\xff\xfe":
        raise ValueError("not a UTF-16 file with a byte order mark")
    lines = raw[2:].decode("utf-16-le").split("\n")
    section, seen = "", []
    for i, line in enumerate(lines):
        if line.startswith("["):
            section = line.strip()
        name, eq, old = line.partition("=")
        if section != "[MainDlg]" or not eq or name not in TEXTS:
            continue
        has, new = TEXTS[name]
        if has not in old:
            raise ValueError(f"{name} is not the text expected")
        seen.append(name)
        lines[i] = name + "=" + new + ("\r" if line.endswith("\r") else "")
    if sorted(seen) != sorted(TEXTS):
        raise ValueError(f"lines found: {seen}")
    return b"\xff\xfe" + "\n".join(lines).encode("utf-16-le")


def main(argv):
    if len(argv) != 2:
        sys.exit(__doc__)
    with open(argv[0], "rb") as f:
        raw = f.read()
    try:
        out = change(raw)
    except ValueError as err:
        sys.exit(f"STOPPED: {argv[0]}: {err}")
    with open(argv[1], "wb") as f:
        f.write(out)


if __name__ == "__main__":
    main(sys.argv[1:])
