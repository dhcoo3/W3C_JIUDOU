// Offline MDX 800 reader. The v1 actors use one rigid matrix per vertex group.
function binary(data){
 const b=new DataView(data.buffer,data.byteOffset,data.byteLength)
 let pos=0
 const get=(meth,n)=>()=>{let v=b[meth](pos,true);pos+=n;return v}
 const u=get('getUint32',4),f=get('getFloat32',4),h=get('getUint16',2),byte=get('getUint8',1)
 const s=n=>{const p=pos;pos+=n;return String.fromCharCode(...data.subarray(p,pos)).split('\0')[0]}
 const check=(x,y)=>{if(x!==y)throw Error('MDX '+x+' != '+y+' at '+pos)}
 const arr=(n,func)=>Array.from({length:n},()=>func())
 const expect=k=>check(s(4),k)
 const block=func=>{const end=pos+u(),v=func(end);check(pos,end);return v}
 function seqTracks(end){
   let tracks={}
   while(pos<end){
     let k=s(4),n=u();check(u(),1);check(u(),4294967295)
     tracks[k]=arr(n,()=>[u(),...arr(({KGSC:3,KGTR:3,KGRT:4,KMTA:1})[k],f)])
   }
   return tracks
 }
 let model={seq:[],mats:[],geo:[],bones:[],tex:[],att:[]}
 expect('MDLX')
 while(pos<data.length){
  let tag=s(4),n=u(),end=pos+n
  if(tag==='VERS')check(u(),800)
  else if(tag==='MODL'){model.name=s(80);pos=end}
  else if(tag==='SEQS')while(pos<end){model.seq.push([s(80),u(),u()]);pos+=44}
  else if(tag==='TEXS')while(pos<end){check(u(),0);model.tex.push(s(260).split('\\').pop());u()}
  else if(tag==='MTLS')while(pos<end)model.mats.push(block(()=>{
   let priority=u();u();expect('LAYS');check(u(),1)
   return block(e=>{let mode=u(),flags=u(),tex=u();u();u();let alpha=f();return {mode,flags,tex,priority,alpha,...seqTracks(e)}})
  }))
  else if(tag==='BONE')while(pos<end){
   let node=block(e=>({name:s(80),id:u(),parent:u(),flags:u(),...seqTracks(e)}))
   check(node.id,model.bones.length);model.bones.push(node);u();u()
  }
  else if(tag==='ATCH')while(pos<end)block(()=>{
   model.att.push(block(()=>[s(80),u(),u(),u()]));pos+=264
  })
  else if(tag==='CAMS')model.camera=block(()=>({name:s(80),pos:arr(3,f),fov:f(),far:f(),near:f(),aim:arr(3,f)}))
  else if(tag==='PIVT')model.piv=arr(n/12,()=>arr(3,f))
  else if(tag==='GEOS')while(pos<end)model.geo.push(block(()=>{
   expect('VRTX');const points=arr(u(),()=>arr(3,f))
   expect('NRMS');check(u(),points.length);for(let p of points)p.push(...arr(3,f))
   expect('PTYP');check(u(),1);check(u(),4);expect('PCNT');check(u(),1);let count=u()
   expect('PVTX');check(u(),count);let ids=arr(count,h)
   expect('GNDX');check(u(),points.length);let groups=arr(points.length,byte)
   expect('MTGC');let g=arr(u(),u);g.forEach(x=>check(x,1))
   expect('MATS');check(u(),g.length);let bones=arr(g.length,u)
   let mat=u();pos+=36;let z=u();pos+=28*z
   expect('UVAS');check(u(),1);expect('UVBS');check(u(),points.length)
   points.forEach((p,i)=>p.push(f(),f(),bones[groups[i]]))
   if(ids.length%3||ids.some(v=>v>=points.length)||points.some(p=>!p.every(Number.isFinite)))throw Error('Invalid geometry')
   return {points,ids,mat}
  }))
  else pos=end
  check(pos,end)
 }
 check(pos,data.length);check(model.piv.length,model.bones.length+model.att.length)
 return model
}
function blp(data){
 const b=new DataView(data.buffer,data.byteOffset,data.byteLength),u=i=>b.getUint32(i,true)
 if(u(0)!==0x31504c42||u(4)!==1||![0,8].includes(u(8)))throw Error('BLP1')
 if(u(8)===8&&u(20)!==3)throw Error('Classic client alpha format mismatch')
 const n=u(12),p=u(28),pixels=new Uint8Array(4*n*n)
 for(let i=0;i<n*n;i++){let j=156+data[p+i]*4;pixels[i*4]=data[j+2];pixels[i*4+1]=data[j+1];pixels[i*4+2]=data[j];pixels[i*4+3]=u(8)?data[p+n*n+i]:255}
 return {n,pixels}
}
function sample(keys,t,def){
 if(!keys)return def
 let j=keys.findIndex(k=>k[0]>=t)
 if(j<=0)return keys[j===0?0:keys.length-1].slice(1)
 const a=keys[j-1],b=keys[j],r=(t-a[0])/(b[0]-a[0])
 const sign=(a.length===5&&a.slice(1).reduce((v,x,i)=>v+x*b[i+1],0)<0)?-1:1
 return a.slice(1).map((v,i)=>v*(1-r)+sign*b[i+1]*r)
}
function matrices(m,t){
 let result=[]
 for(let b of m.bones){
  const pivot=m.piv[b.id],v=sample(b.KGTR,t,[0,0,0]),q=sample(b.KGRT,t,[0,0,0,1]),s=sample(b.KGSC,t,[1,1,1])
  const len=Math.hypot(...q),[x,y,z,w]=q.map(e=>e/len)
  const r=[1-2*y*y-2*z*z,2*x*y-2*w*z,2*x*z+2*w*y,2*x*y+2*w*z,1-2*x*x-2*z*z,2*y*z-2*w*x,2*x*z-2*w*y,2*y*z+2*w*x,1-2*x*x-2*y*y].map((k,i)=>s[i%3]*k)
  for(let j=0;j<3;j++)r.push(pivot[j]+v[j]-pivot.reduce((d,val,k)=>d+val*r[j*3+k],0))
  const p=result[b.parent]
  result.push(p?r.map((val,i)=>{let j=i<9?i-i%3:(i-9)*3,k=i<9?i%3:9
   return p[j]*r[k]+p[j+1]*r[k+(k===9?1:3)]+p[j+2]*r[k+(k===9?2:6)]+(k===9?p[i]:0)
  }):r)
 }
 return result
}
function drawModel(img,depth,m,textures,t,W,H,yaw,tilt,scale,ox,oy,cz=0){
 const bones=matrices(m,t),ca=Math.cos(yaw),sa=Math.sin(yaw),ce=Math.cos(tilt),se=Math.sin(tilt)
 for(let g of m.geo){
  const mat=m.mats[g.mat],tex=textures[m.tex[mat.tex]],size=tex.n,buf=tex.pixels,alpha=sample(mat.KMTA,t,[mat.alpha])[0]
  if(alpha<.002)continue
  const v=g.points.map(p=>{
    let b=bones[p[8]],x=p[0],y=p[1],z=p[2],X=x*b[0]+y*b[1]+z*b[2]+b[9],Y=x*b[3]+y*b[4]+z*b[5]+b[10],Z=x*b[6]+y*b[7]+z*b[8]+b[11]-cz
    let d=X*ca+Y*sa,light=1
    if(!(mat.flags&1)){
     let a=b[0]*p[3]+b[1]*p[4]+b[2]*p[5],c=b[3]*p[3]+b[4]*p[4]+b[5]*p[5],e=b[6]*p[3]+b[7]*p[4]+b[8]*p[5]
     light=.65+.54*Math.max(0,a*.55-c*.42+e*.73)+.19*Math.max(0,-a*.8+c*.3+e*.5)
    }
    return [ox+(Y*ca-X*sa)*scale,oy+(d*se-Z*ce)*scale,d*ce+Z*se,p[6]*size-.5,p[7]*size-.5,light]
  })
  for(let i=0;i<g.ids.length;i+=3){
   let p=v[g.ids[i]],q=v[g.ids[i+1]],r=v[g.ids[i+2]],x0=p[0],y0=p[1],x1=q[0]-x0,x2=r[0]-x0,y1=q[1]-y0,y2=r[1]-y0,det=x1*y2-y1*x2
   if(Math.abs(det)<.00001)continue
   const l=Math.max(0,Math.ceil(Math.min(x0,q[0],r[0]))),ri=Math.min(W-1,Math.floor(Math.max(x0,q[0],r[0]))),top=Math.max(0,Math.ceil(Math.min(y0,q[1],r[1]))),bottom=Math.min(H-1,Math.floor(Math.max(y0,q[1],r[1])))
   for(let y=top;y<=bottom;y++)for(let x=l;x<=ri;x++){
    let a=((x-x0)*y2-(y-y0)*x2)/det,b=((y-y0)*x1-(x-x0)*y1)/det,c=1-a-b
    if(a<0||b<0||c<0)continue
    let z=p[2]*c+q[2]*a+r[2]*b,o=y*W+x
    if(z<depth[o])continue
    if(!(mat.flags&128))depth[o]=z
    let u=p[3]*c+q[3]*a+r[3]*b,vv=p[4]*c+q[4]*a+r[4]*b,lum=p[5]*c+q[5]*a+r[5]*b
    let U=Math.floor(u),V=Math.floor(vv),k=4*(U+V*size),stride=size*4,fx=u-U,fy=vv-V
    let d1=(1-fx)*(1-fy),d2=fx*(1-fy),d3=fy*(1-fx),d4=fy*fx
    let opa=alpha*(buf[k+3]*d1+buf[k+7]*d2+buf[k+stride+3]*d3+buf[k+stride+7]*d4)/255
    for(let j=0;j<3;j++){
     let pix=buf[k+j]*d1+buf[k+j+4]*d2+buf[k+j+stride]*d3+buf[k+j+stride+4]*d4
     img[4*o+j]=img[4*o+j]*(mat.mode===4?1:1-opa)+pix*opa*lum
    }
   }
  }
 }
}
function frame(m,tex,t,W,H,yaw,tilt,snow=false,zoom=1){
 const img=new Uint8ClampedArray(W*H*4),depth=new Float32Array(W*H).fill(-1e8)
 const sun=m.name==='jdv_sun',moon=m.name==='jdv_moon',actor=sun||moon
 const extent=Math.max(...m.geo.map(g=>g.points.reduce((v,p)=>Math.max(v,Math.abs(p[0]),Math.abs(p[1]),.73*Math.abs(p[2])),1)))
 const scale=Math.min(H,W)*zoom/(sun?186:moon?334:extent*2.18)
 for(let j=0;j<H;j++)for(let i=0;i<W;i++){
  const x=(i/W-.5)*2,y=(j/H-.5)*2,r=Math.max(0,1-x*x-y*y),s=actor?Math.max(0,1-2*x*x-88*(y-2*scale*79*Math.cos(tilt)/H)**2):0
  let v=r*19-21*s
  img.set(snow?[174+v,195+v,206+v,255]:[12+v,25+v*1.55,32+v*1.6,255],(j*W+i)*4)
 }
 if(m.camera){
  const {pos,fov,aim}=m.camera
  const size=H*zoom/(2*Math.hypot(...pos.map((x,i)=>x-aim[i]))*Math.tan(fov/2))
  drawModel(img,depth,m,tex,t,W,H,yaw,tilt,size,W/2+(aim[0]*Math.sin(yaw)-aim[1]*Math.cos(yaw))*size,
    H/2-size*(aim[0]*Math.cos(yaw)+aim[1]*Math.sin(yaw))*Math.sin(tilt),aim[2])
 }else drawModel(img,depth,m,tex,t,W,H,yaw,tilt,scale,W/2,H*(actor?.5:.61),actor?79:extent*.15)
 return img
}
if(typeof module!=='undefined')module.exports={binary,blp,frame,drawModel,matrices}
