"""Rebuild block 2 from the untouched map backup. No height or path edits."""
import struct,math,random,json,sys
from pathlib import Path
from collections import Counter
ROOT=Path(__file__).resolve().parents[2]
work=ROOT/'.codex_tmp/war3-model-import-visual-v1'
base=Path(sys.argv[1]) if len(sys.argv)>1 else work/'before'
rel=Path('Build/projects/JiuDou/w3x/map')
dest=ROOT/rel
src=base/rel
read=lambda n:(src/('war3map.'+n)).read_bytes()
b=bytearray(read('w3e'));sh=bytearray(read('shd'))
d=read('doo');bounds=struct.unpack_from('<4f',read('w3r'),8+16+12+8+1+4)
assert bounds==(-2016,2176,1984,6944),bounds
x1,y1,x2,y2=bounds
def inside(x,y,inset=0):return x1+inset<x<x2-inset and y1+inset<y<y2-inset
assert struct.unpack_from('<II',b,81)==(129,129)
assert b[17:41]==b'LdrtLdroLdrgLrokLgrsLgrd'
assert len(b)==97+7*129**2 and len(sh)==512*512
assert len(d)==24+50*struct.unpack_from('<I',d,12)[0]
rng=random.Random(317)
original=[]
for off in range(16,len(d)-8,50):
 x,y=struct.unpack_from('<ff',d,off+8)
 if inside(x,y): original.append([d[off:off+4].decode(),round(x),round(y)])
placements=[]
def add(kind,x,y,r=0):placements.append([kind,x,y,r])
for x,y in [(-1390,6160),(-1030,5330),(1260,5810),(1400,3190),(-1040,2930),(670,6390)]:
 add('stone',x,y,rng.randrange(8)*45)
 add('mist',x,y)
 for k in range(3):
  ang=math.tau*k/3+.6;add('fern',x+round(math.cos(ang)*155),y+round(math.sin(ang)*155),k*70)
for x,y,r in [(-1580,5170,25),(-810,6290,-15),(1130,6210,-38),(1430,3610,88),(-780,2780,16),(-1430,3630,65),(920,2810,0)]:
 add('ruin',x,y,r)
 for k in [-1,1]:add('fern',x+134*k,y-107,r)
for i in range(11):
 x=rng.choice([-1,1])*rng.randint(1380,1740)
 y=rng.randint(2650,6590)
 add('fern',x,y,rng.randrange(360))
for k,x,y,r in placements:assert inside(x,y,130)
def shade(x,y,rx,ry,crown):
 for j in range(-6,7):
  for i in range(-6,7):
   u,v=int((x+8192)//32)+i,int((y+8192)//32)+j
   px,py=u*32-8176,v*32-8176
   if not inside(px,py,40):continue
   dist=((px-x)/rx)**2+((py-y)/ry)**2
   if dist<1 and (not crown or rng.random()>dist*.62):sh[v*512+u]=255
for kind,x,y in original:
 if kind in ('BTtw','BTtc'):
  shade(x+51,y-44,124,95,True);shade(x,y,48,36,False)
 else:shade(x+20,y-16,53,38,False)
for k,x,y,ang in placements:
 if k=='ruin':
  for i in (-103,0,100):shade(x+i*math.cos(math.radians(ang))+23,y+i*math.sin(math.radians(ang))-18,88,65,False)
 if k=='stone':shade(x+27,y-32,113,96,False)
 if k=='fern':shade(x,y,45,38,False)
before=[];after=[];counts=Counter()
for j in range(129):
 for i in range(129):
  x,y=i*128-8192,j*128-8192
  if not inside(x,y):continue
  off=97+(j*129+i)*7+4;old=b[off]&15
  before.append([x,y,old])
  if inside(x,y,152) and old in (0,1,2,3,4,5):
   r=rng.random();noise=math.sin(x/254)+math.sin(y/203)+math.cos((x+y)/337)+.9*r
   line=abs(x-.72*(y-4590)-225*math.sin(y/546))
   border=min(x-x1,x2-x,y-y1,y2-y)
   kind=5 if border<550 and noise>.15 else 4 if noise>1.13 else 2 if noise>-.6 else 0
   if line<214:kind=3 if r>.20 else 0
   elif line<363:kind=0 if r<.7 else 2
   elif border<660 and r>.76:kind=1
   b[off]=(b[off]&240)|kind
  counts[b[off]&15]+=1
  after.append([x,y,b[off]&15])
assert len(counts)==6 and all(a==b0 or (i>=97 and (i-97)%7==4 and a>>4==b0>>4) for i,(a,b0) in enumerate(zip(b,read('w3e'))))
for name,data in [('w3e',b),('shd',sh)]:
 p=dest/('war3map.'+name);assert p.read_bytes() in (data,read(name));p.write_bytes(data)
for name in ['wpm','w3r','doo']:assert (dest/('war3map.'+name)).read_bytes()==read(name)
code="""--- 第二区的装饰仅创建特效，由战场清理流程统一释放，无碰撞、无随机数。
local placements = {
"""+''.join('    {"%s", %d, %d, %d},\n'%tuple(item) for item in placements)+r'''}

local function dress(field)
    for _, point in ipairs(placements) do
        field.hold("war3mapModel\\jdv_" .. point[1] .. ".mdx", point[2], point[3], math.huge, point[4])
    end
end

JiuDou.publish("gameplay.adventure.forest", { dress = dress })
'''
(ROOT/'Build/projects/JiuDou/scripts/globals/jiudou/gameplay/adventure/forest.lua').write_text(code,encoding='utf8')
(work/'terrain.json').write_text(json.dumps(dict(original=original,placements=placements,before=before,after=after)),encoding='utf8')
print('Decor',len(placements),'shadow',sum(v>0 for v in sh),'changed',sum(a!=b for a,b in zip(before,after)),counts)
