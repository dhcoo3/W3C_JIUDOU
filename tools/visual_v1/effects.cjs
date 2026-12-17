// 九斗 V1。先生成角色模型，狼魂取自狼王扑击动作，仅写入 New 目录。
const fs=require('fs'), path=require('path'), assert=require('assert')
const dir=path.resolve('Build/vendor/assets')
let texName="jdv_prism.blp"
const {abs,min,max,exp,sin,cos,sqrt,hypot,PI,round,floor,pow}=Math, TAU=PI*2
let seed=723
function rand(){ seed=(Math.imul(seed,1664525)+1013904223)>>>0; return seed/4294967296 }
const clamp=v=>max(0,min(1,v))
function write(folder,name,data){
  let d=path.join(dir,folder+'New');fs.mkdirSync(d,{recursive:true})
  fs.writeFileSync(path.join(d,name),data);console.log(name,data.length)
}

// 每个子区 64x64。每行 16 个颜色，明暗独立用透明度控制。
const ramps=[
 ['081329','172b48'],['493ee5','daa7ff'],['0759ac','63edff'],['4443d8','eee3ff'],
 ['1d1150','5532b1'],['5133de','ffffff'],['062759','193ccd'],['00b8f4','feffff'],
 ['001139','3479ea'],['193693','63ecff'],['0070ae','afffff'],['52ddff','ffffff'],
 ['8acaff','ffffff'],['254df9','f4fdff'],['8167ff','fff2ff'],['6178fd','baffff']
].map(p=>p.map(h=>[...Buffer.from(h,'hex')]))
function pixel(i,x,y){
 let X=abs(x),Y=abs(y),r=hypot(x,y),a=1,s=.65
 if(i<4){a=pow(max(0,1-r),2.5)*[.96,.78,.87,.95][i];s=1-r}
 else if(i<8){
   a=(exp(-X*5)*.7+exp(-X*X*154)*.9)*clamp((1-X)*4)
   s=exp(-X*X*43); if(i==4||i==6)a=min(1,1.5*a+.61*exp(-X*X*5))
 }else if(i<12){
   s=clamp(.58-.45*y+.18*x+.065*sin(x*10-y*6)+.06*sin(7*x+y*15))
   a=.98-.05*y
 }else if(i==12){
   let cross=exp(-X*52-Y*3.7)+exp(-Y*48-X*4.5)
   a=clamp(1-r)*(1.8*cross+.75*exp(-r*4)+.7*exp(-r*r*220));s=1-r
 }else if(i==13||i==14){
   s=exp(-X*X*55);a=clamp((1-Y)*4)*clamp(1-X)*(exp(-X*X*87)+.65*exp(-X*4))*(1-Y*Y)
 }else{a=clamp(1-r)*(.65+.35*sin(19*x+6*y)*sin(5*x-10*y));s=1-r}
 return [16*i+round(15*clamp(s)),round(255*clamp(a))]
}
function atlas(){
 let head=Buffer.alloc(1180); head.write('BLP1')
 // The classic client needs type 3 to sample the separate 8-bit alpha plane.
 ;[1,8,256,256,3,1].forEach((v,i)=>head.writeUInt32LE(v,i*4+4))
 ramps.forEach(([a,b],i)=>{for(let j=0;j<16;j++){
   const off=156+(16*i+j)*4
   for(let k=0;k<3;k++) head[off+2-k]=round(a[k]+(b[k]-a[k])*j/15)
   head[off+3]=255
 }})
 let blocks=[head],offset=head.length,prev
 for(let l=0;l<9;l++){
   const n=256>>l,b=Buffer.alloc(2*n*n)
   head.writeUInt32LE(offset,28+4*l);head.writeUInt32LE(b.length,92+4*l)
   for(let y=0;y<n;y++) for(let x=0;x<n;x++){
     let off=y*n+x
     if(!l) [b[off],b[off+n*n]]=pixel(4*(y>>6)+(x>>6),((x%64)-31.5)/31.5,((y%64)-31.5)/31.5)
     else {
       let q=y*4*n+2*x, inds=[q,q+1,q+2*n,q+2*n+1]
       b[off]=l>6?prev[q]:round(inds.reduce((a,j)=>a+prev[j],0)/4)
       b[off+n*n]=round(inds.reduce((a,j)=>a+prev[j+4*n*n],0)/4)
     }
   }
   prev=b;blocks.push(b);offset+=b.length
 }
 return Buffer.concat(blocks)
}
function rad(r,a,z=0){return [r*cos(a),r*sin(a),z]}
const add=(a,b)=>a.map((v,i)=>v+b[i]), mul=(a,b)=>a.map(v=>v*b)
const mix=(a,b,k)=>add(mul(a,1-k),mul(b,k))
function uv(c,x,y){return [((c%4)*64+2.5+59*x)/256,((c>>2)*64+2.5+59*y)/256]}
class Part{
 constructor(name,mode,alpha,scale){Object.assign(this,{name,mode,alpha,scale,v:[],ids:[]})}
 poly(c,pts,uvs=[[0,0],[1,0],[1,1],[0,1]]){
   let n=this.v.length
   pts.forEach((p,i)=>this.v.push([...p,...uv(c,...uvs[i])]))
   for(let j=2;j<pts.length;j++) this.ids.push(n,n+j-1,n+j)
 }
 sprite(c,p,w,h=w,tilt=0,az=0){
   let u=rad(w,az),v=rad(h*cos(tilt),az+PI/2,h*sin(tilt))
   this.poly(c,[[-1,1],[1,1],[1,-1],[-1,-1]].map(([a,b])=>add(p,add(mul(u,a),mul(v,b)))))
 }
 ray(c,p,q,width,end=width,perp){
   let d=perp??atanNormal(p,q),v=mul(d,width),w=mul(d,end)
   this.poly(c,[add(p,mul(v,-1)),add(p,v),add(q,w),add(q,mul(w,-1))])
 }
 arc(c,r,z,a,b,w,n){
   for(let i=0;i<n;i++){
     let p=a+i*(b-a)/n,q=p+(b-a)/n
     let h=x=>w*(.08+.92*sin(PI*x))
     this.poly(c,[rad(r-h(i/n),p,z),rad(r+h(i/n),p,z),rad(r+h((i+1)/n),q,z),rad(r-h((i+1)/n),q,z)])
   }
 }
}
function atanNormal(p,q){let a=Math.atan2(q[1]-p[1],q[0]-p[0]);return rad(1,a+PI/2)}
function thunder(){
 const shadow=new Part('Ground',2,[[0,.6],[70,1],[260,.86],[430,0],[480,0]],[[0,.4,1],[105,1,1],[480,1.12,1]])
 const wave=new Part('Corona',4,[[0,.45],[62,.97],[145,.79],[245,.23],[400,0],[480,0]],[[0,.23,.25],[90,.95,1],[200,1.18,1],[480,1.22,1]])
 const ink=new Part('Indigo',2,[[0,.95],[95,1],[138,.4],[165,.95],[240,0],[480,0]],[[0,.52,1.1],[65,1,1],[130,.9,.96],[165,1.04,1],[270,1.08,.32],[480,1,.2]])
 const bolt=new Part('Strike',4,[[0,.5],[45,1],[108,.82],[140,.14],[161,1],[205,.44],[265,0],[480,0]],ink.scale)
 const sparks=new Part('Afterglow',4,[[0,0],[65,.51],[133,1],[210,.94],[390,.24],[480,0]],[[0,.18,.2],[100,.89,.93],[275,1.12,1.19],[480,1.2,.5]])
 shadow.sprite(0,[0,0,6],197)
 wave.sprite(1,[0,0,7],144)
 for(let i=0;i<8;i++){
   let a=TAU*i/8
   wave.arc(i%2?5:7,121,10,a,a+.73,10,7)
   wave.arc(5,126,10,a+.4,a+.88,2,4)
   shadow.arc(4,124,8,a,a+.8,12,6)
   let p=rad(11,a,8)
   for(let j=1;j<6;j++){
     let q=rad(j*(23+rand()*5),a+.36*rand(),9)
     shadow.ray(4,p,q,9-j,8-j)
     wave.ray(i%3?5:7,p,q,7-j,6-j);p=q
   }
   wave.ray(14,rad(38,a,9),rad(131,a+.12,12),8,4)
 }
 const path=[[0,0,8],[-13,2,48],[13,4,91],[4,1,85],[25,0,133],[-31,2,124],[-16,4,163],[-39,4,179],[-5,0,236],[-15,2,229],[4,4,292],[2,1,337]]
 function lightning(points,width,core){
   for(let j=1;j<points.length;j++){
     let p=points[j-1],q=points[j],s=width*(1-.51*j/points.length)*(j===1&&core?.48:1)
     let normal=rad(1,Math.atan2(q[2]-p[2]+.95*(q[1]-p[1]),q[0]-p[0])-PI/2)
     let d=[normal[0],.8*normal[1],.7*normal[1]]
     ink.ray(4,p,q,1.3*s,1.2*s,d)
     bolt.ray(core?5:7,p,q,s,s*.85,d)
     bolt.ray(core?5:7,p,q,s*.46,s*.39,d)
     if(core) bolt.ray(5,p,q,.65*s,.59*s,[0,1,0])
     if(core||j%2) bolt.sprite(core?1:2,p,core?s*1.92:s*1.4,core?s*1.92:s*1.4,.83)
   }
 }
 lightning(path,26,true)
 lightning([path[7],[-70,0,163],[-56,7,129],[-98,12,106],[-93,16,78],[-121,29,13]],7,false)
 lightning([path[4],[61,3,117],[47,-7,98],[92,-5,59],[76,-11,47],[104,-19,9]],8,false)
 lightning([path[6],[34,17,198],[69,22,167],[95,22,176],[101,24,148]],4,false)
 lightning([path[2],[-13,-22,91],[-47,-31,50],[-35,-35,41],[-69,-60,11]],5,false)
 bolt.sprite(3,[0,0,17],46,46,.77)
 bolt.sprite(12,[0,1,17],113,72,.88)
 for(let i=0;i<54;i++){
   let a=rand()*TAU,r=36+rand()*113,h=rand()**2*129+8
   let p=rad(r,a,h),q=rad(r+rand()*18+4,a,h+rand()*25)
   sparks.ray(i%3?14:13,p,q,2+rand()*4,1)
   if(i%4===0)sparks.sprite(12,q,rand()*13+5,rand()*19+4,.82)
 }
 return [shadow,wave,ink,bolt,sparks]
}
function frost(){
 const shadow=new Part('Ground',2,[[0,.4],[80,1],[275,.97],[480,0]],[[0,.5,1],[115,1,1],[480,1.09,1]])
 const wave=new Part('Snowflake',4,[[0,.42],[80,.96],[175,.8],[330,.34],[480,0]],[[0,.21,.3],[95,1,1],[280,1.08,1],[480,1.13,.86]])
 const body=new Part('Ice',2,[[0,.45],[66,1],[253,.99],[345,.68],[480,0]],[[0,.54,.04],[61,.93,.63],[116,1,1.06],[172,1,.96],[306,1.03,.93],[480,1.09,.16]])
 const edge=new Part('Bevel',4,[[0,.1],[120,.96],[178,.46],[252,.75],[380,.32],[480,0]],body.scale)
 const motes=new Part('Splinters',4,[[0,0],[55,.27],[142,1],[300,.8],[480,0]],[[0,.46,.18],[122,.89,.75],[296,1.06,1.24],[480,1.17,1.32]])
 shadow.sprite(0,[0,0,6],207);wave.sprite(2,[0,0,7],177)
 let list=[]
 for(let i=0;i<6;i++){
   let a=TAU*(i+.26)/6
   shadow.arc(6,138,8,a,a+1.04,12,10)
   wave.arc(7,139,9,a+.03,a+1,11,10)
   wave.arc(7,146,9,a+.27,a+.82,3,6)
   for(let b of [shadow,wave]){
     let c=b===wave?7:6,w=b===wave?6:10
     b.ray(c,rad(11,a,9),rad(151,a,9),w*1.65,w*.7)
     for(let j of [-1,1]) for(let r of [69,93])b.ray(c,rad(r,a,9),rad(r+31,a+.23*j,9),w,2)
   }
   list.push([a+.52,51,109+(i%3)*18+rand()*20,20+rand()*5],[a+.19,79,41+rand()*29,10+rand()*5])
 }
 list.sort((a,b)=>sin(b[0])-sin(a[0]))
 for(let [a,r,h,w] of list){
   let base=rad(r,a,8),tip=rad(r+h*.41,a,h+8)
   let shoulder=mix(base,tip,.68)
   let ring=Array.from({length:5},(_,i)=>add(shoulder,rad(w,a+TAU*i/5,-.32*w*cos(TAU*i/5))))
   for(let j=0;j<5;j++){
     let p=ring[j],q=ring[(j+1)%5],c=[9,8,10,9,8][j]
     body.poly(c,[base,p,q],[[.53,1],[0,.08],[1,.17]])
     body.poly([11,10,11,10,9][j],[p,q,tip],[[0,.93],[1,.73],[.5,0]])
     if(j%2==0)edge.ray(7,p,tip,1.7,.45)
     if(j===2||j===3)edge.ray(7,base,p,1,2.4)
   }
   edge.sprite(2,base,w*2,w*2,.88)
   edge.sprite(12,tip,w*1.22,w*1.72,.88)
 }
 edge.sprite(2,[0,0,21],55,61,.89)
 edge.sprite(12,[0,0,18],84,66,.89)
 for(let i=0;i<62;i++){
   let a=rand()*TAU,r=45+rand()*105,h=12+rand()**1.4*145,p=rad(r,a,h),w=1.5+rand()*3.2
   if(i%4===0)motes.sprite(12,p,w*3,w*4,.88)
   else{
     let q=rad(r+3+rand()*7,a,h+w*3)
     motes.poly(10,[p,add(p,rad(w,a+PI/2,2)),q],[[.1,1],[1,.6],[.6,.1]])
     motes.poly(11,[p,add(p,rad(w,a-PI/2,2)),q],[[.1,1],[1,.6],[.6,.1]])
   }
 }
 return [shadow,wave,body,edge,motes]
}
const cat=(...args)=>Buffer.concat(args.flat().map(v=>typeof v==='string'?Buffer.from(v):v))
const pack=(width,meth)=>(...args)=>{let b=Buffer.alloc(width*args.length);args.forEach((v,i)=>b[meth](v,width*i));return b}
const u=pack(4,'writeUInt32LE'),h=pack(2,'writeUInt16LE'),f=pack(4,'writeFloatLE'),none=0xffffffff
const fixed=(s,n)=>{let b=Buffer.alloc(n);b.write(s);return b}
function rec(...args){let b=cat(...args);return cat(u(b.length+4),b)}
function block(k,...args){let b=cat(...args);return cat(k,u(b.length),b)}
function track(k,keys,held=false,osc=false){
 const show=keys.find(e=>e[0]>=95)
 let full=[keys[0],[120,...show.slice(1)],[200,...show.slice(1)],[300,...show.slice(1)],[1100,...show.slice(1)],...keys.map(([t,...q])=>[1200+t,...q])]
 if(held){const v=keys.find(e=>e[0]>=95).slice(1);const l=k==='KMTA';const alt=osc?v.map(x=>x*(l?.58:.83)):v;full=[[0,...alt],[200,...v],[300,...v],[700,...alt],[1100,...v],[1200,...v],[1320,...(l?[0]:v)],[1680,...(l?[0]:v)]]}
 return cat(k,u(full.length,1,none),full.map(([t,...a])=>cat(u(t),f(...a))))
}
function encode(name,parts,held=false,birthEnd=200){
 const ex=f(1050,-680,-680,-300,680,680,birthEnd===200 ? 700 : 960)
 const seq=[['Birth',0,birthEnd],['Stand',300,1100],['Death',1200,1680]].map(([s,a,b])=>cat(fixed(s,80),u(a,b,0,+(s!=='Stand'),0,0),ex))
 const mats=[],geo=[],bones=[]
 parts.forEach(({name,mode,alpha,scale,v,ids},i)=>{
   let n=v.length
   const opacity = parts[i].opacity || track('KMTA',alpha,held,i>0)
   mats.push(rec(u(i,0),'LAYS',u(1),rec(u(mode,0x91,0,none,0),f(1),opacity)))
   geo.push(rec('VRTX',u(n),v.map(([x,y,z])=>f(x,y,z)),'NRMS',u(n),v.map(()=>f(0,0,1)),
     'PTYP',u(1,4),'PCNT',u(1,ids.length),'PVTX',u(ids.length),h(...ids),
     'GNDX',u(n),Buffer.alloc(n),'MTGC',u(1,1),'MATS',u(1,i),u(i,0,4),ex,u(3),ex,ex,ex,
     'UVAS',u(1),'UVBS',u(n),v.map(row=>f(row[3],row[4]))))
   const move=parts[i].move||[]
   bones.push(cat(rec(fixed(name,80),u(i,none,256),move,track('KGSC',scale.map(([t,x,z])=>[t,x,x,z]),held,i>0&&!name.endsWith('lane')&&!name.endsWith('zone'))),u(i,none)))
 })
 const origin=name==='jdv_quill'
 const attach=origin?block('ATCH',rec(rec(fixed('Origin Ref',80),u(parts.length,0,2048)),Buffer.alloc(260),u(0))):Buffer.alloc(0)
 return cat('MDLX',block('VERS',u(800)),block('MODL',fixed(name,340),ex,u(0)),block('SEQS',seq),
   block('MTLS',mats),block('TEXS',u(0),fixed('war3mapTextures\\'+texName,260),u(0)),block('GEOS',geo),
   block('BONE',bones),attach,block('PIVT',Buffer.alloc(12*(parts.length+Number(origin)))))
}
function save(id,parts,held=false){
 const name='jdv_'+id
 write('war3mapModel',name+'.mdx',encode(name,parts,held))
}
const alpha=[[0,.36],[52,.96],[100,1],[214,.78],[360,.35],[480,0]]
const flares=[[0,.32,.36],[100,1,1],[280,1.14,1.1],[480,1.24,.65]]
const steady=[[0,1,1],[100,1,1],[480,1,1]]
function dust(w,r,n,z=60,c=14){
 for(let i=0;i<n;i++){
  const a=rand()*TAU,R=r*(.26+.74*rand()),h=rand()*z
  const p=rad(R,a,h+4)
  w.ray(c,p,rad(R+rand()*r*.24,a,h+12+rand()*z*.32),1+r*.024,.3)
  if(i%3===0)w.sprite(12,p,r*.075+2,r*.12+1,.83)
 }
}
function crown(w,r,n=12,z=9,c=5){
 for(let i=0;i<n;i++){
  let a=i*TAU/n,d=TAU/n
  w.arc(c,r,z,a,a+d*.99,r*.087,8)
  w.arc(c,r*.86,z,a+.14*d,a+.95*d,r*.034,6)
  w.ray(c,rad(r*.68,a,z),rad(r*1.13,a,z),r*.027,r*.065)
  w.poly(11,[rad(r*.90,a-.03,z),rad(1.08*r,a,z),rad(.9*r,a+.03,z)])
 }
}
function wing(part,r,z,sign,c){
 for(let j=0;j<12;j++){
  let h=j/11
  let p=[sign*r*.075,0,z-r*.15*h],q=[sign*r*(.4-.15*h),0,z+r*(.17-.37*h)],t=[sign*r*(1-.49*h),r*.06,z+r*(.53-.96*h)]
  let a=add(q,[0,0,-r*.085])
  part.poly(c,[p,q,t,a],[[0,.86],[.65,.1],[1,.25],[.4,.99]])
  part.ray(5,q,t,r*.018,.14,[0,0,1])
 }
}
function phoenix(p,r,z){
 for(let s of [-1,1]){
  wing(p,r,z,s,9)
  for(let j=0;j<3;j++){
   const a=[0,0,z],q=[s*r*.12*(j+1),0,z-r*(.43-.08*j)]
   p.ray(5,a,q,r*.035,.45,[1,0,0])
  }
 }
 p.sprite(1,[0,0,z],r*.52,r*.52,.95)
 p.sprite(12,[0,0,z],r*.35,r*.49,.84)
 p.poly(11,[[0,0,z-r*.23],[-.09*r,0,z],[0,0,z+.17*r],[.07*r,0,z]])
}

