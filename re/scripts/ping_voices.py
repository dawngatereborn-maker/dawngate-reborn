#!/usr/bin/env python3
"""Voice lines for the pings that some Shapers never had a recording for (the pings set of add_live_classes.py).

A ping plays the sound event Play_PC_<Shaper>_VO_<ping> of the Shaper who pings. Two are missing from the game's banks:
    Ping_care  the danger ping      7 Shapers
    Ping_omw   the on my way ping  16 Shapers
This makes one small bank with those events. Each plays one of the Shaper's own lines, picked at random, with the
settings of the Shapers' other pings. At its start the client loads every bank below Audio_Wwise/, so a new name is
enough: no bank of the game is replaced, and without the file all is as before.

A line of the table is the number of its recording, which stays in the Shaper's own bank (<Shaper>_VO.bnk, loaded in a
match). So nothing of the game is in this repository.

A ping can get lines of our own on top: a folder with <class>_<ping>.wav or <class>_<ping>_<anything>.wav, such as
HighHuntress_Ping_omw_story.wav (16 bit, mono, 22050 Hz, as the game's own uncompressed lines). Those sounds go into the
bank itself. The folder stays out of the repository too; without it the pings have the lines of the table alone.

The bank also holds the lines for a new level of the Shapers without one of their own (Play_PC_<Shaper>_VO_levelup), made
the same way, and the sound of a skill that is ranked up, RANK_EVENT, which the HUD bar plays (HudBar.as, RANK_SOUND).
The game's own event for it, Play_In_Game_level_up, belongs to a place in the world and is silent when the HUD plays it.
Ours plays the same recording, which stays in In_Game.bnk, without a place.

    python -I re/scripts/ping_voices.py check "<client>/game/Data"           # are all recordings where the table says?
    python -I re/scripts/ping_voices.py write <file.bnk> [<folder of wavs>]  # the bank alone
"""
import os
import struct
import sys
import wave

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import snap  # noqa: E402

BANK = "Dawngate_Pings"
PATH = f"Audio_Wwise/{BANK}.bnk"
VERSION = 0x38  # the format of the game's banks
SOUND, ACTION, EVENT, CONTAINER = 2, 3, 4, 5
PCM = 0x00010001  # the codec number of uncompressed sound
RATE = 22050

