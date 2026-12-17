"""Build Nezha's readable wheel, silk and blast effects as classic MDX assets."""
from argparse import ArgumentParser
from dataclasses import dataclass
from math import cos, pi, sin, tau
from pathlib import Path

from PIL import Image, ImageDraw

from build_leigong_effects import ADD_ALPHA, BLEND, Layer, encode_blp, export, floats, ints, record, track


ASSETS = Path(__file__).resolve().parents[1] / "Build/vendor/assets"
TEXTURE = "jd_nezha_readable.blp"
WHEEL_TEXTURE = "jd_nezha_wheel_surge.blp"
TILE = 128


def solid(rgb):
    return Image.new("RGBA", (TILE, TILE), (*rgb, 255))


def silk_tile():
    image = Image.new("RGBA", (TILE, TILE))
    draw = ImageDraw.Draw(image)
    for y in range(TILE):
        toward_edge = abs(y - 63.5) / 63.5
        shine = max(0, 1 - ((y - 43) / 55) ** 2)
        color = (142 + round(78 * shine), 15 + round(36 * shine), 35 + round(31 * shine), 245)
        if toward_edge > 0.96:
            color = (86, 16, 33, 220)
        elif toward_edge > 0.80:
            color = (229, 155, 67, 250) if toward_edge > 0.86 else (108, 28, 42, 247)
        draw.line((0, y, 127, y), fill=color)
    for x in range(2, TILE, 7):
        draw.line((x, 5, x + 4, 5), fill=(250, 189, 104, 245))
        draw.line((x, 122, x + 4, 122), fill=(250, 189, 104, 245))
    return image


def trail_tile(rgb, intensity):
    image = Image.new("RGBA", (TILE, TILE))
    image.putdata([
        (*rgb, round(intensity * max(0, 1 - abs(2*y/127 - 1))**1.5 * (x/127)**1.6))
        for y in range(TILE) for x in range(TILE)
    ])
    return image


