"""每个 New 模型独立建图及回读，全部通过后才允许同步正式资源。"""
from pathlib import Path
from shutil import copy2
from subprocess import run,PIPE,STDOUT
import hashlib,sys,re,json,struct
root=Path(__file__).resolve().parents[2]
B=root/'Build'
assets=B/'vendor/assets'
stage=root/'.codex_tmp/war3-model-import-visual-v1'
def sha(p): return hashlib.sha256(p.read_bytes()).hexdigest()
def models():
    return sorted((assets/'war3mapModelNew').glob('jdv_*.mdx'))
def dependencies(p):
    data=p.read_bytes()
    assert data[:8]==b'MDLXVERS' and struct.unpack_from('<I',data,12)[0]==800
    files=[assets/'war3mapTexturesNew'/s.decode() for s in sorted(set(re.findall(rb'war3mapTextures\\([\w]+\.blp)',data)))]
    assert files and all(x.read_bytes()[:4]==b'BLP1' for x in files),p
    return [p]+files
def formal(p):
    if p.suffix=='.blp':return assets/'war3mapTextures'/p.name
    return assets/'war3mapModel'/('unit' if p.stem.removesuffix('_Portrait') in ('jdv_sun','jdv_moon') else 'effect')/p.name
def preview(p):
    files=dependencies(p)
    # A changed atlas requires a new unpack destination even if the MDX did not change.
    key=hashlib.sha256(''.join(map(sha,files)).encode()).hexdigest()[:16]
    d=stage/'preview'/p.stem/key
    for dep in files:
        dest=d/'vendor/assets'/dep.parent.name/dep.name
        dest.parent.mkdir(parents=True,exist_ok=True)
        copy2(dep,dest)
    for folder in ['library','offline']:(d/folder).mkdir(parents=True,exist_ok=True)
    assert not list((d/'offline').iterdir())
    war=re.search(r'(?m)^war3:.*', (B/'env.yaml').read_text(encoding='utf-8-sig')).group()
    (d/'env.yaml').write_text(f'''{war}
pwd: "."
we: "offline"
weConfig: "{B.as_posix()}/vendor/KKWE/bin/YDWEConfig.exe"
w3x2lni: "{B.as_posix()}/vendor/w3x2lni"
assets: "vendor/assets"
''',encoding='utf-8')
    def call(log,args):
        proc=run(args,cwd=d,stdout=PIPE,stderr=STDOUT,timeout=80)
        (d/log).write_bytes(proc.stdout)
        return proc.stdout.decode('utf8','replace')
    # A repeated run can reuse the verified package only after comparing every input.
    dest=d/'check'
    old=[dest/s.parent.name.removesuffix('New')/s.name for s in files]
    if all(x.exists() and sha(x)==sha(y) for x,y in zip(old,files)):
        print(p.stem,'verified cached bytes',flush=True)
        return
    out=call('build.log',[B/'tools/xlik.exe','model','-n',p.stem])
    assert '模型图已生成' in out and 'offline/WE.exe' in out.replace(chr(92),'/'),out
    maps=list((d/'.tmp/_modelW3x').glob('*.w3x'))
    assert len(maps)==1,out
    dest=d/'check'
    out=call('unpack.log',[B/'vendor/w3x2lni/w2l.exe','unpack',maps[0],dest])
    for src in files:
        check=dest/src.parent.name.removesuffix('New')/src.name
        assert check.exists() and sha(check)==sha(src),(src,check,out)
    print(p.stem,'OK',flush=True)
if __name__=='__main__':
    for p in models():preview(p)
    if '--promote' in sys.argv:
        files={v for p in models() for v in dependencies(p)}
        for p in files:
            dst=formal(p)
            dst.parent.mkdir(parents=True,exist_ok=True)
            if dst.exists() and sha(dst)!=sha(p):
                (stage/'previous'/sha(dst)).mkdir(parents=True,exist_ok=True)
                copy2(dst,stage/'previous'/sha(dst)/dst.name)
            copy2(p,dst)
        (stage/'promoted.json').write_text(json.dumps({formal(p).relative_to(root).as_posix():sha(p) for p in sorted(files)},indent=2))