# the Shaper's class, the ping, the bus its voice plays on, its lines (codec, recording, its bank, its place there, size)
VOICES = (
    ("TidalQueen", "Ping_omw", 0x38E46762, (  # Amarynth
        (0x40001, 31381418, 0x3860BE17, 19056, 15162),  # Let me aid you
    )),
    ("Warden", "Ping_omw", 0x33E1831E, (  # Cerulean
        (0x40001, 939681950, 0xF3BC2840, 2075920, 12114),  # I'm coming
        (0x40001, 811206537, 0xF3BC2840, 2018976, 12661),  # Moving out
    )),
    ("Desecrator", "Ping_omw", 0x2420E608, (  # Desecrator
        (0x40001, 836733113, 0xE4145543, 3506544, 14382),  # I'll deal with this
    )),
    ("Dreamer", "Ping_omw", 0x32090689, (  # Dibs
        (0x40001, 669343994, 0xA2D3B135, 2506096, 13159),  # Better hustle
        (0x40001, 310674825, 0xA2D3B135, 2479120, 11846),  # Let's go
        (0x40001, 337299872, 0xA2D3B135, 2490976, 15118),  # Off we go
    )),
    ("Survivor", "Ping_omw", 0x147582CD, (  # Freia
        (0x40001, 499302239, 0x74E07E36, 156032, 18128),  # I'm coming for you
    )),
    ("Shepherd", "Ping_omw", 0x0A67DC2B, (  # Kel
        (0x40001, 345821090, 0x2B7A3D97, 2490448, 8672),  # I'll help
        (0x40001, 782014022, 0x2B7A3D97, 2228816, 22115),  # I know the way
    )),
    ("ShadowAssassin", "Ping_omw", 0x2565B9B3, (  # Kindra
        (0x40001, 191536866, 0x0C733362, 3707744, 10117),  # I'm coming
    )),
    ("MerchantPrincess", "Ping_omw", 0x06A4EC20, (  # Mikella
        (0x40001, 253812674, 0x3F180C92, 412656, 16192),  # In a moment
        (0x40001, 907863176, 0x3F180C92, 3606496, 11084),  # Very well
    )),
    ("Otter", "Ping_omw", 0x15E1F1EB, (  # Moya
        (0x40001, 976804361, 0x57B134CD, 2091728, 10806),  # Going
        (0x40001, 469806711, 0x57B134CD, 2080320, 11396),  # Moving
    )),
    ("HighHuntress", "Ping_omw", 0x156F7456, (  # Nissa
        (0x40001, 454164137, 0xCD458785, 204096, 15611),  # Now for swiftness
    )),
    ("Artificer", "Ping_omw", 0x310F0331, (  # Petrus
        (0x40001, 861275689, 0xF76169F2, 26080, 24342),  # Let me show you how it's done
    )),
    ("Guardian", "Ping_omw", 0x37138A20, (  # Raina
        (0x40001, 977673713, 0x6CA969B2, 2010448, 14502),  # I'll head that way
        (0x40001, 458041507, 0x6CA969B2, 1998208, 12236),  # Redeploying
    )),
    ("Sculptor", "Ping_omw", 0x35436CC9, (  # Renzo
        (0x40001, 360624430, 0x7BE16F17, 2128, 28890),  # Fear not, Renzo is here
        (0x40001, 16585089, 0x7BE16F17, 329072, 20927),  # Keep up, Renzo advances
    )),
    ("Penitent", "Ping_omw", 0x10B4F0E3, (  # Salous
        (0x40001, 268976267, 0xD98D55EC, 355568, 13470),  # Journey on
        (0x40001, 77365406, 0xD98D55EC, 369040, 15709),  # Keep walking
    )),
    ("WarlockKnight", "Ping_omw", 0x28A85B03, (  # Voluc
        (0x40001, 142686275, 0xAB030B5A, 2358528, 16545),  # My path is clear
    )),
    ("Artist", "Ping_omw", 0x0F4378D4, (  # Zeri
        (0x40001, 552141281, 0x5B1AC776, 2647504, 12855),  # I'm going
        (0x40001, 163356507, 0x5B1AC776, 2550416, 11756),  # Let's go
    )),
    ("Planeswalker", "Ping_care", 0x193B255C, (  # Lillin
        (0x40001, 515752406, 0x2FD83AF0, 213360, 8815),
        (0x40001, 152267377, 0x2FD83AF0, 222176, 7230),
        (0x40001, 375980298, 0x2FD83AF0, 229408, 8609),
    )),
    ("Weaver", "Ping_care", 0x2565B9B3, (  # Rezen
        (0x10001, 1475412060, 0x55C96141, 8340480, 37126),
        (0x10001, 1475412061, 0x55C96141, 8377616, 40582),
        (0x10001, 1475412062, 0x55C96141, 8418208, 57806),
    )),
    ("Penitent", "Ping_care", 0x10B4F0E3, (  # Salous
        (0x40001, 40714312, 0xD98D55EC, 310592, 10835),
        (0x40001, 450729148, 0xD98D55EC, 321440, 11204),
        (0x40001, 563086764, 0xD98D55EC, 332656, 10808),
    )),
    ("Creature", "Ping_care", 0x3BB3C363, (  # Vex
        (0x40001, 912865904, 0xADB23A20, 265744, 15266),
        (0x40001, 842540347, 0xADB23A20, 281024, 16376),
        (0x40001, 737689196, 0xADB23A20, 297408, 18907),
    )),
    ("DeepOne", "Ping_care", 0x1F812DA1, (  # Viridian
        (0x40001, 288434468, 0x51343931, 193936, 11604),
        (0x40001, 401049958, 0x51343931, 205552, 10082),
        (0x40001, 766215763, 0x51343931, 215648, 9695),
    )),
    ("BloodMage", "Ping_care", 0x1D0A8C5F, (  # Viyana
        (0x40001, 204673993, 0x6506A535, 282128, 10713),
        (0x40001, 705394260, 0x6506A535, 292848, 8504),
        (0x40001, 788476706, 0x6506A535, 301360, 9856),
    )),
    ("LoreMaster", "Ping_care", 0x353D3C21, (  # Zalgus
        (0x40001, 230242664, 0x550E52E7, 197168, 10218),
        (0x40001, 278993206, 0x550E52E7, 207392, 9347),
        (0x40001, 532082397, 0x550E52E7, 216752, 11224),
    )),
    # not pings: Vex's lines for a ranked E. The game's own events for them (without _flat) belong to a place in the world
    # and are silent when the HUD plays them (HudBar.as, speakLine)
    ("Creature", "e_levelup_01_flat", 0x3BB3C363, ((0x40001, 623078329, 0xADB23A20, 904640, 15096),)),
    ("Creature", "e_levelup_02_flat", 0x3BB3C363, ((0x40001, 905013762, 0xADB23A20, 919744, 16433),)),
    ("Creature", "e_levelup_03_flat", 0x3BB3C363, ((0x40001, 961896825, 0xADB23A20, 936192, 24285),)),
    ("Creature", "e_levelup_04_flat", 0x3BB3C363, ((0x40001, 360519716, 0xADB23A20, 960480, 29307),)),
    ("Creature", "e_levelup_05_flat", 0x3BB3C363, ((0x40001, 98987621, 0xADB23A20, 989792, 39946),)),
    # not pings either: a line for a new level, for the Shapers whose voice bank has none (HudBar.as, levelBeat). Lines they
    # say at other times, picked by ear
    ("TidalQueen", "levelup", 0x38E46762, (  # Amarynth
        (0x40001, 745064621, 0x3860BE17, 186944, 21548),  # The power of a storm!
        (0x40001, 686948735, 0x3860BE17, 154192, 19794),  # I feel a gale within
        (0x40001, 583623412, 0x3860BE17, 280768, 23449),  # Our tide rises
    )),
    ("Warden", "levelup", 0x33E1831E, (  # Cerulean
        (0x40001, 250309120, 0xF3BC2840, 206448, 22411),  # I'm at a million per cent
        (0x40001, 113180964, 0xF3BC2840, 2131104, 29513),  # Whoa, that's what I'm talking about!
        (0x40001, 966728156, 0xF3BC2840, 176624, 17666),  # Oh yeah
    )),
    ("Desecrator", "levelup", 0x2420E608, (  # Desecrator
        (0x40001, 992933826, 0xE4145543, 227872, 21526),  # A delicious power
        (0x40001, 377989364, 0xE4145543, 3584016, 21782),  # This outcome pleases me
        (0x40001, 139854821, 0xE4145543, 3120320, 29653),  # There is more flesh to reap
    )),
    ("Dreamer", "levelup", 0x32090689, (  # Dibs
        (0x40001, 590838852, 0xA2D3B135, 182080, 28501),  # Wow! That feels great!
        (0x40001, 816057581, 0xA2D3B135, 210592, 32729),  # I feel like I'm full of stars!
        (0x40001, 4171288, 0xA2D3B135, 243328, 21670),  # Now I'm invincible, I bet!
    )),
    ("Survivor", "levelup", 0x147582CD, (  # Freia
        (0x40001, 623970282, 0x74E07E36, 188800, 23783),  # Good. I needed that
        (0x40001, 410664897, 0x74E07E36, 228112, 15207),  # I want more
    )),
    ("Shepherd", "levelup", 0x0A67DC2B, (  # Kel
        (0x40001, 782253598, 0x2B7A3D97, 144880, 23569),  # Huh, I feel stronger
        (0x40001, 1014080010, 0x2B7A3D97, 168464, 24337),  # Like a spring wind
        (0x40001, 879903647, 0x2B7A3D97, 192816, 19683),  # The colors just get brighter?
    )),
    ("ShadowAssassin", "levelup", 0x2565B9B3, (  # Kindra
        (0x40001, 834163701, 0x0C733362, 163328, 33096),  # Ah surprisingly strong
        (0x40001, 841350056, 0x0C733362, 1932544, 31340),  # I believe I want more
        (0x40001, 325939769, 0x0C733362, 4019760, 18558),  # Enthralling
    )),
    ("MerchantPrincess", "levelup", 0x06A4EC20, (  # Mikella
        (0x40001, 431640534, 0x3F180C92, 3379392, 26378),  # I expected nothing less, of course
        (0x40001, 87096037, 0x3F180C92, 1769040, 16317),  # None can best me
        (0x40001, 884564554, 0x3F180C92, 200384, 15600),  # Remarkable
    )),
    ("Otter", "levelup", 0x15E1F1EB, (  # Moya
        (0x40001, 695419493, 0x57B134CD, 255744, 33595),  # Whoa, I could get used to this
        (0x40001, 979444060, 0x57B134CD, 189792, 33151),  # Hmm, that's better than a strong cup of something!
        (0x40001, 263845914, 0x57B134CD, 222944, 32795),  # If I could bottle this, I'd make a mint
    )),
    ("HighHuntress", "levelup", 0x156F7456, (  # Nissa
        (0x40001, 432409949, 0xCD458785, 135984, 12051),  # A great blessing
        (0x40001, 202808283, 0xCD458785, 1922784, 31912),  # Witness my feat, spirits of the sky
    )),
    ("Artificer", "levelup", 0x310F0331, (  # Petrus
        (0x40001, 377273414, 0xF76169F2, 260240, 34906),  # Gracious and unexpected power
        (0x40001, 433255200, 0xF76169F2, 295152, 24702),  # Very nice indeed
        (0x40001, 322682090, 0xF76169F2, 2176, 23889),  # That's how we progress
    )),
    ("Guardian", "levelup", 0x37138A20, (  # Raina
        (0x40001, 176171295, 0x6CA969B2, 190768, 20688),  # That's better than the description
        (0x40001, 888023928, 0x6CA969B2, 3112832, 33477),  # Well fought, colleagues. I've learned from this
        (0x40001, 491480003, 0x6CA969B2, 327904, 21555),  # Excellent. Keep that up
    )),
    ("Sculptor", "levelup", 0x35436CC9, (  # Renzo
        (0x40001, 841138446, 0x7BE16F17, 1772992, 20790),  # Renzo is inspired
        (0x40001, 432022931, 0x7BE16F17, 1793792, 22202),  # Ready for greatness
        (0x40001, 641172250, 0x7BE16F17, 1816000, 23770),  # Prepare for genius
    )),
    ("Penitent", "levelup", 0x10B4F0E3, (  # Salous
        (0x40001, 208532268, 0xD98D55EC, 288128, 22459),  # Blessing of the spirits
        (0x40001, 292205599, 0xD98D55EC, 226032, 32726),  # This will aid our efforts
        (0x40001, 406961448, 0xD98D55EC, 258768, 29353),  # The odds tilt in our favour
    )),
    ("WarlockKnight", "levelup", 0x28A85B03, (  # Voluc
        (0x40001, 15426992, 0xAB030B5A, 215488, 22167),  # Such power they hold!
        (0x40001, 146773292, 0xAB030B5A, 237664, 23537),  # I must use this wisely
        (0x40001, 486561853, 0xAB030B5A, 194880, 20606),  # A great blessing
    )),
    ("LoreMaster", "levelup", 0x353D3C21, (  # Zalgus
        (0x40001, 1022600115, 0x550E52E7, 4382272, 34800),  # New pages are written every day
        (0x40001, 856537497, 0x550E52E7, 4256016, 16325),  # Knowledge is power!
        (0x40001, 59432423, 0x550E52E7, 964272, 38061),  # Truth is oft revealed by starlight
    )),
    ("Artist", "levelup", 0x0F4378D4, (  # Zeri
        (0x40001, 185284371, 0x5B1AC776, 2711744, 35138),  # I make this look good!
        (0x40001, 369446621, 0x5B1AC776, 2746896, 33233),  # Damn, I am brilliant, right? Right?
        (0x40001, 986613582, 0x5B1AC776, 247904, 21409),  # Oh, that's nice!
    )),
)