function flameTrail(length, width, sparkCount, height, vertical = false) {
 const outer = new Part('Outer flame', 4, [[0,.48],[100,.68],[480,0]], steady)
 const inner = new Part('White-hot flame', 4, [[0,.62],[100,.87],[480,0]], steady)
 const embers = new Part('Embers', 4, [[0,.24],[100,.84],[480,0]], steady)
 const point = (distance, sideways, azimuth) => vertical
   ? [sideways * cos(azimuth), sideways * sin(azimuth), distance]
   : [-distance, sideways * cos(azimuth), height + sideways * sin(azimuth)]
 for (let azimuth of [0, PI / 2]) {
  const cross = vertical ? [cos(azimuth), sin(azimuth), 0] : [0, cos(azimuth), sin(azimuth)]
  for (let side of [-1, 1]) {
   const position = t => point(length * t, side * width * (.5 + .32 * sin(t * TAU)) * sin(t * PI), azimuth)
   const thickness = t => width * pow(1 - t, 1.3) * (.72 + .28 * cos(3 * PI * t))
   for (let segment = 0; segment < 10; segment++) {
    const from = segment / 10, to = (segment + 1) / 10
    const head = position(from), tail = position(to)
    const a = mul(cross, thickness(from)), b = mul(cross, thickness(to))
    outer.poly(6, [add(head, mul(a, -1)), add(head, a), add(tail, b), add(tail, mul(b, -1))],
      [[0, from], [1, from], [1, to], [0, to]])
   }
  }
  inner.ray(7, point(0, 0, azimuth), point(length * .79, 0, azimuth), width * .41, .05, cross)
  inner.ray(5, point(length * .14, 0, azimuth), point(length * .94, 0, azimuth), width * .19, .05, cross)
 }
 for (const progress of [.10, .28, .47, .63]) {
  const size = width * (1.72 - progress)
  const span = length * (.25 - progress * .12)
  const center = point(length * progress, width * sin(progress * TAU) * .32, 0)
  outer.sprite(1, center, vertical ? size : span, vertical ? span : size, vertical ? PI / 2 : .8)
 }
 for (let i = 0; i < sparkCount; i++) {
  const progress = .14 + .83 * rand(), azimuth = TAU * rand()
  const offset = width * (.4 + 1.1 * rand()) * sin(progress * PI)
  const size = width * (.075 + .12 * rand())
  embers.sprite(i % 3 === 0 ? 12 : 10, point(length * progress, offset, azimuth),
    size * 1.85, size, PI / 3, azimuth)
 }
 return [outer, inner, embers]
}

