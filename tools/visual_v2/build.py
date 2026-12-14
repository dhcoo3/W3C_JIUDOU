"""Blender-only. Build an isolated V2 candidate using the project's MDX 800 writer."""
from pathlib import Path
import sys,math,json,os
from math import sin,cos,pi,tau,radians,sqrt,atan2
from mathutils import Vector as V, Quaternion, Euler
import bpy
here=Path(__file__).resolve().parent
sys.path.insert(0,str(here.parent/'visual_v1'))
import build as legacy
sys.path.pop(0)
sys.path.insert(0,str(here))
Q=legacy.Q
base=here.parents[1]
out=base/'outputs/JiuDou-Visual-V2'
art=base/'Art/VisualV2'
gray='--clay' in sys.argv
folder=(base/'.codex_tmp/v2-clay' if gray else out)
legacy.models=folder/'Build/vendor/assets/war3mapModelNew'
legacy.textures=folder/'Build/vendor/assets/war3mapTexturesNew'
legacy.art=folder/'clay' if gray else art
for p in [out,art,legacy.art,legacy.models,legacy.textures]:p.mkdir(exist_ok=True,parents=True)
if not gray:
 def texture(name,palette,n,metal):
    image=bpy.data.images.load(str(art/(name+'.png')))
    assert image.size[0]==n and image.size[1]==n
    image.pack()
    return image
 legacy.atlas=texture
zero=V((0,0,0))
ident=Q()
def mix(u,v,t):return V(u).lerp(V(v),t)
def clamp(t):return min(max(t,0),1)
def smooth(t):
 t=clamp(t);return t*t*(3-2*t)
def curve(t,*values):
 if t<=values[0][0]:return values[0][1]
 for (x,a),(y,b) in zip(values,values[1:]):
    if t<=y:return a+(b-a)*smooth((t-x)/(y-x))
 return values[-1][1]
def solve(a,b,l1,l2,pole):
 v=b-a;length=v.length
 n=v.normalized();side=V(pole);side=(side-n*side.dot(n)).normalized()
 mid=(length*length+l1*l1-l2*l2)/(2*max(.1,length))
 return a+n*mid+side*sqrt(max(0,l1*l1-mid*mid))
def limb(a,b,x,y):return (V(b)-V(a)).rotation_difference(y-x)
def side(s):return 'L' if s==1 else 'R'