# the skill rank-up: its recording, and the settings that play it without a place as a part of Play_In_Game_player_level_up
RANK_EVENT = "Play_DG_skill_rank_up"
RANK_SOUND = (0x40001, 6960656, 0xB0E12A89, 964928, 45543)  # as in the lines of VOICES
RANK_BUS = 0x195DED29
RANK_VOLUME = -10.0  # dB; -20 in the game's event, where it is a layer below another sound
RANK_SETTINGS = bytes.fromhex(
    "000000c000000040000000000000000000000000000000000000000000000000000000000000000000002041010000000000"
    "0000000000c8420000000000000000000000000000000000010000007a44000000000000000001000000000001000001")

# the settings of the game's own pings (Ping_mia, Ping_retreat and Ping_defend of nearly every Shaper), as in its banks
ACTION_SETTINGS = bytes.fromhex(
    "2c010000000000000000000021000000000000000000000000000000040100000000000000000000000000000000000000")
CONTAINER_SETTINGS = bytes.fromhex(
    "00000000320000f6000000c10000000000000000000000000000000000000000000000000000000000000000000000000000"
    "0000000000000100000000000000000000c8420000000000000000000000000000000000010000007a440000000000000000"
    "01000001000001000001")
SOUND_SETTINGS = bytes.fromhex(
    "640000f600000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000"
    "000000000000000000000000000000000000010000000000")


