#!/usr/bin/env python3
"""New wording for the game's crash window (CrashRpt's language file, game/crashrpt_lang.ini).

    python -I re/scripts/crash_prompt.py "<client>/game/crashrpt_lang.ini" "<file to write>"

The old texts name Waystone Games, which is closed, and promise that a report is sent. The launcher answers the
report itself and passes it to nobody (launcher/front.go), so the window says that and where to tell us instead. Only the lines below change; the file keeps its
encoding (UTF-16 with a byte order mark) and line ends. A file without exactly one of each line is refused.
Python 3.8 or newer, nothing else to install.
"""
import sys

# key -> (what the old text holds, the new text); all in [MainDlg]
TEXTS = {
    "SubHeaderText": ("send us this error report (%s)",
                      "An error report (%s) was made on this PC. It is not sent to anyone."),
    "YourEmail": ("Waystone Games",
                  "(Optional) Your notes here are not sent either. To get help, tell us on the Dawngate Reborn "
                  "Discord what you were doing.  (%u/%u char limit)"),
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
