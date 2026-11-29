#!/usr/bin/env python3
"""Build the add-on into WD2 Extended's patch3 archive.

    python mod/build.py <original patch3.fat> <original patch3.dat> <output folder> [--full]

Always point it at the ORIGINAL (unmodded) WD2 Extended patch3 files.

Output (default, fast):
    addon.fat       new index   (installed as patch3.fat)
    addon.bin       new data to append to the original patch3.dat
    then on Windows run install.bat, or:
        copy /y addon.fat patch3.fat
        copy /b patch3_original.dat + addon.bin patch3.dat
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
    # murky water screen effect, built from WD2E's flashback effect
    sys.path.insert(0, d)
    import murky
    put(murky.EFFECT_PATH, murky.make_sequence(get(murky.SOURCE_PATH)))
    put(murky.POSTFX_LIST_HASH, murky.register(get(murky.POSTFX_LIST_HASH)))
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
        '        <Binding signal="uw_reset">\n'
        '            <Input input="kb:insert" action="press"/>\n'
        '            <Input input="kb:b" action="press"/>\n'
        '        </Binding>\n'
        "        <!--swim keys, also here in case the dive layer doesn't load (only used while diving)-->\n"
        '        <Binding input="kb:w" action="update" signal="uw_forward" additive="1"/>\n'
        '        <Binding input="kb:s" action="update" signal="uw_backward" additive="1"/>\n'
        '        <Binding input="kb:a" action="update" signal="uw_left" additive="1"/>\n'
        '        <Binding input="kb:d" action="update" signal="uw_right" additive="1"/>\n'
        '        <Binding input="kb:space" action="update" signal="uw_up" additive="1"/>\n'
        '        <Binding input="kb:c" action="update" signal="uw_down" additive="1"/>\n'
        '        <Binding input="kb:lctrl" action="update" signal="uw_down" additive="1"/>\n'
        '        <Binding input="kb:lshift" action="press" signal="uw_fast_on" additive="1"/>\n'
        '        <Binding input="kb:lshift" action="release" signal="uw_fast_off" additive="1"/>\n'
        '        <PadFilter name="uw_lstick" device="pad">\n'
        '            <Binding input="left_thumb_leftright" axis="0" sensitivity="1" curve="Curves.MovementCurves.Joystick_LeftRight"/>\n'
        '            <Binding input="left_thumb_updown" axis="1" sensitivity="1" curve="Curves.MovementCurves.Joystick_UpDown"/>\n'
        '        </PadFilter>\n'
        '        <PadFilter name="uw_rstick" device="pad">\n'
        '            <Binding input="right_thumb_leftright" axis="0" sensitivity="1" curve="Curves.MovementCurves.Joystick_LeftRight"/>\n'
        '            <Binding input="right_thumb_updown" axis="1" sensitivity="1" curve="Curves.MovementCurves.Joystick_UpDown"/>\n'
        '        </PadFilter>\n'
        '        <Binding input="pad:uw_lstick" action="update" signal="uw_pad_move" additive="1"/>\n'
        '        <Binding input="pad:uw_rstick" action="update" signal="uw_pad_look" additive="1"/>\n'
        '        <Binding input="mouse:move" action="update" signal="uw_mouse_move" additive="1"/>\n'
        '        <Binding input="pad:right_shoulder" action="update" signal="uw_up" additive="1"/>\n'
        '        <Binding input="pad:left_shoulder" action="update" signal="uw_down" additive="1"/>\n'
    ), "input system map")
    layer_anchor = b'  <ActionMap name="photomodecamera" isLayer="1">'
    xml = replace_once(xml, layer_anchor, crlf(open(os.path.join(d, "keys.xml")).read()) + layer_anchor, "input layer")
    put(INPUT_XML_HASH, xml)


def addon_houses(get, put):
    d = os.path.join(HERE, "houses")
    put("domino\\freeroam\\houses.lua", crlf(open(os.path.join(d, "houses.lua")).read()))

    boot = get(BOOTSTRAP)
    anchor = b'  SCRIPT_FOCUSC = CDominoManager_GetInstance():SpawnDominoEntity("Domino/Freeroam/focus_controller.lua")\r\n'
    boot = replace_once(boot, anchor, anchor + crlf(
        "  \n"
        "  --BUYABLE HOUSES ADD-ON\n"
        "  CDominoManager_GetInstance():RemoveDominoEntity(SCRIPT_HOUSES)\n"
        '  SCRIPT_HOUSES = CDominoManager_GetInstance():SpawnDominoEntity("Domino/Freeroam/houses.lua")\n'
    ), "bootstrap (houses)")
    put(BOOTSTRAP, boot)

    # lock house interiors until bought
    core_name = "domino\\freeroam\\interiors\\interiors_core.lua"
    core = get(core_name)
    core = replace_once(core,
        b'if IsMissionPlayed(v[8]) == 1 and Extra_Interior_Check(v[14]) == 1 then',
        b'if IsMissionPlayed(v[8]) == 1 and Extra_Interior_Check(v[14]) == 1 and (HouseAccess == nil or HouseAccess(v[13]) == 1) then',
        "interiors_core base table")
    core = replace_once(core,
        b'if checkInteriorDLC2("MissionList.-9223372000673178674") == 1 then',
        b'if checkInteriorDLC2("MissionList.-9223372000673178674") == 1 and (HouseAccess == nil or HouseAccess("CEO House") == 1) then',
        "interiors_core CEO house")
    put(core_name, core)

    xml = get(INPUT_XML_HASH)
    sys_anchor = b'        <!--UNDERWATER SWIM ADD-ON: dive key-->\r\n'
    xml = replace_once(xml, sys_anchor, crlf(
        "        <!--BUYABLE HOUSES ADD-ON-->\n"
        '        <Binding input="kb:h" action="click" signal="house_action" additive="1"/>\n'
        '        <Binding input="kb:h" action="hold" signal="house_gohome" additive="1"/>\n'
        '        <Binding signal="house_action">\n'
        '            <Input input="pad:left_shoulder" action="press"/>\n'
        '            <Input input="pad:left" action="press"/>\n'
        '        </Binding>\n'
        '        <Binding signal="house_gohome">\n'
        '            <Input input="pad:left_shoulder" action="press"/>\n'
        '            <Input input="pad:right" action="press"/>\n'
        '        </Binding>\n'
        "\n") + sys_anchor, "input system map (houses)")
    put(INPUT_XML_HASH, xml)


def addon_cctv(get, put):
    d = os.path.join(HERE, "cctv")
    put("domino\\freeroam\\cctv.lua", crlf(open(os.path.join(d, "cctv.lua")).read()))

    boot = get(BOOTSTRAP)
    anchor = b'  SCRIPT_FOCUSC = CDominoManager_GetInstance():SpawnDominoEntity("Domino/Freeroam/focus_controller.lua")\r\n'
    boot = replace_once(boot, anchor, anchor + crlf(
        "  \n"
        "  --CCTV POLICE ADD-ON\n"
        "  CDominoManager_GetInstance():RemoveDominoEntity(SCRIPT_CCTV)\n"
        '  SCRIPT_CCTV = CDominoManager_GetInstance():SpawnDominoEntity("Domino/Freeroam/cctv.lua")\n'
    ), "bootstrap (cctv)")
    put(BOOTSTRAP, boot)

    xml = get(INPUT_XML_HASH)
    sys_anchor = b'        <!--UNDERWATER SWIM ADD-ON: dive key-->\r\n'
    xml = replace_once(xml, sys_anchor, crlf(
        "        <!--CCTV POLICE ADD-ON: debug scan-->\n"
        '        <Binding signal="cctv_debug">\n'
        '            <Input input="kb:insert" action="press"/>\n'
        '            <Input input="kb:c" action="press"/>\n'
        '        </Binding>\n'
        "\n") + sys_anchor, "input system map (cctv)")
    put(INPUT_XML_HASH, xml)


def addon_hud(get, put):
    d = os.path.join(HERE, "hud")
    put("domino\\freeroam\\hud.lua", crlf(open(os.path.join(d, "hud.lua")).read()))

    boot = get(BOOTSTRAP)
    anchor = b'  SCRIPT_FOCUSC = CDominoManager_GetInstance():SpawnDominoEntity("Domino/Freeroam/focus_controller.lua")\r\n'
    boot = replace_once(boot, anchor, anchor + crlf(
        "  \n"
        "  --GTA STYLE HUD ADD-ON\n"
        "  CDominoManager_GetInstance():RemoveDominoEntity(SCRIPT_GTAHUD)\n"
        '  SCRIPT_GTAHUD = CDominoManager_GetInstance():SpawnDominoEntity("Domino/Freeroam/hud.lua")\n'
    ), "bootstrap (hud)")
    put(BOOTSTRAP, boot)

    xml = get(INPUT_XML_HASH)
    sys_anchor = b'        <!--UNDERWATER SWIM ADD-ON: dive key-->\r\n'
    xml = replace_once(xml, sys_anchor, crlf(
        "        <!--GTA STYLE HUD ADD-ON-->\n"
        '        <Binding input="kb:z" action="click" signal="hud_peek" additive="1"/>\n'
        '        <Binding input="kb:z" action="hold" signal="hud_toggle" additive="1"/>\n'
        '        <Binding signal="hud_peek">\n'
        '            <Input input="pad:left_shoulder" action="press"/>\n'
        '            <Input input="pad:down" action="press"/>\n'
        '        </Binding>\n'
        "\n") + sys_anchor, "input system map (hud)")
    put(INPUT_XML_HASH, xml)


def addon_common(get, put):
    """Shared log file + safe-call helpers, placed before all add-on scripts start."""
    boot = get(BOOTSTRAP)
    anchor = b'  SCRIPT_FOCUSC = CDominoManager_GetInstance():SpawnDominoEntity("Domino/Freeroam/focus_controller.lua")\r\n'
    common = open(os.path.join(HERE, "common", "addon_log.lua")).read()
    boot = replace_once(boot, anchor, anchor + crlf("  \n" + common), "bootstrap (common)")
    put(BOOTSTRAP, boot)


# addon_common must stay LAST: each add-on inserts right after the same anchor, so the
# last one inserted ends up first in the startup script.
ADDONS = [addon_underwater, addon_houses, addon_cctv, addon_hud, addon_common]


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

    write_fat(os.path.join(out, "patch3.fat" if full else "addon.fat"), header, entries)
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
