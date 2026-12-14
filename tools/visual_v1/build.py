"""Blender --background --factory-startup --python-exit-code 1 --python tools/visual_v1/build.py"""
import sys,struct,math,random,json
from pathlib import Path
from math import sin,cos,pi,tau,radians,sqrt
import bpy
import numpy as np
from mathutils import Vector as V, Euler, Quaternion
from collections import defaultdict
root=Path(__file__).resolve().parents[2]
art=root/'Art/VisualV1'
assets=root/'Build/vendor/assets'
models=assets/'war3mapModelNew'
textures=assets/'war3mapTexturesNew'
audit=root/'.codex_tmp/war3-model-import-visual-v1'
for p in [art,models,textures,audit]:p.mkdir(parents=True,exist_ok=True)
bpy.context.preferences.filepaths.save_version=0
random.seed(884)
def u(*x):return struct.pack('<%dI'%len(x),*x)
def f(*x):return struct.pack('<%df'%len(x),*x)
def st(s,n=80):return s.encode('ascii').ljust(n,b'\0')
def rec(b):return u(4+len(b))+b
def block(k,v):return k.encode()+u(len(v))+v
nil=0xffffffff
def track(key,data):
 return key.encode()+u(len(data),1,nil)+b''.join(u(t)+f(*q) for t,q in data)
def emit(path,data):
 if path.exists() and path.read_bytes()!=data and not path.name.startswith('jdv_'):raise FileExistsError(path)
 path.write_bytes(data)
# 色板依次为玄甲、金边、丝绸、长发、皮肤、深肤、玉石、高光、铁、白、棕、暗面、橙、青、红、黑
human='174658 E8A246 C4222E 182334 DC9669 984230 089DAB FFE29B 445A71 FFF8DA 793620 091626 FFA011 76F7FF E95129 0D101B'
beast='557083 E3AD5A 1C5378 233549 D3E0E0 8398AE 1098BA F9E2A9 455572 F5F8F6 865035 142340 448ACC 52F9FF D47662 090F20'
ruin='34535A B48040 293B39 1E3235 81988B 5A7270 388354 E4C991 365B4A 9CBA63 604334 112326 1D90AE 63FFF9 A07845 10202B'
# 等参 UV 分区内烘入褶皱、刻线、边缘高光与底部环境遮蔽
def atlas(name,palette,n,metal):
 cols=np.array([list(bytes.fromhex(x)) for x in palette.split()],float)
 colors=np.clip(cols[:,None,:]*np.linspace(.25,1.55,16)[None,:,None]+np.maximum(np.arange(16)-11,0)[None,:,None]*8,0,255).astype('uint8').reshape(256,3)
 y,x=np.indices((n,n));w=n//4;zone=y//w*4+x//w
 a=x%w/w;b=y%w/w
 g=np.random.default_rng(18).normal(0,.45,(n,n))
 spec=8.5+3.8*np.sin(pi*b)**.7-6*b+1.45*np.sin(tau*a)+g
 detail=(np.sin(112*a+2*np.sin(b*7))+np.sin(346*a+3*b))*1.1
 spec+=np.where(np.isin(zone,[3,5,9])|((zone==4)&('moon' in name)),detail,.0)
 spec+=np.where((zone==2)|(zone==0),2*np.sin(38*a+np.cos(b*4)),0)
 if metal:
  spec+=np.sin(21*a-4*b)*1.65+np.where(abs(b-.16)<.025,3,0)
  spec+=np.where(abs(b-.65-.065*np.cos(a*38))<.017,3,0)
 if 'stone' in name:spec+=np.sin(a*78+b*19)*np.sin(b*47)*1.35+g*1.6
 spec+=np.where((zone==13)|(zone==12),3,0)
 def indices(k):
  r=spec[::k,::k];return (zone[::k,::k]*16+np.clip(np.round(r),0,15)).astype('uint8')
 buf=bytearray(1180);buf[:28]=b'BLP1'+u(1,0,n,n,5,1)
 buf[156:]=np.c_[colors[:,::-1],np.full(256,255,np.uint8)].tobytes()
 for i in range(n.bit_length()):
  l=n>>i
  struct.pack_into('<I',buf,28+4*i,len(buf));struct.pack_into('<I',buf,92+4*i,l*l)
  buf.extend(indices(1<<i).tobytes())
 emit(textures/(name+'.blp'),buf)
 pixels=colors[indices(1)]
 image=bpy.data.images.new(name,width=n,height=n,alpha=False)
 image.pixels.foreach_set(np.dstack([(pixels[::-1]/255.)**2.2,np.ones((n,n))]).astype('float32').ravel())
 image.filepath_raw=str(art/(name+'.png'));image.file_format='PNG';image.save();image.pack()
 return image

