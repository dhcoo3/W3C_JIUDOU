"""Rest proportions. Remap geometry, joints and sockets together, before IK baking."""
def reshape(a,transform):
 for vertices,uv,ids,faces in a.parts.values():
    by_id=list(a.bones.keys())
    vertices[:]=[tuple(transform(by_id[i],V(p))) for p,i in zip(vertices,ids)]
 for b,(i,parent,pos) in a.bones.items():
    a.bones[b]=(i,parent,transform(b,pos))
 a.att=[(tag,b,transform(b,p)) for tag,b,p in a.att]

def adult(a,limbdata):
 # 145.2 to crown, 125.0 to chin. Hips 75.4, acromion 114.8.
 def f(b,v):
    x,y,z=v
    if b in ('Brow','Knot','Tress'):
        return V((.638*x,.638*y,125+.626*(z-108)))
    if b.startswith('Mantle'):
        return V((x*.78,y*.78,114.84+(z-99)*.79))
    if b in ('Bow','String') or b.startswith('Palm'):
        scale=.635 if b.startswith('Palm') else .94
        s=-1 if b=='PalmR' else 1
        return (v-V((32,s*21,78)))*scale+V((32,s*18,94))
    if b.startswith('Upper') or b.startswith('Fore'):
        s=1 if b.endswith('L') else -1
        if b.startswith('Upper'):
            r=clamp((99-z)/26)
            origin=mix((0,s*20,99),(9,s*26,73),r)
            dest=mix((0,s*15.6,114.84),(8,s*21,89),r)
        else:
            r=clamp((x-9)/23)
            origin=mix((9,s*26,73),(32,s*21,78),r)
            dest=mix((8,s*21,89),(32,s*18,94),r)
        return dest+(v-origin)*.68
    if b.startswith('Boot'):return V((x*.87,y*.78,z))
    if b in ('Stream','Sash'):return V((x*.82,y*1.21,z*1.16-4*clamp((-x-11)/30)))
    if b=='Coat':return V((x*.72,.8*y,z*1.16))
    if b=='Sun':return V((x*.79,y*.84,122+(z-107)*.84))
    if b=='Chest' and z>106 and abs(x)<7.4 and abs(y)<7.4:return V((.67*x,.67*y,123+(z-106)*.86))
    return V((x*.75,y*.78,z*1.16))
 reshape(a,f)
 for s in [-1,1]:
    limbdata[s]=tuple(f(b+side(s),p) for b,p in zip(('Thigh','Shin','Boot','Upper','Fore','Palm'),limbdata[s]))
def canine(a,paws):
 def f(b,v):
    x,y,z=v
    if b in ('Mandible','Skull','EarL','EarR'):
        return V((79+(x-79)*.90,.86*y,105+(z-105)*.86))
    if b in ('Hackles','Ruff','Nape'):return V((x,.89*y,98+(z-98)*.91))
    if b in ('Brush','Tip','Tail'):
        return V((-67+(x+67)*.96,y*.85,83+(z-83)*1.17))
    if b.startswith('Paw'):
        front='F' in b
        toe=V((51 if front else -61,24*(1 if b.endswith('L') else -1),9))
        return V((toe.x if front else toe.x-15,toe.y*.85,7.2))+(v-toe)*.77
    if b.startswith('Lower'):
        s=1 if b.endswith('L') else -1
        if 'F' in b:return V((x,.85*y,14.13+(z-18)*1.14))
        return V((x-12*clamp((53-z)/26),.85*y,21.06+(z-27)*1.175))
    if b.startswith('Paul'):return V((x,y*.885,z))
    return V((x,y*.85,z))
 reshape(a,f)
 for k,(s,front,basej,joint,ankle,toe) in paws.items():
    paws[k]=(s,front,f(k,basej),f('Lower'+k,joint),f('Paw'+k,ankle),f('Paw'+k,toe))
