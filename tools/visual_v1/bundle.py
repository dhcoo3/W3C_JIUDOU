"""Create versioned art and rollback kits. Changes nothing in the playable project."""
from pathlib import Path
from zipfile import ZipFile,ZIP_DEFLATED
import re,hashlib,struct,json,difflib
from stage import root,assets,stage,models,dependencies,formal,sha
old=stage/'before'
out=root/'outputs/JiuDou-Visual-V1'
report=out/'logs'
P='Build/projects/JiuDou/'
G=P+'scripts/globals/jiudou/gameplay/'
U='Build/vendor/assets/war3mapImage/selectHero/'
ui=[U+'portraits/h0n0.blp']+[U+f'skills/a0n{i}.blp' for i in range(1,5)]
artifacts=json.loads((stage/'promoted.json').read_text())
assert len(artifacts)==41
for f in models():
    for s in dependencies(f):
        final=formal(s)
        assert sha(s)==sha(final)==artifacts[final.relative_to(root).as_posix()]
for k in ui+[U+'portraits/jdv_sun.blp']:
    artifacts[k]=sha(root/k)
for k in artifacts:
    if k.endswith('blp'):
        buf=(root/k).read_bytes()
        assert buf[:4]==b'BLP1'
        pal,alpha,w,h,kind=struct.unpack_from('<5I',buf,4)
        assert kind==(3 if alpha==8 else 5),k
        assert w==h and w in (128,256,512,1024) and pal==1 and alpha in (0,8)
        for i in range(w.bit_length()):
            start=struct.unpack_from('<I',buf,28+4*i)[0]
            length=struct.unpack_from('<I',buf,92+4*i)[0]
            assert start>=1180 and length==(w>>i)**2*(1+alpha//8) and start+length<=len(buf),k
(report/'assets.sha256').write_text(''.join(f'{v}  {k}\n' for k,v in sorted(artifacts.items())),encoding='utf8')
actors=['excelCfg/unit.xlsx',P+'assets/Image.lua']+ui
fx=['generate_lua_config.ps1',G+'rogue/skills/houyi.lua',G+'evolution/main.lua',G+'adventure/disaster.lua',G+'adventure/field.lua','tools/opening_load.lua','tools/test_warnings.lua','tools/test_evolution.lua']
scene=[P+'w3x/map/war3map.'+x for x in ('w3e','shd')]+[G+'adventure/main.lua']
shared=['.gitignore',P+'assets/model.lua','tools/build_opening_test.lua','tools/check_opening_package.lua']
added=[G+'adventure/forest.lua','tools/opening_visual.lua']
orig={k:v for v,k in (s.split('  ',1) for s in (old/'files.sha256').read_text(encoding='utf-8-sig').splitlines())}
for k in actors+fx+scene+shared:
    assert sha(old/k)==orig[k]
for name in ['war3mapUnits.doo','war3map.doo','war3map.w3r','war3map.wpm']:
    k=P+'w3x/map/'+name
    assert sha(root/k)==orig[k]
terrain=stage/'terrain.json'
tiles=json.loads(terrain.read_text())
assert len(tiles['placements'])==62
assert sum(i!=j for i,j in zip(tiles['before'],tiles['after']))==805
assert sum(bool(x) for x in (root/scene[1]).read_bytes())==3073
before,after=[(x/scene[0]).read_bytes() for x in [old,root]]
indices=[k for k,(a,b) in enumerate(zip(before,after)) if a!=b]
assert len(indices)==805 and all((i-97)%7==4 and before[i]>>4==after[i]>>4 for i in indices)
for k in [P+'slk/generated_unit.lua',P+'scripts/globals/config/units.lua']:
    oldlines=(old/k).read_text(encoding='utf-8-sig').splitlines()
    newlines=(root/k).read_text(encoding='utf-8-sig').splitlines()
    changed=[s for s in difflib.ndiff(oldlines,newlines) if s[:2] in ('+ ','- ')]
    assert all(any(t in s for t in ('["file"]','["Art"]','["Missileart_1"]')) for s in changed),changed[:12]
    assert sum('jdv_moon' in s for s in newlines)==20
    print(k,len(changed),'added/removed visual lines only')
def save(name,entries):
    with ZipFile(out/name,'w',compression=ZIP_DEFLATED,compresslevel=6) as z:
        for k,v in sorted(entries.items()):
            z.writestr(k,v if isinstance(v,bytes) else v.read_bytes())
    with ZipFile(out/name) as z:assert z.testzip() is None
    print(name,len(entries),'CRC OK')
sources={k:root/k for k in list(artifacts)+actors+fx+scene+shared+added}
for k in [P+'assets/native_ui.lua',P+'assets/ui/native.json','开发文档/Windows沙盒后台测试.md']:
    sources[k]=root/k
for group in json.loads(sources[P+'assets/ui/native.json'].read_text(encoding='utf-8-sig')):
    for name in group['files']:
        k=P+'assets/ui/'+group['from']+'/'+name
        sources[k]=root/k
for folder in ('Art/VisualV1','tools/visual_v1','tools/sandbox'):
    for path in (root/folder).iterdir():
        if path.is_file() and path.suffix in ['.png','.blend','.json','.cjs','.js','.py','.ps1','.lua','.html','.md','.cs']:
            sources[path.relative_to(root).as_posix()]=path
sources['validation/models.json']=out/'models.json'
sources['validation/terrain.json']=terrain
sources['validation/assets.sha256']=report/'assets.sha256'
save('VisualV1-Source.zip',sources)
bak={}
for name,files in [('Actors',actors),('Effects',fx),('Forest',scene),('Shared',shared)]:
    for k in files:bak[name+'/'+k]=old/k
# Optional overlay when reverting actors alone, preventing V1 sequence indices on native models.
for k in [G+'rogue/skills/houyi.lua',G+'evolution/main.lua',G+'adventure/disaster.lua']:
    text=(root/k).read_text(encoding='utf8')
    bak['NativeAnimation/'+k]=re.sub(r'(?m)^ +if [^\n]*jass\.SetUnitAnimationByIndex.*\n','',text).encode()
bak['before.sha256']=old/'files.sha256'
bak['after.sha256']=''.join(sha(root/k)+'  '+k+'\n' for k in actors+fx+scene+shared+added).encode()
bak['README.md']=root/'tools/visual_v1/README.md'
save('VisualV1-Rollback.zip',bak)
print('PASS 47 assets, BLP mipmaps, 805 tiles, 3073 shadows, original pathing, regions and spawning records')

