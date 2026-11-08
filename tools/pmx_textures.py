import struct, sys
d = open(sys.argv[1], 'rb').read()
assert d[:4] == b'PMX ', d[:4]
p = 8
n = d[p]; p += 1
g = list(d[p:p+n]); p += n
enc = 'utf-16-le' if g[0] == 0 else 'utf-8'
adduv, vi = g[1], g[2]
def text():
    global p
    l, = struct.unpack_from('<i', d, p); p += 4
    s = d[p:p+l].decode(enc); p += l; return s
name = text(); text(); text(); text()
nv, = struct.unpack_from('<i', d, p); p += 4
for _ in range(nv):
    p += 32 + 16*adduv
    w = d[p]; p += 1
    p += {0: vi, 1: 2*vi+4, 2: 4*vi+16, 3: 2*vi+4+36, 4: 4*vi+16}[w]
    p += 4
nf, = struct.unpack_from('<i', d, p); p += 4 + nf*vi
nt, = struct.unpack_from('<i', d, p); p += 4
print('model:', name, 'vertices:', nv, 'faces:', nf//3, file=sys.stderr)
for _ in range(nt): print(text().replace('\\', '/'))
