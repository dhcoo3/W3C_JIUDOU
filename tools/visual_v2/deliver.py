"""Build a relative-path source archive and verify the files supplied with this V2 candidate."""
from pathlib import Path
from hashlib import sha256
from zipfile import ZipFile, ZIP_DEFLATED
import re,shutil
root=Path(__file__).resolve().parents[2]
out=root/'outputs/JiuDou-Visual-V2'
audit=root/'开发文档/后羿与啸月狼王V2.md'
def digest(path):
    return sha256(path.read_bytes()).hexdigest()
body=audit.read_text(encoding='utf8')
for link in re.findall(r'\]\(([^)]+)\)',body):
    assert (audit.parent/link).exists(),link
for path in out.glob('*.w3x'):
    assert digest(path) in body, path
for run,count in [('6cdb0f67c211',146),('f940520f92ba',126),('20a4c7060049',209)]:
    target=root/'outputs/Visual-Sandbox'/run
    assert (target/'result.txt').read_text().strip()=='DONE'
    assert len(list(target.glob('*.jpg')))==count
    if run=='20a4c7060049':
        assert digest(out/'JiuDou-Visual-V2-Quicklook.w3x') in (target/'guest.log').read_text().lower()
assert len(list((out/'logs').glob('test_*.log')))==19
for name in ['blend','verify','preview','package']:
    assert 'PASS' in (out/(name+'.log')).read_text(encoding='utf-8-sig')
# A local copy uses the output folder as its base for the same links.
def local(match):
    from os.path import relpath
    return ']('+Path(relpath((audit.parent/match[1]).resolve(),out)).as_posix()+')'
(out/'验收记录.md').write_text(re.sub(r'\]\(([^)]+)\)',local,body),encoding='utf8')
deps=[root/'tools/visual_v1'/n for n in ['build.py','stage.py','engine.js']]
src=[p for p in (root/'tools/visual_v2').iterdir() if p.is_file() and p.suffix in ('.cjs','.lua','.py','.html')]
art=[p for p in (root/'Art/VisualV2').iterdir() if p.suffix in ('.blend','.png')]
assets=[p for p in (out/'Build/vendor/assets').rglob('*') if p.suffix in ('.blp','.mdx')]
assert len(art)==6 and len(assets)==8
old=[root/p.relative_to(out) for p in assets]
files=sorted(art+src+deps+assets+old+[audit,root/'Art/VisualV1/portrait.png']+list(out.glob('*.json')))
archive=out/'VisualV2-Source.zip'
with ZipFile(archive,'w',compression=ZIP_DEFLATED,compresslevel=6) as z:
    for f in files:z.write(f,f.relative_to(root).as_posix())
    z.writestr('README.txt','九斗 V2 角色源文件。Art/VisualV2 的 .blend 已内嵌贴图。新版 MDX 和 BLP 在 outputs/JiuDou-Visual-V2/Build 下。根目录 Build 下的八个旧版文件仅供离线对照。请解压到新目录，避免覆盖已有文件。打包和回归需要九斗工程、项目工具和 V1 基线地图。详见开发文档。')
with ZipFile(archive) as z:
    assert not z.testzip()
    for f in files:
        assert z.read(f.relative_to(root).as_posix())==f.read_bytes()
items=sorted(p for p in out.rglob('*') if p.is_file() and p.name!='SHA256SUMS.txt')
(out/'SHA256SUMS.txt').write_text(''.join(digest(p)+'  '+p.relative_to(out).as_posix()+'\n' for p in items),encoding='utf8')
print('PASS',len(files),'source files, two map hashes, 3 sandbox runs, linked evidence and',len(items),'output files')
