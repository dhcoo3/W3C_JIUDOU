"""从仓库根目录用 Blender 后台模式执行。仅生成 B01 的 New 副本和可编辑预览。"""
from math import cos, sin, tau, hypot
from pathlib import Path
from struct import pack

import bpy

ROOT = Path(__file__).resolve().parents[1]
ASSETS = ROOT / "Build/vendor/assets"
AUDIT = ROOT / ".codex_tmp/war3-model-import-b01"
TEXTURE = "jd_fx_atlas.blp"
# 第一行预警，第二行电弧，第三、四行冰晶。所有色块都在自己的 UV 中心采样。
COLORS = [bytes.fromhex(hex_rgb) for hex_rgb in (
    "651328", "f12d13", "ff9332", "fff0ae",
    "322375", "7756ff", "55ddff", "fffbea",
    "12326a", "137cc6", "39d9ff", "e1ffff",
    "2458af", "6ca9f5", "97efff", "ffffff",
)]
SEQUENCES = [(b"Birth", 0, 200), (b"Stand", 300, 1100), (b"Death", 1200, 1680)]


def atlas():
    """原版调色板 BLP1，调色板 BGRA，透明度由模型材质轨道控制。"""
    data = bytearray(1180)
    data[:28] = pack("<4s6I", b"BLP1", 1, 0, 64, 64, 5, 1)
    for i, rgb in enumerate(COLORS):
        data[156 + 4*i:160 + 4*i] = rgb[::-1] + b"\xff"
    for i in range(7):
        n = 64 >> i
        data[28+4*i:32+4*i] = pack("<I", len(data))
        data[92+4*i:96+4*i] = pack("<I", n*n)
        data.extend((4*y//n)*4 + 4*x//n for y in range(n) for x in range(n))
    return data


def radial(r, angle, z):
    return (r*cos(angle), r*sin(angle), z)


class Mesh:
    def __init__(self):
        self.points, self.faces, self.indices = [], [], {}

    def face(self, color, *points):
        # 三角形或凸四边形，跨色边界拆分顶点。
        face = []
        for p in points:
            key = (color, *(round(x, 4) for x in p))
            if key not in self.indices:
                self.indices[key] = len(self.points)
                self.points.append(p)
            face.append(self.indices[key])
        for i in range(2, len(face)):
            self.faces.append((face[0], face[i-1], face[i]))

    def band(self, inner, outer, z, color, segments, gap=0):
        for i in range(segments):
            a = (i + gap/2)*tau/segments
            b = (i + 1 - gap/2)*tau/segments
            self.face(color, radial(inner, a, z), radial(outer, a, z),
                      radial(outer, b, z), radial(inner, b, z))

    def stripe(self, a, b, width, color):
        x, y, z = a
        u, v, h = b
        scale = width / (2 * hypot(u-x, v-y))
        dx, dy = (v-y)*scale, (x-u)*scale
        self.face(color, (x+dx,y+dy,z), (u+dx,v+dy,h), (u-dx,v-dy,h), (x-dx,y-dy,z))

    def blender_mesh(self, name, index, materials):
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata(self.points, [], self.faces)
        if mesh.validate():
            raise ValueError("Blender 修正了无效网格 " + name)
        mesh.update()
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.collection.objects.link(obj)
        obj.location = (index % 2 * 630, -(index // 2) * 630, 0)
        colors = [key[0] for key in self.indices]
        uv = mesh.uv_layers.new(name="Palette")
        for material in materials:
            mesh.materials.append(material)
        for face in mesh.polygons:
            assert face.area > .001 and len(face.vertices) == 3
            color = colors[face.vertices[0]]
            face.material_index = color
            for i in face.loop_indices:
                uv.data[i].uv = ((color % 4 + .5)/4, 1-(color // 4 + .5)/4)
        return mesh


def warning_ring(m):
    # 实心边界给出固定伤害半径，内侧刻度和八个内指尖角表示危险一侧。
    m.band(231, 260, 11, 0, 48)
    m.band(235, 256, 12, 1, 48)
    m.band(250, 255, 13, 2, 48)
    m.band(216, 224, 13, 2, 32, .28)
    for i in range(8):
        a = tau*i/8
        for c, z, r, gap in [(0, 14, 173, .112), (2, 15, 182, .084), (3, 16, 193, .047)]:
            m.face(c, radial(r, a, z), radial(245, a-gap, z), radial(258, a, z), radial(245, a+gap, z))
    for i in range(4):
        a = tau*i/4
        m.stripe(radial(18, a, 10), radial(53, a, 10), 11, 0)
        m.stripe(radial(18, a, 11), radial(51, a, 11), 6, 2)


def warning_arrow(m):
    # 前缘尖端朝 +X，依次排布时留下间隔。边缘短轨强调横向宽度。
    for s in [-1, 1]:
        for color, x, height, tail, z in [(0, 145, 112, -38, 11), (1, 135, 100, -27, 12),
                                         (2, 125, 91, 9, 13), (3, 116, 56, 40, 14)]:
            m.face(color, (x,0,z), (tail+43,s*height,z), (tail,s*height,z), (x-54,0,z))
        m.face(1, (-2,0,12), (-85,s*83,12), (-113,s*83,12), (-40,0,12))
        m.face(0, (-145,s*119,11), (12,s*119,11), (26,s*130,11), (-130,s*130,11))
        m.stripe((-118,s*125,12), (1,s*125,12), 5, 2)


def thunder(m):
    m.band(82, 99, 8, 4, 12, .22)
    m.band(86, 96, 9, 6, 12, .24)
    for i in range(6):
        a = tau*i/6
        m.face(7, radial(14, a, 12), radial(53, a-.10, 12), radial(90, a+.13, 14))
        m.face(6, radial(14, a, 12), radial(90, a+.13, 14), radial(53, a+.08, 12))
    # 每段电弧在两个相交平面都有颜色，旋转相机后仍能看到亮芯。
    paths = [[(0,0,240),(-33,-6,158),(18,8,169),(-12,-7,81),(12,1,90),(0,0,9)],
             [(-22,0,183),(-64,-7,132),(-49,-10,116),(-80,0,66)],
             [(7,3,139),(51,25,121),(43,21,98),(79,37,79)]]
    for i, path in enumerate(paths):
        for a,b in zip(path, path[1:]):
            for w, c in [(18,4), (13,5), (8,6), (4,7)]:
                half = w if i == 0 else w*.45
                for dx,dy in [(half,0),(0,half)]:
                    x,y,z = a
                    u,v,h = b
                    m.face(c, (x-dx,y-dy,z), (x+dx,y+dy,z),
                           (u+dx,v+dy,h), (u-dx,v-dy,h))


def frost(m):
    m.band(127, 149, 7, 8, 24, .18)
    m.band(131, 145, 8, 10, 24, .2)
    for i in range(6):
        a = tau*i/6
        m.stripe(radial(8, a, 9), radial(128, a, 9), 9, 14)
        for sign in [-1, 1]:
            m.stripe(radial(80, a, 9), radial(114, a+sign*.26, 9), 7, 11)
        for radius, h, angle, w in [(83, 120, a, 23), (107, 68, a+tau/12, 14)]:
            x,y,z = radial(radius-31, angle, 30)
            tip = radial(radius+16, angle, h)
            base = radial(radius-47, angle, 3)
            edge = [(x+w*cos(b),y+w*sin(b),z) for b in [angle+k*tau/5 for k in range(5)]]
            for k in range(5):
                m.face([9,12,14,15,10][k], edge[k-1], edge[k], tip)
                m.face([8,8,12,9,13][k], edge[k], edge[k-1], base)


def u(*values):
    return pack("<" + "I"*len(values), *values)


def f(*values):
    return pack("<" + "f"*len(values), *values)


def record(data):
    return u(len(data)+4) + data


def chunk(tag, data):
    return tag + u(len(data)) + data


def track(tag, keys):
    return tag + u(len(keys), 1, 0xffffffff) + b"".join(u(t)+f(*v) for t,v in keys)


def export_mdx(name, mesh):
    warning = name.startswith("jd_warning")
    bound = 276 if warning else 180
    top = 260 if name == "jd_thunder_hit" else (30 if warning else 140)
    extent = f(hypot(bound, top), -bound,-bound,0, bound,bound,top)
    model = name.encode().ljust(340, b"\0") + extent + u(0)
    seq = b"".join(label.ljust(80,b"\0") + u(start,end) + f(0) + u(label != b"Stand")
                   + f(0) + u(0) + extent for label,start,end in SEQUENCES)
    alpha = ([(0,.88),(200,1),(300,1),(700,.68),(1100,1),(1200,1),(1300,0),(1680,0)]
             if warning else [(0,.95),(200,1),(300,1),(1100,1),(1200,1),(1420,.9),(1680,0)])
    # 单层 Blend，不受光、双面、关闭深度写入。保留深度测试，不覆盖英雄。
    layer = u(2, 0x91, 0, 0xffffffff, 0) + f(1) + track(b"KMTA", [(t,(a,)) for t,a in alpha])
    material = record(u(0,0) + b"LAYS" + u(1) + record(layer))
    texture = u(0) + ("war3mapTextures\\" + TEXTURE).encode().ljust(260, b"\0") + u(0)
    vs, faces = mesh.vertices, mesh.polygons
    n, count = len(vs), len(faces)*3
    uv = [None]*n
    for loop in mesh.loops:
        point = mesh.uv_layers.active.data[loop.index].uv
        uv[loop.vertex_index] = f(point.x, 1-point.y)
    geo = (b"VRTX" + u(n) + b"".join(f(*v.co) for v in vs)
           + b"NRMS" + u(n) + f(0,0,1)*n
           + b"PTYP" + u(1,4) + b"PCNT" + u(1,count)
           + b"PVTX" + u(count) + b"".join(pack("<3H", *face.vertices) for face in faces)
           + b"GNDX" + u(n) + bytes(n) + b"MTGC" + u(1,1) + b"MATS" + u(1,0)
           + u(0,0,4) + extent + u(len(SEQUENCES)) + extent*len(SEQUENCES)
           + b"UVAS" + u(1) + b"UVBS" + u(n) + b"".join(uv))
    node = b"Root".ljust(80,b"\0") + u(0, 0xffffffff, 0x100)
    if not warning:
        scales = [(0,.62,.72),(200,1,1),(300,1,1),(1100,1,1),
                  (1200,.68,.75),(1300,1,1),(1420,.96,.93),(1680,1.12,.28)]
        node += track(b"KGSC", [(t,(x,x,z)) for t,x,z in scales])
    bone = record(node) + u(0xffffffff,0xffffffff)
    return (b"MDLX" + chunk(b"VERS",u(800)) + chunk(b"MODL",model) + chunk(b"SEQS",seq)
            + chunk(b"MTLS",material) + chunk(b"TEXS",texture) + chunk(b"GEOS",record(geo))
            + chunk(b"BONE",bone) + chunk(b"PIVT",f(0,0,0)))


def stage(path, payload):
    path.parent.mkdir(parents=True, exist_ok=True)
    if path.exists() and path.read_bytes() != payload:
        raise FileExistsError("不同内容的预演文件已存在 " + str(path))
    path.write_bytes(payload)


def main():
    AUDIT.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.preferences.filepaths.file_preview_type = "NONE"
    bpy.context.preferences.filepaths.save_version = 0
    materials = []
    for color in COLORS:
        mat = bpy.data.materials.new(color.hex())
        mat.diffuse_color = [*(v/255 for v in color), 1]
        materials.append(mat)
    stage(ASSETS / "war3mapTexturesNew" / TEXTURE, atlas())
    for i, (name, build) in enumerate([("jd_warning_ring",warning_ring), ("jd_warning_arrow",warning_arrow),
                                      ("jd_thunder_hit",thunder), ("jd_frost_hit",frost)]):
        shape = Mesh()
        build(shape)
        mesh = shape.blender_mesh(name, i, materials)
        stage(ASSETS / "war3mapModelNew" / (name+".mdx"), export_mdx(name, mesh))
        print(name, len(mesh.vertices), "vertices", len(mesh.polygons), "triangles")
    bpy.ops.wm.save_as_mainfile(filepath=str(AUDIT / "jd_b01.blend"))


if __name__ == "__main__":
    main()
