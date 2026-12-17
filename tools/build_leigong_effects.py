"""Author Lei Gong's strike and storm MDX 800 effects in the xlik New folders.

Run from the repository with Python and Pillow. The live map uses the reviewed copies
under war3mapModel/effect and war3mapTextures. The approved aura and drum
models are imported with their own textures.
"""

from dataclasses import dataclass, field
from math import cos, exp, hypot, pi, sin, tau
from pathlib import Path
from random import Random
from struct import pack, pack_into

from PIL import Image, ImageDraw, ImageFilter


ASSETS = Path(__file__).resolve().parents[1] / "Build/vendor/assets"
ATLAS = "jd_leigong_burst.blp"
LIGHTNING_ATLAS = "jd_leigong_light.blp"
PARTICLE_TEXTURE = "jd_leigong_storm_particle.blp"
TILE = 256
SIZE = 4 * TILE
PALE_BLUE = (151, 234, 255)
CYAN = (21, 182, 255)
BLUE = (17, 83, 255)
SEQUENCES = (("Birth", 0, 360), ("Stand", 500, 2500), ("Death", 2700, 4000))
STORM_FIELD_SEQUENCES = (("Birth", 0, 3600), ("Stand", 3700, 3900), ("Death", 4000, 4100))
DEATH = SEQUENCES[2][1]
BLEND = 2
ADD_ALPHA = 4


def mask():
    return Image.new("L", (TILE, TILE))


def map_xy(x, y):
    return (128 + 115*x, 128 + 115*y)


def radial(r, angle):
    return r*cos(angle), r*sin(angle)


def arc(draw, radius, start, stop, width, intensity=255, roughness=0, phase=0):
    steps = max(4, round(32*(stop-start)))
    points = []
    for i in range(steps+1):
        angle = start + (stop-start)*i/steps
        r = radius + roughness*(sin(i*2.6+phase) + .57*sin(i*.86+phase))
        points.append(map_xy(*radial(r, angle)))
    draw.line(points, fill=intensity, width=width, joint="curve")


def ink_line(draw, points, intensity=255, width=2):
    draw.line([map_xy(*p) for p in points], fill=intensity, width=width, joint="curve")


def light(color, alpha):
    image = Image.new("RGBA", (TILE, TILE), (*color, 0))
    image.putalpha(alpha)
    return image


def tune(image, strength):
    return image.point([min(255, round(i*strength)) for i in range(256)])


def neon(ink, tint, peak, haze=None):
    haze = haze if haze is not None else ink.filter(ImageFilter.GaussianBlur(14))
    image = light(tint, tune(haze, 1.5))
    image.alpha_composite(light(tint, tune(ink.filter(ImageFilter.GaussianBlur(4.4)), 2.35)))
    image.alpha_composite(light(peak, tune(ink.filter(ImageFilter.GaussianBlur(.65)), 1.1)))
    return image


def falloff(wide, thin=0, skew=(1,1)):
    values = []
    for y in range(TILE):
        for x in range(TILE):
            r = hypot(skew[0]*(x-128)/115, skew[1]*(y-128)/115)
            edge = max(0, min(1, (1.06-r)*8))
            value = exp(-r*r/wide) + (thin * exp(-r*r/.015))
            values.append(min(255, round(value*255*edge)))
    image = mask()
    image.putdata(values)
    return image


def wave_tile(color, peak, variant):
    ink = mask()
    draw = ImageDraw.Draw(ink)
    arc(draw,.72,0,tau,4,175,.012,variant)
    arc(draw,.83,0,tau,3,185,.016,variant)
    for i in range(12):
        a = i*tau/12+variant
        arc(draw,.90,a,a+.34,2,200,.03,i)
    return neon(ink,color,peak)


