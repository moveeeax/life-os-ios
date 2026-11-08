import bpy, sys, addon_utils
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

if clothes:
    body_arm = arm[0]
    before = set(bpy.data.objects)
    bpy.ops.mmd_tools.import_model(filepath=clothes, scale=0.08, types={'MESH','ARMATURE'}, log_level='WARNING', rename_bones=False)
    new = [o for o in bpy.data.objects if o not in before]
    for m in [o for o in new if o.type == 'MESH']:
        drop_faces(m, lambda mat: not mat or mat.name.split('.')[0] not in KEEP)
        m.shape_key_clear()
        mw = m.matrix_world.copy()
        m.parent = body_arm; m.matrix_world = mw
        for mod in m.modifiers:
            if mod.type == 'ARMATURE': mod.object = body_arm
        missing = [g.name for g in m.vertex_groups if g.name not in body_arm.data.bones]
        print('clothes', m.name, len(m.data.vertices), 'materials', len(m.data.materials),
              'groups without a body bone', len(missing))
    for o in new:
        if o.type != 'MESH': bpy.data.objects.remove(o)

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
        if img.depth == 32: nt.links.new(t.outputs['Alpha'], bs.inputs['Alpha'])
    nt.links.new(bs.outputs['BSDF'], out.inputs['Surface'])
    print('material', mat.name, 'tex', img.name if img else None, 'alpha', round(dc[3],2))
# The body's own lingerie is never shown: she wears the dress over it.
drop_faces(meshes[0], lambda mat: mat and mat.name == 'Lingerie')
print('lingerie removed, vertices', len(meshes[0].data.vertices))

bpy.ops.wm.usd_export(filepath=dst, export_animation=False, export_armatures=True,
    export_shapekeys=True, export_materials=True, export_textures_mode='NEW', relative_paths=True,
    selected_objects_only=False,
    convert_orientation=True, export_global_forward_selection='NEGATIVE_Z', export_global_up_selection='Y')
print('exported', dst)
