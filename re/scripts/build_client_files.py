#!/usr/bin/env python3
"""Makes the two client files that hold copies of the client's own movies, from the movies a client really shows.

    python -I re/scripts/build_client_files.py "<client>/game/Data" "<folder to write into>" [--without hud,shop,guides,profile,social,select,camps]

zz_zzzProfile.snap       Profile, Guides, Shop, HUD, the friends/chat/mail windows, Shaper select's questions and the camps' minimap dots
zz_zzzLoginShapers.snap  the login screen
BUILT-FROM.txt           the SHA-256 of zz_zzChatLevel.snap they were made from

Nothing in the client folder is changed. Run it again after any change to zz_zzChatLevel.snap or another movie archive.
Python 3.8 or newer, nothing else to install.
"""
import hashlib
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))
LIVE = "zz_zzChatLevel.snap"
SETS = ["profile", "guides", "shop", "hud", "social", "select", "camps"]


def main(argv):
    without = []
    if len(argv) == 4 and argv[2] == "--without":
        without = argv[3].split(",")
        argv = argv[:2]
    if len(argv) != 2 or not set(without) < set(SETS):
        sys.exit(__doc__)
    data, out = argv
    os.makedirs(out, exist_ok=True)
    live = os.path.join(data, LIVE)
    if not os.path.isfile(live):
        sys.exit(f"STOPPED: no {LIVE} in {data}")
    for step in ([os.path.join(HERE, "add_live_classes.py"), data] + [s for s in SETS if s not in without] +
                 ["--out", os.path.join(os.path.abspath(out), "zz_zzzProfile.snap")],
                 [os.path.join(REPO, "client_ui", "login", "add_login_shapers.py"), data, "--out", out, "--movie-only"]):
        if subprocess.run([sys.executable, "-I"] + step).returncode:
            sys.exit("STOPPED: the client files were not made")
    with open(live, "rb") as f:
        digest = hashlib.sha256(f.read()).hexdigest()
    with open(os.path.join(out, "BUILT-FROM.txt"), "w", newline="\n") as f:
        f.write(f"{digest}  {LIVE}\n")


if __name__ == "__main__":
    main(sys.argv[1:])