def star_tile(color, seed):
    rng = Random(seed)
    marks = mask()
    draw = ImageDraw.Draw(marks)
    for i in range(10):
        a = i*tau/10 + rng.uniform(-.13,.13)
        r = rng.uniform(.35,.90)
        draw.polygon([map_xy(*radial(.14,a-.24)),map_xy(*radial(r,a)),
                      map_xy(*radial(.11,a+.17)),map_xy(0,0)], fill=rng.randint(140,255))
    draw.ellipse((*map_xy(-.15,-.15),*map_xy(.15,.15)),fill=255)
    return neon(marks,color,(238,246,255),tune(falloff(.28),.85))


def ribbon_tile(color, edge_color, falloff=1.65):
    image = Image.new("RGBA", (TILE,TILE))
    pixels = image.load()
    for x in range(TILE):
        d = abs(x-128)/116
        glow = exp(-falloff*d**4)
        hot = max(0,1-d*d)
        rgb = tuple(round(t*hot+c*(1-hot)) for t,c in zip(color,edge_color))
        for y in range(9,247):
            edge = max(0,min(1,(1-d)*8)) * min(1,(y-9)/17,(247-y)/17)
            pixels[x,y] = (*rgb,round(255*glow*edge))
    return image


def pool_tile(color, tint):
    pool = light(color, tune(falloff(.35,.15),.94))
    pool.alpha_composite(light(tint, tune(falloff(.12,.37),.63)))
    return pool


def rim_tile(color, edge, intensity):
    image = Image.new("RGBA",(TILE,TILE))
    draw = ImageDraw.Draw(image)
    draw.rectangle((8,47,247,207),fill=(*color,intensity))
    draw.rectangle((8,62,247,89),fill=(*edge,255))
    draw.rectangle((8,187,247,202),fill=(*edge,255))
    return image


def storm_ribbon_tile(color, edge):
    image = Image.new("RGBA",(TILE,TILE))
    pixels = image.load()
    for x in range(8,248):
        distance = abs(x-128)/120
        opacity = max(0,min(1,(1-distance)*11))
        center = max(0,1-distance**3)
        rgb = tuple(round(light*center+dark*(1-center)) for light,dark in zip(color,edge))
        for y in range(10,246):
            taper = min(1,(y-10)/10,(246-y)/10)
            pixels[x,y] = (*rgb,round(255*opacity*taper))
    return image


def burst_tiles():
    return {
        0: rim_tile((40,37,128),(93,109,250),238),
        1: rim_tile((88,80,251),(174,204,255),204),
        4: light((68,43,202),tune(falloff(.16,.20),.80)),
        5: star_tile((142,71,255),111),
        6: star_tile((53,154,255),235),
        8: storm_ribbon_tile((155,83,255),(71,40,205)),
        9: storm_ribbon_tile((72,164,255),(29,74,219)),
        10: star_tile((164,108,255),81),
        11: star_tile((56,179,255),261),
        12: storm_ribbon_tile((250,235,255),(149,111,255)),
        13: storm_ribbon_tile((55,33,157),(32,20,114)),
        14: storm_ribbon_tile((219,246,255),(76,125,255)),
        15: storm_ribbon_tile((36,66,168),(19,39,126)),
    }


def aura_tile(sector=None):
    ink = mask()
    draw = ImageDraw.Draw(ink)
    if sector is None:
        for i in range(8):
            angle=i*tau/8
            arc(draw,.85,angle,angle+.52,8,185,.018,.26)
        return neon(ink,(15,53,181),(27,111,234))
    for i in range(2):
        angle = sector*tau/3+i*pi
        arc(draw,.856,angle,angle+1.13,10,244,.031,i+sector)
        arc(draw,.883,angle+.28,angle+.93,4,189,.036,i+1)
        ink_line(draw,[radial(r,angle+a) for r,a in ((.85,.84),(.90,.92),(.88,.99),(.95,1.04))],195,2)
    backed = light((18,39,132),tune(ink.filter(ImageFilter.MaxFilter(9)),.9))
    backed.alpha_composite(neon(ink,(21,112,255),(110,213,255)))
    return backed


