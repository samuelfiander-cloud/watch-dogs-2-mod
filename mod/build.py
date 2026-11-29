#!/usr/bin/env python3
"""Build the add-on into WD2 Extended's patch3 archive.

    python mod/build.py <original patch3.fat> <original patch3.dat> <output folder> [--full]

Always point it at the ORIGINAL (unmodded) WD2 Extended patch3 files.

Output (default, fast):
    patch3.fat      new index
    addon.bin       new data to append to the original patch3.dat
    then on Windows:   copy /b patch3_original.dat + addon.bin patch3.dat
With --full it also writes a complete patch3.dat (1.1 GB) instead.
"""
import os, sys, hashlib

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "tools"))
from wd2fat import read_fat, write_fat, name_hash  # noqa: E402

ORIGINAL_DAT_SHA256 = "1b559512f2ed1ca1fe240db0090a8eb7615bbf5067462981e28c6fab93c47d2b"
ORIGINAL_DAT_SIZE = 1155370287
INPUT_XML_HASH = 0xA158D51414C76EF1          # WD2E game input action map (name unknown)
BOOTSTRAP = "domino\\system\\multipleor.lua"  # WD2E startup script


def read(p):
    with open(p, "rb") as f:
        return f.read()


def crlf(text: str) -> bytes:
    return text.replace("\r\n", "\n").replace("\n", "\r\n").encode("latin-1")


def replace_once(data: bytes, anchor: bytes, new: bytes, what: str) -> bytes:
    n = data.count(anchor)
    if n != 1:
        raise SystemExit(f"[{what}] expected anchor once, found {n} times - is this the right WD2E version?")
    return data.replace(anchor, new)


# ---------------------------------------------------------------- add-ons
def addon_underwater(get, put):
    d = os.path.join(HERE, "underwater")
    # 1) new script
    put("domino\\freeroam\\underwater_swim.lua", crlf(open(os.path.join(d, "underwater_swim.lua")).read()))

    # 2) start it from WD2E's bootstrap, right after the focus controller
    boot = get(BOOTSTRAP)
    anchor = b'  SCRIPT_FOCUSC = CDominoManager_GetInstance():SpawnDominoEntity("Domino/Freeroam/focus_controller.lua")\r\n'
    boot = replace_once(boot, anchor, anchor + crlf(
        "  \n"
        "  --UNDERWATER SWIM ADD-ON\n"
        "  CDominoManager_GetInstance():RemoveDominoEntity(SCRIPT_UNDERWATER)\n"
        '  SCRIPT_UNDERWATER = CDominoManager_GetInstance():SpawnDominoEntity("Domino/Freeroam/underwater_swim.lua")\n'
    ), "bootstrap")
    put(BOOTSTRAP, boot)

    # 3) key bindings: dive key in the always-on "system" map + a layer used while diving
    xml = get(INPUT_XML_HASH)
    sys_anchor = (b'        <Binding signal="photo_mode_enable">\r\n'
                  b'            <!--<Input input="kb:lalt" action="hold"/>-->\r\n'
                  b'            <Input input="cs:map_open" action="hold"/>\r\n'
                  b'        </Binding>\r\n')
    xml = replace_once(xml, sys_anchor, sys_anchor + crlf(
        "\n"
        "        <!--UNDERWATER SWIM ADD-ON: dive key-->\n"
        '        <Binding input="kb:b" action="press" signal="uw_toggle" additive="1"/>\n'
        '        <Binding input="pad:right_thumb_push" action="hold" signal="uw_toggle" additive="1"/>\n'
    ), "input system map")
    layer_anchor = b'  <ActionMap name="photomodecamera" isLayer="1">'
    xml = replace_once(xml, layer_anchor, crlf(open(os.path.join(d, "keys.xml")).read()) + layer_anchor, "input layer")
    put(INPUT_XML_HASH, xml)


ADDONS = [addon_underwater]


# ---------------------------------------------------------------- build
def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    full = "--full" in sys.argv
    if len(args) != 3:
        print(__doc__); sys.exit(1)
    fat_in, dat_in, out = args
    os.makedirs(out, exist_ok=True)

    size = os.path.getsize(dat_in)
    if size != ORIGINAL_DAT_SIZE:
        raise SystemExit(f"{dat_in} is {size} bytes, expected the original WD2E patch3.dat ({ORIGINAL_DAT_SIZE}). "
                         "Use your untouched backup.")

    header, entries = read_fat(fat_in)
    by_hash = {e["hash"]: e for e in entries}
    datf = open(dat_in, "rb")

    def key(name):
        return name if isinstance(name, int) else name_hash(name)

    changed = {}

    def get(name):
        h = key(name)
        if h in changed:
            return changed[h]
        e = by_hash[h]
        datf.seek(e["offset"])
        return datf.read(e["csize"])

    def put(name, data):
        changed[key(name)] = data

    for addon in ADDONS:
        addon(get, put)

    blob = bytearray()
    for h, data in changed.items():
        off = ORIGINAL_DAT_SIZE + len(blob)
        blob += data
        if h in by_hash:
            by_hash[h]["offset"], by_hash[h]["csize"] = off, len(data)
        else:
            e = {"hash": h, "offset": off, "csize": len(data), "usize": 0, "scheme": 0}
            entries.append(e); by_hash[h] = e

    write_fat(os.path.join(out, "patch3.fat"), header, entries)
    if full:
        with open(os.path.join(out, "patch3.dat"), "wb") as o:
            datf.seek(0)
            while True:
                chunk = datf.read(1 << 24)
                if not chunk:
                    break
                o.write(chunk)
            o.write(blob)
    else:
        open(os.path.join(out, "addon.bin"), "wb").write(blob)
    datf.close()
    print(f"{len(changed)} files changed/added, {len(blob)} bytes of new data -> {out}")
    print("addon sha256:", hashlib.sha256(blob).hexdigest())


if __name__ == "__main__":
    main()