function fallingFire(milliseconds, startHeight, tailLength, width, sparks) {
 const parts = flameTrail(tailLength, width, sparks, 0, true)
 const core = parts[1]
 for (const azimuth of [0, PI / 2]) {
  core.sprite(12, [0, 0, 9], width * .92, width * 1.2, PI / 2, azimuth)
  core.sprite(1, [0, 0, 18], width * 1.65, width * 2.5, PI / 2, azimuth)
 }
 const transform = (tag, keys) => cat(tag, u(keys.length, 1, none),
   keys.map(([time, ...values]) => cat(u(time), f(...values))))
 for (const part of parts) {
  part.move = transform('KGTR', [
   [0, 0, 0, startHeight], [Math.round(milliseconds * .46), 0, 0, startHeight * .69],
   [milliseconds, 0, 0, 6], [300, 0, 0, 6], [1680, 0, 0, 6]
  ])
  part.opacity = transform('KMTA', [
   [0, .36], [Math.round(milliseconds * .17), .84], [milliseconds, .92],
   [300, 0], [1100, 0], [1200, 0], [1680, 0]
  ])
 }
 return parts
}

if (process.argv[2] === '--houyi-trails') {
 const output = path.resolve(process.argv[3] || path.join(dir, 'war3mapModelNew', 'houyi-fire-preview'))
 fs.mkdirSync(output, { recursive: true })
 texName = 'jdv_flare.blp'
 const models = [
  ['shot', projectileParts('shot', 33).concat(flameTrail(94, 8, 5, 0)), true, 200],
  ['quill', projectileParts('quill', 86).concat(flameTrail(142, 12, 7, 68)), true, 200],
  ['q_tail', flameTrail(236, 19, 13, 68), true, 200],
  ['r_dive', fallingFire(150, 400, 148, 24, 9), false, 150],
  ['r_finish', fallingFire(280, 610, 245, 40, 18), false, 280],
 ]
 for (const [id, parts, held, birthEnd] of models) {
  const name = 'jdv_' + id
  const bytes = encode(name, parts, held, birthEnd)
  fs.writeFileSync(path.join(output, name + '.mdx'), bytes)
  console.log(name, bytes.length)
 }
 return
}