class Sculpt(legacy.Actor):
 def __init__(self,title):
    super().__init__(title,legacy.human if title=='sun' else legacy.beast)
    self.world={};self.manifest=[];self.last={};self.skin={}
 def mesh(self,b,c,points,uv,faces,m=0):
    # Face and relief islands use art-space UVs. All other regions have gutters.
    if c=='paint':
        if gray:uv=[(.128,.36)]*len(uv)
        else:uv=[(u/1254,v/1254) for u,v in uv]
    else:
        uv=[((c%4+.05+.9*max(0,min(1,u)))/4,(c//4+.045+.91*max(0,min(1,v)))/4) for u,v in uv]
        if self.name=='jdv_sun':m=max(1,m)
    vs,tex,ids,polys=self.parts[m]
    off=len(vs)
    for p,q in zip(points,uv):vs.append(tuple(p));tex.append(q);ids.append(self.bones[b][0])
    for f in faces:polys.append(tuple(i+off for i in f))
 def grid(self,b,c,rows,coords=None,m=0,flip=False):
    w=len(rows[0]);p=[];uv=[];tri=[]
    for j,row in enumerate(rows):
        for i,v in enumerate(row):
            p.append(v);uv.append(coords[j][i] if coords else (i/(w-1),j/(len(rows)-1)))
            if i*j:
                z=len(p)-1
                for f in [(z-w-1,z-w,z),(z-w-1,z,z-1)]:tri.append(f[::-1] if flip else f)
    self.mesh(b,c,p,uv,tri,m)
 def blade(self,b,c,edges,depth=(0,0,1),m=1,edge=None):
    # A folded, tapered leaf with independently shaped leading/trailing edges.
    rows=[]
    for j,(l,r) in enumerate(edges):
        l,r=V(l),V(r)
        rows.append([l,l.lerp(r,.46)+V(depth)*min(1,(l-r).length*.28),r])
    self.grid(b,c,rows,m=m)
    if edge is not None:self.tube(b,edge,[r[0] for r in rows],[.75]*(len(rows)-1)+[.11],5,1)
 def begin(self,t):
    self.world={};self.t=t
 def pose(self,b,pos=None,q=None,scale=None):
    _,parent,pivot=self.bones[b]
    orig,pq=self.world[parent] if parent else (zero,ident)
    pos=orig+pq@pivot if pos is None else V(pos)
    q=pq if q is None else q
    qr=pq.inverted()@q
    if b in self.last and qr.dot(self.last[b])<0:qr.negate()
    self.last[b]=qr
    self.key(b,self.t,qr,pq.inverted()@(pos-orig)-pivot,scale)
    self.world[b]=(pos-q@pivot,q)
 def tr(self,b,v):
    org,q=self.world[b];return org+q@V(v)
 def rotate(self,b,angles):
    parent=self.bones[b][1]
    self.pose(b,q=self.world[parent][1]@Q(*angles))
 def segment(self,b,tip,start,end):
    rest=self.bones[b][2]
    # Orient an independent surface basis along each limb. Per-axis stretch
    # follows both IK sockets exactly without scaling the child joint.
    if b not in self.skin:
        skin='Surface_'+b
        self.bone(skin,b,rest)
        axis=V((1,0,0)).rotation_difference(V(tip)-rest)
        self.skin[b]=(skin,axis)
        for vs,uv,ids,faces in self.parts.values():
            for i,index in enumerate(ids):
                if index==self.bones[b][0]:
                    vs[i]=tuple(rest+axis.inverted()@(V(vs[i])-rest))
                    ids[i]=self.bones[skin][0]
    skin,axis=self.skin[b];q=limb(rest,tip,start,end)
    self.pose(b,start,q)
    self.pose(skin,start,q@axis,((end-start).length/(V(tip)-rest).length,1,1))
 def clip(self,title,dur,loop=False,speed=0,keys=()):
    self.seqadd(title,dur,loop,speed)
    self.last={}
    # Bake IK into the linear tracks supported by classic Warcraft.
    n=math.ceil(dur/(6 if self.name=='jdv_sun' and title.startswith('Attack') else 14 if title.startswith('Walk') else 32))
    times=sorted({round(j*dur/n) for j in range(n+1)}|set(keys))
    for ms in times:
        self.begin(ms/dur)
        yield ms/dur,ms
        assert self.world.keys()==self.bones.keys(),self.bones.keys()-self.world.keys()
 def finish(self):
    # Slot order is the ABI shared by the map scripts, normal unit and portrait.
    count=sum(len(p[3]) for p in self.parts.values())
    print('V2',self.name,count,'triangles',len(self.bones),'joints',flush=True)
    self.output()
    metadata=dict(model=self.name,triangles=count,bones=len(self.bones),clips=self.seq)
    (folder/(self.name+'.json')).write_text(json.dumps(metadata,indent=2))
    # Reframe and animate only the upper body in a dedicated portrait resource.
    raw=(legacy.models/(self.name+'.mdx')).read_bytes()
    portrait=(legacy.models/(self.name+'_Portrait.mdx'))
    wolf=self.name.endswith('moon')
    look=(91,0,103) if wolf else (1,0,133)
    cam=(211,-74,127) if wolf else (49,-13,138)
    if not wolf:
        # Baked portrait art already includes key / bounce light. Remove the second
        # lighting pass from just this camera's face and embossed shoulder layer.
        key=b'LAYS'+legacy.u(1,28,0,16,0,legacy.nil,0)+legacy.f(1)
        assert raw.count(key)==1
        raw=raw.replace(key,key[:16]+legacy.u(17)+key[20:])
    shot=legacy.rec(legacy.st('Portrait')+legacy.f(*cam,.71,1200,3,*look))
    short=raw.replace(legacy.st('Stand',80),legacy.st('Portrait',80),1).replace(legacy.st('Stand 2',80),legacy.st('Portrait Talk',80),1)
    portrait.write_bytes(short+legacy.block('CAMS',shot))
if __name__=='__main__':
 for f in ('anatomy','archer','wolf'):
    path=here/(f+'.py')
    if path.exists():exec(compile(path.read_text(encoding='utf8'),str(path),'exec'),globals())

