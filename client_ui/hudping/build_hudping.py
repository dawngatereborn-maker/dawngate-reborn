#!/usr/bin/env python3
"""Compile PingChatFmt.as, HudInfoPing.as, and ShopInfoPing.as via Apache Flex 4.16.1 mxmlc on VPS."""

import hashlib
import os
import struct
import sys
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
SRC_ROOT = os.path.dirname(os.path.dirname(HERE))
PROJECT_ROOT = os.path.dirname(SRC_ROOT)
sys.path.insert(0, SRC_ROOT)
sys.path.insert(0, os.path.join(PROJECT_ROOT, "Rezen", "work"))

import deploy_reborn as dr
import patch_practice_client as ppc


def extract_swf_abc(swf_bytes: bytes, label: str) -> bytes:
    sig = swf_bytes[:3]
    if sig == b"CWS":
        body = zlib.decompress(swf_bytes[8:])
    elif sig == b"FWS":
        body = swf_bytes[8:]
    else:
        raise RuntimeError(f"{label}: invalid SWF header {sig!r}")
    pos = (5 + 4 * (body[0] >> 3) + 7) // 8 + 4
    found = []
    while pos < len(body):
        (h,) = struct.unpack_from("<H", body, pos)
        code, ln, hdr = h >> 6, h & 0x3F, 2
        if ln == 0x3F:
            (ln,) = struct.unpack_from("<I", body, pos + 2)
            hdr = 6
        data = body[pos + hdr : pos + hdr + ln]
        if code == 82:
            nul = data.index(b"\0", 4)
            found.append(data[nul + 1 :])
        elif code == 72:
            found.append(data)
        pos += hdr + ln
        if code == 0:
            break
    if len(found) != 1:
        raise RuntimeError(f"{label}: expected 1 DoABC tag, got {len(found)}")
    return found[0]


def list_abc_classes(abc_bytes: bytes) -> list[str]:
    abc = ppc.ABCFile(abc_bytes)
    assert abc.to_bytes() == abc_bytes, "ABC round-trip check failed!"
    names = []
    for inst in abc.instances:
        kind, data = abc.multinames[inst["name_mn"] - 1]
        if kind in (0x07, 0x0D):
            names.append(abc.strings[data[1] - 1].decode("utf-8", "replace"))
    return names


def main() -> None:
    targets = ["PingChatFmt", "HudInfoPing", "ShopInfoPing", "LoadoutShare", "RememberPassword", "ShaperSelectLoadout", "LobbyChatCopy"]
    ssh = dr.connect_ssh()
    try:
        dr.run_ssh(ssh, "rm -rf /tmp/hudping_build && mkdir -p /tmp/hudping_build")
        for name in targets:
            src_path = os.path.join(HERE, f"{name}.as")
            dr.upload_stream(ssh, f"/tmp/hudping_build/{name}.as", open(src_path, "rb").read())
        # LoadoutShare's helper: compiled into it, no class of its own in a movie
        dr.upload_stream(ssh, "/tmp/hudping_build/LoadoutSync.as", open(os.path.join(HERE, "LoadoutSync.as"), "rb").read())

        compile_cmds = ["set -e", "cd /tmp/hudping_build"]
        for name in targets:
            compile_cmds.append(
                "java -Xmx512m -Dsun.io.useCanonCaches=false -Djava.util.Arrays.useLegacyMergeSort=true "
                "-jar /opt/flex_tools/flex_sdk_4.16.1/lib/mxmlc.jar "
                "+flexlib=/opt/flex_tools/flex_sdk_4.16.1/frameworks "
                "-load-config= "
                "-external-library-path=/opt/flex_tools/playerglobal.swc "
                "-source-path=/tmp/hudping_build "
                "-target-player=11.1 -swf-version=13 -debug=false -optimize=true -default-size=1,1 "
                f"-output=/tmp/hudping_build/{name}.swf /tmp/hudping_build/{name}.as"
            )
        dr.run_ssh(ssh, "\n".join(compile_cmds), timeout=180)

        for name in targets:
            swf = dr.download_stream(ssh, f"/tmp/hudping_build/{name}.swf")
            abc = extract_swf_abc(swf, name)
            classes = list_abc_classes(abc)
            out_abc = os.path.join(HERE, f"{name}.abc")
            with open(out_abc, "wb") as f:
                f.write(abc)
            sha = hashlib.sha256(abc).hexdigest()[:16]
            print(f"[ok] {name}.abc: {len(abc):6,d} B  classes={classes}  sha256={sha}")
    finally:
        ssh.close()


if __name__ == "__main__":
    main()
