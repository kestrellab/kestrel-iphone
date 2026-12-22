"""Streams in Apple's LZ4 framing as Kestrel for Windows writes them (AppleLz4.cs): blocks of any size, packed ("bv41") or
plain ("bv4-"). Usage: make.py <folder>   writes <name>.packed and <name>.raw"""
import os, struct, sys, random
import lz4.block
random.seed(5)
M = 1 << 20
def stream(data, size, plain=False):
    out = b""
    for i in range(0, len(data), size):
        block = data[i:i + size]
        packed = lz4.block.compress(block, store_size=False)
        if plain or len(packed) >= len(block): out += b"bv4-" + struct.pack("<I", len(block)) + block
        else: out += b"bv41" + struct.pack("<II", len(block), len(packed)) + packed
    return out + b"bv4$"
noise = random.randbytes(17 * M + 700000)
text = b"".join(b"%d squares %d\n" % (i, i * i) for i in range(900000))
# A 3DS state: packed already, so nearly every block is plain, between two that aren't.
state = text[:M] + noise[:16 * M] + text[:700000]
cases = {}
for name, size in (("64k", 1 << 16), ("256k", 1 << 18), ("1m", M)):
    cases["text-" + name] = (text, size)
    cases["noise-" + name] = (noise, size)
    cases["state-" + name] = (state, size)
for name, (data, size) in cases.items():
    open(os.path.join(sys.argv[1], name + ".packed"), "wb").write(stream(data, size))
    open(os.path.join(sys.argv[1], name + ".raw"), "wb").write(data)
