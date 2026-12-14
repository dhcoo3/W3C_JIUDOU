"""Verify saved source, not the in-memory build. No editor window or file writes."""
import bpy,json
from pathlib import Path
root=Path(__file__).resolve().parents[2]
out=root/'outputs/JiuDou-Visual-V1'
manifest=json.loads((out/'models.json').read_text(encoding='utf8'))
for name in ('jdv_sun','jdv_moon','jdv_fern','jdv_ruin','jdv_stone'):
    spec=next(s for s in manifest if s['name']==name)
    bpy.ops.wm.open_mainfile(filepath=str(root/'Art/VisualV1'/(name+'.blend')),load_ui=False,use_scripts=False)
    scene=bpy.context.scene
    rig,=[o for o in scene.objects if o.type=='ARMATURE']
    meshes=[o for o in scene.objects if o.type=='MESH']
    assert len(rig.data.bones)==spec['bones']
    assert sorted(m.name for m in scene.timeline_markers)==sorted(s[0] for s in spec['animations'])
    assert sum(len(m.data.loop_triangles) for m in meshes)==spec['tris']
    assert all(len(m.data.uv_layers)>0 and m.find_armature()==rig for m in meshes)
    images=[i for i in bpy.data.images if i.packed_file]
    assert sorted(i.size[0] for i in images)==[512,1024]
    if name in ('jdv_sun','jdv_moon'):
        assert rig.animation_data.action
        for _,a,b in spec['animations']:
            for t in (a,(a+b)/2,b):
                scene.frame_set(round(t/20))
                assert all(all(abs(x)<1000 for x in v) for obj in meshes for v in obj.bound_box)
    print('PASS',name,len(scene.timeline_markers),'clips',spec['tris'],'triangles, UV, armature, packed images')

