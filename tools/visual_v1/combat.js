// 12.8-second offline staging. This timeline never runs in a match.
function combat(t,models,textures,ground,snow,render=drawModel){
 const W=768,H=512,scale=.675,tilt=.86
 const dst=new Uint8ClampedArray(ground),depth=new Float32Array(W*H)
 const hero=-228,wolf=194
 if(snow)for(let p=0;p<dst.length;p+=4){
  const v=dst[p+1]*.6
  dst[p]=151+v;dst[p+1]=169+v;dst[p+2]=178+v
 }
 function draw(name,time,x=0,y=0,z=0,yaw=0,zoom=1){
  depth.fill(-1e8)
  render(dst,depth,models['jdv_'+name],textures,time,W,H,-Math.PI/2-yaw,tilt,scale*zoom,
    W/2+x*scale,H*.59-(y*Math.sin(tilt)+z*Math.cos(tilt))*scale)
 }
 function flash(name,start,x,y,z=0,yaw=0){
  if(t>=start&&t<start+480)draw(name,t-start+1200,x,y,z,yaw)
 }
 const pulse=300+t%800
 const frame=(a,i,elapsed)=>models['jdv_'+a].seq[i][1]+elapsed
 let h=frame('sun',0,t%2000),m=frame('moon',0,t%2400)
 if(t<1600)m=frame('moon',8,t)
 if(t>=1100&&t<2300)h=frame('sun',6,t-1100)
 if(t>=2300&&t<3500)h=frame('sun',3+Math.floor((t-2300)/600),(t-2300)%600)
 if(t>=3950&&t<5700){
  for(let i=-3;i<=2;i++)draw('lane',pulse,-84-i*175,0,0,Math.PI)
  m=frame('moon',6,Math.min(t-3950,1740))
 }
 if(t>=5700&&t<6340)m=frame('moon',7,t-5700)
 if(t>=6400&&t<8150)draw('zone',pulse,-115,45)
 if(t>=8400&&t<10150)draw('zone',pulse,-115,-22)
 if(t>=6500&&t<8510)draw('orbit',pulse,wolf,15)
 if(t>=6500&&t<7700)h=frame('sun',7,t-6500)
 if(t>=11000&&t<12200)h=frame('sun',7,t-11000)
 draw('moon',m,wolf,15,0,Math.PI)
 draw('sun',h,hero,0)
 flash('howl',100,wolf,15)
 flash('sunrise',1280,hero,0,30)
 if(t>=1610&&t<2080)for(let i=-1;i<=1;i++){
  const d=(t-1610)*.92
  draw('quill',pulse,hero+d,Math.sin(i*.26)*d,4,i*.26)
 }
 if(t>=2080&&t<2750)draw('day',pulse,wolf,15,168)
 if(t>=2750&&t<3390)draw('zenith',pulse,wolf,15,168)
 flash('spark',2080,wolf,15,62)
 for(let i=0;i<3;i++){
  let a=2470+380*i
  if(t>=a&&t<a+266)draw('shot',pulse,hero+(t-a)*1.59,9,76)
  flash('spark',a+266,wolf,15,68)
  flash('trace',a+266,wolf+81,15+98*(i%2?1:-1),0,i%2?.89:-.89)
 }
 flash('burst',3495,wolf,15)
 flash('spirit',5700,0,0,0,Math.PI)
 for(let i=-3;i<=2;i++)flash('dust',5700,-84-i*175,0)
 for(let i=0;i<8;i++)flash('fall',6500+(i+1)*222,wolf+161*Math.cos(i*Math.PI/4),15+161*Math.sin(i*Math.PI/4))
 flash('eclipse',8500,wolf,15)
 flash('bolt',8150,-115,45)
 for(let i=0;i<3;i++)flash('rime',10150+i*1000,-115,-22)
 if(t>=10150&&t<12150)draw('zone',pulse,-115,-22)
 flash('ascend',11390,hero,0,30)
 return dst
}
if(typeof module!=='undefined')module.exports=(...args)=>combat(...args,require('./engine.js').drawModel)