def sound_id(name):
    """The number the sound engine gives a name: FNV-1 of its lower case."""
    h = 0x811C9DC5
    for c in name.lower().encode():
        h = (h * 0x01000193 & 0xFFFFFFFF) ^ c
    return h


def read_cuts(folder):
    """{(class, ping): [(number, sound file as the engine wants it)]} of a folder of wavs. A file that fits no ping stops it."""
    out = {}
    for name in sorted(n for n in os.listdir(folder) if n.lower().endswith(".wav")):
        stem = name[:-4]
        key = next(((s, p) for s, p, _, _ in VOICES if stem == f"{s}_{p}" or stem.startswith(f"{s}_{p}_")), None)
        if not key:
            raise ValueError(f"{name}: no ping of the table has this name")
        with wave.open(os.path.join(folder, name), "rb") as w:
            if (w.getnchannels(), w.getsampwidth(), w.getframerate()) != (1, 2, RATE):
                raise ValueError(f"{name}: has to be 16 bit, mono, {RATE} Hz")
            pcm = w.readframes(w.getnframes())
        head = struct.pack("<HHIIHHHHI", 0xFFFE, 1, RATE, RATE * 2, 2, 16, 6, 16, 4)
        body = b"WAVE" + chunk(b"fmt ", head) + chunk(b"data", pcm)
        out.setdefault(key, []).append((sound_id(f"{BANK}_{stem}"), chunk(b"RIFF", body)))
    return out