def lightning_tiles():
    red = (247,24,33)
    return {
        0: aura_tile(), 1: aura_tile(0), 2: aura_tile(1), 3: aura_tile(2),
        4: wave_tile((16,85,255),(110,219,255),.6),
        5: pool_tile((11,38,239),(28,137,255)),
        6: ribbon_tile((24,145,255),(19,49,228)),
        7: star_tile(BLUE,33),
        8: ribbon_tile((255,38,40),(193,14,30)),
        9: pool_tile((151,6,16),red),
        10: star_tile(red,68),
        11: light((255,66,45),falloff(.16,.84)),
        12: ribbon_tile((213,246,255),(78,154,255),4),
        13: ribbon_tile((255,234,206),(255,125,87),4),
        14: ribbon_tile((21,58,188),(14,28,114)),
        15: ribbon_tile((134,12,30),(76,10,29)),
    }


def atlas(tiles):
    canvas = Image.new("RGBA", (SIZE,SIZE))
    for slot, tile in tiles.items():
        canvas.paste(tile, ((slot%4)*TILE,(slot//4)*TILE))
    return encode_blp(canvas)


def encode_blp(canvas):
    size = canvas.width
    colors = canvas.convert("RGB").quantize(colors=256,dither=Image.Dither.NONE)
    data = bytearray(1180)
    data[:28] = pack("<4s6I",b"BLP1",1,8,size,size,3,1)
    palette = colors.getpalette()
    for i in range(256):
        data[156+4*i:160+4*i] = bytes(palette[3*i:3*i+3][::-1]+[255])
    for i in range(size.bit_length()):
        n = size >> i
        mip = canvas if i == 0 else canvas.resize((n,n),Image.Resampling.LANCZOS)
        index = colors if i == 0 else mip.convert("RGB").quantize(palette=colors,dither=Image.Dither.NONE)
        pack_into("<I",data,28+4*i,len(data))
        pack_into("<I",data,92+4*i,2*n*n)
        data.extend(index.tobytes())
        data.extend(mip.getchannel("A").tobytes())
    return data


def particle_texture():
    sprite = light((255,255,255),falloff(.19,.24))
    return encode_blp(sprite.resize((64,64),Image.Resampling.LANCZOS))


@dataclass(frozen=True)
class ImpactEmitter:
    name: str
    altitude: float
    speed: float
    variation: float
    spread: float
    gravity: float
    lifespan: float
    rate: float
    footprint: float
    size: tuple
    colors: tuple
    opacity: tuple
    tail: float = 0
    additive: bool = False
    ground_aligned: bool = False

    def encode(self, object_id, texture_id):
        flags = 0x9000 | (0x100000 if self.ground_aligned else 0)
        header = self.name.encode().ljust(80,b"\0")+ints(object_id,0xffffffff,flags)
        motion = floats(self.speed,self.variation,self.spread,self.gravity,
                        self.lifespan,0,self.footprint,self.footprint)
        material = ints(int(self.additive),1,1,2 if self.tail else 0)+floats(self.tail,.28)
        gradient = b"".join(floats(*color) for color in self.colors)
        gradient += bytes(self.opacity)+floats(*self.size)
        uv_intervals = ints(*(0,0,1)*4)
        window = envelope(0,[(0,self.rate*.48),(16,self.rate),(68,self.rate*.65),(104,0)])
        return record(record(header)+motion+material+gradient+uv_intervals
                      +ints(texture_id,0,0,0)+track(b"KP2E",[(t,(rate,)) for t,rate in window]))


@dataclass
class Layer:
    alpha: list
    origin: tuple = (0,0,0)
    scales: list = field(default_factory=list)
    rotations: list = field(default_factory=list)
    travel: list = field(default_factory=list)
    blend: int = ADD_ALPHA
    vertices: list = field(default_factory=list)
    uv: list = field(default_factory=list)
    faces: list = field(default_factory=list)

    def quad(self, texture, corners, uv=((.034,.034),(.966,.034),(.966,.966),(.034,.966))):
        start = len(self.vertices)
        self.vertices.extend(corners)
        self.uv.extend(((texture%4+s)/4,(texture//4+t)/4) for s,t in uv)
        self.faces.extend([(start,start+1,start+2),(start,start+2,start+3)])

    def ground(self, slot, x, y, radius, z=10):
        self.quad(slot,[(x-radius,y+radius,z),(x+radius,y+radius,z),
                        (x+radius,y-radius,z),(x-radius,y-radius,z)])

    def ring(self, slot, outer, width, z, segments, start=0, sweep=tau):
        inner = outer-width
        for i in range(segments):
            a = start+sweep*i/segments
            b = start+sweep*(i+1)/segments
            points = [(*radial(r,theta),z) for r,theta in ((outer,a),(outer,b),(inner,b),(inner,a))]
            # Use the visible band of the tile so its outer edge reaches the given radius.
            self.quad(slot,points,((.06,.19),(.94,.19),(.94,.80),(.06,.80)))

    def ground_path(self, slot, points, width, z):
        for (x1,y1),(x2,y2) in zip(points,points[1:]):
            length = hypot(x2-x1,y2-y1)
            dx,dy = (x2-x1)*width/length/2,(y2-y1)*width/length/2
            self.quad(slot,[(x1-dx-dy,y1-dy+dx,z),(x1-dx+dy,y1-dy-dx,z),
                            (x2+dx+dy,y2+dy-dx,z),(x2+dx-dy,y2+dy+dx,z)],
                      ((.073,.21),(.927,.21),(.927,.79),(.073,.79)))

    def stars(self, slot, x, y, z, radius):
        self.ground(slot,x,y,radius,z)
        for a in (pi/4,3*pi/4):
            dx,dy = radial(radius,a)
            self.quad(slot,[(x-dx,y-dy,z+radius),(x+dx,y+dy,z+radius),
                            (x+dx,y+dy,z-radius),(x-dx,y-dy,z-radius)])

    def ribbon(self, slot, path, widths):
        left = [.037,.034,.034,.037]
        right = [.963,.966,.966,.963]
        for i in range(len(path)-1):
            a,b = path[i],path[i+1]
            # Cross the quads so the edge-on beam still has a second luminous face.
            for ax,ay in [(1,0),(0,1)]:
                w,v = widths[i],widths[i+1]
                t0 = .095 if i == 0 else .21
                t1 = .905 if i == len(path)-2 else .79
                points = [(a[0]-w*ax,a[1]-w*ay,a[2]),(a[0]+w*ax,a[1]+w*ay,a[2]),
                          (b[0]+v*ax,b[1]+v*ay,b[2]),(b[0]-v*ax,b[1]-v*ay,b[2])]
                self.quad(slot,points,[(left[0],t0),(right[0],t0),(right[1],t1),(left[1],t1)])


def envelope(delay, keys):
    shifted = [(DEATH+delay+age,alpha) for age,alpha in keys]
    return [(0,0),(500,0),(2500,0)] + ([(DEATH,0)] if delay else []) + shifted + [(4000,0)]


def expansion(delay, keys):
    return [(DEATH+delay+age,value) for age,value in keys]


def bolt_path(height, sway, seed):
    rng = Random(seed)
    levels = (1,.89,.76,.66,.54,.43,.33,.20,.11)
    path = [(sway*(sin(i*1.66+seed)+rng.uniform(-.35,.35)),
             sway*rng.uniform(-.55,.55),18+height*z) for i,z in enumerate(levels)]
    return path+[(0,0,18)]


def charged_bolt(slots, height, width, sway, seed, duration, fork_count=2):
    edge_slot, body_slot, core_slot = slots
    path = bolt_path(height,sway,seed)
    widths = [width*f for f in (1,.83,1.04,.88,1,.82,.96,1.1,.84,.78)]
    edge = Layer(envelope(0,[(0,.35),(28,.88),(duration//2,.80),(duration,0)]),blend=BLEND)
    edge.ribbon(edge_slot,path,[w*1.25 for w in widths])
    body = Layer(envelope(0,[(0,.28),(28,.99),(duration//2,.91),(duration,0)]),blend=BLEND)
    body.ribbon(body_slot,path,widths)
    core = Layer(envelope(0,[(0,.28),(32,.91),(78,.59),(130,.27),(duration,0)]))
    core.ribbon(core_slot,path,[w*.25 for w in widths])
    for i in range(fork_count):
        x,y,z = path[3+2*i]
        side = 1 if i%2 else -1
        branch = [(x,y,z),(x+side*width,y-5,z-16),
                  (x+side*width*1.85,y+12,z-37),(x+side*width*2.25,y,z-51)]
        body.ribbon(body_slot,branch,[width*f for f in (.4,.29,.19,.055)])
    return [edge,body,core]


def impact_crown(slots, radius, height, rays, seed):
    body_slot, core_slot = slots
    rim = Layer(envelope(0,[(0,.04),(45,.96),(103,.90),(198,.62),(320,0)]),
                scales=expansion(0,[(0,.43),(71,.84),(188,1.06),(320,1.18)]),blend=BLEND)
    flash = Layer(envelope(0,[(0,.04),(48,.88),(112,.65),(218,0)]),
                  scales=expansion(0,[(0,.53),(71,.85),(218,1.12)]))
    rng = Random(seed)
    for index in range(rays):
        angle = index*tau/rays+rng.uniform(-.26,.26)
        width = radius*rng.uniform(.085,.13)
        a,b = radial(radius*.32,angle+.15)
        c,d = radial(radius*rng.uniform(.59,.76),angle-.12)
        e,f = radial(radius*rng.uniform(.86,1),angle)
        path = [(a,b,16),(c,d,height*rng.uniform(.75,1)),(e,f,height*.43)]
        rim.ribbon(body_slot,path,[width*.83,width,width*.20])
        flash.ribbon(core_slot,path,[width*.33,width*.42,width*.09])
    return [rim,flash]


def hit_sparks(slot, radius, count, seed, lifetime):
    spark = Layer(envelope(0,[(0,0),(56,.90),(188,.81),(lifetime,0)]),
                  scales=expansion(0,[(0,.42),(170,.85),(lifetime,1.25)]),
                  travel=[(DEATH,(0,0,0)),(DEATH+185,(0,0,24)),(DEATH+lifetime,(0,0,0))])
    rng=Random(seed)
    for i in range(count):
        x,y = radial(radius*rng.uniform(.43,.98),i*tau/count+rng.uniform(-.22,.22))
        spark.stars(slot,x,y,rng.uniform(24,48),rng.uniform(4,9))
    return spark


def storm_bolt(main=False, finale=False):
    slots = (13,8,12) if main else (15,9,14)
    height = 429 if main else 178
    width = 34 if finale else (30 if main else 11)
    return charged_bolt(slots,height,width,37 if main else 15,42 if main else 104,
                        318 if finale else (292 if main else 205),3 if main else 1)


def storm_emitters(main=False, finale=False):
    spark_size = (12,7.6,1.45) if main else (8.2,5.2,1.05)
    glow_size = (22,39,51) if main else (12,24,33)
    color = (.56,.47,1) if main else (.28,.65,1)
    return (
        ImpactEmitter("Impact electric sparks",26,245 if main else 195,.52,72,370,
                      .36 if main else .29,252 if finale else (205 if main else 104),
                      30 if main else 15,spark_size,((.98,.97,1),color,(.30,.52,.92)),
                      (255,232,0),tail=.103 if main else .086),
        ImpactEmitter("Impact afterglow",12,18 if main else 12,.48,77,0,
                      .45 if main else .35,64 if main else 31,49 if main else 24,
                      glow_size,((.82,.93,1),color,(.17,.26,.53)),(205,133,0),
                      additive=True,ground_aligned=True),
        ImpactEmitter("Early electric glints",39 if main else 34,250 if main else 200,
                      .46,76,295,.18 if main else .16,
                      103 if finale else (86 if main else 58),27 if main else 15,
                      (12,7.8,1) if main else (8.6,5.6,.7),
                      ((.89,.97,1),(.59,.78,1),(.26,.54,.86)),(251,123,0),additive=True),
    )


def storm_sigil(engraving, energy, flash):
    def trace(points, width, blue=True):
        engraving.ground_path(13,points,width+10,20)
        energy.ground_path(9 if blue else 8,points,width,24)
        flash.ground_path(14 if blue else 12,points,width*.76,41)

    # Axes connect nine runes to the three points of the central thunder seal.
    for i in range(9):
        angle = i*tau/9
        radial_x,radial_y = radial(1,angle)

        def at(radius, tangent):
            return (radius*radial_x-tangent*radial_y,
                    radius*radial_y+tangent*radial_x)

        trace([at(326,0),at(388,-29),at(459,-29),at(498,0)],13,False)
        trace([at(501,0),at(554,53),at(623,0),at(554,-53),at(501,0)],17)
        stroke = (
            [(594,-22),(559,15),(565,-11),(526,19)],
            [(593,0),(564,22),(542,0),(564,-22),(593,0),(521,0)],
            [(570,-27),(548,0),(570,27),(591,0),(524,0)],
        )[i%3]
        trace([at(radius,tangent) for radius,tangent in stroke],16,i%3!=1)
        trace([at(623,0),at(641,0)],11)
        for side in (-1,1):
            trace([at(509,side*67),at(556,side*94),at(608,side*69)],10,False)
            trace([at(607,side*107),at(632,side*95),at(638,side*77)],8)

    for i in range(3):
        angle = i*tau/3
        trace([radial(r,angle+a) for r,a in (
            (168,-.39),(300,-.22),(364,0),(300,.22),(168,.39),(212,0),(168,-.39),
        )],16,False)
        for side in (-1,1):
            trace([radial(r,angle+side*a) for r,a in (
                (217,.41),(255,.49),(294,.41),(317,.32),
            )],8)
    trace([radial(227,angle*pi/6) for angle in range(13)],10,False)
    trace([radial(175,angle*pi/3) for angle in range(7)],18)
    trace([(-30,107),(45,27),(1,27),(50,-104),(-50,-11),(-9,-11),(-30,107)],22)


def storm_field():
    radius = 660
    pulse = [(0,.98),(180,.98),(440,.83),(885,.81),(1040,.98),(1440,.83),(1885,.81),
             (2040,.98),(2440,.83),(2885,.81),(3040,1),(3290,.86),(3600,0),(3700,0),(4100,0)]
    border = Layer(pulse,blend=BLEND)
    border.ring(0,radius,27,12,96)
    engraving = Layer(pulse,blend=BLEND)
    engraving.ring(0,482,24,20,72)
    engraving.ring(0,155,17,20,36)
    energy = Layer(pulse,blend=BLEND)
    flash_alpha = []
    for start in (0,1000,2000,3000):
        flash_alpha.extend((start+t,a) for t,a in [(0,.55),(42,1),(114,.96),(244,.44),(375,0)])
    flash = Layer(flash_alpha+[(3600,0),(3700,0),(4100,0)],blend=BLEND)
    storm_sigil(engraving,energy,flash)
    flash.ring(1,radius,24,38,96)
    flash.ring(1,483,17,39,72)
    flash.ring(1,156,13,39,36)
    accents = Layer([(t,opacity*.84) for t,opacity in pulse])
    for index in range(9):
        start=index*tau/9
        accents.ring(1,radius-11,15,28,8,start+.10,tau/13)
        accents.ring(1,radius-34,8,27,5,start+.15,tau/19)
        accents.ring(1,470,10,27,8,start+.12,tau/13)
        flash.ring(1,585,14,43,5,start+.20,tau/24)
    charge_alpha,charge_scale = [],[]
    for start in (0,1000,2000,3000):
        charge_alpha.extend((start+t,a) for t,a in [(0,0),(76,.77),(210,.52),(459,0)])
        charge_scale.extend((start+t,s) for t,s in [(0,.27),(160,.57),(459,1)])
    charge = Layer(charge_alpha+[(3600,0),(4100,0)],scales=charge_scale)
    charge.ring(1,458,10,18,64)
    charge.ring(1,443,4,18,64)
    stars = Layer([(t,opacity*.56) for t,opacity in pulse],
                  rotations=[(t,-t*tau/4700) for t in range(0,3601,450)])
    rng = Random(264)
    for i in range(24):
        x,y = radial(rng.uniform(410,625),i*tau/24+rng.uniform(-.10,.10))
        stars.stars(10 if i%3 else 11,x,y,rng.uniform(16,30),rng.uniform(4,8))
    return [border,engraving,energy,accents,charge,stars,flash]


def single_strike(jump=False):
    size = 72 if jump else 120
    wave = Layer(envelope(0,[(0,.22),(42,.93),(140,.69),(310,.27),(470,0)]),
                 scales=expansion(0,[(0,.34),(118,.93),(470,1.25)]),blend=BLEND)
    wave.ground(4,0,0,size,15)
    after = Layer(envelope(0,[(0,.14),(64,.85),(184,.57),(505,0)]),blend=BLEND)
    after.ground(5,0,0,size*.9,9)
    flash = Layer(envelope(0,[(0,.1),(36,.89),(99,.64),(210,0)]))
    flash.stars(7,0,0,34,size*.31)
    body = charged_bolt((14,6,12),251 if jump else 457,12 if jump else 24,
                        14 if jump else 25,10 if jump else 53,194 if jump else 290,1 if jump else 2)
    crown = impact_crown((6,12),size,43 if jump else 77,4 if jump else 7,118)
    return [after,wave,*body,*crown,flash,hit_sparks(7,size,5 if jump else 10,81,505)]


def tail_strike():
    after = Layer(envelope(0,[(0,.21),(55,.82),(230,.62),(450,.34),(830,0)]),
                  scales=expansion(0,[(0,.59),(96,.98),(400,1.17),(830,1.30)]),blend=BLEND)
    after.ground(9,0,0,115,8)
    light = Layer(envelope(0,[(0,.24),(48,.91),(196,.68),(520,0)]))
    light.stars(10,0,0,37,34)
    body = charged_bolt((15,8,13),398,35,32,74,330,1)
    crown = impact_crown((8,13),95,67,7,127)
    return [after,*body,*crown,light,hit_sparks(11,109,16,243,720)]


def ints(*values): return pack("<"+"I"*len(values),*values)
def floats(*values): return pack("<"+"f"*len(values),*values)
def record(data): return ints(len(data)+4)+data
def chunk(tag,data): return tag+ints(len(data))+data


def track(tag,keys):
    return tag+ints(len(keys),1,0xffffffff)+b"".join(ints(t)+floats(*v) for t,v in keys)


def export(name,layers,texture,sequences=SEQUENCES,bound=650,emitters=()):
    extent = floats(bound,-bound,-bound,-90,bound,bound,bound)
    model = name.encode().ljust(340,b"\0")+extent+ints(0)
    seq = b"".join(s.encode().ljust(80,b"\0")+ints(a,b)+floats(0)+ints(s!="Stand")
                   +floats(0)+ints(0)+extent for s,a,b in sequences)
    textures = (texture,PARTICLE_TEXTURE) if emitters else (texture,)
    tex = b"".join(ints(0)+(f"war3mapTextures\\{t}").encode().ljust(260,b"\0")+ints(0) for t in textures)
    materials, geos, bones, pivots = [], [], [], []
    for i,layer in enumerate(layers):
        n = len(layer.vertices)
        material = ints(layer.blend,0x91,0,0xffffffff,0)+floats(1)+track(b"KMTA",[(t,(a,)) for t,a in layer.alpha])
        materials.append(record(ints(i,0)+b"LAYS"+ints(1)+record(material)))
        geo = (b"VRTX"+ints(n)+b"".join(floats(*v) for v in layer.vertices)+b"NRMS"+ints(n)+floats(0,0,1)*n
               +b"PTYP"+ints(1,4)+b"PCNT"+ints(1,3*len(layer.faces))
               +b"PVTX"+ints(3*len(layer.faces))+b"".join(pack("<3H",*face) for face in layer.faces)
               +b"GNDX"+ints(n)+bytes(n)+b"MTGC"+ints(1,1)+b"MATS"+ints(1,i)
               +ints(i,0,4)+extent+ints(3)+extent*3+b"UVAS"+ints(1)+b"UVBS"+ints(n)
               +b"".join(floats(*v) for v in layer.uv))
        geos.append(record(geo))
        node = f"Layer {i:02d}".encode().ljust(80,b"\0")+ints(i,0xffffffff,0x100)
        if layer.travel:
            node += track(b"KGTR",layer.travel)
        if layer.rotations:
            node += track(b"KGRT",[(t,(0,0,sin(a/2),cos(a/2))) for t,a in layer.rotations])
        if layer.scales:
            node += track(b"KGSC",[(t,(s,s,s)) for t,s in layer.scales])
        bones.append(record(node)+ints(0xffffffff,0xffffffff))
        pivots.append(floats(*layer.origin))
    particle_nodes = b""
    if emitters:
        particle_nodes = chunk(b"PRE2",b"".join(
            emitter.encode(i,1) for i,emitter in enumerate(emitters,len(layers))
        ))
        pivots.extend(floats(0,0,emitter.altitude) for emitter in emitters)
    return (b"MDLX"+chunk(b"VERS",ints(800))+chunk(b"MODL",model)+chunk(b"SEQS",seq)
            +chunk(b"MTLS",b"".join(materials))+chunk(b"TEXS",tex)+chunk(b"GEOS",b"".join(geos))
            +chunk(b"BONE",b"".join(bones))+chunk(b"PIVT",b"".join(pivots))+particle_nodes)


def main():
    # Keep the full tile sets to reproduce the approved quantized palettes.
    for name,tiles in ((ATLAS,burst_tiles()),(LIGHTNING_ATLAS,lightning_tiles())):
        (ASSETS/"war3mapTexturesNew"/name).write_bytes(atlas(tiles))
    (ASSETS/"war3mapTexturesNew"/PARTICLE_TEXTURE).write_bytes(particle_texture())
    for suffix,layers,texture in (
        ("strike",single_strike(),LIGHTNING_ATLAS),
        ("strike_jump",single_strike(jump=True),LIGHTNING_ATLAS),
        ("tail",tail_strike(),LIGHTNING_ATLAS), ("storm_field",storm_field(),ATLAS),
    ):
        name = "jd_leigong_"+suffix
        if suffix == "storm_field":
            data = export(name,layers,texture,STORM_FIELD_SEQUENCES,bound=1200)
        else:
            data = export(name,layers,texture)
        (ASSETS/"war3mapModelNew"/(name+".mdx")).write_bytes(data)
        print(name,len(layers),"layers",len(data),"bytes")
    for suffix,is_main,is_finale in (("storm",True,False),("storm_final",True,True),
                                     ("storm_impact",False,False)):
        name = "jd_leigong_"+suffix
        data = export(name,storm_bolt(is_main,is_finale),ATLAS,
                      emitters=storm_emitters(is_main,is_finale))
        (ASSETS/"war3mapModelNew"/(name+".mdx")).write_bytes(data)
        print(name,"native sparks and glow",len(data),"bytes")


if __name__ == "__main__":
    main()
