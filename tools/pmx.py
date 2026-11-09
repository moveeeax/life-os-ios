"""A minimal PMX 2.x reader: the texture list and the bones.

python3 -I tools/pmx.py textures Ani.pmx   -> one texture path per line
python3 -I tools/pmx.py bones Ani.pmx      -> JSON [{name, parent, pos, grant, physical}]
python3 -I tools/pmx.py names Ani.pmx      -> JSON {PMX name: app name} (see ident)
python3 -I tools/pmx.py rig body.pmx lender.pmx...
                                           -> JSON {physical, bones}: the body's bones with a
                                              rigid body in any of the files, by index, as the
                                              site's springs.ts takes them; and every bone with
                                              its parent and bind position (site frame)

Bone positions are given as three.js's MMDLoader has them (z negated, MMD units),
the frame the site's clips are sampled in.
"""
import json
import re
import struct
import sys

_JAPANESE = re.compile(r'[^\x00-\x7f]')


def ident(name, name_en=''):
    """The name Ani's bones and morphs go by in the app: a Japanese MMD name
    becomes the model's own English name with the spaces dropped (上半身2 is
    UpperBody2, 左腕捩1 is ArmTwist1_L); every name keeps only letters, digits
    and '_' (P1-Skirt_0_0 is P1_Skirt_0_0), as a USD prim name must."""
    if _JAPANESE.search(name) and name_en.strip():
        name = name_en.replace(' ', '')
    return re.sub(r'[^A-Za-z0-9_]', '_', name)


def names(path):
    """{PMX name: app name} for the bones and morphs of a PMX."""
    _, _, bones, _, morphs = read(path)
    return {x['name']: ident(x['name'], x['name_en']) for x in bones + morphs}


class Reader:
    def __init__(self, data):
        self.d, self.p = data, 0

    def take(self, fmt):
        v = struct.unpack_from('<' + fmt, self.d, self.p)
        self.p += struct.calcsize('<' + fmt)
        return v if len(v) > 1 else v[0]

    def skip(self, n):
        self.p += n


def read(path):
    r = Reader(open(path, 'rb').read())
    assert r.d[:4] == b'PMX ', 'not a PMX file'
    r.skip(8)
    n = r.take('B')
    g = list(r.d[r.p:r.p + n]); r.skip(n)
    enc = 'utf-16-le' if g[0] == 0 else 'utf-8'
    adduv, vsize, tsize, msize, bsize = g[1], g[2], g[3], g[4], g[5]
    signed = {1: 'b', 2: 'h', 4: 'i'}
    unsigned = {1: 'B', 2: 'H', 4: 'i'}

    def text():
        n = r.take('i')
        s = r.d[r.p:r.p + n].decode(enc); r.skip(n)
        return s

    def tex(): return r.take(signed[tsize])
    def bone(): return r.take(signed[bsize])

    model = text(); text(); text(); text()
    for _ in range(r.take('i')):
        r.skip(32 + 16 * adduv)
        w = r.take('B')
        r.skip({0: bsize, 1: 2 * bsize + 4, 2: 4 * bsize + 16,
                3: 2 * bsize + 4 + 36, 4: 4 * bsize + 16}[w])
        r.skip(4)
    r.skip(r.take('i') * vsize)
    textures = [text().replace('\\', '/') for _ in range(r.take('i'))]

    materials = []
    for _ in range(r.take('i')):
        name = text(); text()
        diffuse = list(r.take('4f'))
        r.skip(12 + 4)
        ambient = list(r.take('3f'))
        flags = r.take('B')
        r.skip(16 + 4)
        texture, sphere, sphere_mode = tex(), tex(), r.take('B')
        shared = r.take('B')
        toon = r.take('B') if shared else tex()
        text(); r.skip(4)
        # Sphere modes: 0 none, 1 multiply, 2 add, 3 sub-texture.
        materials.append({
            'name': name, 'diffuse': diffuse, 'ambient': ambient,
            'texture': textures[texture] if 0 <= texture < len(textures) else None,
            'sphere': textures[sphere] if 0 <= sphere < len(textures) and sphere_mode in (1, 2) else None,
            'sphereMode': sphere_mode,
            'toon': ('shared', toon) if shared else (textures[toon] if 0 <= toon < len(textures) else None),
            'doubleSided': bool(flags & 1),
        })

    bones = []
    for _ in range(r.take('i')):
        name = text(); name_en = text()
        x, y, z = r.take('3f')
        parent = bone()
        r.skip(4)
        flags = r.take('H')
        bone() if flags & 0x1 else r.skip(12)
        grant = None
        if flags & 0x300:
            src, ratio = bone(), r.take('f')
            if flags & 0x100: grant = {'from': src, 'ratio': ratio}
        if flags & 0x400: r.skip(12)
        if flags & 0x800: r.skip(24)
        if flags & 0x2000: r.skip(4)
        if flags & 0x20:
            bone(); r.skip(8)
            for _ in range(r.take('i')):
                bone()
                if r.take('B'): r.skip(24)
        bones.append({'name': name, 'name_en': name_en, 'parent': parent, 'pos': [x, y, -z], 'grant': grant})

    morph_size, rigid_size = g[6], g[7]
    morphs = []
    for _ in range(r.take('i')):
        morph_name, morph_en = text(), text()
        morphs.append({'name': morph_name, 'name_en': morph_en})
        r.skip(1)
        kind = r.take('B')
        item = {0: morph_size + 4, 1: vsize + 12, 2: bsize + 28, 8: msize + 113,
                9: morph_size + 4, 10: rigid_size + 25}.get(kind, vsize + 16)
        r.skip(r.take('i') * item)
    for _ in range(r.take('i')):
        text(); text(); r.skip(1)
        for _ in range(r.take('i')):
            r.skip(bsize if r.take('B') == 0 else morph_size)

    # Bones with a physics rigid body (mode 1 or 2): the ones the author let move.
    physical = []
    for _ in range(r.take('i')):
        text(); text()
        b = bone()
        r.skip(1 + 2 + 1 + 36 + 20)
        if r.take('B') != 0 and 0 <= b < len(bones):
            physical.append(bones[b]['name'])
    for b in bones:
        b['physical'] = b['name'] in physical
    return model, textures, bones, materials, morphs


if __name__ == '__main__':
    what, path = sys.argv[1:3]
    model, textures, bones, materials, morphs = read(path)
    if what == 'names':
        json.dump(names(path), sys.stdout, ensure_ascii=False)
    elif what == 'rig':
        moving = {i for i, b in enumerate(bones) if b['physical']}
        for lender in sys.argv[3:]:
            moving |= {i for i, b in enumerate(read(lender)[2]) if b['physical']}
        app = [ident(b['name'], b['name_en']) for b in bones]
        json.dump({'physical': [app[i] for i in sorted(moving)],
                   'bones': [{'name': app[i], 'parent': b['parent'], 'pos': b['pos']} for i, b in enumerate(bones)]},
                  sys.stdout, ensure_ascii=False)
    elif what == 'morphs':
        json.dump(morphs, sys.stdout, ensure_ascii=False)
    elif what == 'materials':
        json.dump(materials, sys.stdout, ensure_ascii=False)
    elif what == 'textures':
        print('model:', model, file=sys.stderr)
        print('\n'.join(textures))
    else:
        json.dump(bones, sys.stdout, ensure_ascii=False)