def layout(cuts):
    """(the bank's head up to its first sound, its sounds, {number: (place in the file, size)})"""
    head = chunk(b"BKHD", struct.pack("<5I", VERSION, sound_id(BANK), 0, 0, 0))
    sounds = [s for key in sorted(cuts) for s in cuts[key]]
    if not sounds:
        return head, b"", {}
    index, data, at = b"", b"", {}
    for number, raw in sounds:
        data += bytes(-len(data) % 16)
        index += struct.pack("<3I", number, len(data), len(raw))
        at[number] = (len(data), len(raw))
        data += raw
    pad = -(len(head) + 8 + len(index) + 8) % 16  # the sounds start at a multiple of 16
    head = chunk(b"BKHD", head[8:] + bytes(pad)) + chunk(b"DIDX", index)
    return head, chunk(b"DATA", data), {n: (len(head) + 8 + place, size) for n, (place, size) in at.items()}


def objects(cuts=None):
    """[(kind, number, body)]: per ping its sounds, the container that picks one, the action that plays it, the event."""
    out, cuts = [], cuts or {}
    places = layout(cuts)[2]
    for shaper, ping, bus, lines in VOICES:
        event = f"Play_PC_{shaper}_VO_{ping}"
        lines = lines + tuple((PCM, n, sound_id(BANK), *places[n]) for n, _ in cuts.get((shaper, ping), ()))
        box, action = sound_id(f"{BANK}_{event}_box"), sound_id(f"{BANK}_{event}_play")
        ids = [sound_id(f"{BANK}_{event}_line{i}") for i in range(len(lines))]
        for number, (codec, recording, bank, place, size) in zip(ids, lines):
            out.append((SOUND, number, struct.pack("<6I", codec, 0, recording, bank, place, size) + b"\1" + bytes(6) +
                        struct.pack("<I", box) + SOUND_SETTINGS))
        out.append((CONTAINER, box, bytes(2) + struct.pack("<I", bus) + CONTAINER_SETTINGS +
                    struct.pack(f"<I{len(ids)}I", len(ids), *sorted(ids)) + struct.pack("<H", len(ids)) +
                    b"".join(struct.pack("<IB", i, 50) for i in ids)))
        out.append((ACTION, action, struct.pack("<HHI", 0x4011, 0, box) + ACTION_SETTINGS +
                    struct.pack("<I", sound_id(BANK))))
        out.append((EVENT, sound_id(event), struct.pack("<II", 1, action)))
    out += rank_objects()
    numbers = [n for _, n, _ in out]
    if len(set(numbers)) != len(numbers):
        raise ValueError("two objects of the ping bank have one number")
    return out


