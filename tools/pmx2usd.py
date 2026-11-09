import bpy, os, re, sys, addon_utils
args = sys.argv[sys.argv.index('--')+1:]
src, dst = args[:2]
clothes = args[2] if len(args) > 2 else None
# The dress (outfit p1) and what is worn with every outfit, as on the site
# (life-os-cpp, frontend/src/pages/now/ani/engine.ts: P1, SHARED).
KEEP = ['P1-BackBow', 'P1-TopCloth', 'P1-Vest', 'P1-Vest-Metal', 'P1-UnderPants',
        'P1-InnerSkirt', 'P1-OutSkirt', 'Shared-Glove',
        'Shared-Socks-Lace', 'Shared-Collar', 'Shared-Boots', 'Hair-Band']
bpy.ops.wm.read_factory_settings(use_empty=True)
for m in addon_utils.modules():
    if 'mmd_tools' in m.__name__:
        addon_utils.enable(m.__name__, default_set=True); print('enabled', m.__name__)
bpy.ops.mmd_tools.import_model(filepath=src, scale=0.08, types={'MESH','ARMATURE','MORPHS'}, log_level='WARNING', rename_bones=False)
arm = [o for o in bpy.data.objects if o.type=='ARMATURE']
meshes = [o for o in bpy.data.objects if o.type=='MESH']
print('armatures', [(a.name, len(a.data.bones)) for a in arm])
for m in meshes:
    sk = m.data.shape_keys
    print('mesh', m.name, len(m.data.vertices), 'shapekeys', len(sk.key_blocks) if sk else 0)
import bmesh

def drop_faces(m, unwanted):
    idx = [i for i, ms in enumerate(m.material_slots) if unwanted(ms.material)]
    if not idx: return
    bm = bmesh.new(); bm.from_mesh(m.data)
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.material_index in idx], context='FACES')
    bm.to_mesh(m.data); bm.free()
    for i in reversed(idx): m.data.materials.pop(index=i)

_alpha = {}


def has_alpha(img):
    if img.name not in _alpha:
        _alpha[img.name] = min(img.pixels[3::4]) < 0.999
    return _alpha[img.name]


LACE = ['P1-InnerSkirt', 'P1-UnderPants', 'Shared-Socks-Lace']
MMD = 0.08  # metres a model unit, the import scale


def hug_lace(cloth, body):
    """The site's hugLace (life-os-cpp, engine.ts): lace made for the first model
    sinks into the v2 skin in places and stands off it in others. Each lace vertex
    goes to the nearest point of the v2 skin, 0.03 units out along its normal
    plus a twentieth of any depth it stood off, and takes the bone weights the
    skin has there (its triangle's three vertices blended by barycentric weight,
    the four strongest bones kept)."""
    from mathutils import Vector
    from mathutils.bvhtree import BVHTree
    from mathutils.geometry import barycentric_transform

    skin = {i for i, ms in enumerate(body.material_slots) if ms.material and ms.material.name == 'Body_Skin'}
    bw = body.matrix_world
    verts = [bw @ v.co for v in body.data.vertices]
    tris = [list(p.vertices) for p in body.data.polygons if p.material_index in skin and len(p.vertices) == 3]
    tree = BVHTree.FromPolygons(verts, tris)
    normals = [(bw.to_3x3() @ v.normal).normalized() for v in body.data.vertices]
    bgroups = {g.index: g.name for g in body.vertex_groups}
    bweights = [{bgroups[e.group]: e.weight for e in v.groups if e.weight > 0} for v in body.data.vertices]

    lace = {i for i, ms in enumerate(cloth.material_slots)
            if ms.material and ms.material.name.split('.')[0] in LACE}
    targets = {v for p in cloth.data.polygons if p.material_index in lace for v in p.vertices}
    cw = cloth.matrix_world
    inv = cw.inverted()
    groups = {}

    def group(name):
        if name not in groups:
            groups[name] = cloth.vertex_groups.get(name) or cloth.vertex_groups.new(name=name)
        return groups[name]

    moved = 0
    for vi in targets:
        v = cloth.data.vertices[vi]
        p = cw @ v.co
        sp, _, ti, _ = tree.find_nearest(p)
        if sp is None:
            continue
        a, b, c = (verts[k] for k in tris[ti])
        # Barycentric weights of sp in its triangle: sp carried onto the unit triangle.
        w = barycentric_transform(sp, a, b, c, Vector((1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1)))
        sn = (normals[tris[ti][0]] * w.x + normals[tris[ti][1]] * w.y + normals[tris[ti][2]] * w.z).normalized()
        depth = (p - sp).dot(sn)
        want = (0.03 + max(0, depth / MMD - 0.03) * 0.05) * MMD
        v.co = inv @ (sp + sn * want)
        blend = {}
        for k, share in zip(tris[ti], (w.x, w.y, w.z)):
            for bone, wt in bweights[k].items():
                blend[bone] = blend.get(bone, 0) + wt * share
        top = sorted(blend.items(), key=lambda kv: -kv[1])[:4]
        total = sum(wt for _, wt in top) or 1
        for g in list(v.groups):
            cloth.vertex_groups[g.group].remove([vi])
        for bone, wt in top:
            group(bone).add([vi], wt / total, 'REPLACE')
        moved += 1
    print('lace hugged', moved, 'vertices of', len(targets))


