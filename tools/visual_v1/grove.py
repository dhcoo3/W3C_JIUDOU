"""Compile nonblocking ornaments and terrain swatches for block 2."""
from pathlib import Path
import sys
sys.path.insert(0,str(Path(__file__).parent))
from build import *
def plinth():
 a=Actor('stone',ruin);b='Root'
 a.bone('Light',b,(0,0,138))
 def tier(x,y,z,r,h,c,n=8,m=0):
  a.loft(b,c,[(z,x,y,r*.91,r*.91),(z+4,x,y,r,r),(z+h,x,y,r*.98,r*.98)],n,m=m,twist=pi/8)
 for z,r,height,color in [(-12,82,31,3),(18,75,9,1),(28,61,66,0),(94,75,12,2),(103,76,8,1),(111,64,10,3)]:
  tier(0,0,z,r,height,color,m=int(color==1))
 for s in [-1,1]:
  for j in [-1,1]:tier(s*42,j*42,25,10,69,1,6,1)
  a.ring(b,1,(0,s*58,62),22,3,'y',1,.43,5.9,17)
  a.ring(b,1,(s*58,0,62),22,3,'x',1,.43,5.9,17)
  a.rod(b,13,(0,s*59,48),(0,s*59,77),7,2,5,2)
  a.rod(b,13,(s*59,0,48),(s*59,0,77),7,2,5,2)
 for i in range(7):
  p=rad(0 if not i else 29,i*tau/6,117)
  a.tube('Light',12 if i%2 else 13,[p,p+V((p.x*.16,p.y*.16,44 if not i else 21)),p+V((p.x*.57,p.y*.57,104 if not i else 50))],[16 if not i else 10,25 if not i else 12,.38],5,2)
 for j in range(3):
  x=-117+15*j;y=25+j*43
  tier(x,y,-12,38,41+13*j,5,7)
  tier(x,y,27+13*j,37,7,1,7,1)
 for j in range(5):
  x,y,_=rad(78,j*1.7,0)
  a.tube(b,10,[(x*.7,y*.7,84),(x,y,27),(x*1.5,y*1.3,8),(x*2,y*1.4,1)],[3,9,6,.22],6)
 for j in range(7):
  x,y,_=rad(96,j*2.09)
  a.ball(b,8,(x,y,6),(20,23,13),7,4)
 a.seqadd('Stand',2200,True)
 for j in range(9):a.key('Light',j/8,(0,0,6*sin(j*tau/8)),(0,0,4*sin(j*tau/8)))
 a.output()
def fern():
 a=Actor('fern',ruin);b='Root'
 a.bone('Leaves',b,(0,0,0))
 for i in range(11):
  v=rad(1,i*2.4);size=random.uniform(35,65)
  a.tube('Leaves',6 if i%2 else 8,[(0,0,1),v*size*.47+V((0,0,28)),v*size+V((0,0,18))],[2,6,.25],4,ratio=.24)
  for j in range(3):
   p=v*size*(.19+.17*j)+V((0,0,16+j*5))
   d=rad(15-j*2,i*2.4+pi*.5);e=v*14
   for s in [1,-1]:
    a.mesh('Leaves',9 if j==1 else 6,[p,p+d*s+e,p+e*.7],[(0,1),(.5,0),(1,1)],[(0,1,2)],1)
 for j in range(5):
  p=rad(46,j*2.2,4);a.ball(b,5,p,(14,13,8),5,3)
 a.seqadd('Stand',3400,True)
 for i in range(5):a.key('Leaves',i/4,(0,6*sin(i*pi/2),0))
 a.output()
def wall():
 a=Actor('ruin',ruin);b='Root'
 for i,h in enumerate([122,58,38,26]):
  x=82*i-124
  for j in range(3):
   r=53 if j!=1 else 45
   z=[-12,5,h][j]
   a.loft(b,[3,0,5][j],[(z,x,0,r,r),(h if j==1 else z+16,x,0,r-3,r-3)],4,twist=pi/4)
  a.rod(b,1,(x,0,h-4),(x,0,h+5),39,39,8,1)
  for side in [-1,1]:
   a.rod(b,1,(x-15,side*33,14),(x+15,side*33,h-3),3,3,5,1)
 for j in range(9):
  x=random.uniform(-159,159);y=random.choice([-1,1])
  a.ball(b,8 if j%2 else 3,(x,y*54,8),(19,18,20),7,4)
  a.tube(b,10,[(x+5,22*y,43),(x,49*y,16),(x-27,65*y,6),(x-66,75*y,2)],[3,8,6,.24],5)
 a.seqadd('Stand',2000,True);a.output()
plinth();fern();wall()