def rank_objects():
    """The objects of RANK_EVENT, built as the game builds its own: sound, container, action, event."""
    sound, box, action = (sound_id(f"{BANK}_{RANK_EVENT}_{part}") for part in ("line0", "box", "play"))
    return [
        (SOUND, sound, struct.pack("<6I", RANK_SOUND[0], 0, *RANK_SOUND[1:]) + b"\1" + bytes(6) +
         struct.pack("<I", box) + SOUND_SETTINGS),
        (CONTAINER, box, bytes(2) + struct.pack("<II", RANK_BUS, 0) + bytes.fromhex("640000f6") +
         struct.pack("<f", RANK_VOLUME) + RANK_SETTINGS + struct.pack("<IIHIB", 1, sound, 1, sound, 50)),
        (ACTION, action, struct.pack("<HHI", 0x4011, 0, box) + ACTION_SETTINGS + struct.pack("<I", sound_id(BANK))),
        (EVENT, sound_id(RANK_EVENT), struct.pack("<II", 1, action)),
    ]


def chunk(tag, body):
    return tag + struct.pack("<I", len(body)) + body


def build(cuts=None):
    """The bank's bytes."""
    found = objects(cuts)
    head, data, _ = layout(cuts or {})
    body = b"".join(struct.pack("<BII", kind, len(b) + 4, number) + b for kind, number, b in found)
    name = BANK.encode()
    return (head + data + chunk(b"HIRC", struct.pack("<I", len(found)) + body) +
            chunk(b"STID", struct.pack("<3IB", 1, 1, sound_id(BANK), len(name)) + name))


def read_bank(raw):
    """({number: (kind, body)}, {recording: (place, size)}, the bank's number)"""
    at, found, media, bank = 0, {}, {}, 0
    while at < len(raw):
        tag, size = raw[at:at + 4], struct.unpack_from("<I", raw, at + 4)[0]
        at += 8
        if tag == b"BKHD":
            bank = struct.unpack_from("<I", raw, at + 4)[0]
        elif tag == b"DIDX":
            for i in range(at, at + size, 12):
                recording, place, length = struct.unpack_from("<3I", raw, i)
                media[recording] = (place, length)
        elif tag == b"HIRC":
            p = at + 4
            for _ in range(struct.unpack_from("<I", raw, at)[0]):
                kind, length, number = struct.unpack_from("<BII", raw, p)
                found[number] = (kind, raw[p + 9:p + 5 + length])
                p += 5 + length
        at += size
    return found, media, bank


def check(data_dir):
    """What is wrong with the table for this client: a list of texts, empty if all is well."""
    wrong, banks, taken = [], {}, set()
    ours = {n for _, n, _ in objects()}
    for name in sorted(n for n in os.listdir(data_dir) if n.lower().endswith(".snap")):
        s = snap.Snap(os.path.join(data_dir, name))
        for e in s.entries:
            low = e.name.lower()
            if low.endswith(("_vo.bnk", "/in_game.bnk")) and "frontend" not in low:
                found, media, bank = read_bank(s.read(e))
                banks[bank] = (e.name, found, media)
                taken |= ours & set(found)
    if taken:
        wrong.append(f"{len(taken)} numbers of ours are in use in the game's banks")
    for shaper, ping, bus, lines in VOICES:
        for codec, recording, bank, place, size in lines:
            what = f"{shaper} {ping} {recording}"
            if bank not in banks:
                wrong.append(f"{what}: no bank 0x{bank:08X}")
                continue
            _, found, media = banks[bank]
            want = struct.pack("<6I", codec, 0, recording, bank, place, size)
            if media.get(recording, (0, 0))[1] != size or not any(k == SOUND and b[:24] == want for k, b in found.values()):
                wrong.append(f"{what}: not in {banks[bank][0]} as listed")
            mia = found.get(sound_id(f"Play_PC_{shaper}_VO_Ping_mia"))
            if not mia:
                wrong.append(f"{what}: {banks[bank][0]} is not this Shaper's")
    codec, recording, bank, place, size = RANK_SOUND
    want = struct.pack("<6I", codec, 0, recording, bank, place, size)
    if bank not in banks or not any(k == SOUND and b[:24] == want for k, b in banks[bank][1].values()):
        wrong.append(f"the skill rank-up's recording {recording} is not in the game's banks as listed")
    return wrong


def main(argv):
    if len(argv) == 2 and argv[0] == "check":
        wrong = check(argv[1])
        print("\n".join(wrong) or f"all {sum(len(v[3]) for v in VOICES)} recordings of {len(VOICES)} pings and lines and the rank-up are there")
        return 1 if wrong else 0
    if len(argv) in (2, 3) and argv[0] == "write":
        raw = build(read_cuts(argv[2]) if len(argv) == 3 else None)
        with open(argv[1], "wb") as f:
            f.write(raw)
        return 0
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
