const fs=require('fs'),assert=require('assert')
const {load,out,matrices}=require('./proof.cjs')
const hero=load('jdv_sun'),wolf=load('jdv_moon')
function pose(m,i,t){
 let bs=matrices(m,m.seq[i][1]+t)
 return (joint,pos)=>{
  let id=typeof joint==='number'?joint:m.bones.find(o=>o.name===joint).id
  let a=bs[id],p=pos||m.piv[id]
  return [0,1,2].map(j=>p[0]*a[3*j]+p[1]*a[3*j+1]+p[2]*a[3*j+2]+a[9+j])
 }
}
const diff=(a,b)=>a.map((x,i)=>x-b[i])
const len=(a,b)=>Math.hypot(...diff(a,b))
const dot=(a,b)=>a.reduce((s,x,i)=>s+x*b[i],0)
const cross=([x,y,z],[i,j,k])=>[y*k-z*j,z*i-x*k,x*j-y*i]
function intersects(o,end,a,b,c){
 const ray=diff(end,o),e=diff(b,a),f=diff(c,a),h=cross(ray,f),det=dot(h,e)
 if(Math.abs(det)<1e-8)return false
 const v=diff(o,a),u=dot(h,v)/det
 if(u<0||u>1)return false
 const q=cross(v,e),r=dot(ray,q)/det
 if(r<0||r+u>1)return false
 const t=dot(f,q)/det;return t>0&&t<1
}
function triangles(m,names){
 let tris=[]
 for(const g of m.geo){
    for(let i=0;i<g.ids.length;i+=3){
      const ps=g.ids.slice(i,i+3).map(j=>g.points[j])
      if(ps.every(p=>names.includes(m.bones[p[8]].name)))tris.push(ps)
    }
 }
 return tris
}
const torso=triangles(hero,['Chest','Brow','Hips'])
const result={hero:[],wolf:{},checks:[]}
for(let n of [3,4,5,6]){
 const times=n===6?[0,12]:n===5?[260,286,300]:[110,145,165,180,190,198,200]
 for(let t of times){
    let tr=pose(hero,n,t),mid=tr('String'),left=tr('Bow')
    let hits=0
    for(const s of [-1,1]){
        const tip=tr('Bow',[32-9*.94,18,94+s*47])
        for(const tri of torso)if(intersects(mid,tip,...tri.map(p=>tr(p[8],p))))hits++
    }
    result.hero.push({n,t,hand:len(mid,tr('PalmR')),grip:len(left,tr('PalmL')),cross:hits})
 }
}
let feet=wolf.geo.flatMap(g=>g.points.filter(p=>wolf.bones[p[8]].name.startsWith('Paw')))
for(let idx of [0,2,3,6,7]){
 let worst=Infinity,highest=-Infinity,mins=[Infinity,Infinity,Infinity,Infinity],maxs=mins.map(()=>-Infinity)
 let tags=['PawFR','PawFL','PawHR','PawHL']
 for(let t=0;t<=wolf.seq[idx][2]-wolf.seq[idx][1];t+=10){
    const tr=pose(wolf,idx,t),levels=tags.map(()=>Infinity)
    for(const p of feet){
      const j=tags.indexOf(wolf.bones[p[8]].name)
      levels[j]=Math.min(levels[j],tr(p[8],p)[2])
    }
    for(let j=0;j<4;j++){mins[j]=Math.min(mins[j],levels[j]);maxs[j]=Math.max(maxs[j],levels[j])}
    worst=Math.min(worst,...levels);highest=Math.max(highest,...levels)
 }
 result.wolf[wolf.seq[idx][0]]={worst,highest}
}
const a=pose(wolf,6,1740),b=pose(wolf,7,0)
result.seamMax=Math.max(...wolf.geo.flatMap(g=>g.points.map(p=>len(a(p[8],p),b(p[8],p)))))
for(let m of [hero,wolf]){
 const count=m.geo.reduce((s,g)=>s+g.ids.length/3,0)
 assert(m.seq.length===11&&m.tex.length===2)
 assert(m===hero?count>=8000&&count<=12000:count>=12000&&count<=18000)
 for(const [i,[label,start,end]] of m.seq.entries()){
   for(let t=0;t<=end-start;t+=20)assert(matrices(m,start+t).flat().every(Number.isFinite),label)
 }
 result.checks.push([m.name,count,m.bones.length])
}
const raw=JSON.stringify(result,(_,v)=>typeof v==='number'?+v.toFixed(5):v,2)
fs.writeFileSync(out+(process.argv.includes('--clay')?'clay-':'')+'checks.json',raw)
console.table(JSON.parse(raw).hero);console.log(JSON.parse(raw).wolf,result.seamMax)
assert(result.hero.every(p=>p.cross===0&&p.grip<.01&&p.hand<.1))
assert(result.wolf['Spell Channel'].worst>=-.1&&result.wolf['Spell Channel'].highest<1.2)
assert(result.wolf.Walk.worst>-.1&&result.wolf['Walk Fast'].worst>-.1)
assert(result.seamMax<.05)
console.log('PASS all contacts and 22 finite clips')