def make_atlas():
    colors = {
        0:(28,101,132), 1:(106,223,236), 2:(201,246,241),
        4:(112,33,24), 5:(219,71,29), 6:(255,159,46),
        9:(181,86,31), 10:(224,133,49), 11:(255,181,80),
        13:(109,27,37), 14:(239,158,80), 15:(172,48,24),
    }
    tiles = {i: solid(color) for i, color in colors.items()}
    tiles[3] = trail_tile((106,207,228), 154)
    tiles[7] = trail_tile((247,120,29), 174)
    tiles[8] = silk_tile()
    tiles[12] = trail_tile((203,94,44), 134)
    atlas = Image.new("RGBA", (4 * TILE, 4 * TILE))
    for i, image in tiles.items():
        atlas.paste(image, (i % 4 * TILE, i // 4 * TILE))
    return encode_blp(atlas)


def point(radius, angle, z):
    return radius*cos(angle), radius*sin(angle), z


def triangle(layer, slot, a, b, c):
    # A fourth duplicate vertex would create a degenerate triangle.
    i = len(layer.vertices)
    layer.vertices.extend((a,b,c))
    layer.uv.extend([((slot%4+.5)/4, (slot//4+.5)/4)]*3)
    layer.faces.append((i,i+1,i+2))


WHEEL_SEQUENCES = (("Birth",0,80),("Stand",120,920),("Death",1000,1100))
WHEEL_ALPHA = [(0,.75),(75,1),(120,1),(920,1),(1000,.7),(1090,0)]
FUNNEL_SEQUENCES = (("Birth",0,320),("Stand",400,2080),("Death",2150,2270))


def wheel_atlas():
    atlas = Image.new("RGBA", (4 * TILE, 4 * TILE))
    colors = ((53,174,206),(158,241,255),(96,209,233),(117,216,237),
              (217,55,19),(255,177,56),(255,100,24),(246,107,25))
    for i,rgb in enumerate(colors):
        image = Image.new("RGBA", (TILE, TILE))
        for y in range(TILE):
            v = y/(TILE-1)
            for x in range(TILE):
                u = x/(TILE-1)
                center = .5 + .16*sin(u*tau+.8)*(i in (0,2,4,6))
                if i in (4,6):
                    center += .1*sin(u*3*tau)
                width = .22 + .21*u if i in (3,7) else .32
                edge = max(0,1-abs(v-center)/width)**1.35
                fade = u**.72 if i in (3,7) else sin(pi*u)**.48
                image.putpixel((x,y),(*rgb,round(255*edge*fade)))
        atlas.paste(image,(i%4*TILE,i//4*TILE))
    return encode_blp(atlas)


def spin(start, stop, turns, phase=0):
    steps = abs(turns)*8
    return [(round(start+(stop-start)*i/steps),phase+tau*turns*i/steps) for i in range(steps+1)]


def wheel_tail(wind):
    layer = Layer([(0,.28),(80,.86),(120,.83),(920,.83),(1000,.47),(1100,0)],blend=BLEND)
    for i,(length,offset,width) in enumerate(((252,-24,19),(214,22,15),(166,0,18))):
        if not wind:
            length,offset=length-15,offset*.8
        z=5+i*3
        layer.quad(3 if wind else 7,[(-length,offset*1.85+4,z),(-12,offset+width,z+6),
                                     (-12,offset-width,z),(-length,offset*1.85-4,z)])
    return layer


@dataclass(frozen=True)
class WheelEmitter:
    altitude: float
    wind: bool
    phase: float

    def encode(self, object_id, texture_id):
        wind = self.wind
        sign = 1 if wind else -1
        motion = [(t,(42*cos(a),42*sin(a),2*sin(a))) for t,a in
                  spin(0,80,sign,self.phase)+spin(120,920,8*sign,self.phase)]
        # World-space particles keep following the flight path after emission.
        node = ("Wind wisps" if wind else "Fire embers").encode().ljust(80,b"\0")
        node += ints(object_id,0xffffffff,0x9000)+track(b"KGTR",motion)
        mover = floats(43 if wind else 86,.62,55 if wind else 59,-14 if wind else 58,
                       .35 if wind else .42,0,10,10)
        material = ints(1,1,1,2)+floats(.15 if wind else .19,.27)
        colors = ((.60,.98,1),(.21,.75,.90),(.14,.49,.66)) if wind else ((1,.84,.35),(1,.33,.07),(.48,.09,.02))
        gradient = b"".join(floats(*rgb) for rgb in colors)
        gradient += bytes((125,188,0) if wind else (172,222,0))+floats(10,12 if wind else 8,2)
        rate = track(b"KP2E",[(0,(48,)),(80,(58,)),(120,(58,)),(920,(58,)),(1000,(0,)),(1100,(0,))])
        return record(record(node)+mover+material+gradient+ints(*(0,0,1)*4)+ints(texture_id,0,0,0)+rate)


@dataclass(frozen=True)
class FunnelMist:
    altitude: float
    radius: float
    phase: float

    def encode(self,object_id,texture_id):
        orbit = spin(0,320,1,self.phase)+spin(400,2080,3,self.phase)
        positions = [(t,(self.radius*cos(a),self.radius*sin(a),0)) for t,a in orbit]
        node = b"Funnel spray".ljust(80,b"\0")+ints(object_id,0xffffffff,0x9000)+track(b"KGTR",positions)
        motion = floats(180,.39,18,-72,.56,0,14,14)
        material = ints(1,1,1,2)+floats(.11,.32)
        gradient = floats(.66,.95,1,.29,.78,1,.13,.51,.66)+bytes((55,108,0))+floats(9,15,3)
        rate = track(b"KP2E",[(0,(0,)),(82,(16,)),(240,(33,)),(400,(33,)),
                             (1620,(25,)),(1880,(0,)),(2080,(0,)),(2150,(0,))])
        return record(record(node)+motion+material+gradient+ints(*(0,0,1)*4)+ints(texture_id,0,0,0)+rate)


def wheel_band(layer,slot,radius,width,z,begin=0,sweep=tau):
    full_circle = sweep==tau
    segments = 36 if full_circle else 12
    for i in range(segments):
        low,high = i/segments,(i+1)/segments
        a,b = begin+sweep*low,begin+sweep*high
        corners = [point(r,t,z) for r,t in ((radius,a),(radius,b),(radius-width,b),(radius-width,a))]
        u0,u1 = (.5,.5) if full_circle else (.014+.972*low,.014+.972*high)
        layer.quad(slot,corners,((u0,.08),(u1,.08),(u1,.92),(u0,.92)))


def wheel(wind):
    sign = 1 if wind else -1
    turns = 9 if wind else 11
    rotation = spin(0,80,sign)+spin(120,920,turns*sign)+spin(1000,1100,sign)
    rim = Layer(WHEEL_ALPHA,rotations=rotation,blend=BLEND)
    wake_rotation = spin(0,80,-sign)+spin(120,920,(3-turns)*sign)+spin(1000,1100,-sign)
    outer = Layer(WHEEL_ALPHA,rotations=wake_rotation,blend=ADD_ALPHA)
    wheel_band(rim,0 if wind else 4,58,20 if wind else 24,2)
    for i in range(5):
        angle = i*tau/5+.11
        wheel_band(rim,1 if wind else 5,61,11,4,angle,1.11)
        wheel_band(outer,2 if wind else 6,74+(i%2)*5,24,10+i%3,angle-.21,1.18)
        if not wind:
            corners = [point(r,t,z) for r,t,z in ((51,angle-.33,3),(65,angle+.09,12),
                                                 (93,angle+.48,24),(69,angle+.48,11))]
            outer.quad(7,corners,((.96,.19),(.96,.82),(.04,.8),(.04,.19)))
    emitters = [WheelEmitter(12,wind,phase) for phase in (.6,2.7,4.8)]
    return [wheel_tail(wind),rim,outer],emitters


def wind_funnel():
    rise = [(0,(0,0,-365)),(95,(0,0,-220)),(205,(0,0,-40)),(320,(0,0,10)),
            (400,(0,0,10)),(2080,(0,0,15)),(2270,(0,0,52))]
    fade = [(0,.13),(115,.66),(290,.80),(400,.80),(900,.64),(1260,.47),
            (1630,.27),(1940,.05),(2050,0),(2080,0),(2270,0)]
    body = Layer(fade,travel=rise,rotations=spin(0,320,1)+spin(400,2080,3),blend=BLEND)
    glints = Layer([(t,a*.65) for t,a in fade],travel=rise,
                   rotations=spin(0,320,1,.25)+spin(400,2080,4,.25),blend=ADD_ALPHA)
    for phase in (0,tau*.52):
        sections = 72
        for i in range(sections):
            a,b = i/sections,(i+1)/sections
            points = []
            for t,edge in ((a,-1),(b,-1),(b,1),(a,1)):
                angle = phase+t*tau*3.5
                radius = 42+106*t**1.4+6*sin(angle*2+.6)
                points.append((radius*cos(angle)+18*t*sin(7*t),radius*sin(angle),
                               18+369*t+edge*(15+17*t)))
            low,high = .017+a*.966,.017+b*.966
            body.quad(0 if phase else 2,points,((low,.10),(high,.10),(high,.90),(low,.90)))
            if i>=4 and i<68:
                left,right = (i-4)%16/16,((i-4)%16+1)/16
                glints.quad(1,[(x*1.03,y*1.03,z+10) for x,y,z in points],
                            ((left,.31),(right,.31),(right,.69),(left,.69)))
    return [body,glints]


SILK_SEQUENCES = (("Birth",0,440),("Stand",500,940),("Death",1000,1110))


def silk_point(t, side, branch=0):
    phase=2.65*tau*t+.16
    center=31*sin(phase)*min(1,t*4) + branch*44*max(0,t-.66)/.34
    width=(10+24*sin(pi*t)**.65)
    if branch:
        width=15*(1-.61*max(0,t-.66)/.34)
    twist=.64*sin(phase+.7)
    height=42+21*sin(phase-.35)+24*t
    return 650*t,center+side*width*cos(twist),height+side*width*sin(twist)


def silk():
    layers=[]
    for branch, first, stop, count in [(0,0,.92,13),(-1,.66,1,6),(1,.70,1,5)]:
        step=(stop-first)/count
        for i in range(count):
            a=first+step*i
            b=min(stop,a+step*1.09)
            lag=round(a*172)
            curve=[(0,0),(lag,0),(lag+28,.96),(245,.96),(365,.54),(435,0)]
            # The renderer may enter either Birth or Stand when creating a transient effect.
            alpha=sorted(dict(curve+[(t+500,v) for t,v in curve]+[(1000,.32),(1110,0)]).items())
            fabric=Layer(alpha,blend=BLEND)
            fabric.quad(8,[silk_point(a,-1,branch),silk_point(b,-1,branch),
                           silk_point(b,1,branch),silk_point(a,1,branch)],
                        ((0,0),(1,0),(1,1),(0,1)))
            layers.append(fabric)
    return layers


BLAST_SEQUENCES=(("Birth",0,400),("Stand",500,900),("Death",1000,1070))


def ground_blast(main):
    radius=246 if main else 178
    peak=.83 if main else .49
    curve=[(0,.13),(48,peak),(145,peak*.76),(255,peak*.35),(390,0)]
    scale=[(0,.28),(80,.61),(180,.96),(310,1.02)]
    rim=Layer(curve+[(t+500,a) for t,a in curve]+[(1000,0),(1070,0)],
              scales=scale+[(t+500,v) for t,v in scale],blend=BLEND)
    segments=12 if main else 8
    for i in range(segments):
        angle=i*tau/segments
        rim.ring(9,radius,13 if main else 8,6,5,angle,.79*tau/segments)
        rim.ring(10,radius-2,4,7,5,angle+.05,.60*tau/segments)
        triangle(rim,11,point(radius-17,angle+.04,8),point(radius-5,angle+.12,8),
                 point(radius-22,angle+.20,10))
    if main:
        rim.ring(15,radius*.61,5,8,40)
    return [rim]


def silk_impact():
    curve=[(0,.12),(48,.92),(125,.72),(220,.25),(340,0)]
    spread=[(0,.25),(84,.73),(158,1),(340,1.03)]
    petals=Layer(curve+[(t+500,a) for t,a in curve]+[(1000,0),(1070,0)],
                 scales=spread+[(t+500,a) for t,a in spread],blend=BLEND)
    for i in range(5):
        angle=i*tau/5
        petals.ring(15,218,11,8,9,angle,.93)
        petals.ring(5,215,4,9,8,angle+.02,.87)
        petals.ring(6,76,9,11,8,angle+.15,.84)
        triangle(petals,15,point(41,angle-.16,11),point(168,angle+.06,13),
                 point(73,angle+.37,16))
        triangle(petals,10,point(55,angle+.04,13),point(169,angle+.06,14),
                 point(82,angle+.24,15))
    return [petals]


def main():
    parser=ArgumentParser(description=__doc__)
    parser.add_argument("--q-only",action="store_true",help="Rebuild only the wheels and landing funnel")
    args=parser.parse_args()
    texture_dir=ASSETS/"war3mapTexturesNew"
    model_dir=ASSETS/"war3mapModelNew"
    (texture_dir/WHEEL_TEXTURE).write_bytes(wheel_atlas())
    for suffix,wind in (("airwheel",True),("firewheel",False)):
        name="jd_nezha_"+suffix
        layers,emitters=wheel(wind)
        (model_dir/(name+".mdx")).write_bytes(export(name,layers,WHEEL_TEXTURE,WHEEL_SEQUENCES,245,emitters))
    name="jd_nezha_funnel"
    mist = [FunnelMist(53,52,.5),FunnelMist(174,83,2.7)]
    (model_dir/(name+".mdx")).write_bytes(export(name,wind_funnel(),WHEEL_TEXTURE,FUNNEL_SEQUENCES,500,mist))
    if args.q_only:
        return
    (texture_dir/TEXTURE).write_bytes(make_atlas())
    for suffix,layers,sequences,bound in (
        ("damask",silk(),SILK_SEQUENCES,665),
        ("silk_hit",silk_impact(),BLAST_SEQUENCES,230),
        ("r_pulse",ground_blast(False),BLAST_SEQUENCES,190),
        ("r_wave",ground_blast(True),BLAST_SEQUENCES,260),
    ):
        name="jd_nezha_"+suffix
        asset=model_dir/(name+".mdx")
        asset.write_bytes(export(name,layers,TEXTURE,sequences,bound))
        print(asset.name,asset.stat().st_size)


if __name__=="__main__":
    main()
