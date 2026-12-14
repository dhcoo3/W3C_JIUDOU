"""逐个读取 B01 MDX、BLP1，校验引用和动画。--preview 需要 Pillow，默认仅标准库。"""
import argparse
import hashlib
import math
import struct
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ASSETS = ROOT / "Build/vendor/assets"
REPORT = ROOT / ".codex_tmp/war3-model-import-b01"
NAMES = ("jd_warning_ring", "jd_warning_arrow", "jd_thunder_hit", "jd_frost_hit")
TEXTURE = "jd_fx_atlas.blp"


def digest(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()


class Reader:
    def __init__(self, data):
        self.buf, self.pos = data, 0

    def take(self, size):
        assert 0 <= size <= len(self.buf) - self.pos, "区块越界"
        self.pos += size
        return self.buf[self.pos-size:self.pos]

    def fields(self, fmt):
        fmt = "<" + fmt
        return struct.unpack(fmt, self.take(struct.calcsize(fmt)))

    def u(self):
        return self.fields("I")[0]

    def block(self):
        return Reader(self.take(self.u()-4))

    def end(self):
        assert self.pos == len(self.buf), "剩余字段 " + str(self.buf[self.pos:self.pos+8])

    def expect(self, tag):
        assert self.take(4) == tag, (tag, self.pos)

    def array(self, tag, fmt):
        self.expect(tag)
        return [self.fields(fmt) for _ in range(self.u())]

    def track(self, tag, fmt):
        self.expect(tag)
        n = self.u()
        assert self.fields("2i") == (1, -1)
        entries = [(self.u(), self.fields(fmt)) for _ in range(n)]
        assert all(left[0] < right[0] for left, right in zip(entries, entries[1:]))
        return dict(entries)


def texture(path):
    data = path.read_bytes()
    header = struct.unpack_from("<4s6I32I", data)
    assert header[:7] == (b"BLP1", 1, 0, 64, 64, 5, 1)
    offset = 1180
    for i in range(16):
        n = 64 >> i
        assert header[7+i] == (offset if n else 0) and header[23+i] == n*n
        offset += n*n
    assert len(data) == offset
    palette = [data[156+i*4:159+i*4][::-1].hex() for i in range(16)]
    assert len(set(palette)) == 16 and max(data[1180:]) < 16
    return ["#" + palette[i] for i in data[1180:1180+4096]]


def read_model(path, colors):
    r = Reader(path.read_bytes())
    r.expect(b"MDLX")
    blocks = {}
    while r.pos < len(r.buf):
        tag, size = r.fields("4sI")
        assert tag not in blocks
        blocks[tag] = Reader(r.take(size))
    assert set(blocks) == {b"VERS",b"MODL",b"SEQS",b"MTLS",b"TEXS",b"GEOS",b"BONE",b"PIVT"}
    assert blocks[b"VERS"].u() == 800
    model = blocks[b"MODL"]
    assert model.take(340).rstrip(b"\0").decode() == path.stem
    extent = model.fields("7f")
    assert model.u() == 0
    seq = blocks[b"SEQS"]
    keys = []
    for name in (b"Birth", b"Stand", b"Death"):
        assert seq.take(80).rstrip(b"\0") == name
        start, end, speed, flags, rarity, sync = seq.fields("2IfIfI")
        assert start < end and flags == (name != b"Stand") and (not keys or start > keys[-1])
        keys.extend((start, end))
        assert seq.fields("7f") == extent
    tex = blocks[b"TEXS"]
    assert tex.u() == 0
    assert tex.take(260).rstrip(b"\0").decode() == "war3mapTextures\\" + TEXTURE
    assert tex.u() == 0
    mat = blocks[b"MTLS"].block()
    assert mat.fields("2I4sI") == (0, 0, b"LAYS", 1)
    layer = mat.block()
    assert layer.fields("5if") == (2, 0x91, 0, -1, 0, 1)
    alpha = layer.track(b"KMTA", "f")
    assert all(0 <= a <= 1 for a, in alpha.values())
    assert all(alpha[t][0] > .5 for t in keys[:-1]) and alpha[keys[-1]] == (0,)
    bone = blocks[b"BONE"]
    node = bone.block()
    assert node.take(80).rstrip(b"\0") == b"Root"
    assert node.fields("3i") == (0, -1, 0x100) and bone.fields("2i") == (-1, -1)
    scales = [(1,1,1)]
    if path.stem.endswith("_hit"):
        track = node.track(b"KGSC", "3f")
        assert all(k in track for k in keys)
        scales = list(track.values())
    assert blocks[b"PIVT"].fields("3f") == (0,0,0)
    geo = blocks[b"GEOS"].block()
    points = geo.array(b"VRTX","3f")
    assert len(geo.array(b"NRMS","3f")) == len(points)
    assert geo.array(b"PTYP","I") == [(4,)]
    count = geo.array(b"PCNT","I")
    indices = [v for v, in geo.array(b"PVTX","H")]
    assert count == [(len(indices),)] and 0 < len(indices) <= 1500 and len(indices)%3 == 0
    assert set(indices) == set(range(len(points)))
    assert geo.array(b"GNDX","B") == [(0,)]*len(points)
    assert geo.array(b"MTGC","I") == [(1,)] and geo.array(b"MATS","I") == [(0,)]
    assert geo.fields("3I") == (0,0,4) and geo.fields("7f") == extent and geo.u() == 3
    for _ in range(3): assert geo.fields("7f") == extent
    geo.expect(b"UVAS")
    assert geo.u() == 1
    uv = geo.array(b"UVBS", "2f")
    assert len(points) == len(uv) and all(0 < s < 1 and 0 < t < 1 for s,t in uv)
    for item in (*blocks.values(), mat, layer, node, geo):
        item.end()
    for scale in scales:
        for point in points:
            pos = [v*s for v,s in zip(point, scale)]
            assert math.hypot(*pos) <= extent[0]
            assert all(extent[i+1] <= x <= extent[i+4] for i,x in enumerate(pos))
    tris = []
    for i in range(0,len(indices),3):
        ids = indices[i:i+3]
        assert len({uv[j] for j in ids}) == 1
        s,t = uv[ids[0]]
        tris.append(([points[j] for j in ids], colors[int(t*64)*64 + int(s*64)]))
    assert len({c for _,c in tris}) >= 3
    radius = max(math.hypot(x,y) for x,y,_ in points)
    if path.stem.endswith("ring"): assert 259.9 <= radius <= 260.1
    if path.stem.endswith("arrow"): assert max(x for x,y,z in points) == 145
    print(f"{path.name} MDX 800, {len(tris)} triangles, radius={radius:.1f}, z={max(z for x,y,z in points):.1f}")
    return tris


def preview(name, triangles):
    """解码模型的实际网格与贴图，输出正交投影，不能验证游戏内深度测试和动画。"""
    from PIL import Image, ImageDraw
    canvas = Image.new("RGB", (1800,900), "#171720")
    pen = ImageDraw.Draw(canvas)
    for i, background in enumerate(["#415339", "#b8cbd3"]):
        pen.rectangle((i*900,0,(i+1)*900,900), fill=background)
        for points, color in triangles:
            def project(p):
                x,y,z = p
                return (450+i*900+1.48*x, 480-1.48*(.79*y+.61*z))
            pen.polygon(list(map(project, points)),fill=color)
    canvas.resize((680,340),Image.Resampling.LANCZOS).save(REPORT / (name+".png"))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--new", action="store_true", help="仅校验预演源")
    parser.add_argument("--promote", action="store_true", help="校验预演文件，仅补齐缺失的正式资源")
    parser.add_argument("--preview", action="store_true")
    parser.add_argument("--unpacked", type=Path, help="解包后的地图根目录")
    args = parser.parse_args()
    if not __debug__: raise RuntimeError("请勿使用 python -O 跳过断言")
    REPORT.mkdir(parents=True, exist_ok=True)
    if sum(bool(x) for x in (args.new, args.unpacked, args.promote)) > 1:
        parser.error("--new、--promote 与 --unpacked 不能同时使用")
    aliases = (ROOT / "Build/projects/JiuDou/assets/model.lua").read_text(encoding="utf-8-sig")
    rows, missing = [], []
    for name in [TEXTURE] + [s+".mdx" for s in NAMES]:
        is_model = name.endswith(".mdx")
        folder = "war3mapModel" if is_model else "war3mapTextures"
        source = ASSETS / (folder+"New") / name
        target = ASSETS / folder
        if is_model: target /= "effect"
        destination = target / name
        path = source if args.new or args.promote else destination
        sha = digest(path)
        if not args.new:
            if args.promote and not destination.exists():
                missing.append((path, destination, sha))
            elif source.exists():
                assert digest(destination) == digest(source), "同名文件内容不同 " + name
            if is_model:
                assert aliases.count(f'assets_model("effect/{path.stem}", "{path.stem}")') == 1
            if args.unpacked: assert sha == digest(args.unpacked / folder / name)
        if is_model:
            tris = read_model(path, colors)
            if args.preview: preview(path.stem, tris)
        else:
            colors = texture(path)
        rows.append(f"{sha}  {name}")
    # 先验证整批，再独占创建，不覆盖已有资源。
    for source, destination, sha in missing:
        destination.parent.mkdir(parents=True, exist_ok=True)
        with destination.open("xb") as out:
            out.write(source.read_bytes())
        assert digest(destination) == sha
    filename = "staged.sha256" if args.new else "formal.sha256"
    (REPORT / filename).write_text("\n".join(rows)+"\n",encoding="ascii")
    print("OK", filename, "4 MDX, 1 BLP1")


if __name__ == "__main__":
    main()