def by_index(body_pmx, cloth_pmx):
    """Cloth bone name -> body bone name, by index: the site binds the dress to
    the body skeleton as it is (same 628 bones in the same order), and four of
    them are named differently (tit_L is Breast_L, buttocks_L is Buttock_L)."""
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import pmx
    body_bones, cloth_bones = pmx.read(body_pmx)[2], pmx.read(cloth_pmx)[2]
    return {c['name']: b['name'] for b, c in zip(body_bones, cloth_bones) if b['name'] != c['name']}


COVER = ['P1-TopCloth', 'P1-Vest']


def hide_covered_skin(body, cloth, out=0.08, back=0.04, rings=2, sink=0.012):
    """The v2 body is fuller at the chest, shoulders and armpits than the body
    the dress was made for, so its skin comes through the bodice and the
    sleeves as the arms move. The first model hid its own skin under the dress
    (its BodySkin-Chest(Hide) material); this does the same for v2.

    A skin vertex is covered when the bodice, the corset or a sleeve lies within
    `out` metres along its normal (or `back` metres under it, for cloth already
    sunk in). Skin goes only where it is covered `rings` rings deep, so the gaps
    between sleeve and bodice keep skin behind them; covered skin that stays is
    sunk `sink` metres along its normal (in every shape key), out of the
    cloth's way. The skirt is left out: skin shows under it."""
    import bmesh
    from mathutils.bvhtree import BVHTree

    cw = cloth.matrix_world
    covered_mats = {i for i, ms in enumerate(cloth.material_slots)
                    if ms.material and ms.material.name.split('.')[0] in COVER}
    cverts = [cw @ v.co for v in cloth.data.vertices]
    ctris = [list(p.vertices) for p in cloth.data.polygons if p.material_index in covered_mats]
    tree = BVHTree.FromPolygons(cverts, ctris)

    skin = {i for i, ms in enumerate(body.material_slots) if ms.material and ms.material.name == 'Body_Skin'}
    skin_verts = {v for p in body.data.polygons if p.material_index in skin for v in p.vertices}
    bw = body.matrix_world
    n3 = bw.to_3x3()
    covered = set()
    for v in body.data.vertices:
        if v.index not in skin_verts:
            continue
        p, n = bw @ v.co, (n3 @ v.normal).normalized()
        if tree.ray_cast(p, n, out)[0] is not None or tree.ray_cast(p, -n, back)[0] is not None:
            covered.add(v.index)

    neighbours = {i: set() for i in skin_verts}
    for e in body.data.edges:
        a, b = e.vertices
        if a in neighbours and b in neighbours:
            neighbours[a].add(b)
            neighbours[b].add(a)
    deep = set(covered)
    for _ in range(rings):
        deep = {v for v in deep if neighbours[v] <= deep}

    # Sink the covered skin that stays, the same in every shape key.
    inv = n3.inverted()
    keys = body.data.shape_keys.key_blocks if body.data.shape_keys else []
    for i in covered - deep:
        v = body.data.vertices[i]
        delta = inv @ ((n3 @ v.normal).normalized() * -sink)
        v.co += delta
        for k in keys:
            k.data[i].co += delta

    bm = bmesh.new()
    bm.from_mesh(body.data)
    gone = [f for f in bm.faces if f.material_index in skin and all(v.index in deep for v in f.verts)]
    bmesh.ops.delete(bm, geom=gone, context='FACES_ONLY')
    bm.to_mesh(body.data)
    bm.free()
    print('skin under the dress:', len(covered), 'vertices covered,', len(covered - deep), 'sunk,',
          len(gone), 'triangles hidden')