def vec(x):return V(tuple(x))
def rad(r,a,z=0):return V((r*cos(a),r*sin(a),z))
def Q(x=0,y=0,z=0):return Euler(tuple(radians(v) for v in (x,y,z)),'XYZ').to_quaternion()
class Actor:
 def __init__(self,name,colors):
  self.name='jdv_'+name;self.colors=colors
  self.bones={};self.seq=[];self.chan=defaultdict(list);self.att=[]
  self.parts=defaultdict(lambda:[[],[],[],[]])
  self.bone('Root',None,(0,0,0))
 def bone(self,name,parent,pos):
  self.bones[name]=(len(self.bones),parent,V(pos))
 def at(self,name,bone,p):self.att.append((name+' Ref',bone,V(p)))
 def seqadd(self,name,dur,loop=False,speed=0):
  t=self.seq[-1][2]+200 if self.seq else 100
  self.seq.append((name,t,t+dur,not loop,speed))
 def key(self,name,r,rot=None,move=None,scale=None):
  t=round(self.seq[-1][1]+r*(self.seq[-1][2]-self.seq[-1][1]))
  if rot is not None:
   q=Q(*rot) if not isinstance(rot,Quaternion) else rot
   self.chan[name,'KGRT'].append((t,(q.x,q.y,q.z,q.w)))
  if move is not None:self.chan[name,'KGTR'].append((t,tuple(move)))
  if scale is not None:self.chan[name,'KGSC'].append((t,(scale,)*3 if isinstance(scale,(int,float)) else tuple(scale)))
 def mesh(self,b,c,points,uv,faces,m=0):
  vs,tex,ids,polys=self.parts[m];offset=len(vs)
  for p,(x,y) in zip(points,uv):
   vs.append(tuple(p));tex.append(((c%4+.055+.89*x)/4,(c//4+.055+.89*y)/4));ids.append(self.bones[b][0])
  for face in faces:polys.append(tuple(offset+j for j in face))
 def loft(self,b,c,levels,n=10,axis='z',m=0,twist=0):
  # 站立截面 (z,x,y,rx,ry) 或水平截面 (x,y,z,ry,rz)
  p=[];uv=[];faces=[]
  for j,(z,x,y,rx,ry) in enumerate(levels):
   for i in range(n):
    a=tau*i/n+twist
    pt=(x+rx*cos(a),y+ry*sin(a),z)
    p.append(pt if axis=='z' else (z,*pt[:2]))
    uv.append((i/n,1-j/(len(levels)-1)))
    if j:
     k=n*(j-1)+i;l=n*(j-1)+(i+1)%n
     faces.extend([(k,l,l+n),(k,l+n,k+n)])
  end=len(p)-n
  for i in range(1,n-1):faces.extend([(0,i+1,i),(end,end+i,end+i+1)])
  self.mesh(b,c,p,uv,faces,m)
 def ball(self,b,c,center,r,n=10,k=6,m=0):
  x,y,z=center;a,d,h=r
  self.loft(b,c,[(z+h*sin(t),x,y,a*cos(t),d*cos(t)) for t in np.linspace(-1.45,1.45,k)],n,m=m)
 def tube(self,b,c,points,widths,n=7,m=0,ratio=1,guide=None):
  p=list(map(V,points));verts=[];uv=[];faces=[];s=None
  for j,v in enumerate(p):
   t=(p[min(len(p)-1,j+1)]-p[max(0,j-1)]).normalized()
   if s is None:s=V(guide) if guide else (V((0,1,0)) if abs(t.y)<.93 else V((1,0,0)))
   s=(s-t*s.dot(t)).normalized();r=t.cross(s)
   for i in range(n):
    a=tau*i/n
    verts.append(v+widths[j]*(s*cos(a)+ratio*r*sin(a)));uv.append((i/n,1-j/(len(p)-1)))
    if j:
     k=n*(j-1)+i;l=n*(j-1)+(i+1)%n
     faces.extend([(k,l,l+n),(k,l+n,k+n)])
  end=len(verts)-n
  for i in range(1,n-1):faces.extend([(0,i+1,i),(end,end+i,end+i+1)])
  self.mesh(b,c,verts,uv,faces,m)
 def rod(self,b,c,p,q,w,end=None,n=7,m=0):self.tube(b,c,[p,q],[w,w if end==None else end],n,m)
 def ring(self,b,c,p,r,w,axis='x',m=1,begin=0,span=tau,n=24):
  pts=[]
  for i in range(n+1):
   a=begin+span*i/n;d=r*cos(a);e=r*sin(a)
   pts.append(V(p)+V((0,d,e) if axis=='x' else (d,0,e) if axis=='y' else (d,e,0)))
  self.tube(b,c,pts,[w]*(n+1),5,m)
 def output(self):
  name=self.name
  bpy.ops.wm.read_factory_settings(use_empty=True)
  bpy.context.preferences.filepaths.save_version=0
  bpy.context.preferences.filepaths.file_preview_type='NONE'
  scene=bpy.context.scene;scene.render.fps=50
  tex=[name+'_body',name+'_trim']
  images=[atlas(k,self.colors,1024 if not i else 512,i) for i,k in enumerate(tex)]
  arm=bpy.data.armatures.new(name);rig=bpy.data.objects.new(name,arm);scene.collection.objects.link(rig)
  bpy.context.view_layer.objects.active=rig;rig.select_set(True);bpy.ops.object.mode_set(mode='EDIT')
  for b,(i,parent,p) in self.bones.items():
   bone=arm.edit_bones.new(b);bone.head=p;bone.tail=p+V((0,5,0))
   if parent:bone.parent=arm.edit_bones[parent]
  bpy.ops.object.mode_set(mode='OBJECT')
  for (b,key),data in self.chan.items():
   obj=rig.pose.bones[b];attr={'KGRT':'rotation_quaternion','KGTR':'location','KGSC':'scale'}[key]
   for t,v in data:
    setattr(obj,attr,(v[3],*v[:3]) if key=='KGRT' else v)
    obj.keyframe_insert(data_path=attr,frame=t/20,group=b)
  scene.frame_start=5;scene.frame_end=round(self.seq[-1][2]/20)
  for title,t,_,_,_ in self.seq:scene.timeline_markers.new(title,frame=round(t/20))
  scene.frame_set(5)
  size=max(max(V(p).length for p in a[0]) for a in self.parts.values())
  S=math.ceil(size*1.35)
  ex=f(S*1.4,-S,-S,-S,S,S,S)
  seq=b''.join(st(s)+u(a,b)+f(speed)+u(flag)+f(0)+u(0)+ex for s,a,b,flag,speed in self.seq)
  mtls=geo=b'';count=0
  for ix,(m,(pts,uv,ids,faces)) in enumerate(sorted(self.parts.items())):
   mesh=bpy.data.meshes.new(name+str(m));mesh.from_pydata(pts,[],faces)
   assert not mesh.validate();mesh.update();n=len(pts);count+=len(faces)
   obj=bpy.data.objects.new(mesh.name,mesh);scene.collection.objects.link(obj)
   layer=mesh.uv_layers.new(name='Atlas')
   for j,loop in enumerate(mesh.loops):
    a,b=uv[loop.vertex_index];layer.data[j].uv=(a,1-b)
   mat=bpy.data.materials.new(['Body','Relief','Light'][m]);mat.use_nodes=True
   nodes=mat.node_tree.nodes;shader=nodes.get('Principled BSDF');t=nodes.new('ShaderNodeTexImage');t.image=images[min(m,1)]
   mat.node_tree.links.new(t.outputs[0],shader.inputs['Base Color'])
   if m==2:
    mat.node_tree.links.new(t.outputs[0],shader.inputs['Emission Color']);shader.inputs['Emission Strength'].default_value=1.7
   mesh.materials.append(mat)
   for b,(i,parent,p) in self.bones.items():
    group=[k for k,v in enumerate(ids) if v==i]
    if group:obj.vertex_groups.new(name=b).add(group,1,'REPLACE')
   obj.modifiers.new('Rig','ARMATURE').object=rig
   normals=[tuple(v.normal) for v in mesh.vertices]
   keys=[(a+round((b-a)*j/4),(.6+.33*sin(tau*j/4),)) for _,a,b,_,_ in self.seq for j in range(5)]
   layer=u(4 if m==2 else 0,145 if m==2 else 16,min(m,1),nil,0)+f(1)+(track('KMTA',keys) if m==2 else b'')
   mtls+=rec(u(m,0)+b'LAYS'+u(1)+rec(layer))
   groups=sorted(set(ids));indices=np.array(faces,'<u2').tobytes()
   geo+=rec(b'VRTX'+u(n)+np.array(pts,'<f4').tobytes()+b'NRMS'+u(n)+np.array(normals,'<f4').tobytes()
     +b'PTYP'+u(1,4)+b'PCNT'+u(1,len(faces)*3)+b'PVTX'+u(len(faces)*3)+indices
     +b'GNDX'+u(n)+bytes(groups.index(i) for i in ids)+b'MTGC'+u(len(groups))+u(1)*len(groups)
     +b'MATS'+u(len(groups),*groups)+u(ix,0,0)+ex+u(len(self.seq))+ex*len(self.seq)
     +b'UVAS'+u(1)+b'UVBS'+u(n)+np.array(uv,'<f4').tobytes())
  bones=piv=atts=b''
  for b,(i,parent,p) in self.bones.items():
   anim=b''.join(track(k,self.chan[b,k]) for k in ['KGTR','KGRT','KGSC'] if (b,k) in self.chan)
   bones+=rec(st(b)+u(i,self.bones[parent][0] if parent else nil,256)+anim)+u(nil,nil)
   piv+=f(*p)
  for i,(b,parent,p) in enumerate(self.att):
   atts+=rec(rec(st(b)+u(i+len(self.bones),self.bones[parent][0],2048))+bytes(260)+u(i));piv+=f(*p)
  data=b'MDLX'+block('VERS',u(800))+block('MODL',st(name,340)+ex+u(0))+block('SEQS',seq)+block('MTLS',mtls)
  data+=block('TEXS',b''.join(u(0)+st('war3mapTextures\\'+s+'.blp',260)+u(0) for s in tex))
  data+=block('GEOS',geo)+block('BONE',bones)+(block('ATCH',atts) if atts else b'')+block('PIVT',piv)
  emit(models/(name+'.mdx'),data)
  if self.att:
   wolf='moon' in name
   look=(86,0,109) if wolf else (1,0,122)
   pos=(223,-62,137) if wolf else (78,-24,130)
   cam=rec(st('Portrait')+f(*pos,.69,1200,3,*look))
   portrait=data.replace(st('Stand',80),st('Portrait',80),1).replace(st('Stand 2',80),st('Portrait Talk',80),1)+block('CAMS',cam)
   emit(models/(name+'_Portrait.mdx'),portrait)
  bpy.ops.wm.save_as_mainfile(filepath=str(art/(name+'.blend')))
  print(name,count,'triangles',len(self.bones),'bones',len(self.seq),'animations',flush=True)

def sun():
 a=Actor('sun',human)
 B,T,L,R,O=a.ball,a.tube,a.loft,a.rod,a.ring
 a.bone('Pelvis','Root',(0,0,61));a.bone('Torso','Pelvis',(0,0,70))
 a.bone('Head','Torso',(0,0,109));a.bone('Hair','Head',(-4,0,133))
 a.bone('Silk','Torso',(-10,0,103));a.bone('Seal','Torso',(-15,0,105))
 a.at('Origin','Root',(0,0,0));a.at('Overhead','Head',(0,0,152));a.at('Head','Head',(2,0,123));a.at('Chest','Torso',(3,0,90))
 p='Pelvis';t='Torso';h='Head'
 L(t,0,[(62,0,0,9,11),(74,0,0,10,12),(83,-1,0,11,15),(96,0,0,13,20),(102,-2,0,10,18),(106,0,0,7,8)],16)
 for i in range(4):
  z=72+6*i
  L(t,0,[(z,0,0,11+i,13+2*i),(z+5,0,0,11.5+i,15+2*i),(z+6,0,0,11+i,15+2*i)],16,m=1)
  L(t,1,[(z-.4,0,0,11.3+i,13.6+2*i),(z+.6,0,0,11.6+i,13.8+2*i)],16,m=1)
 for s in [-1,1]:
  for j in range(3):
   T(t,1,[(14,0,81+j*5),(13,s*8,86+j*5),(7,17*s,92+j*4)],[1.3,1.6,.3],5,1)
 L(p,10,[(61,0,0,12,16),(66,0,0,13,17),(71,0,0,12,15)],14)
 O(p,1,(13,0,66),5,1.5,n=14);B(p,12,(14,0,66),(2,3.8,3.8),8,4,2)
 R(t,4,(0,0,97),(0,0,117),7,6,12)
 for i in range(3):B(t,2,(0,-i,102+i*3),(15-i*2,18-i*2,5),12,4)
 # Jaw, brow, ears and swept locks
 L(h,4,[(109,5,0,4.7,4),(111,3,0,8,6),(116,1,0,10.4,9),(121,1,0,11,10),(129,0,0,11,10),(135,0,0,7,7)],16)
 B(h,3,(-3,0,128),(13,12,12),16,8)
 T(h,4,[(10,0,124),(13,0,117.9),(11.4,0,116.9)],[1,1.85,1.45],6)
 R(h,5,(11,-3.6,114.4),(11,3.6,114.4),.4,.36,6)
 for s in [-1,1]:
  B(h,4,(-1,10*s,118),(2.4,2.3,4.2),8,4)
  T(h,3,[(12,s,122),(11,4.6*s,123.7),(8,8*s,124.4)],[.45,1.1,.3],5)
  T(h,15,[(11.9,1.8*s,120.5),(11.35,4*s,120.6),(9.2,7*s,121.7)],[.3,1.1,.15],6)
  B(h,12,(12,4.1*s,120.7),(.6,.94,.68),8,4,2)
  T(h,3,[(5,8*s,132),(7,10*s,125),(6,10.4*s,116),(9,10*s,110)],[3,2.2,1,.08],6)
  for j in range(4):
   T(h,3,[(11-j*1.8,(1+j*2)*s,127-j*.4),(4-j,3*s+j*2*s,136-j*.9),(-7,3*s,140)], [1.6,3.7,2],7)
  R(h,1,(-7,2*s,137),(-3,8*s,146),2.8,.24,6,1)
 B(h,1,(-5,0,139),(6.7,6.7,4),10,4,1);B(h,12,(1,0,140),(1.5,3,3),8,4,2)
 for s in [-1,0,1]:
  T('Hair',3,[(-7,0,140),(-16,s*2,148),(-28,s*4,145),(-33,s*5,128),(-43,s*5,119),(-49,s*7,118)],[4,6,5,4,2.5,.15],7)
 for s in [-1,1]:
  T('Silk',2,[(-10,0,104),(-23,9*s,100),(-35,16*s,82),(-50,23*s,72),(-63,21*s,81)],[4,6,5,4,.16],6,ratio=.24)
  T('Silk',1,[(-11,0,104),(-23,14*s,100),(-35,20*s,82),(-50,26*s,72),(-63,21*s,81)],[.6,.7,.55,.38,.12],4,1)
 for i in range(2):O('Seal',1 if not i else 12,(-19,0,105),24+i*3,1 if not i else .51,m=1+i,n=32)
 for j in range(12):
  d=V((0,cos(tau*j/12),sin(tau*j/12)))
  R('Seal',1,V((-19,0,105))+d*24,V((-19,0,105))+d*(34 if j%3==0 else 29),1.9,.1,5,1)
 for s in [-1,1]:
  leg='Thigh'+str(s);shin='Shin'+str(s);arm='Arm'+str(s);fore='Cuff'+str(s)
  a.bone(leg,p,(0,8*s,61));a.bone(shin,leg,(3,12*s,34))
  T(leg,3,[(0,s*8,62),(0,10*s,51),(3,12*s,33)],[8.8,9,6],10)
  T(shin,0,[(3,12*s,35),(1,13*s,28),(-2,14*s,10),(-1,14*s,6)],[6,7,4,5],10)
  B(shin,3,(3,14*s,6),(11,6,5),10,5);B(shin,1,(9,14*s,6),(6,6,3.7),9,4,1)
  for z in (11,25,30):
   R(shin,1,(-2+(z-11)*.21,13.5*s,z),(-2+(z-11)*.21,13.5*s,z+2),5.9 if z==11 else 7.4,n=9,m=1)
  B(shin,8,(8,12*s,33),(3.4,6.4,8),8,5,1)
  R(shin,1,(10,12*s,38),(11,12*s,26),2.4,.25,6,1)
  a.at('Foot '+('Left' if s==1 else 'Right'),shin,(0,14*s,3))
  for j in range(3):
   z=62-j*7
   T(leg,0,[(-2,s*(11+2*j),z),(-4,s*(17+2*j),z-13),(-10,s*(22+2*j),z-26)], [9,11,10],7,ratio=.28,guide=(1,0,0))
   R(leg,1,(-20,s*(22+2*j),z-26),(0,s*(22+2*j),z-26),1,1,5,1)
  T(leg,2,[(10,s*5,62),(12,s*7,49),(11,10*s,33),(9,s*16,22)], [6,6,4,.25],7,ratio=.32)
  shoulder=(0,19*s,96);elbow=(16,26,75) if s==1 else (-3,-26,72)
  wrist=(36,21,84) if s==1 else (14,-17,82)
  a.bone(arm,t,shoulder);a.bone(fore,arm,elbow)
  a.at('Hand '+('Left' if s==1 else 'Right'),fore,wrist)
  T(arm,3,[shoulder,V(shoulder).lerp(V(elbow),.5),elbow],[8,7.7,5],10)
  T(fore,0,[elbow,V(elbow).lerp(V(wrist),.25),wrist],[5.7,6.8,4],10,1)
  for j in [.2,.72,.88]:
   R(fore,1,V(elbow).lerp(V(wrist),j),V(elbow).lerp(V(wrist),j+.07),7.4-3*j,n=9,m=1)
  B(fore,10,wrist,(5,4,5.5),8,5)
  B(arm,0,(0,21*s,97),(12,12,10),12,6,1)
  for j in range(5):
   T(arm,1,[(8-j*3,15*s,102),(7-j*3,22*s,109),(-j*4,32*s,106),(-7-j*5,(35+j)*s,99+j*2)],[2.7,4,3.5,.14],6,1,.48,(1,0,0))
  B(arm,1,(11,22*s,98),(3,6,6),9,5,1);B(arm,12,(13,22*s,98),(2,3.9,3.9),8,4,2)
 a.bone('SunArc','Cuff1',(36,21,84))
 for s in [-1,1]:
  def arc(x,z,dy=0):return (36+x,21+dy,84+z*s)
  pts=[arc(0,0),arc(0,10),arc(8,23),arc(4,37),arc(-10,50),arc(-6,59)]
  T('SunArc',1,pts,[2,3,5,3,2.1,.1],8,1)
  T('SunArc',2,[(x,y-3,z) for x,y,z in pts],[1,2.2,3,1.8,1,.1],6,1)
  # A separate draw joint moves the center of the string during attacks.
  if 'Draw' not in a.bones:a.bone('Draw','SunArc',arc(-15,0))
  R('SunArc',7,arc(-10,50),arc(-15,0),.34,n=4,m=2)
  for i in [-4,-2]:a.parts[2][2][i]=a.bones['Draw'][0]
  for i in [-3,-1]:a.parts[2][2][i]=a.bones['Draw'][0]
  for j in range(4):
   T('SunArc',1,[arc(7,16+4*j),arc(16,23+4*j),arc(18,33+5*j)],[2.5,3,.1],5,1)
 O('SunArc',1,(40,21,84),13,1.6,'y',n=20)
 B('SunArc',12,(40,21,84),(4.2,4.2,4.2),9,5,2)
 for s in [-1,1]:
  for j in range(3):
   T(p,0,[(-6,6*s,61),(-14,(6+j*4)*s,46),(-17,(7+j*6)*s,23),(-24,(9+j*7)*s,14+j*5)],[7,8,6,.24],6,ratio=.24)
   T(p,1,[(-11,6*s,60),(-17,(7+j*4)*s,46),(-19,(9+j*6)*s,23),(-24,(9+j*7)*s,14+j*5)],[1,1,.9,.1],4,1)
  for j in range(4):
   T(h,3,[(10,s*(3+j),129),(10-j,9*s,130-j),(1-j*3,12*s,123-j),(-9-j*3,11*s,111-j*2)],[1.5,2.5,2.2,.09],6)
  for j in range(3):
   T(t,1,[(14,0,91),(14.5,s*(6+j*2),94-j),(9,s*(14+j*2),101-j*1.5)],[1.5,1.1,.2],6,1)
  for j in range(4):
   T('Arm'+str(s),1,[(4,s*29,102-j),(0,s*33,100-j*2),(-10-j*2,s*(36-j),95-j*2)],[2.8,3,.1],7,1,.42)
 for j in range(7):
  R(p,1,(11*cos(j*.44),16*sin(j*.44),62),(12*cos(j*.44),17*sin(j*.44),69),.9,.9,5,1)
 for title,dur,motion in [('Stand',2000,'idle'),('Stand 2',2400,'look'),('Walk',800,'walk'),('Attack',600,'shot'),('Attack 2',600,'shot2'),('Spell',800,'cast'),('Spell Channel',1200,'charge'),('Spell Slam',1200,'wake'),('Death',1300,'die'),('Birth',1300,'rise'),('Dissipate',1600,'fade')]:
  a.seqadd(title,dur,motion in ['idle','look','walk'],270 if motion=='walk' else 0)
  times=[0,.18,.3,1/3,.49,.75,1] if motion.startswith('shot') else [j/8 for j in range(9)]
  for r in times:
   w=sin(tau*r);run=w if motion=='walk' else 0
   die=min(1,(r if motion=='die' else 1-r)*1.25) if motion in ['die','rise'] else int(motion=='fade')
   aim=sin(pi*r) if motion in ['cast','charge','wake'] else max(0,min(1,r*3.4,(1-r)*2)) if motion.startswith('shot') else 0
   release=(max(0,1-abs(r-.49)*5.7) if motion.startswith('shot') else 0)
   a.key('Draw',r,move=(-29*aim*(1-release),-20*aim*(1-release),0))
   a.key('Root',r,move=(0,0,abs(run)*3-46*die+(r*105 if motion=='fade' else .9*w)))
   a.key(p,r,(0,-86*die,run*6))
   a.key(t,r,(0,abs(run)*9-aim*5,w*3-aim*16))
   a.key(h,r,(0,-w*3+die*17,aim*14+(w*24 if motion=='look' else 0)))
   a.key('Hair',r,(w*10,run*18+w*7,5*cos(tau*r)))
   a.key('Silk',r,(w*8,-w*12-abs(run)*25,w*9))
   a.key('Seal',r,(r*360,0,0),scale=1+(.38*aim if motion=='wake' else .04*w))
   for s in [-1,1]:
    a.key('Thigh'+str(s),r,(0,-run*s*31,0));a.key('Shin'+str(s),r,(0,max(0,s*cos(tau*r))*39 if motion=='walk' else 0,0))
    if s==1:
     up=(42 if motion=='wake' else 20 if motion=='cast' else 6 if motion=='charge' else 0)*aim
     a.key('Arm1',r,(0,-aim*57+run*11-2*w-up,-aim*10));a.key('Cuff1',r,(0,aim*78,0))
     a.key('SunArc',r,((28 if motion=='shot2' else 6)*aim,-21*aim+12*(1-aim),0))
    else:
     a.key('Arm-1',r,(0,aim*72+release*21-run*24,aim*8))
     a.key('Cuff-1',r,(0,-aim*68-release*9,aim*34))
   if motion=='fade':a.key('Root',r,scale=max(.001,1-r*r))
 a.output()

def moon():
 a=Actor('moon',beast);B,T,L,R,O=a.ball,a.tube,a.loft,a.rod,a.ring
 a.bone('Spine','Root',(0,0,78));a.bone('Neck','Spine',(47,0,90))
 a.bone('Skull','Neck',(75,0,111));a.bone('Jaw','Skull',(89,0,100))
 a.bone('Tail','Root',(-64,0,80));a.bone('Brush','Tail',(-108,0,60))
 h='Skull';t='Spine';k='Neck'
 a.at('Origin','Root',(0,0,0));a.at('Overhead',h,(65,0,165));a.at('Head',h,(98,0,114));a.at('Chest',k,(69,0,78))
 L(t,0,[(-79,0,73,9,16),(-65,0,81,24,25),(-47,0,83,26,27),(-24,0,81,20,23),(0,0,80,23,26),(27,0,84,32,36),(48,0,84,32,39),(65,0,86,27,32),(74,0,91,17,21)],20,'x')
 T(k,5,[(32,0,85),(55,0,99),(69,0,108),(82,0,109)],[31,38,30,24],18)
 L(h,4,[(65,0,112,18,18),(76,0,114,28,27),(91,0,115,27,26),(104,0,112,22,21),(113,0,110,15,14),(136,0,108,10,8)],18,'x')
 L(h,3,[(86,0,130,14,8),(105,0,125,10,7),(117,0,114,6,5),(133,0,112,7,3)],10,'x')
 B(h,15,(136,0,109),(6,10.7,6.4),12,6)
 B('Jaw',15,(114,0,99),(23,12,6.2),12,6)
 T('Jaw',4,[(87,0,100),(108,0,93),(132,0,94)],[14,12,8],12,ratio=.55)
 for s in [-1,1]:
  T(h,3,[(78,17*s,126),(77,20*s,139),(69,27*s,160)],[13,10,.48],9,ratio=.68)
  T(h,0,[(85,17*s,131),(83,21*s,140),(70,27*s,157)],[8,6,.4],7,ratio=.6)
  T(h,15,[(111,s*10,113),(105,19*s,117),(95,25*s,121)],[1.9,5,1.3],8)
  T(h,13,[(113,12*s,114),(110,19*s,117),(98,26*s,121)],[.5,3.3,.32],8,2)
  B(h,13,(109,19*s,117),(3.2,3.7,2.6),9,5,2)
  for i in range(3):
   T(k,13,[(75-i*8,34*s,120),(65-i*8,39*s,126),(43-i*9,48*s,143+i*3)],[2,3,.1],6,2)
  T(t,1,[(31,31*s,88),(9,28*s,76),(-13,21*s,75),(-38,26*s,86)],[3.5,3,2,1],7,1)
  for i in range(5):
   R(t,13,(15-8*i,s*(29-i),82),(8-8*i,s*(28-i),75),1.2,.18,5,2)
  T(h,3,[(110,10*s,118),(103,20*s,124),(83,27*s,134)],[2,5,.2],7)
  T(h,1,[(112,5*s,122),(96,11*s,138),(82,17*s,142)],[1,3.5,.26],6,1)
  for i in range(6):
   x=130-i*4
   R(h,9,(x,(10+i*.72)*s,102),(x-1,(10+i*.72)*s,92 if i==1 else 97),2,.22,7)
  R('Jaw',9,(126,10*s,93),(129,11*s,102),2.5,.18,8)
  for j in range(7):
   T(h,9 if j%3==1 else 4,[(95,(16+j%2*4)*s,123-4*j),(82,26*s,120-4*j),(61,39*s,124-j*6)],[6.8,7.4,.11],7,ratio=.56)
 B(h,1,(96,0,137),(11,10,3),10,6,1);B(h,13,(97,0,140),(8,6,2.7),8,5,2)
 # Silver mane in asymmetric layers around the neck
 for j in range(5):
  for i in range(21):
   ang=tau*(i+.5*(j%2))/21
   def lock(x,r,z=0):return (x,r*cos(ang),101+r*sin(ang)+z)
   x=78-j*8+random.uniform(-3,3);r=22+j*1.9
   color=random.choice([4,5,9,4]) if j<3 else random.choice([0,5,5,3])
   line=[lock(x,r),lock(x-11,r+8),lock(x-21,r+13),lock(x-37-random.random()*14,r+18+random.uniform(-4,5),3)]
   T(k,color,line,[7,9.5,6,.24],6,ratio=.48,guide=(0,-sin(ang),cos(ang)))
   if (i+j)%4==0:
    R(k,13,line[-2],line[-1],2.4,.25,5,2)
 for s in [-1,1]:
  for front in [0,1]:
   side=('F' if front else 'H')+str(s)
   top=(42 if front else -52,21*s,79);joint=(28 if front else -31,24*s,46)
   ankle=(44 if front else -65,25*s,21);toe=(49 if front else -60,26*s,9)
   a.bone(side,t if front else 'Root',top);a.bone('Leg'+side,side,joint);a.bone('Paw'+side,'Leg'+side,ankle)
   if front:a.at('Hand '+('Left' if s==1 else 'Right'),'Paw'+side,toe)
   else:a.at('Foot '+('Left' if s==1 else 'Right'),'Paw'+side,toe)
   B(side,0,top,(23,15,29),13,7)
   T(side,5,[top,V(top).lerp(V(joint),.56),joint],[16,15,9],12,ratio=1.24)
   T('Leg'+side,4,[joint,V(joint).lerp(V(ankle),.32),ankle],[10,9,6.4],10)
   T('Paw'+side,4,[ankle,toe],[6.5,9],10)
   B('Paw'+side,4,toe,(15,11,8.2),11,6)
   for j in range(-1,2):
    x,y,z=toe;B('Paw'+side,9,(x+9,y+j*6,z-2),(8,4.3,5.4),8,5)
    R('Paw'+side,15,(x+14,y+j*6,6),(x+21,y+j*6,2),2.3,.18,6)
   for q in [.56,.78]:
    R('Leg'+side,1,V(joint).lerp(V(ankle),q),V(joint).lerp(V(ankle),q+.12),10,9,10,1)
   x=top[0];z=top[2]+10
   B(side,1,(x,34*s,z),(23,9,22),13,7,1)
   B(side,11,(x,38*s,z),(20,7,19),12,6,1)
   O(side,1,(x,44*s,z),15,2.3,'y',1,.55,5,19)
   O(side,13,(x+1,46*s,z+1),10,1.8,'y',2,.9,4.5,16)
   for j in range(3):
    R(side,7,(x-12+8*j,43*s,z+9),(x-23+8*j,46*s,z+24-j*3),4,.15,6,1)
 for i in range(6):
  x=-54+12*i
  for s in [-1,1]:
   T(t,3,[(x+8,s*9,101),(x,s*15,106),(x-19,s*23,113)],[7,9,.28],6,ratio=.55)
 T('Tail',0,[(-58,0,86),(-79,0,80),(-101,0,63),(-111,0,59)],[11,16,16,12],14)
 T('Brush',5,[(-103,0,61),(-122,0,57),(-139,0,68),(-159,0,79)],[15,16,11,.2],12)
 for j in range(13):
  d=rad(1,tau*j/13);s=V((0,d.x,d.y))
  T('Brush',4 if j%2 else 0,[V((-106,0,61))+s*9,V((-125,0,60))+s*15,V((-147,0,74))+s*16],[6,5,.14],6)
 for title,dur,motion in [('Stand',2400,'idle'),('Stand 2',2100,'sniff'),('Walk',900,'walk'),('Walk Fast',620,'run'),('Attack',800,'bite'),('Attack 2',800,'claw'),('Spell Channel',1740,'crouch'),('Spell Slam',640,'leap'),('Spell',1600,'howl'),('Death',1240,'death'),('Decay Flesh',2000,'fade')]:
  a.seqadd(title,dur,motion in ['idle','sniff','walk','run'],285 if motion=='walk' else 460 if motion=='run' else 0)
  for j in range(13):
   r=j/12;phase=r*tau;w=sin(phase);hit=sin(pi*r)**2
   run=motion in ['walk','run'];gallop=motion=='run'
   low=min(1,r*3) if motion=='crouch' else 0;leap=hit if motion=='leap' else 0
   die=min(1,r*1.38) if motion=='death' else int(motion=='fade')
   howl=hit if motion=='howl' else 0;bite=hit if motion=='bite' else 0;claw=hit if motion=='claw' else 0
   a.key('Root',r,(83*die,0,0),move=(0,0,-50*die+leap*24-8*low+(abs(w)*5 if run else w*.7)-(r*115 if motion=='fade' else 0)))
   a.key(t,r,(0,low*11+4*bite-6*howl-7*leap-7*claw,w*(4 if run else 1)))
   a.key(k,r,(0,low*10-19*howl+2*w-10*bite,claw*12))
   a.key(h,r,(0,-28*howl-11*low+10*bite+5*w*int(motion=='sniff'),w*(15 if motion=='sniff' else 3)))
   a.key('Jaw',r,(0,5+22*howl+28*bite+3*w,0))
   a.key('Tail',r,(0,w*8+leap*17+10*die,14*w));a.key('Brush',r,(0,cos(phase)*14,18*cos(phase)))
   for s in [-1,1]:
    for front in [0,1]:
     side=('F' if front else 'H')+str(s)
     w1=phase+(pi if front else 0)+(0 if s==1 else (.74 if gallop else pi))
     stride=(39 if gallop else 26)*sin(w1) if run else 0
     lift=max(0,cos(w1))*(35 if front else -38) if run else 0
     swing=claw*(1 if s==-1 and front else 0)
     a.key(side,r,(swing*37,stride-24*low+leap*(-57 if front else 32)-swing*66,0))
     a.key('Leg'+side,r,(0,lift+low*37+leap*15+swing*15,0))
     a.key('Paw'+side,r,(0,-stride-lift*.4+leap*26+swing*37,0))
 a.output()
if __name__=='__main__':
 sun();moon()
