"""Read both editable sources afresh. No UI and no trusted scripts."""
import bpy, json, math
from pathlib import Path
root=Path(__file__).resolve().parents[2]
out=root/'outputs/JiuDou-Visual-V2'
for name in ['jdv_sun','jdv_moon']:
    meta=json.loads((out/(name+'.json')).read_text())
    bpy.ops.wm.open_mainfile(filepath=str(root/'Art/VisualV2'/(name+'.blend')),load_ui=False,use_scripts=False)
    scene=bpy.context.scene
    arm,=[o for o in scene.objects if o.type=='ARMATURE']
    assert len(arm.data.bones)==meta['bones']
    assert arm.animation_data.action
    assert len(scene.timeline_markers)==11
    for clip,begin,end,*_ in meta['clips']:
        assert scene.timeline_markers[clip].frame==round(begin/20)
        for t in [begin,(begin+end)/2,end]:
            scene.frame_set(int(t//20),subframe=(t%20)/20)
            assert all(math.isfinite(v) for b in arm.pose.bones for row in b.matrix for v in row)
    images=set()
    total=0
    for obj in scene.objects:
        if obj.type!='MESH':continue
        mesh=obj.data
        assert any(m.type=='ARMATURE' and m.object==arm for m in obj.modifiers)
        assert all(len(v.groups)==1 for v in mesh.vertices)
        assert mesh.uv_layers.active and len(mesh.uv_layers.active.data)==len(mesh.loops)
        mesh.calc_loop_triangles()
        total+=len(mesh.loop_triangles)
        for mat in mesh.materials:
            for node in mat.node_tree.nodes:
                if node.type=='TEX_IMAGE':
                    assert node.image.packed_file
                    images.add(tuple(node.image.size))
    assert total==meta['triangles'] and images=={(512,512),(1024,1024)}
    print('PASS',name,total,'triangles,',len(arm.data.bones),'bones, UV and packed 1024/512, 11 clips',flush=True)
