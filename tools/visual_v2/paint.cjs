// Generate custom material atlases and paletted BLP1 mip levels, no source overwrite.
const fs=require('fs'),sharp=require('../../.codex_tmp/node_modules/sharp')
const art='Art/VisualV2/',root='outputs/JiuDou-Visual-V2/Build/vendor/assets/war3mapTexturesNew/'
for(const dir of [art,root])fs.mkdirSync(dir,{recursive:true})
const sun='26526A BC914F 8E211F 141D28 D08C5D 955132 089DAB FFE9A9 255268 FFF8DA 502B20 122633 EE781B 76F7FF E95129 0D101B'
const moon='637786 BF8B55 1C5378 27394F A7BBC8 8395A3 1098BA EDFFFF 455572 CEDCE0 544330 415B6B 448ACC 37EBF5 D47662 101420'
const {sin,cos,PI,exp,abs,min,max,floor}=Math
const clamp=x=>max(0,min(255,Math.round(x)))
const ridge=(a,r)=>exp(-a*a/(r*r))
function atlas(colors,n,animal){
 const pal=colors.split(' ').map(k=>Array.from(Buffer.from(k,'hex'))),data=Buffer.alloc(n*n*3)
 let seed=356
 function rnd(){seed=(1664525*seed+1013904223)>>>0;return seed/4294967296}
 for(let j=0;j<n;j++)for(let i=0;i<n;i++){
   const u=(i%(n/4))/(n/4),v=(j%(n/4))/(n/4),c=floor(i*4/n)+floor(j*4/n)*4
   let [r,g,b]=pal[c],shadow=.98+.17*sin(PI*(v+.03))-.25*v,sp=0,noise=rnd()-.5
   if((animal&&[0,3,4,5,9].includes(c))||(!animal&&c===3)){
     // flow-aligned undercoat with deliberately displaced tufts and cool guard hairs
     const x=u+.017*cos(v*6+7*u)+.006*sin(21*u-4*v)
     const locks=sin(52*x-3*v)+.42*sin(97*x+7*v)
     const fiber=sin(601*x+1.5*sin(v*23+x*48))+sin(373*x-2*v)+.5*sin(836*x)
     shadow=.69+.34*cos(v*2.4-1.3)+.096*locks+.064*fiber+.05*noise
     shadow*=.91+.15*sin(3*u*PI+v*3)
     sp=12*ridge(v-.41-.09*cos(7*x),.18)+10*ridge(fiber-2,.35)
     if(animal){
       const streak=sin(11*u+v*1.1)+.42*sin(31*u+3*v)
       shadow+=.084*streak+.055*sin(124*x+7*v)+.04*sin(390*x+v*2)
       sp+=5*noise
     }else sp*=.65
   }else if(c===1){
     const z=v+.022*sin(u*18)+.01*cos(u*33)
     shadow=.55+.52*sin(PI*v)+.22*cos(14*u+v*4)+.18*cos(28*z)+noise*.12
     sp=125*ridge(z-.29,.053)+52*ridge(z-.68,.034)+80*ridge(u-.36,.1)+70*ridge(v-.89,.014)
     shadow+=.2*ridge(v-.14,.012)-.32*ridge(v-.17,.021)
     if(animal)sp*=.77
   }else if(c===0||c===8||c===11){
     const xx=(u*5)%1,yy=(v*4)%1
     const edge=min(xx,1-xx,yy,1-yy),stud=Math.hypot(xx-.5,yy-.27)
     shadow=.65+.33*sin(PI*xx)+.17*cos(PI*yy)+.1*noise+ridge(v-.18,.09)*.33
     sp=13*ridge(xx-.3,.15)+8*noise
     if(edge<.046)shadow*=.32
     if((xx<.08||yy>.88)&&edge>.038||stud<.075){r=187;g=137;b=65;shadow=.54+.31*sin(v*17)+.1*noise;sp=25}
   }else if(c===2){
     const w=u+.034*sin(v*7)
     shadow=.98+.25*sin(w*19)+.17*sin(w*36+1)+.12*sin(w*49)+.085*noise
     sp=18*ridge(v-.35+.035*cos(w*23),.056)
     if(abs(w-.18)<.004||abs(w-.81)<.004){r=235;g=149;b=48}
   }else if(c===12||c===13||c===7){shadow=.8+.35*sin(v*PI);sp=32*ridge(u-.44,.24)}
   else shadow+=.09*noise+.17*cos(PI*2*u+v)
   let k=3*(j*n+i)
   data[k]=clamp(r*shadow+sp);data[k+1]=clamp(g*shadow+sp*.93);data[k+2]=clamp(b*shadow+sp*(c===1?.52:1.15))
 }
 return sharp(data,{raw:{width:n,height:n,channels:3}})
}
async function blp(name,file,size){
 const png=await file.removeAlpha().png({palette:true,colours:256,dither:.31,effort:7}).toBuffer()
 fs.writeFileSync(art+name+'.png',png)
 const pixels=await sharp(png).removeAlpha().raw().toBuffer(),lut=new Map()
 const header=Buffer.alloc(1180)
 header.write('BLP1')
 ;[1,0,size,size,5,1].forEach((v,i)=>header.writeUInt32LE(v,4+4*i))
 const p=Buffer.alloc(size**2)
 for(let i=0;i<p.length;i++){
    const rgb=pixels.readUIntBE(i*3,3)
    if(!lut.has(rgb)){
      header.writeUInt32LE(rgb,156+lut.size*4)
      lut.set(rgb,lut.size)
    }
    p[i]=lut.get(rgb)
 }
 const palette=[...lut.keys()],cache=new Map()
 function nearest(r,g,b){
   let k=(r>>2)*4096+(g>>2)*64+(b>>2)
   if(cache.has(k))return cache.get(k)
   let best=Infinity,j=0
   for(let i=0;i<palette.length;i++){
      const c=palette[i],dist=(r-(c>>16))**2+1.3*(g-(c>>8&255))**2+(b-(c&255))**2
      if(dist<best){best=dist;j=i}
   }
   cache.set(k,j);return j
 }
 let items=[header],offset=1180
 for(let z=0;size>>z;z++){
   const w=size>>z,buf=z?Buffer.alloc(w*w):p
   if(z){
     const sub=await sharp(png).resize(w,w).removeAlpha().raw().toBuffer()
     for(let k=0;k<buf.length;k++)buf[k]=nearest(sub[3*k],sub[3*k+1],sub[3*k+2])
   }
   header.writeUInt32LE(offset,28+4*z);header.writeUInt32LE(buf.length,92+4*z)
   items.push(buf);offset+=buf.length
 }
 fs.writeFileSync(root+name+'.blp',Buffer.concat(items))
 console.log(name,size,palette.length,'palette entries')
}
;(async()=>{
 // Existing selection art is used as a UV source for the face and engraved shoulder panel.
 await blp('jdv_sun_body',sharp('Art/VisualV1/portrait.png').resize(1024,1024),1024)
 await blp('jdv_sun_trim',atlas(sun,512,false),512)
 await blp('jdv_moon_body',atlas(moon,1024,true),1024)
 await blp('jdv_moon_trim',atlas(moon,512,true),512)
})().catch(e=>{console.error(e);process.exitCode=1})
