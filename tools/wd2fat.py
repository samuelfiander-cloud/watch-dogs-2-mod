#!/usr/bin/env python3
"""Watch Dogs 2 FAT/DAT (FAT5 v11, uncompressed) unpacker / repacker.

Format reference: Gibbed.Disrupt by Rick Gibbed (zlib license).
Files are identified only by a name hash; see name_hash().

Usage:
  wd2fat.py unpack <in.fat> <in.dat> <outdir> [names.txt]
  wd2fat.py pack   <srcdir> <out.fat> <out.dat>

Unpacked files whose real name is known go to <outdir>/<real\\path>;
unknown ones go to <outdir>/__unknown/<HASH16>.<ext>.  When packing,
files under __unknown keep the hash from their file name, and every
other file is hashed from its relative path.
"""
import os, struct, sys

FNV_OFF, FNV_PRIME, M64 = 0xCBF29CE484222325, 0x100000001B3, (1 << 64) - 1
MAGIC = 0x46415435  # 'FAT5'


def name_hash(path: str) -> int:
    """FNV-1 64 of the lowercased backslash path, top 3 bits forced to 101."""
    h = FNV_OFF
    for ch in path.replace("/", "\\").lower():
        h = ((h * FNV_PRIME) & M64) ^ ord(ch)
    return (h & 0x1FFFFFFFFFFFFFFF) | 0xA000000000000000


def read_fat(path):
    data = open(path, "rb").read()
    magic, version, flags, arch_hash = struct.unpack_from("<IiIQ", data, 0)
    if magic != MAGIC or version != 11:
        raise ValueError("not a WD2 FAT5 v11 file")
    dep_count, count = struct.unpack_from("<II", data, 20)
    if dep_count:
        raise ValueError("dependencies not supported")
    off, entries = 28, []
    for _ in range(count):
        a, b, c, d = struct.unpack_from("<QIII", data, off)
        off += 20
        entries.append({"hash": a, "csize": b & 0x3FFFFFFF,
                        "offset": (c << 2) | ((b >> 30) & 3),
                        "usize": (d >> 2) & 0x3FFFFFFF, "scheme": d & 3})
    if any(e["scheme"] for e in entries):
        raise ValueError("compressed entries not supported")
    return {"version": version, "flags": flags, "archive_hash": arch_hash,
            "trailer": data[off:]}, entries


def write_fat(path, header, entries):
    out = bytearray(struct.pack("<IiIQII", MAGIC, header["version"], header["flags"],
                                header["archive_hash"], 0, len(entries)))
    for e in entries:
        o, size = e["offset"], e["csize"]
        if size >= 1 << 30 or o >= 1 << 34:
            raise ValueError("entry too large for FAT v11")
        b = (size & 0x3FFFFFFF) | ((o & 3) << 30)
        out += struct.pack("<QIII", e["hash"], b, (o >> 2) & 0xFFFFFFFF, e.get("usize", 0) << 2)
    out += header.get("trailer", b"")
    open(path, "wb").write(out)


def sniff_ext(b: bytes) -> str:
    if b[:4] == b"nbCF": return "fcb"
    if b[:4] == b"TBX\x00": return "xbt"
    if b[:1] == b"<": return "xml"
    if b and all(c in b"\t\r\n" or 32 <= c < 127 for c in b[:2048]): return "lua"
    return "bin"


def unpack(fat, dat, outdir, names_file=None):
    header, entries = read_fat(fat)
    names = {}
    if names_file:
        for n in open(names_file, encoding="latin-1").read().split():
            names[name_hash(n)] = n
    order = []
    with open(dat, "rb") as f:
        for e in sorted(entries, key=lambda e: e["offset"]):
            f.seek(e["offset"]); b = f.read(e["csize"])
            if e["hash"] in names:
                rel = names[e["hash"]].replace("\\", os.sep)
            else:
                rel = os.path.join("__unknown", f"{e['hash']:016X}.{sniff_ext(b)}")
            p = os.path.join(outdir, rel)
            os.makedirs(os.path.dirname(p), exist_ok=True)
            open(p, "wb").write(b)
            order.append(f"{e['hash']:016X}")
    # remember header and original layout order so repacks stay faithful
    with open(os.path.join(outdir, "__archive.txt"), "w") as m:
        m.write(f"flags {header['flags']}\narchive_hash {header['archive_hash']}\n"
                f"trailer {header['trailer'].hex()}\n")
        m.write("order " + " ".join(order) + "\n")
        m.write("fatorder " + " ".join(f"{e['hash']:016X}" for e in entries) + "\n")
    print(f"unpacked {len(entries)} files ({len(names)} names known) to {outdir}")


def collect(srcdir):
    files = {}
    for root, _, fs in os.walk(srcdir):
        for fn in fs:
            full = os.path.join(root, fn)
            rel = os.path.relpath(full, srcdir).replace(os.sep, "\\")
            if rel == "__archive.txt":
                continue
            if rel.lower().startswith("__unknown\\"):
                h = int(fn.split(".")[0], 16)
            else:
                h = name_hash(rel)
            if h in files:
                raise ValueError(f"hash collision: {rel} vs {files[h]}")
            files[h] = full
    return files


def pack(srcdir, fat, dat):
    meta = {"flags": "0", "archive_hash": str(M64), "trailer": "", "order": "", "fatorder": ""}
    mp = os.path.join(srcdir, "__archive.txt")
    if os.path.exists(mp):
        for line in open(mp):
            k, _, v = line.rstrip("\n").partition(" ")
            meta[k] = v
    files = collect(srcdir)
    rank = {int(h, 16): i for i, h in enumerate(meta["order"].split())}
    frank = {int(h, 16): i for i, h in enumerate(meta["fatorder"].split())}
    big = len(rank) + 1
    layout = sorted(files, key=lambda h: (rank.get(h, big), h))
    entries = []
    with open(dat, "wb") as out:
        for h in layout:
            b = open(files[h], "rb").read()
            entries.append({"hash": h, "offset": out.tell(), "csize": len(b), "usize": 0})
            out.write(b)
    entries.sort(key=lambda e: (frank.get(e["hash"], big), e["hash"]))
    header = {"version": 11, "flags": int(meta["flags"]),
              "archive_hash": int(meta["archive_hash"]), "trailer": bytes.fromhex(meta["trailer"])}
    write_fat(fat, header, entries)
    new = [h for h in files if h not in rank]
    print(f"packed {len(entries)} files ({len(new)} new) into {fat} / {dat}")


if __name__ == "__main__":
    a = sys.argv[1:]
    if a[:1] == ["unpack"] and len(a) in (4, 5):
        unpack(*a[1:])
    elif a[:1] == ["pack"] and len(a) == 4:
        pack(*a[1:])
    else:
        print(__doc__); sys.exit(1)
