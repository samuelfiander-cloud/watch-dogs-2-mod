"""Builds the 'underwater_murky' screen effect from WD2E's dream_effect_memories sequence.

Tweak the numbers below to change the look. Values are what the game's postfx tracks use:
  BlurFactor   - how blurry (WD2E's flashback uses 2.0)
  BlurColor    - RGB tint of the blur glow (WD2E uses 19.04 grey)
  ColorMask    - RGBA tint of the overlay (WD2E uses 0.3 grey)
  Intensity    - overlay strength (WD2E uses 0.3)
"""
import copy, struct, sys, os
sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "..", "tools"))
from fcb import parse, serialize, name_hash as crc
from wd2fat import name_hash as path_hash

EFFECT_NAME = "underwater_murky"
EFFECT_PATH = "sequences\\underwater_murky.cseq"
SOURCE_PATH = "sequences\\dream_effect_memories.cseq"
POSTFX_LIST_HASH = 0xA15BC5F37BC837A7   # WD2E's postfx sequence list (name unknown)
LOOK = {
    "BlurFactor": [1.5],
    "BlurColor": [6.5, 14.0, 15.5],
    "ColorMask": [0.04, 0.28, 0.33, 0.6],
    "Intensity": [0.6],
}
LENGTH = 600.0   # seconds; the dive script stops it when you surface

H_NAME, H_VALUE, H_TIME, H_KEYTIME, H_LABEL = crc("Name"), crc("Value"), crc("Time"), 0xD887523C, 0xA7056326
HEADER_LEN = 20


def _floats(v):
    return list(struct.unpack("<%df" % (len(v) // 4), v))


def _pack(fl):
    return struct.pack("<%df" % len(fl), *fl)


def make_sequence(src: bytes) -> bytes:
    root, end = parse(src, HEADER_LEN)
    assert end == len(src)
    seen = set()
    for node, _ in root.walk():
        f = node.field(H_LABEL)
        if f and f[1] == b"dream_effect_memories\0":
            f[1] = EFFECT_NAME.encode() + b"\0"
        name = node.field(H_NAME)
        if name:
            track = name[1][:-1].decode("latin-1")
            for sub, _ in node.walk():
                if track in LOOK:
                    for fld in sub.fields:
                        if fld[0] == H_VALUE:
                            n = len(fld[1]) // 4
                            assert n == len(LOOK[track]), (track, n)
                            fld[1] = _pack(LOOK[track]); seen.add(track)
                # stretch the 16 s sequence to LENGTH
                for fld in sub.fields:
                    if fld[0] in (H_KEYTIME, H_TIME):
                        fld[1] = _pack([t - 16.0 + LENGTH if t > 2.0 else t for t in _floats(fld[1])])
    missing = set(LOOK) - seen
    assert not missing, "tracks not found: %s" % missing
    return src[:HEADER_LEN] + serialize(root)


def register(listdata: bytes) -> bytes:
    root, end = parse(listdata)
    assert end == len(listdata)
    entries = root.children[0].children
    names = {}
    for e in entries:
        f = e.field(0xF1B1D97B)
        if f:
            names[f[1][:-1].decode("latin-1")] = e
    assert EFFECT_NAME not in names, "already registered"
    new = copy.deepcopy(names["white_vignette_loop"])  # plain looping entry without fades
    new.field(0xF1B1D97B)[1] = EFFECT_NAME.encode() + b"\0"
    new.field(0xA7056326)[1] = struct.pack("<I", crc(EFFECT_NAME))
    new.field(0x8409F0DB)[1] = EFFECT_PATH.encode() + b"\0"
    new.field(0xB8E04A6A)[1] = struct.pack("<Q", path_hash(EFFECT_PATH))
    # the list ends with a blank entry; keep it last
    at = len(entries)
    if entries and entries[-1].field(0xF1B1D97B) is None:
        at -= 1
    entries.insert(at, new)
    return serialize(root)
