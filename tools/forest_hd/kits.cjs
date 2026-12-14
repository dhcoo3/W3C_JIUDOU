const {sharp,encode,raw}=require('./blp.cjs')
const fs=require('node:fs')
module.exports=async function kits(stage,atlas){
const root=stage+"Build/projects/JiuDou/assets/ui/forest/"
const kit=(k,n)=>stage+"Build/vendor/assets/war3mapUI/jiudou_"+k+"/assets/"+n
const source="Art/ui/forest/source/"
fs.mkdirSync(root,{recursive:true})
const read=async file=>sharp(source+file+'.png').ensureAlpha().raw().toBuffer({resolveWithObject:true})
function uv(p,width,src,cap,dest){
 if(p<dest)return p*cap/dest
 if(p>=width-dest)return src-(width-p)*cap/dest
 return cap+(p-dest)*(src-2*cap)/(width-2*dest)
}
function raster(w,h,img,f){
 const a=Buffer.alloc(w*h*4*4), b=img.data, stride=img.info.width
 for(let j=0;j<h*2;j++)for(let i=0;i<w*2;i++){
  const sample=f(i*.5+.25,j*.5+.25)
  if(!sample)continue
  const [x,y]=sample,n=4*(Math.floor(y)*stride+Math.floor(x)),k=4*(i+j*2*w)
  a[k]=b[n];a[k+1]=b[n+1];a[k+2]=b[n+2];a[k+3]=Math.max(0,Math.min(255,(b[n+3]-36)*1.2))
 }
 return sharp(a,raw(w*2,h*2)).resize(w,h,{fit:'fill'})
}

 const [p,c,b]=await Promise.all(['panel','cards','controls'].map(read))
 function panel(w,h,rx,ry){
  return raster(w,h,p,(x,y)=>[11+uv(x,w,1425,210,w*rx),2+uv(y,h,1070,190,h*ry)])
 }
 function card(w,h,on,rx=.145,ry=.097){
  return raster(w,h,c,(x,y)=>[(on?783:28)+uv(x,w,724,101,rx*w),5+uv(y,h,1009,102,ry*h)])
 }
 function bar(w,h,id,rx,ry=.24){
  const [top,sh]=[[6,166],[189,164],[357,179],[550,168]][id]
  return raster(w,h,b,(x,y)=>[30+uv(x,w,2113,id==2?310:147,rx*w),top+uv(y,h,sh,40,ry*h)])
 }
 const sel=n=>kit('select_hero',n), reward=n=>kit('rogue_reward',n)
 await encode(sel('panel-v4'),panel(1024,1024,.135,.17))
 for(let state of [0,1]){
  await encode(sel(state?'card-selected-v3':'card-normal-v2'),card(1024,1024,state,.13,.085))
  await encode(reward(state?'card-selected':'card-normal'),card(1024,256,state,.034,.139))
  let name='button-'+(state?'confirm':'refresh')
  await encode(sel(name),bar(512,128,state,.19))
  fs.copyFileSync(sel(name)+'.blp',reward(name)+'.blp')
  await encode(root+(state?'active':'chip'),bar(256,128,state,.208,.212))
  await encode(root+(state?'row-on':'row'),bar(512,64,state,.068,.20))
 }
 await encode(sel('timer-v2'),bar(256,128,0,.27))
 await encode(sel('skill-detail-v2'),bar(1024,256,2,.09,.139))
 await encode(reward('panel'),panel(1024,1024,.069,.062))
 await encode(reward('timer'),bar(256,128,0,.205))
 await encode(reward('icon-frame'),card(256,256,0,.186,.19))
 await encode(root+'slot',card(256,256,0,.134,.127))
 await encode(kit('cataclysm','cataclysm-title-v1'),bar(1024,256,3,.18))
 await encode(kit('hero_attributes','panel'),panel(1024,1024,.137,.113))
 await encode(kit('hero_attribute_tooltip','panel'),panel(1024,512,.082,.132))
 await encode(kit('equipment_tooltip','panel'),panel(1024,1024,.076,.073))
 await encode(kit('hud_bottom','forest-bottom-strip'),atlas.extract({left:0,top:370,width:3200,height:654}).resize(1024,512,{fit:'fill'}))
 await encode(root+'body',panel(1024,1024,.079,.071))
 await encode(root+'track',panel(1024,256,.069,.164))
 await encode(root+'notice',bar(1024,128,2,.133))
 function edge(s,btn){
  return raster(8*s,s,p,(x,y)=>{
   const i=Math.floor(x/s),u=(x%s)/s,v=y/s, size=btn?96:141
   if(i<4){
    const z=(i%2?1-u:u)*size
    if(z>66)return
    return [i%2?1437-z:11+z,345+v*size]
   }
   const dx=(i%2?1-u:u)*size,dy=(i>=6?1-v:v)*size
   if(dx>68&&dy>68&&dx+dy>185)return
   return [i%2?1437-dx:11+dx,i>=6?1074-dy:3+dy]
  })
 }
 await encode(root+'edge',edge(128,false))
 await encode(root+'trim',edge(32,true))
 await encode(root+'menu',sharp(source+'panel.png').extract({left:500,top:320,width:512,height:512}))
 for(const [id,y] of [['button',233],['pressed',248],['disabled',48],['hover',251]]){
  await encode(root+id,sharp(source+'controls.png').extract({left:680,top:y,width:512,height:58}).resize(id==='hover'?512:256,id==='hover'?64:256,{fit:'fill'}).modulate({brightness:({button:.69,pressed:1.3,disabled:.68,hover:.77})[id]}))
 }
}