if clothes:
    body_arm = arm[0]
    rename = by_index(src, clothes)
    before = set(bpy.data.objects)
    bpy.ops.mmd_tools.import_model(filepath=clothes, scale=0.08, types={'MESH','ARMATURE'}, log_level='WARNING', rename_bones=False)
    new = [o for o in bpy.data.objects if o not in before]
    for m in [o for o in new if o.type == 'MESH']:
        drop_faces(m, lambda mat: not mat or mat.name.split('.')[0] not in KEEP)
        m.shape_key_clear()
        for g in m.vertex_groups:
            if g.name in rename:
                g.name = rename[g.name]
        mw = m.matrix_world.copy()
        m.parent = body_arm; m.matrix_world = mw
        for mod in m.modifiers:
            if mod.type == 'ARMATURE': mod.object = body_arm
        missing = [g.name for g in m.vertex_groups if g.name not in body_arm.data.bones]
        print('clothes', m.name, len(m.data.vertices), 'materials', len(m.data.materials),
              'renamed by index', len(rename), 'groups without a body bone', missing)
    cloth_meshes = [o for o in new if o.type == 'MESH']
    for o in new:
        if o.type != 'MESH': bpy.data.objects.remove(o)
    for m in cloth_meshes:
        hug_lace(m, meshes[0])
        hide_covered_skin(meshes[0], m)

for mat in bpy.data.materials:
    if not mat.use_nodes: continue
    nt = mat.node_tree
    tex = next((n for n in nt.nodes if n.type=='TEX_IMAGE' and n.name=='mmd_base_tex' and n.image), None)
    img = tex.image if tex else None
    dc = tuple(mat.mmd_material.diffuse_color) + (mat.mmd_material.alpha,)
    nt.nodes.clear()
    out = nt.nodes.new('ShaderNodeOutputMaterial'); bs = nt.nodes.new('ShaderNodeBsdfPrincipled')
    bs.inputs['Roughness'].default_value = 0.9
    bs.inputs['Base Color'].default_value = dc[:3] + (1,)
    bs.inputs['Alpha'].default_value = dc[3]
    if img:
        t = nt.nodes.new('ShaderNodeTexImage'); t.image = img
        nt.links.new(t.outputs['Color'], bs.inputs['Base Color'])
        # Only a texture with see-through pixels makes the material blended: every
        # texture here is RGBA, and an opaque one wired to alpha made skin and
        # hair blended too, drawn out of order behind the lace.
        if img.depth == 32 and has_alpha(img):
            nt.links.new(t.outputs['Alpha'], bs.inputs['Alpha'])
    nt.links.new(bs.outputs['BSDF'], out.inputs['Surface'])
    print('material', mat.name, 'tex', img.name if img else None, 'alpha', round(dc[3],2))
# The body's own lingerie is never shown: she wears the dress over it.
drop_faces(meshes[0], lambda mat: mat and mat.name == 'Lingerie')
print('lingerie removed, vertices', len(meshes[0].data.vertices))

# The app's names (tools/pmx.py ident): English for the Japanese MMD names,
# letters, digits and '_' only. Renaming a bone renames the vertex groups
# that follow it, in the body and the dress alike.
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import pmx as _pmx
app = _pmx.names(src)
helper = re.compile(r'^(_dummy_|_shadow_)(.+)$')


def app_name(name):
    m = helper.match(name)
    if m:
        return m.group(1) + app.get(m.group(2), _pmx.ident(m.group(2)))
    return app.get(name, _pmx.ident(name))


for b in arm[0].data.bones:
    b.name = app_name(b.name)
for m in [o for o in bpy.data.objects if o.type == 'MESH']:
    for g in m.vertex_groups:
        if not m.parent or g.name not in m.parent.data.bones:
            g.name = app_name(g.name)
    if m.data.shape_keys:
        for k in m.data.shape_keys.key_blocks[1:]:
            k.name = app_name(k.name)
    bones = m.parent.data.bones if m.parent and m.parent.type == 'ARMATURE' else []
    stray = [g.name for g in m.vertex_groups if bones and g.name not in bones and not g.name.startswith('mmd_')]
    print('names', m.name, 'groups without a bone', stray,
          'non-ascii', [n for n in [g.name for g in m.vertex_groups] +
                        ([k.name for k in m.data.shape_keys.key_blocks] if m.data.shape_keys else [])
                        if re.search(r'[^\x00-\x7f]', n)])

bpy.ops.wm.usd_export(filepath=dst, export_animation=False, export_armatures=True,
    export_shapekeys=True, export_materials=True, export_textures_mode='NEW', relative_paths=True,
    selected_objects_only=False,
    convert_orientation=True, export_global_forward_selection='NEGATIVE_Z', export_global_up_selection='Y')
print('exported', dst)
