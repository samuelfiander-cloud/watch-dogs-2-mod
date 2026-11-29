#!/usr/bin/env python3
"""Check a build: python mod/tests/verify_build.py <orig.fat> <orig.dat> <build dir>
Needs `pip install lupa` for the Lua compile checks."""
import os, sys, xml.dom.minidom
sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "..", "tools"))
from wd2fat import read_fat, name_hash
from fcb import parse as fcb_parse, serialize as fcb_serialize

fat0, dat0, out = sys.argv[1:4]
_, old = read_fat(fat0); _, new = read_fat(os.path.join(out, "addon.fat"))
o = {e["hash"]: e for e in old}; n = {e["hash"]: e for e in new}
base = os.path.getsize(dat0)
d0 = open(dat0, "rb"); add = open(os.path.join(out, "addon.bin"), "rb").read()

def rd_old(e): d0.seek(e["offset"]); return d0.read(e["csize"])
def rd_new(e):
    if e["offset"] >= base: return add[e["offset"] - base: e["offset"] - base + e["csize"]]
    d0.seek(e["offset"]); return d0.read(e["csize"])

assert set(o) <= set(n), "entries lost"
changed = [h for h in n if h not in o or rd_old(o[h]) != rd_new(n[h])]
assert all(n[h]["offset"] >= base for h in changed), "changed file points into old data"
assert max(e["offset"] + e["csize"] for e in new) == base + len(add), "addon size mismatch"
print(f"{len(new)} entries, {len(changed)} changed/new: " + ", ".join(f"{h:016X}" for h in changed))
ok = True
try:
    import lupa.luajit21 as lj
    chk = lj.LuaRuntime().eval("function(s,n) local f,e=loadstring(s,n); if f then return 'OK' end return e end")
except ImportError:
    chk = None; print("(lupa not installed: skipping Lua compile)")
for h in changed:
    b = rd_new(n[h])
    if b[:1] == b"<":
        xml.dom.minidom.parseString(b); print(f"  {h:016X} XML OK")
    elif b.find(b"nbCF") in (0, 20):
        off = b.find(b"nbCF")
        root, end = fcb_parse(b, off)
        good = end == len(b) and fcb_serialize(root) == b[off:]
        print(f"  {h:016X} binary object (FCB) {'OK' if good else 'BAD'}"); ok &= good
    elif chk:
        # WD2's Lua accepts "\/" in strings, stock Lua 5.1 does not
        r = chk(b.decode("latin-1").replace("\\/", "/"), f"{h:016X}")
        print(f"  {h:016X} Lua {r}"); ok &= (r == "OK")
sys.exit(0 if ok else 1)
