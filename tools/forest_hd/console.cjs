// UV registration against the project's 1600x512 console skeleton, not the desktop resolution.
const {sharp,raw,encode}=require('./blp.cjs'),assert=require('node:assert/strict')
const path='Art/ui/console/human/source/'
const load=async f=>{const {data,info}=await sharp(path+f+'.png').ensureAlpha().raw().toBuffer({resolveWithObject:true});return {data,w:info.width,h:info.height}}
const clip=(n,a,b)=>Math.max(a,Math.min(b,n))
function uv(x,P) {
 for(let i=2;i<P.length;i+=2)if(x<=P[i])return P[i-1]+(x-P[i-2])*(P[i+1]-P[i-1])/(P[i]-P[i-2])
 return P.at(-1)
}
function tex(im,x,y){
 let k=(clip(y|0,0,im.h-1)*im.w+clip(x|0,0,im.w-1))*4
 return [im.data[k],im.data[k+1],im.data[k+2],im.data[k+3]]
}
function bake(w,h,render) {
 w*=2;h*=2
 const data=Buffer.alloc(w*h*4)
 for(let y=0;y<h;y++)for(let x=0;x<w;x++){
  let k=(y*w+x)*4,r=0,g=0,b=0,a=0
  for(let j=0;j<3;j++)for(let i=0;i<3;i++){
   const p=render((x+(i+.5)/3)*.5,(y+(j+.5)/3)*.5)
   if(!p)continue
   r+=p[0]*p[3];g+=p[1]*p[3];b+=p[2]*p[3];a+=p[3]
  }
  if(a>0) {data[k]=Math.round(r/a);data[k+1]=Math.round(g/a);data[k+2]=Math.round(b/a);data[k+3]=Math.round(a/9)}
 }
 return {w,h,data}
}
module.exports=async function consoleUI(stage){
 const [art,mat,rig]=await Promise.all(['forest-ruins-v3','forest-materials-v3','HumanUITiles-forest-v2-preview'].map(load))
 assert.equal(art.w,2172);assert.equal(art.h,724);assert.equal(rig.w,1600)
 const X=[0,0,20,33,296,402,310,420,354,485,404,548,424,563,431,571,580,779,588,786,606,823,1006,1358,1024,1396,1029,1400,1104,1502,1181,1600,1194,1620,1228,1672,1233,1679,1317,1791,1404,1907,1491,2023,1574,2135,1580,2143,1600,2172]
 const MINIMAP=[160,224,185,258,219,313,222,319,497,695,512,724]
 const MINIKEY=[160,224,185,258,219,312,223,316,265,377,308,439,352,500,396,562,404,574,453,638,512,724]
 const HERO=[160,220,232,322,281,387,289,397,449,626,456,633,479,665,485,674,508,705,512,711]
 const INFO=[160,220,223,321,277,396,282,403,512,696]
 const BAG=[160,222,235,330,272,383,275,387,352,484,428,586,503,692,512,707]
 // Native inventory in 1600x512 console coordinates. The 63x63 icons have
 // centres (1063.5 + 80*col, 320 + 76*row). Register each painted rail
 // independently: the openings in the source art are not equally spaced.
 const BAG_Y=[280,383,284.5,385,355.5,479.5,360.5,488,431.5,584,436.5,591,507.5,694.5,512,707]
 const BAG_X=[1024,1396,1028,1401.5,1099,1496,1108,1505.5,1179,1599,1194,1620]
 const COMMAND=[160,222,194,269,236,335,240,341,329,457,416,574,499,693,512,724]
 const TOP=[0,0,4,5,174,233,344,466,514,702,684,936,744,1005,772,1041,800,1086,828,1132,856,1166,918,1237,1092,1472,1265,1709,1438,1943,1600,2172]
 function slate(u,v,light=1){
   let q=tex(mat,742+clip(u,0,1)*679,20+clip(v,0,1)*672)
   return [q[0]*light,q[1]*light,q[2]*light,255]
 }
 function metal(u,v,light){
   let q=tex(mat,1520+clip(u,0,1)*593,125+clip(v,0,1)*464)
   return [q[0]*light,q[1]*light,q[2]*light,255]
 }
 function key(q,inset){
   if(q[3]<100)return null
   if(!inset)return [q[0],q[1],q[2],255]
   const weight=clip((Math.max(q[0],q[1],q[2])-3)/23,0,1)
   return [0,1,2].map(k=>q[k]*weight+(1-weight)*inset[k]).concat(255)
 }
 function top(x,y){
   const f=clip((105-Math.abs(800-x))/37,0,1)
   const v=uv(y,[0,0,5,12,39,65,47,82,100,160])*(1-f)+uv(y,[0,0,18,24,45,68,72,111,99,141,100,146])*f
   if(Math.hypot(x-800,y-45)<27.4)return null
   const p=tex(art,x>=1438?uv(x,[1438,1472,1599,1708,1600,1709]):uv(x,TOP),v)
   if(y>49&&Math.abs(x-800)>90)return null
   return key(p,slate((x%172)/172,y/47,1.13))
 }
 function bottom(x,y){
   if(y<160)return null
   // The UI renders the map, portrait, bars, info panel and command cells through these openings.
   if(y>=276 && rig.data[((y|0)*1600+(x|0))*4+3]<128)return null
   if(x>=20&&x<296&&y>=222&&y<276)return null
   if(x>=1233&&x<1574&&((x-1233)%87)<80&&y>=245&&y<276)return null
   const blend=clip((x-297)/11,0,1),a=clip((x-385)/35,0,1),b=clip((x-584)/24,0,1),c=clip((x-1006)/22,0,1),d=clip((x-1180)/42,0,1)
   const mix=(a,b,f)=>a*(1-f)+b*f
   const v=mix(mix(mix(mix(mix(uv(y,MINIMAP),uv(y,MINIKEY),blend),uv(y,HERO),a),uv(y,INFO),b),uv(y,BAG),c),uv(y,COMMAND),d)
   const grid=x>=1024 && x<1194 && y>=280
   let p=grid?tex(art,uv(x,BAG_X),uv(y,BAG_Y)):tex(art,uv(x,X),v)
   if(x>=1027 && x<1184 && y>=244 && y<280) {
     // Inventory title uses its own native text. Use the same blank socket as the resource wells.
     const u=(x-1027)/157,vt=(y-244)/36
     p=tex(art,1473+u*235,8+vt*66)
     return key(p,slate(u,vt,1.25))
   }
   return key(p,(x>=1024&&x<1195)?slate((x-1024)/171,(y-274)/228,.9):null)
 }
 const atlas=bake(1600,512,(x,y)=>y<104?top(x,y):bottom(x,y))
 const clock=bake(256,128,(x,y)=>x>=9&&x<247&&y<100?top(x+674,y):null)
 const cover=bake(256,512,(x,y)=>{
   // Native InventoryCover is placed at console column 944.
   if(x<81||x>=241||y<236||y>511)return null
   return tex(mat,1+(x-81)/160*721,1+(y-236)/275*722)
 })
 const buttons=bake(256,256,(x,y)=>{
   const state=Math.floor(y/64),row=y%64
   if(x>=171||row>=45)return null
   const u=clip(x/170,0,1),v=clip(row/44,0,1)
   const p=tex(art,238+u*224,6+v*69)
   if(state===3) return key(p,metal(u,v,.53))?.map((z,i)=>i===3?255:z*[.13,.32,.35][i])
   const q=key(p,state===2?slate(u,v,.77):metal(u,v,state===0?.38:.20))
   if(!q)return null
   return q.map((z,i)=>i===3?255:z*[1,.83,.66][state])
 })
 const out=stage+'Build/projects/JiuDou/assets/ui/console/'
 const read=img=>sharp(img.data,raw(img.w,img.h))
 for(let i=0;i<4;i++)await encode(out+'HumanUITile0'+(i+1),
   read(atlas).extract({left:i*1024,top:0,width:i===3?128:1024,height:1024}))
 await encode(out+'HumanUITile-TimeIndicatorFrame',read(clock))
 await encode(out+'HumanUITile-InventoryCover',read(cover))
 await encode(out+'human-console-buttonstates2',read(buttons))
 return read(atlas)
}

