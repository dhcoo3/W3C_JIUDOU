from pathlib import Path
import sys,hashlib,subprocess
here=Path(__file__).resolve().parent
sys.path.insert(0,str(here.parent/'visual_v1'))
# Use a unique module name even when this script is also called stage.py
import importlib.util
spec=importlib.util.spec_from_file_location("v1stage",here.parent/'visual_v1/stage.py')
mod=importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)
out=mod.root/'outputs/JiuDou-Visual-V2'
mod.assets=out/'Build/vendor/assets'
mod.stage=mod.root/'.codex_tmp/jiudou-actor-v2'
assert len(mod.models())==4
for m in mod.models():
    mod.preview(m)
for ext,sha in [('.w3x','b063b32a48f24117389996d392e90b20fd0395e294fe75d37ddaF9448203546b'),('-Quicklook.w3x','06e46e11cd3c42b5143da6feb34ff38df65b404dfd01580e7fd6b6201974c1fe')]:
    file=mod.root/('outputs/JiuDou-Visual-V1/JiuDou-Visual-V1'+ext)
    assert mod.sha(file)==sha.lower(),file
subprocess.run([mod.B/'vendor/w3x2lni/bin/w3x2lni-lua.exe',here/'package.lua'],cwd=mod.root,check=True)
for m in sorted(out.glob('*.w3x')):print(m.name,m.stat().st_size,mod.sha(m))
