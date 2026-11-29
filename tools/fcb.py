#!/usr/bin/env python3
"""Minimal reader/writer for Dunia/Disrupt binary object files ('nbCF', version 3).
Format reference: Gibbed.Disrupt BinaryObjectFile/BinaryObject (zlib license)."""
import struct, zlib

MAGIC = 0x4643626E


def name_hash(s: str) -> int:
    return zlib.crc32(s.encode("latin-1")) & 0xFFFFFFFF


class Node:
    def __init__(self, h=0):
        self.hash = h
        self.fields = []      # list of [hash, bytes]
        self.children = []

    def field(self, h):
        for f in self.fields:
            if f[0] == h:
                return f
        return None

    def walk(self, depth=0):
        yield self, depth
        for c in self.children:
            yield from c.walk(depth + 1)


def _count(b, o):
    v = b[o]
    if v < 0xFE:
        return v, False, o + 1
    return struct.unpack_from("<I", b, o + 1)[0], v != 0xFF, o + 5


def _parse_node(b, o, pointers):
    start = o
    n, is_off, o = _count(b, o)
    if is_off:
        return pointers[n], o
    node = Node()
    pointers.append(node)
    node.hash = struct.unpack_from("<I", b, o)[0]; o += 4
    vc, is_off, o = _count(b, o)
    assert not is_off
    for _ in range(vc):
        fh = struct.unpack_from("<I", b, o)[0]; o += 4
        pos = o
        size, is_off, o = _count(b, o)
        if is_off:
            p = pos - size
            size2, _, p2 = _count(b, p)
            val = b[p2:p2 + size2]
        else:
            val = b[o:o + size]; o += size
        node.fields.append([fh, bytes(val)])
    for _ in range(n):
        child, o = _parse_node(b, o, pointers)
        node.children.append(child)
    return node, o


def parse(b: bytes, offset=0):
    magic, ver, flags, objs, vals = struct.unpack_from("<IHHII", b, offset)
    assert magic == MAGIC and ver == 3 and flags == 0, "not an FCB v3"
    root, end = _parse_node(b, offset + 16, [])
    return root, end


def _wcount(out, v):
    if v >= 0xFE:
        out += b"\xff" + struct.pack("<I", v)
    else:
        out.append(v)


def serialize(root: Node) -> bytes:
    body = bytearray(); counts = [0, 0]

    def wnode(n):
        counts[0] += 1
        _wcount(body, len(n.children))
        body.extend(struct.pack("<I", n.hash))
        _wcount(body, len(n.fields))
        for fh, val in n.fields:
            counts[1] += 1
            body.extend(struct.pack("<I", fh))
            _wcount(body, len(val))
            body.extend(val)
        for c in n.children:
            wnode(c)
    wnode(root)
    # the object count in the header does not include the root object
    return struct.pack("<IHHII", MAGIC, 3, 0, counts[0] - 1, counts[1]) + bytes(body)
