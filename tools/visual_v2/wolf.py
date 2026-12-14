def wolf():
 a=Sculpt('moon');B,T,L,R,O,D=a.ball,a.tube,a.loft,a.rod,a.ring,a.blade
 pelvis,t,k,h='Haunch','Withers','Nape','Skull'
 for b,parent,pos in [(pelvis,'Root',(-58,0,77)),(t,pelvis,(-56,0,77)),(k,t,(38,0,91)),(h,k,(79,0,106)),('Mandible',h,(96,0,93)),('Tail',pelvis,(-70,0,83)),('Brush','Tail',(-111,0,60)),('Tip','Brush',(-138,0,42)),('Hackles',k,(51,0,118)),('Ruff',k,(64,0,87))]:a.bone(b,parent,pos)
 for key,node,pt in [('Origin','Root',(0,0,0)),('Chest',k,(60,0,84)),('Head',h,(105,0,110)),('Overhead',h,(74,0,160))]:a.at(key,node,pt)
 # Convex rib cage and tucked abdomen, deep sternum in front, hip kept clear.
 L(t,0,[(-79,0,78,11,10),(-69,0,80,19,19),(-52,0,82,24,22),(-37,0,84,21,20),(-21,0,86,17,17),(-6,0,82,21,24),(16,0,80,28,33),(35,0,82,33,40),(52,0,84,32,41),(64,0,88,23,36),(73,0,94,15,22)],20,'x')
 T(k,5,[(25,0,83),(41,0,91),(57,0,99),(71,0,104),(87,0,104)],[27,37,39,32,22],18,ratio=1.06)
 T('Ruff',4,[(61,0,97),(63,0,78),(56,0,60),(45,0,42)],[24,21,16,.25],12,ratio=.77)
 for s in [-1,1]:
    for j in range(3):
        T(t,5 if j else 4,[(34,17*s,65+j*5),(16,19*s,61+j*5),(-4,17*s,61+j*5),(-26,13*s,68+j*6)],[8,7,4.3,.17],7,ratio=.48)
    for i in range(5):
        x=20-i*11
        T(t,3,[(x+4,s*7,102),(x,s*9,111-i*1.5),(x-15,s*12,114-i*2),(x-31,s*9,113-i*3)],[7,8,5,.1],6,ratio=.6)
    for j in range(3):
        T(t,13,[(25-10*j,s*(26-2*j),86),(11-9*j,s*(25-3*j),81),(-1-11*j,s*(21-2*j),83),(7-10*j,s*(22-2*j),88)],[.18,1.45,1,.08],5,2)
 # Articulated mane. Broad undercoat volumes support swept tufts and sparse icy tips.
 for s in [-1,1]:
    for level in range(4):
        for i in range(5):
            ang=(i-1)*.42-.18*level+.09
            org=V((81-9*level,0,99+level*1.8))
            direction=V((0,s*cos(ang),sin(ang)))
            r=20+4*level;u=sin(i*7.3+level*5.8+s*2)
            line=[org+direction*r,org+direction*(r+8)+V((-11,0,3)),org+direction*(r+11)+V((-25,0,6+u*4)),org+direction*(r+13)+V((-42-7*u,0,10+u*5)),org+direction*(r+14)+V((-54-9*u,0,18+u*6))]
            if i<2:
                line[-2].z-=10;line[-1].z-=17;line[-1].x+=13
            b='Hackles' if i>2 else 'Ruff'
            T(b,[4,9,5,0][level],line,[6.3,11,9.8,5.9,.12],8,ratio=.54,guide=(0,-s*sin(ang),cos(ang)))
            if (i+level)%4==2:
                T(b,13,[line[2]+direction*4,line[3]+direction*3,line[4]],[.3,1.55,.07],5,2)
    for i in range(3):
        T('Ruff',4+i%2,[(76,12*s,90-i*6),(73,17*s,79-i*7),(57,21*s,63-i*5),(42-i*5,20*s,50-i*5)],[8.5,8,6,.15],7,ratio=.67)
 for i in range(-3,4):
    T('Hackles',4 if i%2 else 5,[(78,6*i,119),(62,i*7,134),(40,8*i,138),(19,8*i,136),(-15,10*i,141-i*i*1.7)],[6,9,10,5,.1],7,ratio=.7)
 # Long wedge muzzle, pronounced cheekbones and a hinged lower jaw.
 L(h,4,[(67,0,105,18,22),(79,0,108,27,27),(92,0,107,28,26),(103,0,103,23,22),(110,0,100,18,17),(119,0,98,14,13),(135,0,96,12,10),(140,0,97,8,7)],18,'x')
 L(h,0,[(72,0,120,20,15),(86,0,121,23,15),(99,0,118,18,12),(110,0,109,10,9),(124,0,104,7,5),(134,0,103,5,3)],14,'x')
 B(h,15,(138,0,99),(6.4,11.3,6.7),12,6)
 T('Mandible',15,[(89,0,93),(105,0,88),(122,0,86),(135,0,87)],[13,15,12,10],12,ratio=.46)
 T('Mandible',4,[(90,0,91),(108,0,84),(126,0,82),(135,0,84)],[12,14,11,8.2],12,ratio=.57)
 for s in [-1,1]:
    e='Ear'+side(s)
    a.bone(e,h,(79,18*s,123))
    T(e,3,[(86,16*s,118),(81,19*s,128),(74,23*s,139),(66,32*s,150)],[13,11.3,7.1,.36],10,ratio=.78)
    D(e,5,[[ (91,13*s,127),(90,29*s,124)],[(85,18*s,134),(81,30*s,134)],[(69,31*s,148),(69,31.3*s,147)]],(3,0,0),0)
    T(h,3,[(115,11*s,103),(109,18.5*s,108),(101,23.7*s,112),(86,28*s,118)],[.65,4.1,3.45,.1],9)
    T(h,0,[(115,9*s,110),(106,18*s,115),(98,23*s,118),(78,27*s,122)],[.34,2.5,2.8,.2],7)
    T(h,15,[(115,13*s,104),(111,20*s,107),(105,23.7*s,109),(100,26.4*s,112)],[.1,2.7,3,.09],8)
    T(h,13,[(114,16*s,105.4),(112,21.8*s,107),(106.5,25*s,109),(103,26*s,110)],[.1,1.33,1.42,.07],8,1)
    B(h,13,(110.5,23.85*s,108.14),(1.76,1.66,1.61),8,5,2)
    B(h,15,(111.95,24.85*s,108.3),(.91,.89,1.03),7,4,1)
    B(h,15,(142.8,6.2*s,100.5),(1.65,2.85,1.85),8,4)
    T(h,15,[(140,5*s,90),(135,10*s,89),(119,14*s,89.6),(108,18*s,89),(98,23*s,88)],[.14,1.1,1.6,1.24,.1],6)
    T(h,5,[(135,9*s,97),(129,13*s,95),(115,16*s,95),(103,22*s,95)],[.12,.84,1.63,.1],6)
    for i in range(6):
        x=134-4.5*i;y=(9+1.23*i)*s;z=91+int(i>3)*2
        R(h,9,(x,y,z),(x-2,y,z-(11 if i==1 else 6.5)),2.05,.08,6)
    R('Mandible',9,(123,11*s,86),(125,12*s,94),2.36,.1,7)
    for i in range(6):
        T(h,4 if i in (1,2,4) else 5,[(101,16*s,109-2*i),(93,24*s,109-3*i),(82+sin(i*8),30*s,111-4.7*i),(57+7*sin(i*4),s*(36+3*cos(i*7)),124-8*i)],[4.7,8.2,6,.1],8,ratio=.85)
    for j in range(5):
        T(h,9 if j%2 else 4,[(89,25*s,110-3*j),(79,31*s,114-4.6*j),(67,34*s,115-6*j),(51+8*sin(j*3.2),43*s,123-8*j)],[2.2,3.4,2.35,.08],6,ratio=.47)
    for j in range(4):
        T(t,5,[(14,25*s,95-3*j),(-4,22*s,90-3*j),(-24,18*s,89-3*j),(-44,22*s,99-6*j)],[2,4,3,.03],6,ratio=.44)
    # Broken bands of fine pale fur follow the slope of the brow and jaw.
    for j in range(5):
        T(h,4 if j>1 else 5,[(113,15*s,108+1.8*j),(106,(21-.96*j)*s,111+2*j),(96,(26-.78*j)*s,114+2.9*j),(82,(29-j)*s,118+3.5*j)],[.12,1.67,1.82,.03],5,ratio=.45)
    for j in range(4):
        T(h,9 if j==1 else 4,[(116,15*s,100-2*j),(106,(21-j*.6)*s,99-2*j),(95,(26-j*.58)*s,98-j*3),(83,(30-j)*s,93-j*4)],[.1,2.1,2.4,.13],5,ratio=.58)
    T(h,1,[(116,0,113),(106,7*s,122),(96,12*s,132),(78,14*s,136)],[.2,2.3,3,.24],7,1)
    T(h,13,[(114,1*s,115),(106,5*s,123),(96,9*s,131)],[.28,1.4,.1],6,2)
 # Tail articulated in thirds
 T('Tail',0,[(-64,0,85),(-82,0,80),(-94,0,68),(-111,0,60)],[12,14,15,12],12)
 T('Brush',5,[(-104,0,64),(-119,0,51),(-138,0,42)],[13,18,14],12)
 T('Tip',4,[(-130,0,46),(-148,0,39),(-166,0,47),(-178,0,62)],[12,15,9,.2],10)
 for i in range(9):
    v=V((0,sin(tau*i/9),cos(tau*i/9)))
    T('Tip',9 if i%3==0 else 4,[V((-132,0,45))+v*8,V((-149,0,39))+v*12,V((-169,0,50))+v*10,V((-176,0,63))+v*5+V((-4*cos(i*7),0,8*sin(i*2)))],[5,7,4,.08],6)
 paws={}
 for s in [-1,1]:
    for front in (True,False):
        sideName=('F' if front else 'H')+side(s)
        basej=V((42 if front else -54,21*s,84 if front else 76))
        joint=V((29 if front else -28,23*s,49 if front else 53))
        ankle=V((46 if front else -74,24*s,18 if front else 27))
        toe=V((51 if front else -61,24*s,9))
        top,low,pad=sideName,'Lower'+sideName,'Paw'+sideName
        a.bone(top,t if front else pelvis,basej);a.bone(low,top,joint);a.bone(pad,low,ankle)
        a.at(('Hand ' if front else 'Foot ')+('Left' if s==1 else 'Right'),pad,toe)
        paws[sideName]=(s,front,basej,joint,ankle,toe)
        T(top,0,[basej+V((-4,0,11)),basej,mix(basej,joint,.45),joint],[14,18.5 if front else 19.7,16,9],12,ratio=1.27)
        B(top,0,basej,(20 if front else 21,13.5,23),12,6)
        T(low,5,[joint,mix(joint,ankle,.35),mix(joint,ankle,.8),ankle],[10.5,10 if front else 12,6.1,6.6],11)
        B(pad,5,ankle,(7,7,7.2),10,5)
        B(low,5,joint,(9.2,8.1,8.8),9,4)
        T(pad,4,[ankle,mix(ankle,toe,.58),toe],[6.8,7.2,10],9)
        B(pad,4,toe,(14.5,11.7,8.6),11,6)
        for j in range(-1,2):
            x,y,z=toe
            B(pad,9,(x+10,y+6*j,6.8),(8,4.55,6.45),8,5)
            R(pad,15,(x+14,y+j*6,7),(x+21,y+j*6,1.4),2,.07,6)
        if front:
            # An open crescent with a pointed apron. The hip has no matching disc.
            pa='Paul'+side(s);a.bone(pa,t,basej)
            shape=[[(58,s*35,108),(22,s*38,108)],[(66,s*42,94),(13,s*43,98)],[(55,s*44,79),(18,s*44,85)],[(37,s*42,64),(29,s*42,66)]]
            D(pa,11,shape,(0,7*s,1),1,1)
            T(pa,1,[r[1] for r in shape],[2.1,2.8,2.1,.6],7,1)
            for i in range(3):
                T(pa,1,[(56-i*6,42*s,102),(36-i*6,47*s,105),(21-i*8,43*s,111),(-4-i*7,40*s,125-i*4)],[3,6,4,.08],7,1,ratio=.47)
            pts=[];widths=[]
            for j in range(12):
                th=.72*pi+1.01*pi*j/11
                pts.append((39+11*cos(th),s*(49+1.5*sin(pi*j/11)),94+13*sin(th)));widths.append(.07+1.68*sin(pi*j/11)**1.45)
            T(pa,13,pts,widths,8,2)
            # Offset etched bronze lines follow the same diagonal as the fur.
            for j in range(3):
                T(pa,1,[(61-j*6,44*s,99),(51-j*6,48*s,90),(42-j*6,50*s,79),(35-j*4,45*s,68)],[.35,1.35,1.05,.07],6,1)
            for j in range(3):
                R(pa,1,(24+j*12,47*s,99-j),(27+j*12,47*s,96-j),1.8,.17,5,1)
            R(low,1,mix(joint,ankle,.37),mix(joint,ankle,.48),11,10,10,1)
        else:
            for i in range(3):
                x=-47-i*7
                T(top,5,[(x,27*s,91),(x+3,33*s,81),(x+6,34*s,70),(x+4,31*s,58)],[5,6,4,.1],6,ratio=.61)
            T(top,1,[(-32,29*s,79),(-47,34*s,87),(-59,35*s,89),(-76,29*s,85)],[.1,1.8,2,.1],6,1)
 # Interlocking tapering tufts bridge the hock and tail joints.
 for s in (-1,1):
    for j in range(6):
        x=-46-j*4
        T('H'+side(s),5 if j%3==0 else 0,[(x,24*s,85),(x+4,31*s,76),(x+9,30*s,63),(x+16,28*s,49-j*.7)],[6.7,7.2,6,.1],6,ratio=.42)
    for j in range(4):
        T('Tail',0 if j<2 else 5,[(-80,s*8,80-j*4),(-93,s*12,77-j*5),(-104,s*14,69-j*5),(-127,s*14,63-j*4)],[7,7.5,6,.1],6)
        T('Brush',5,[(-108,s*9,62-j*4),(-123,s*14,62-j*5),(-138,s*13,53-j*5),(-156,s*13,53-j*4)],[5,7.5,6,.1],6)
 canine(a,paws)
 for idx,(name,duration) in enumerate([('Stand',2400),('Stand 2',2100),('Walk',900),('Walk Fast',620),('Attack',800),('Attack 2',800),('Spell Channel',1740),('Spell Slam',640),('Spell',1600),('Death',1240),('Decay Flesh',2000)]):
    moving=idx in (2,3);fast=idx==3
    for r,ms in a.clip(name,duration,idx<4,285 if idx==2 else 460 if fast else 0):
        ph=tau*r;w=sin(ph);hit=sin(pi*r)**2
        low=curve(r,(0,0),(.18,.68),(.33,.83),(.58,.78),(.89,1),(1,1)) if idx==6 else 1-smooth(r/.34) if idx==7 else 0
        spring=curve(r,(0,0),(.12,.15),(.35,1),(.54,.78),(.78,0),(1,0)) if idx==7 else 0
        land=curve(r,(.48,0),(.77,1),(1,0)) if idx==7 else 0
        bite=curve(r,(0,0),(.31,-.44),(.53,1),(.68,.63),(1,0)) if idx==4 else 0
        claw=curve(r,(0,0),(.3,.69),(.54,1),(.74,.32),(1,0)) if idx==5 else 0
        howl=curve(r,(0,0),(.15,-.23),(.5,1),(.77,.94),(1,0)) if idx==8 else 0
        die=smooth((r-.17)/.73) if idx==9 else int(idx==10)
        fade=r if idx==10 else 0
        # Keep foot targets in world space throughout loading, then drive chest ahead of the hips.
        bob=(4.5*cos(ph*2) if not fast else 6*sin(2*ph+.4)) if moving else .9*w
        haunch=V((-58-6*low+10*spring+7*bite,2*w+5*claw,77+min(bob,3)-7*low+16*spring-5*land-4*howl-45*die-108*fade))
        pitch=11.75*low-5*spring+4*land+5*bite-6*howl-5*claw+(-1.6*w if not moving else 3.4*sin(2*ph+.94))
        a.pose('Root',zero)
        a.pose(pelvis,haunch,Q(85*die,4*low-6*spring,3*w if moving else w))
        a.pose(t,q=Q(85*die-7*claw,pitch,1.5*w+8*claw))
        a.rotate(k,(4*claw,-8*low-4*spring-20*howl+4*bite+2*w+(7*hit if idx==1 else 0),-5*claw+3*w))
        a.rotate(h,(0,-4*low-28*howl-3*spring+6*bite+(7*hit if idx==1 else 0),(-24*hit if idx==1 else 0)-12*claw))
        a.rotate('Mandible',(0,2+1.5*w+25*howl+9*spring+6*low+(29*curve(r,(0,0),(.4,1),(.55,0),(1,0)) if idx==4 else 0),0))
        a.rotate('Tail',(0,6*w+11*low-8*die-16*spring,18*w-5*low))
        a.rotate('Brush',(0,6*sin(ph-1)+6*spring+8*die,18*sin(ph-1.1)))
        a.rotate('Tip',(0,10*cos(ph),15*sin(ph-1.6)))
        a.rotate('Hackles',(3*w,-6*low-11*spring+3*sin(ph-.7),2*w+6*claw))
        a.rotate('Ruff',(2*w,3*sin(ph-.8)+7*low-7*land,2*w))
        for s in (-1,1):
            a.rotate('Ear'+side(s),(s*(8*low+7*hit),-19*spring-12*low+7*w*s,8*s*howl))
        for top,(s,front,basej,joint,ankle,toe) in paws.items():
            parent=t if front else pelvis
            origin=a.tr(parent,basej)
            dx=dz=0
            if moving:
                t0=(r+((.52 if front else 0)+((.14 if fast else .36) if s<0 else 0)))%1
                support=.36 if fast else .52
                stride=(32 if fast else 27)
                if t0<=support:
                    dx=stride*(1-2*t0/support)
                else:
                    phase=(t0-support)/(1-support)
                    dx=stride*(2*smooth(phase)-1)
                    dz=(23 if fast else 17)*sin(pi*phase)**2
            if front:
                dx+=spring*43+6*low+claw*36*(s<0)
                dz+=spring*43+claw*41*(s<0)
            else:
                dx-=spring*21;dz+=spring*22
            pos=ankle+V((dx,s*(4*low+8*claw),dz))
            if die:pos=mix(pos,a.tr(parent,ankle),die)
            pivot=solve(origin,pos,39 if front else 34,36 if front else 42,(-1 if front else 1,.03*s,.08))
            a.segment(top,joint,origin,pivot);a.segment('Lower'+top,ankle,pivot,pos)
            a.pose('Paw'+top,pos,Q(die*78,(-14 if front else 18)*spring-9*claw*(s<0)*front,0))
            if front:a.rotate('Paul'+side(s),(s*2*w,-7*low+9*spring+6*claw,0))
 a.finish()
wolf()
