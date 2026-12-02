#!/usr/bin/env python3
"""Build the add-ons (houses, CCTV police, GTA HUD) into WD2 Extended's patch3 archive.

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


SYS_MAP_ANCHOR = (b'        <Binding signal="photo_mode_enable">\r\n'
                  b'            <!--<Input input="kb:lalt" action="hold"/>-->\r\n'
                  b'            <Input input="cs:map_open" action="hold"/>\r\n'
                  b'        </Binding>\r\n')


def add_system_keys(xml: bytes, block: str, what: str) -> bytes:
    """Insert key bindings into WD2E's always-on "system" action map."""
    return replace_once(xml, SYS_MAP_ANCHOR, SYS_MAP_ANCHOR + crlf("\n" + block), what)


# ---------------------------------------------------------------- add-ons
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
    xml = add_system_keys(xml, (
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
        "\n"), "input system map (houses)")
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
    xml = add_system_keys(xml, (
        "        <!--CCTV POLICE ADD-ON: debug scan-->\n"
        '        <Binding signal="cctv_debug">\n'
        '            <Input input="kb:insert" action="press"/>\n'
        '            <Input input="kb:c" action="press"/>\n'
        '        </Binding>\n'
        "\n"), "input system map (cctv)")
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
    xml = add_system_keys(xml, (
        "        <!--GTA STYLE HUD ADD-ON-->\n"
        '        <Binding input="kb:z" action="click" signal="hud_peek" additive="1"/>\n'
        '        <Binding input="kb:z" action="hold" signal="hud_toggle" additive="1"/>\n'
        '        <Binding signal="hud_peek">\n'
        '            <Input input="pad:left_shoulder" action="press"/>\n'
        '            <Input input="pad:down" action="press"/>\n'
        '        </Binding>\n'
        "\n"), "input system map (hud)")
    put(INPUT_XML_HASH, xml)


def addon_common(get, put):
    """Shared log file + safe-call helpers, placed before all add-on scripts start."""
    boot = get(BOOTSTRAP)
    anchor = b'  SCRIPT_FOCUSC = CDominoManager_GetInstance():SpawnDominoEntity("Domino/Freeroam/focus_controller.lua")\r\n'
    common = open(os.path.join(HERE, "common", "addon_log.lua")).read()
    boot = replace_once(boot, anchor, anchor + crlf("  \n" + common), "bootstrap (common)")
    put(BOOTSTRAP, boot)


def addon_menu(get, put):
    d = os.path.join(HERE, "menu")
    put("domino\\freeroam\\menu.lua", crlf(open(os.path.join(d, "menu.lua")).read()))

    boot = get(BOOTSTRAP)
    anchor = b'  SCRIPT_FOCUSC = CDominoManager_GetInstance():SpawnDominoEntity("Domino/Freeroam/focus_controller.lua")\r\n'
    boot = replace_once(boot, anchor, anchor + crlf(
        "  \n"
        "  --MOD MENU ADD-ON\n"
        "  CDominoManager_GetInstance():RemoveDominoEntity(SCRIPT_MODMENU)\n"
        '  SCRIPT_MODMENU = CDominoManager_GetInstance():SpawnDominoEntity("Domino/Freeroam/menu.lua")\n'
    ), "bootstrap (menu)")
    put(BOOTSTRAP, boot)

    xml = get(INPUT_XML_HASH)
    keys = (
        "        <!--MOD MENU ADD-ON: open with F7 / LB + D-pad Up (navigation keys only act while it's open)-->\n"
        '        <Binding input="kb:f7" action="press" signal="menu_toggle" additive="1"/>\n'
        '        <Binding signal="menu_toggle">\n'
        '            <Input input="pad:left_shoulder" action="press"/>\n'
        '            <Input input="pad:up" action="press"/>\n'
        '        </Binding>\n'
        '        <Binding input="kb:up" action="press" signal="menu_up" additive="1"/>\n'
        '        <Binding input="kb:down" action="press" signal="menu_down" additive="1"/>\n'
        '        <Binding input="kb:return" action="press" signal="menu_select" additive="1"/>\n'
        '        <Binding input="kb:backspace" action="press" signal="menu_back" additive="1"/>\n'
        '        <Binding input="pad:up" action="press" signal="menu_up" additive="1"/>\n'
        '        <Binding input="pad:down" action="press" signal="menu_down" additive="1"/>\n'
        '        <Binding input="pad:a" action="press" signal="menu_select" additive="1"/>\n'
        '        <Binding input="pad:b" action="press" signal="menu_back" additive="1"/>\n'
        "\n")
    xml = add_system_keys(xml, keys, "input system map (menu)")
    # layer pushed while the menu is open: takes the D-pad / A / B so the game doesn't also act on them
    layer = (
        "  <!-- MOD MENU ADD-ON: key layer while the menu is open -->\n"
        '  <ActionMap name="addon_menu" isLayer="1">\n'
        '    <Binding input="kb:up" action="press" signal="menu_up" consume="1"/>\n'
        '    <Binding input="kb:down" action="press" signal="menu_down" consume="1"/>\n'
        '    <Binding input="kb:return" action="press" signal="menu_select" consume="1"/>\n'
        '    <Binding input="kb:backspace" action="press" signal="menu_back" consume="1"/>\n'
        '    <Binding input="kb:f7" action="press" signal="menu_toggle" consume="1"/>\n'
        '    <Binding input="pad:up" action="press" signal="menu_up" consume="1"/>\n'
        '    <Binding input="pad:down" action="press" signal="menu_down" consume="1"/>\n'
        '    <Binding input="pad:a" action="press" signal="menu_select" consume="1"/>\n'
        '    <Binding input="pad:b" action="press" signal="menu_back" consume="1"/>\n'
        '    <Binding input="pad:a" action="click" signal="" consume="1"/>\n'
        '    <Binding input="pad:b" action="click" signal="" consume="1"/>\n'
        '    <Binding input="pad:up" action="click" signal="" consume="1"/>\n'
        '    <Binding input="pad:down" action="click" signal="" consume="1"/>\n'
        "  </ActionMap>\n\n")
    layer_anchor = b'  <ActionMap name="photomodecamera" isLayer="1">'
    xml = replace_once(xml, layer_anchor, crlf(layer) + layer_anchor, "input layer (menu)")
    put(INPUT_XML_HASH, xml)


# addon_common must stay LAST: each add-on inserts right after the same anchor, so the
# last one inserted ends up first in the startup script.
ADDONS = [addon_houses, addon_cctv, addon_hud, addon_menu, addon_common]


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
