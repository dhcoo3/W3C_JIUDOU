def archer():
 a=Sculpt('sun');B,T,L,R,O,D=a.ball,a.tube,a.loft,a.rod,a.ring,a.blade
 p,t,h='Hips','Chest','Brow'
 a.bone(p,'Root',(0,0,66));a.bone(t,p,(0,0,76));a.bone(h,t,(0,0,108))
 a.bone('Knot',h,(-6,0,140));a.bone('Tress','Knot',(-29,3,141))
 a.bone('Sash',t,(-10,-6,105));a.bone('Stream','Sash',(-39,-12,91))
 a.bone('Coat',p,(-9,0,66));a.bone('Sun',t,(-15,0,106))
 for key,node,pt in [('Origin','Root',(0,0,0)),('Chest',t,(5,0,93)),('Overhead',h,(0,0,160)),('Head',h,(1,0,123))]:a.at(key,node,pt)
 # Sculpt the brow ridge, socket, nose, philtrum, cheek and lips as a continuous surface.
 # Each row has its own mapping to the painted select-hero texture.
 face=[(136,2,6,7,0,575,238,86,110),(132,1,9,9,0,576,275,98,135),(128,1,10.7,10.1,0,580,339,103,150),
 (126,1,11.3,10.4,.35,588,388,117,158),(124.4,1,10.5,10.5,1.15,594,412,120,160),
 (123.6,1,10.3,10.6,1.6,598,424,121,159),(122,1,10.5,10.8,2,599,448,117,164),
 (120,1,10.45,10.5,2.85,600,478,113,161),(118.9,1,10.2,10.2,3.75,600,499,110,159),
 (118,1,10.1,10,2.2,601,513,109,159),(117.45,1,10,9.95,.8,604,522,107,157),
 (116,1,10.3,9.8,.6,609,546,109,155),(115,1,10.6,9.7,.6,611,560,107,151),
 (114.3,1,10.3,9.6,.5,612,570,101,144),(113.6,1,10.4,9.35,.55,613,580,97,132),
 (112.3,1,10.2,8.7,.15,614,602,83,112),(110.8,2,9.55,7.1,0,616,620,63,89),
 (109.6,4,7.35,5.4,0,618,638,49,60),(108.9,5,5.25,3.6,0,620,645,38,48)]
 rows=[];uv=[]
 for z,x,d,w,n,ix,iy,ls,rs in face:
    row=[];coords=[]
    for i in range(-12,13):
        theta=i*pi/24;v=sin(theta)
        socket=math.exp(-((abs(v)-.46)/.24)**2)
        cheek=socket*(.8*math.exp(-((z-121)/1.7)**2)-.69*math.exp(-((z-123.6)/.95)**2))
        row.append((x+d*cos(theta)+n*math.exp(-(v/.17)**2)+cheek,w*v,z+.7*v*v*clamp((114-z)/2)))
        u=ix+v*(ls if i<0 else rs);vv=iy-v*min(21,max(1,(650-iy)*.32))
        coords.append((u,vv))
    rows.append(row);uv.append(coords)
 a.grid(h,'paint',rows,uv,flip=True)
 # Rear half of the cranium, temples and layered ink-coloured locks
 L(h,3,[(110,-3,0,4,6),(116,-4,0,7,10),(124,-4,0,9,11.2),(133,-2,0,11,11.5),(139,-4,0,8,8),(141,-5,0,5,4)],18)
 R(t,4,(-1,0,100),(1,0,118),7.2,6.25,12)
 for s in [-1,1]:
    # Close the cheek contour behind the mapped frontal surface.
    L(h,5,[(111,2,s*4,3,2.4),(114,1,s*5.2,5.6,3.85),(119,0,s*5.35,6.5,4.6),(124,-1,s*5.2,6,5),(128,-3,s*4,6,5.2)],9)
    B(h,5,(1.2,10.2*s,120),(2.2,1.32,3.9),8,5)
    T(h,4,[(2.5,10.7*s,118),(3,11.6*s,121),(2.2,11.7*s,123.5),(.1,11.5*s,122.7),(-.3,11*s,119)],[.18,.4,.48,.44,.1],5)
    for ii in range(3):
        T(h,3,[(7,6*s,134),(12,(7+ii)*s,129),(12.3-ii*.6,(7.4+ii)*s,124-ii*1.2),(11,(8+ii)*s,120-ii*1.6)],[.75,.52,.32,.025],5)
    T(h,3,[(5,8.9*s,131),(6,9.3*s,126),(5,10.3*s,120),(7,11*s,114)],[3,2.5,1.45,.08],7,ratio=.46)
    for j in range(6):
        y=j*1.77
        T(h,3,[(11-.18*j*j,(y+.3)*s,130-j*.38),(10-j*.75,(y+1)*s,134-j*.33),(4-j, (y+.8)*s,138-j*.25),(-5, .56*y*s,140),(-9,s*2,140)],[1.2,2.7,3.1,2,.25],6,ratio=.67)
    T(h,3,[(8,4*s,135),(12,7*s,131),(12.4,9*s,126),(10,11*s,123),(8,12*s,116 if s<0 else 119)],[2,1.2,.82,.55,.06],6)
    for j in range(3):
        T(h,1,[(-8,4*s,138),(-6+j,6*s,142),(-3+j*2,(7+j)*s,145+j*2)],[2.2,1.55,.06],6)
 B(h,3,(-7,0,141),(7,7,6),10,5);R(h,1,(-9,0,142),(-12,0,144),7,6,12)
 O(h,1,(.7,0,141),4.6,.85,n=14);B(h,12,(1,0,141),(1,3.15,3.15),8,4,2)
 for j in range(-2,3):
    v=j*1.85
    T('Knot',3,[(-9,v*.4,142),(-15,v,150),(-23,v+1,150-j*j*.52),(-30,v+3,140-j)],[3,3.8,3.55,2.1],7)
    T('Tress',3,[(-27,v+3,145-j),(-32,v+4,134-j),(-39-j,v+5,125-j*2),(-53+j,v+4,125+j*1.9)],[2.35,3.05,2,.08],7)
 # Lamellar waist, ridged breastplate, crossing silk
 L(t,0,[(65,0,0,10,12),(76,0,0,10.5,14),(84,-1,0,12,16),(96,0,0,14.5,21),(102,-1,0,12,20),(106,-1,0,8,12)],18)
 for i in range(3):
    z=72+i*6
    L(t,8,[(z,0,0,12+i,15+i*1.65),(z+1,0,0,12.2+i,15+i*1.65),(z+7,0,0,12.6+i,16+i*1.65)],18)
    for s in [-1,1]:
        T(t,1,[(12+i,0,z),(11+i,9*s,z+2),(6,(14+i)*s,z+4),(-2,(15+i*1.7)*s,z+4)],[.9,.7,.52,.3],5)
 for s in [-1,1]:
    D(t,0,[[(13,0,85),(13,s*3,84)],[(14.9,0,94),(10,s*16,90)],[(12,0,100),(3,s*21,100)],[(4,0,103),(-4,s*16,104)]],(1.5,1*s,0),edge=1)
    for j in range(3):
        T(t,1,[(15,0,87+j*3),(14,s*7,91+j*3),(10,s*14,96+j*2),(5,s*19,102+j)],[.8,1.7,1,.13],6,ratio=.42)
 L(p,10,[(62,0,0,12,15),(65,0,0,14,17),(72,0,0,12.9,16.5),(73,0,0,12,15)],16)
 for z in (63,71):O(p,1,(0,0,z),14,.8,'z',n=16)
 B(p,1,(13,0,67),(3.6,6.7,6.1),8,5);B(p,12,(16,0,67),(1.2,3,3.2),8,4,2)
 L(t,2,[(99,1,0,12,15),(103,1,0,14,17),(109,-2,0,10,13),(111,-3,0,7,10)],16)
 for j in range(2):
    T(t,2,[(-9,9,107),(3,14,105+j*2),(13,9,100+j*2),(16,0,96+j*3),(12,-10,93+j*3),(6,-18,90+j*3)],[3,4,4.6,4,3,.2],7,ratio=.54)
 for k in (0,1):
    s=1 if k else -1
    first=[((-11,-7,106),(-10,-5,102)),((-21,-11,112),(-23,-10,99)),((-32,-9,106),(-30,-12,94)),((-40,-11,96),(-39,-15,86))]
    second=[first[-1],((-51,-13+5*s,91+4*s),(-49,-16+5*s,81+4*s)),((-64,-11+10*s,93+8*s),(-62,-15+10*s,86+8*s)),((-72+6*s,-10+16*s,100+11*s),(-79+6*s,-11+16*s,99+11*s))]
    D('Sash',2,first,(0,-1.2,0),edge=1);D('Stream',2,second,(0,-1,0),edge=1)
 for s in [-1,1]:
    D('Coat',3,[[(-8,s,69),(-4,s*15,68)],[(-17,s,53),(-14,s*22,53)],[(-23,s*3,35),(-21,s*25,40)],[(-36,s*9,17),(-32,s*29,29)]],(-3,1*s,1),edge=1)
    D('Coat',2,[[(-12,s*4,65),(-10,s*12,65)],[(-19,s*5,54),(-19,s*15,54)],[(-26,s*9,35),(-24,s*17,39)],[(-40,s*14,23),(-38,s*18,31)]],(-1.6,0,0))
 for i in [-1,1]:
    O('Sun',1,(-19,0,107),27,1.1,n=20,begin=pi*.5+(0 if i>0 else pi),span=2.77)
    for j in range(3):
        d=V((0,i*cos(j*.23),sin(j*.23)))
        R('Sun',12,V((-19,0,107))+d*27,V((-21,0,107))+d*(30+6*(j==0)),1.35,.04,5,2)
 limbdata={}
 for s in [-1,1]:
    k=side(s);th='Thigh'+k;sh='Shin'+k;ft='Boot'+k
    hip=V((0,9*s,65));knee=V((7,13*s,36));ankle=V((0,14*s,8))
    for b,parent,pos in [(th,p,hip),(sh,th,knee),(ft,sh,ankle)]:a.bone(b,parent,pos)
    a.at('Foot '+('Left' if s>0 else 'Right'),ft,ankle+V((4,0,-6)))
    T(th,3,[hip,(1,12*s,52),knee],[9.5,10.4,6.5],10)
    T(sh,0,[knee,(6,14*s,29),(1,14*s,19),ankle],[6.8,7,5.4,4.4],10)
    L(ft,3,[(.55,3,14*s,11,5.7),(1.8,3,14*s,11.7,5.8),(4.8,3.6,14*s,11.4,5.8),(6.2,3.6,14*s,10.8,5.2),(7.8,1.2,14*s,7,5.2),(9.8,0,14*s,5.5,5),(13,0,14*s,5,4.7)],10)
    L(ft,10,[(.5,3,14*s,11.2,5.85),(1.75,3,14*s,11.8,5.95)],10)
    T(ft,1,[(8,10*s,6),(12,11*s,7.6),(14,14*s,6.4),(12,17*s,7.6),(8,18*s,6)],[.3,1,1.35,1,.3],5)
    B(sh,8,(11,13*s,35),(4.7,6.9,7.7),9,5)
    T(sh,1,[(12,13*s,41),(16,13*s,35),(11,14*s,27),(5,14*s,12)],[.2,2.4,1.4,.16],6)
    for z in [12,28]:R(sh,1,(.3*(z-9),14*s,z),(.3*(z-9),14*s,z+2),5.65 if z==12 else 7,5.4 if z==12 else 7.3,9)
    for i in range(3):
        z=66-i*5
        D(th,8 if i!=1 else 3,[[(-11,13*s,z),(10,13*s,z)],[(-13,21*s,z-7),(10,20*s,z-9)],[(-16,23*s,z-15),(11,21*s,z-18)],[(-18,23*s,z-21),(4,22*s,z-27)]],(0,2*s,0),edge=1)
    D(th,2,[[(12,0,65),(11,11*s,65)],[(12,6*s,52),(13,15*s,52)],[(16,9*s,38),(15,20*s,38)],[(13,14*s,25),(11,18*s,18)]],(2,0,0),edge=1)
    arm='Upper'+k;low='Fore'+k;hand='Palm'+k
    sp=V((0,s*20,99));el=V((9,26*s,73));wr=V((32,s*21,78))
    for b,parent,pos in [(arm,t,sp),(low,arm,el),(hand,low,wr)]:a.bone(b,parent,pos)
    a.at('Hand '+('Left' if s>0 else 'Right'),hand,wr)
    T(arm,3,[sp,mix(sp,el,.4),mix(sp,el,.76),el],[9,9.3,6.6,5],10)
    T(low,0,[el,mix(el,wr,.22),mix(el,wr,.61),wr],[5.4,7.3,5.8,4.5],10)
    for i in (0,.16,.81):
        R(low,1,mix(el,wr,i),mix(el,wr,i+.075),6.8-i*1.5,7.3-i*1.5,9)
    B(hand,10,wr,(4.9,4.55,5.25),8,5)
    T(hand,5,[wr+V((-.5,-3*s,3.8)),wr+V((2,-4*s,1.2)),wr+V((4,-3*s,-.25))],[2,1.7,1.3],6)
    for j in range(4):
        B(hand,5,wr+V((3,-.65*s,j*1.95-3)),(2.55,3.7,1.26),6,3)
    # Oversized embossed raven pauldron only on the draw side.
    pa='Mantle'+k;a.bone(pa,t,sp)
    if s<0:
        rows=[];uv=[]
        for j in range(7):
            row=[];coords=[]
            for i in range(9):
                u=i/8;v=j/6
                theta=(u-.52)*2.71
                row.append((15*cos(theta)-2+1.6*sin(pi*v),-22-15*sin(theta)-v*3,107+6*sin(pi*u)-v*(14+8*sin(pi*u)-5*u)))
                coords.append((745+480*u,682+325*v))
            rows.append(row);uv.append(coords)
        a.grid(pa,'paint',rows,uv,flip=True)
        for line in [rows[0],rows[-1],[r[-1] for r in rows]]:T(pa,1,line,[1.1]*len(line),5)
    B(pa,0,(-1,s*21,100),(13,12,10),11,6)
    for j in range(5 if s<0 else 3):
        tip=(42-1.4*j if s<0 else 34-j)
        D(pa,1,[[ (9,16*s,106-j),(11,24*s,104-j*1.5)],[(1,23*s,112-j),(-1,32*s,106-j*1.35)],[(-12,29*s,115-j*1.9),(-13,36*s,107-j*2.6)],[(-22-j*2,tip*s,116-j*2.75),(-22.6-j*2,tip*s,115.8-j*2.75)]],(0,s,1.8),edge=10)
    limbdata[s]=(hip,knee,ankle,sp,el,wr)
 # Custom segmented red solar limbs. The central string vertex group has a separate target.
 basebow=limbdata[1][-1]
 a.bone('Bow','PalmL',basebow)
 dp=basebow+V((-17,0,0))
 a.bone('String','Bow',dp)
 for s in [-1,1]:
    def bow(x,z,y=0):return basebow+V((x,y,s*z))
    pts=[bow(0,0),bow(0,9),bow(5,15),bow(12,24),bow(11,33),bow(5,42),bow(-9,50),bow(-13,57),bow(-10,63)]
    T('Bow',2,pts,[1.8,2.4,3.5,4,3.5,2.4,1.9,1.5,.04],8)
    for u in [-1,1]:T('Bow',1,[v+V((0,1.88*u,0)) for v in pts],[.75,1.4,2,2.4,2.1,1.75,.96,.73,.06],6)
    for j in range(4):
        D('Bow',1,[[bow(5,14+j*3),bow(8,20+j*3)],[bow(18,18+j*4),bow(17,25+j*4)],[bow(23-j,26+j*6),bow(23.2-j,26.5+j*6)]],(0,-2,0))
    R('Bow',7,bow(-9,50),dp,.34,n=4,m=2)
    a.parts[2][2][-4:]=[a.bones['String'][0]]*4
 O('Bow',1,basebow+V((10,0,0)),10.7,1.6,'y',n=18)
 B('Bow',12,basebow+V((14,0,0)),(3.3,3.3,3.3),8,5,2)
 # Undercoat panel folds over the hip seam. Thin folded edges stay readable in profile.
 for s in (-1,1):
    for j in range(4):
        x=-7+j*4
        T('Thigh'+side(s),0,[(x,11*s,65),(x-2,15*s,57),(x-5,19*s,43),(x-10,22*s,29-j*2)],[3.5,4.9,4.2,.2],6,ratio=.39)
    for j in range(3):
        T('Mantle'+side(s),1,[(6,s*(16+j*2),107),(10-j*2,s*(25+j*2),106),(8-j*4,s*(32+j*1.5),102),(-1-j*4,s*(36+j),94)],[.15,1.8,1.25,.05],6,1)
    # Center split, quieter than the plated flanks
    D('Thigh'+side(s),3,[[(13,.6*s,65),(12,10*s,65)],[(15,s*3,56),(15,s*11,55)],[(16,s*3,37),(17,14*s,41)],[(13,s*6,23),(12,s*13,30)]],(2,0,0),edge=1)
    T('Thigh'+side(s),1,[(13,10*s,65),(14,16*s,53),(15,18*s,39),(11,17*s,28)],[.59,.78,.49,.08],5)
    T('Chest',2,[(-7,9*s,105),(5,12*s,103),(11,10*s,100),(12,5*s,96),(13,-7*s,94)],[3.1,4,4,3,1],6,ratio=.61)
 adult(a,limbdata)
 for idx,(title,dur) in enumerate([('Stand',2200),('Stand 2',2800),('Walk',800),('Attack',600),('Attack 2',600),('Spell',780),('Spell Channel',1200),('Spell Slam',1200),('Death',1300),('Birth',1300),('Dissipate',1600)]):
    shot=idx in (3,4);alt=idx==4;walk=idx==2
    for r,ms in a.clip(title,dur,idx<3,270 if walk else 0,[115,145,165,180,190,198,200,207,214,224,244,268] if shot else [12,25,42,64,100] if idx==6 else []):
        w=sin(tau*r);br=sin(tau*r+.32)
        die=smooth((r-.13)/.8 if idx==8 else (.86-r)/.75 if idx==9 else int(idx==10))
        sink=r if idx==10 else 0
        lift=0;hold=0;draw=0;release=0;settle=0
        if shot:
            hold=curve(ms,(0,0),(112 if alt else 98,.67),(165,1),(241,1),(330,.76),(495,.18),(600,0))
            draw=curve(ms,(0,0),(115,.78),(180,1),(200,1),(224,0))
            release=curve(ms,(0,0),(200,0),(250,1),(355,.44),(540,0))
        elif idx==5:
            hold=curve(ms,(0,0),(235,1),(377,1),(780,0));draw=curve(ms,(0,0),(286,1),(332,1),(415,0))
        elif idx==6:
            hold=curve(ms,(0,1),(127,1),(360,.65),(700,0));draw=curve(ms,(0,1),(12,1),(52,0));release=curve(ms,(0,0),(85,1),(372,.39),(644,0))
        elif idx==7:
            hold=curve(r,(0,0),(.27,.78),(.56,1),(.73,.78),(1,0))
            lift=curve(r,(0,0),(.35,20),(.58,31),(.75,23),(1,0))
            draw=curve(r,(0,0),(.5,1),(.56,1),(.63,0));release=curve(r,(0,0),(.56,0),(.65,1),(1,0))
        step=w if walk else 0;gait=sin(2*tau*r) if walk else 0
        brace=sin(r*pi) if shot else 0
        crouch=(3+4*alt)*hold+2.8*brace+sin(die*pi)*13
        shift=(-6 if alt else -3)*hold+release*5+2*step
        a.pose('Root',(0,0,0),Q(),max(.01,1-sink*sink))
        hips=V((shift,1.15*br+step*3,75.4+.52*br-crouch+1.7*gait-64*die+98*sink))
        a.pose(p,hips,Q(4*step,-87*die,-12-(15+18*alt)*hold+7*step))
        chestRot=Q(-3-6*alt*hold+3*step,-84*die+4+3*hold+9*alt*hold-7*release-1.15*br,-20-(34+6*alt)*hold-9*step+release*7)
        a.pose(t,q=chestRot)
        a.pose(h,q=Q(1+4*alt*hold,2+1.7*w+7*alt*hold-53*die-lift*.55,-5+5*hold+(36*br if idx==1 else 2*w)))
        a.rotate('Knot',(w*7,5*br+7*gait+8*release,9*w))
        a.rotate('Tress',(4*w,10*sin(tau*r-1)+10*step-14*release,12*sin(tau*r-.6)))
        a.rotate('Sash',(7*w,-6+10*br+13*gait-15*release,9*w+13*hold))
        a.rotate('Stream',(10*w,16*sin(tau*r-1)+11*step,11*br-12*release))
        a.rotate('Coat',(5*w,-7-13*abs(step)-7*hold,9*step-5*hold))
        a.rotate('Sun',(r*360,0,0))
        # Two separate foot targets, under the pelvis plus independent recovery.
        for s in (1,-1):
            k=side(s)
            hip,knee,ank,sp,el,wr=limbdata[s]
            phase=r*tau+(0 if s==1 else pi)
            foot=V((s*13 if not walk else 22*sin(phase),s*(13-5*int(walk)),8+(10*max(0,cos(phase))**2 if walk else 0)))
            if die:foot=mix(foot,a.tr(p,ank),die)
            start=a.tr(p,hip)
            joint=solve(start,foot,35.4,34.6,(1,.49*s,.04))
            a.segment('Thigh'+k,knee,start,joint);a.segment('Shin'+k,ank,joint,foot)
            a.pose('Boot'+k,foot,Q(0,-67*die+step*s*9,(-18 if s<0 else 8)))
        grip=V((34-9*step,18+3*step,87+1.25*br+4*gait))
        target=V((59+shift-lift*.55, -10-2*alt,128-crouch+lift+3*alt-3*release))
        grip=grip.lerp(target,hold)
        grip=mix(grip,a.tr(t,(29,24,86)),die)
        bowq=Q(-17+17*hold+alt*24*hold+step*8,-9+9*hold-79*die-lift*.55,-6+6*hold-9*step-21*die)
        relax=grip+bowq@V((-15.98,0,0))
        anchor=a.tr(h,(10.8,-10.1,128))
        string=mix(relax,anchor,draw)
        resting=V((17+12*step,-16-4*step,87-8*step+br))
        # Contact until release. After release the fingers follow through independently.
        right=mix(resting,anchor,hold)+V((-14*release,-8*release,2.2*release))
        if shot and ms<=200 or idx==6 and ms<=12 or idx==5 and ms<=332 or idx==7 and r<=.56:
            right=mix(resting,string,1 if idx==6 else smooth(ms/(85 if shot else 178)))
        right=mix(right,a.tr(t,(13,-25,73)),die)
        for s in (1,-1):
            k=side(s)
            hip,knee,ank,sp,el,wr=limbdata[s]
            start=a.tr(t,sp);end=grip if s>0 else right
            pole=(0,1,-1+.65*hold) if s>0 else (-.18-.9*hold,-1+.37*hold,-1+1.25*hold+.2*alt*hold)
            joint=solve(start,end,27.6,24.6,pole)
            a.segment('Upper'+k,el,start,joint);a.segment('Fore'+k,wr,joint,end)
            a.pose('Palm'+k,end,bowq if s>0 else Q(-5,-7*hold,-15+32*hold))
            a.rotate('Mantle'+k,(s*hold*6,-5*hold,hold*5*s))
        a.pose('Bow',grip,bowq)
        a.pose('String',string,bowq)
 a.finish()
archer()