write('war3mapTextures',texName,atlas())
save('bolt',thunder());save('rime',frost())
{
 const dusts=new Part('Mist',4,alpha.map(([t,a])=>[t,a*.32]),flares),trail=new Part('Wake',4,alpha,steady)
 for(let i=0;i<5;i++)dusts.sprite(15,[0,i*24-48,15],39,39,.27)
 for(let i=-1;i<=1;i++)trail.ray(7,[-91,30*i,12],[90,30*i,12],6,.3)
 dust(trail,68,19,35,13);save('dust',[dusts,trail])
 const light=new Part('Moon',4,alpha,flares)
 crown(light,123,8,7,7)
 for(let i=0;i<11;i++)light.ray(13,rad(68,TAU*i/11,5),rad(54,TAU*i/11,300),10,28,[1,0,0])
 dust(light,132,42,149,13);save('howl',[light])
}
{
 const haze=new Part('Haze',4,[[0,.13],[100,.15],[480,0]],steady)
 const flies=new Part('Fireflies',4,alpha,steady)
 haze.sprite(2,[0,0,145],135,165,.77)
 for(let i=0;i<6;i++)haze.sprite(15,rad(129,TAU*i/6,28),161,76,.1)
 for(let i=0;i<18;i++){
  const p=rad(70+rand()*110,rand()*TAU,rand()*107+12)
  flies.sprite(2,p,9,9,.84);flies.sprite(12,p,8,11,.76)
 }
 flies.move=cat('KGTR',u(5,1,none),[[300,0,0,0],[500,2,0,4],[700,6,2,6],[900,3,1,1],[1100,0,0,0]].map(([t,...d])=>cat(u(t),f(...d))))
 save('mist',[haze,flies],true)
}
{
 const wolf=new Part('Moonshade',2,[[0,0],[45,.87],[100,.84],[337,.71],[480,0]],steady)
 const trail=new Part('Wake',4,alpha,steady)
 // Cluster the posed vertices to preserve ears, muzzle, tail and paws in the moving silhouette.
 const {binary,matrices}=require('./engine.js')
 const mesh=binary(fs.readFileSync(path.join(dir,'war3mapModelNew/jdv_moon.mdx')))
 const pose=matrices(mesh,mesh.seq[7][1]+321)
 let grid=new Map(),facets=new Set(),cells=[]
 for(const geo of mesh.geo){
  const ids=geo.points.map(([x,y,z,a,b,c,u,v,id])=>{
   const t=pose[id]
   const pos=[0,1,2].map(i=>t[3*i]*x+t[3*i+1]*y+t[3*i+2]*z+t[i+9]-(i===2?20:0))
   const key=pos.map(n=>round(n/18)).join(',')
   if(!grid.has(key))grid.set(key,{index:grid.size,sum:[0,0,0],n:0})
   const p=grid.get(key);p.n++;p.sum=add(p.sum,pos)
   return p
  })
  for(let i=0;i<geo.ids.length;i+=3){
   const pts=geo.ids.slice(i,i+3).map(v=>ids[v])
   const corners=pts.map(v=>v.index).sort((a,b)=>a-b)
   if(new Set(corners).size!==3||facets.has(corners.join(',')))continue
   cells.push(pts);facets.add(corners.join(','))
  }
 }
 for(const pts of cells){
  const tri=pts.map(q=>mul(q.sum,1/q.n))
  const z=tri.reduce((a,q)=>a+q[2]/3,0)
  wolf.poly(z>121?10:z<77?8:9,tri,tri.map(([x,y,h])=>[clamp(.5-y/100),clamp(1-h/158)]))
 }
 for(let i=0;i<12;i++){
  const y=32*sin(i*TAU/12),z=86+32*cos(i*TAU/12)
  trail.ray(13,[-205-i*7,y*1.42,z-33],[-37,y,z],1,8,[0,0,1])
 }
 for(let s of [-1,1])trail.sprite(12,[84,s*15,136],16,16,.8)
 for(let part of [wolf,trail])part.move=track('KGTR',[[0,-437,0,0],[100,-255,0,23],[240,0,0,45],[480,437,0,0]])
 save('spirit',[wolf,trail])
}
projectile('echo',89)
{
 const p=new Part('Azure',4,alpha,flares)
 dust(p,69,28,85,13)
 p.sprite(2,[0,0,33],70,52,.98)
 for(let i=0;i<12;i++)p.arc(13,52,19,i*TAU/12,(i+1)*TAU/12,6,4)
 save("return",[p])
}
texName='jdv_flare.blp'
const gold=['220D17 431823','d62c06 ffaa28','ed6808 ffffba','b42900 ffd463','560b19 bb2628','ec4701 ffffc6','7f070d fc2800','ed5605 fffff6','53111d e62b09','bd1f08 ffb52d','df5101 ffe97a','ff9200 fffff0','ffab17 ffffff','ffa607 ffffc7','ff3500 ffb532','cc3702 ffda4e']
for(let i=0;i<16;i++)ramps[i]=gold[i].split(' ').map(h=>[...Buffer.from(h,'hex')])
write('war3mapTextures',texName,atlas())
for(let id of ['zone','lane']){
 let base=new Part('Danger',2,alpha,steady),glow=new Part('Pulse',4,alpha,steady)
 if(id==='zone'){
  for(let i=0;i<64;i++){
   let a=TAU*i/64,b=a+TAU/64
   for(let [r,R,c,z] of [[234,260,8,9],[238,256,9,10],[251,255,11,11]])base.poly(c,[rad(r,a,z),rad(R,a,z),rad(R,b,z),rad(r,b,z)])
   if(i%2===0)glow.arc(5,225,12,a,b+.055,9,4)
   if(i%8===0){
    base.poly(8,[rad(172,a,13),rad(243,a-.105,13),rad(257,a,13),rad(243,a+.105,13)])
    base.poly(10,[rad(181,a,14),rad(243,a-.08,14),rad(253,a,14),rad(243,a+.08,14)])
    glow.ray(7,rad(196,a,15),rad(251,a,15),5,17)
   }
  }
 }else{
  for(let s of [-1,1]){
   for(let [x,c,z,w] of [[141,8,10,68],[133,9,11,53],[121,10,12,29],[113,11,13,11]]){
    base.poly(c,[[x,0,z],[x-135,108*s,z],[x-135-w,108*s,z],[x-w,0,z]])
   }
   base.poly(8,[[-119,s*120,10],[43,s*120,10],[29,s*132,10],[-135,s*132,10]])
   glow.ray(7,[-120,s*126,14],[32,s*126,14],6,11)
   for(let i=0;i<3;i++){
    let x=12-27*i
    base.poly(9,[[x,0,15],[x-70,70*s,15],[x-100,84*s,15],[x-10,0,15]])
    glow.ray(5,[x,0,16],[x-88,79*s,16],9,1)
   }
  }
 }
 save(id,[base,glow],true)
}
function projectileParts(id,n){
 const gold=new Part('Fire',4,alpha,steady),core=new Part('Feather',2,alpha,steady)
 for(let a of [0,PI/2]){
  let axis=[0,cos(a),sin(a)]
  gold.ray(5,[-n*1.5,0,0],[n*.45,0,0],1,n*.24,axis)
  gold.ray(7,[-n*.69,0,0],[n*.56,0,0],n*.03,n*.09,axis)
  for(let s of [-1,1])for(let j=0;j<4;j++){
   let x=-.14*j*n
   let p=[x,0,0],end=add([x-.36*n,0,0],mul(axis,s*n*(.36-.05*j)))
   core.poly(10,[p,add(p,mul(axis,s*n*.11)),end,[x-.14*n,0,0]])
   gold.ray(7,p,end,n*.042,.1,axis)
  }
 }
 gold.sprite(12,[n*.32,0,0],n*.41,n*.52,.85)
 // Only the native basic attack missile receives height from the engine.
 if(id!=='shot')for(const part of [core,gold])for(const vertex of part.v)vertex[2]+=68
 return [core,gold]
}
function projectile(id,n){
 save(id,projectileParts(id,n),true)
}
projectile('shot',33);projectile('quill',86)
for(let id of ['day','zenith']){
 let mark=new Part('Rune',2,alpha,steady),shine=new Part('Ember',4,alpha,steady)
 let r=id==='day'?13:19
 for(let i=0;i<20;i++){
  let a=TAU*i/20,b=a+TAU/20
  let pos=(r,t)=>[r*cos(t),.68*r*sin(t),.73*r*sin(t)+14]
  mark.poly(9,[pos(r*.63,a),pos(r,a),pos(r,b),pos(r*.63,b)])
  if(i%2===0)mark.poly(11,[pos(r*.83,a),pos(r*1.37,a+.12),pos(r*.83,b)])
 }
 shine.sprite(12,[0,0,14],r,r,.86);shine.sprite(1,[0,0,14],2*r,2*r,.86)
 if(id==='zenith')for(let s of [-1,1])wing(shine,31,17,s,10)
 save(id,[mark,shine],true)
}
for(let [id,r,n] of [['spark',34,18],['sunrise',105,34],['burst',138,54],['fall',83,25],['eclipse',240,93],['ascend',208,92],['orbit',240,0]]){
 let b=new Part('Flame',4,alpha,flares),p=new Part('Solar',4,[[0,.9],[100,.88],[220,.37],[395,0],[480,0]],[[0,.6,1.3],[100,1,1],[260,1.08,.63],[480,1.15,.3]])
 let rain=new Part('Afterglow',4,[[0,0],[100,.78],[210,.99],[400,.33],[480,0]],[[0,.33,.04],[100,.83,.65],[365,1.12,1.13],[480,1.12,1.35]])
 if(id!=='spark')crown(b,r,id==='eclipse'||id==='ascend'?18:9)
 b.sprite(1,[0,0,14],r*1.45,r*1.45,.17);dust(rain,r,n,r*.78,13)
 if(id==='orbit'){save(id,[b],true);continue}
 p.sprite(12,[0,0,id==='spark'?43:21],r*.88,r*.91,1.1)
 if(id==='fall'||id==='eclipse'){
  for(let j=0;j<7;j++){
   const r1=rand()*r*.28,a=j*TAU/7
   p.ray(j?14:7,rad(r1,a,2),rad(r1*1.65,a,320+rand()*137),j?8:24,j?13:48,[1,0,0])
  }
 }
 if(['eclipse','ascend','sunrise'].includes(id))phoenix(p,r*(id==='eclipse'?1.25:.93),r*(id==='eclipse'?.95:.76))
 if(id==='eclipse'){
  for(let i=0;i<36;i++){
   let a=i*TAU/36
   rain.arc(5,r*1.21,20,a,a+.163,7,5)
   rain.poly(9,[rad(.98*r,a,15),rad(1.03*r,a-.035,18),rad(1.16*r,a,9),rad(1.03*r,a+.035,18)])
  }
 }
 if(id==='ascend'){
  for(let i=0;i<9;i++){
   const a=TAU*i/9,pt=rad(r*.76,a,123)
   b.sprite(3,pt,57,57,.89);b.sprite(12,pt,37,37,.89)
   for(let j=0;j<14;j++){
    let x=TAU*j/14,y=TAU*(j+1)/14
    let spot=(t,n)=>add(pt,[cos(t)*n,.54*n*sin(t),.86*n*sin(t)])
    b.poly(10,[spot(x,15),spot(x,18),spot(y,18),spot(y,15)])
   }
   b.ray(5,rad(r*.76,a,7),pt,10,3,[1,0,0])
  }
 }
 if(id==='burst')for(let i=0;i<24;i++)b.ray(14,rad(r*.15,i*TAU/24,11),rad(r*1.08,i*TAU/24,23),13,2)
 save(id,[b,p,rain])
}
{
 const p=new Part('Tail',4,alpha,steady)
 for(let j=-1;j<=1;j++)p.ray(j?14:7,[-90,j*7,65],[90,j*7,65],2,8,[0,1,0])
 const tip=new Part('Meteor',4,alpha,steady)
 tip.sprite(12,[0,0,65],30,19,.87)
 tip.sprite(1,[0,0,65],34,22,.87)
 for(let s of [-1,1])for(let i=0;i<8;i++){
  let a=[-i*6,0,65],b=[-28-i*6,s*(13-i),65]
  tip.ray(i%2?14:5,a,b,3,.1)
 }
 tip.move=track('KGTR',[[0,-86,0,0],[100,-17,0,5],[245,86,0,0],[480,86,0,0]])
 save('trace',[p,tip])
}

