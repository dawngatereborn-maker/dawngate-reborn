"""Test builds only: python -I re/keys_probe/make.py <game/Data with zz_zzChatLevel.snap> <out folder>"""
import hashlib, os, sys
H = os.path.dirname(os.path.abspath(__file__)); R = os.path.dirname(os.path.dirname(H))
sys.path.insert(0, os.path.join(R, "re", "scripts"))
import snap, patch_login_movie as plm, add_live_classes as alc
P = "UI/Scaleform/Options/Options_KeyBinding.gfx"
L = snap.Snap(os.path.join(sys.argv[1], "zz_zzChatLevel.snap"))
live = [L.read(e) for e in L.entries if e.name == P][0]
A = os.path.join(R, "client_ui", "options", "keys")
pics = [("UI/Scaleform/Options/keys/" + n, open(os.path.join(A, n), "rb").read()) for n in sorted(os.listdir(A)) if n.endswith(".dds")]
bare = alc.without_class(live, 2000, b"keybindsearch")
os.makedirs(sys.argv[2], exist_ok=True)
T = os.path.join(R, "server", "internal", "setup", "moviepatch", "optionskeybinding_tags.hex")
out = [(n, plm.patch_movie(bare, plm.read_tags(t), plm.SPECS["keybinding"])) for n, t in
       (("F-fixed.snap", T), ("H-errors-only.snap", os.path.join(H, "H.hex")), ("G-fixed-with-log.snap", os.path.join(H, "G.hex")))]
for n, movie in out:
    b = plm.pack_bytes([(P, movie)] + pics)
    open(os.path.join(sys.argv[2], n), "wb").write(b)
    print(hashlib.sha256(b).hexdigest(), n)
