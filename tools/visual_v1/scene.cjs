// Render block 2 from tile IDs, static shadow bytes and the actual decoration list.
// Original doodads use footprints; the classic client's terrain textures aren't bundled.
const fs=require('fs'),{load,mdls,tex,out,createCanvas,ImageData,drawModel}=require('./proof.cjs')
const data=JSON.parse(fs.readFileSync('.codex_tmp/war3-model-import-visual-v1/terrain.json'))
const sh=fs.readFileSync('Build/projects/JiuDou/w3x/map/war3map.shd')
const palette=[[97,77,60],[82,66,54],[75,77,53],[98,101,96],[55,83,58],[36,65,51]]
function terrain(w,h,cx,cy,scale,tilt,after){
 let seed=2510,rand=()=>((seed=seed*16807%2147483647)/2147483647)
 const canvas=createCanvas(w,h),g=canvas.getContext('2d'),pixels=g.createImageData(w,h)
 const map=new Map(data[after?'after':'before'].map(([x,y,id])=>[x+65536*y,id]))
 const sy=scale*Math.sin(tilt),X=x=>w*.5+(x-cx)*scale,Y=y=>h*.5-(y-cy)*sy
 const color=(x,y)=>palette[map.get(x+65536*y)??5]
 for(let j=0;j<h;j++)for(let i=0;i<w;i++){
  let x=(i-w*.5)/scale+cx,y=(h*.5-j)/sy+cy
  const u=x+22*Math.sin(.039*y)+14*rand(),v=y+27*Math.sin(.021*x)+16*rand()
  const a=128*Math.floor(u/128),b=128*Math.floor(v/128)
  let dx=(u-a)/128,dy=(v-b)/128
  const mix=t=>t*t*(3-2*t)
  dx=mix(dx);dy=mix(dy)
  const c=color(a,b),d=color(a+128,b),e=color(a,b+128),f=color(a+128,b+128)
  const shadow=after&&sh[(Math.floor(y/32)+256)*512+Math.floor(x/32)+256]
  let noise=.73+.20*rand()+.06*Math.sin(x*.05+y*.013)+.06*Math.cos(y*.042)+.06*Math.sin(x*.17)*Math.cos(y*.12)
  if(shadow)noise*=.57
  const k=(j*w+i)*4
  for(let n=0;n<3;n++){
   const p=((c[n]*(1-dx)+d[n]*dx)*(1-dy)+(e[n]*(1-dx)+f[n]*dx)*dy)*noise
   pixels.data[k+n]=p*[.74,.92,1.03][n]
  }
  pixels.data[k+3]=255
 }
 g.putImageData(pixels,0,0)
 function disk(x,y,r,c){
  g.fillStyle=c;g.beginPath();g.ellipse(x,y,r,r*Math.sin(tilt),0,0,2*Math.PI);g.fill()
 }
 for(let [id,x,y] of data.original.slice().sort((a,b)=>b[2]-a[2])){
  let u=X(x),v=Y(y),tree=/^(.T|BRgs)/.test(id),r=scale*(tree?124:44)
  if(tree){
   for(let k=0;k<48;k++){
    const t=k*2.4,z=Math.sqrt(1-k/49)
    disk(u+Math.cos(t)*r*z*.78,v+Math.sin(t)*r*z*.67-r*(1-z)*1.4*Math.cos(tilt),r*(.21+rand()*.22),['#102a25','#173a31','#1c4838','#285041','#376248'][Math.floor(k/12+rand())])
   }
  }else disk(u,v,r,'#353d39')
 }
 if(after){
  const image=g.getImageData(0,0,w,h),depth=new Float32Array(w*h)
  for(let [id,x,y,yaw] of data.placements.slice().sort((a,b)=>b[2]-a[2])){
   if(X(x)<-300||X(x)>w+300||Y(y)<-300||Y(y)>h+350)continue
   if(!mdls['jdv_'+id])load('jdv_'+id)
   depth.fill(-1e8,Math.max(0,Math.floor(Y(y)-350))*w,Math.min(h,Math.ceil(Y(y)+350))*w)
   drawModel(image.data,depth,mdls['jdv_'+id],tex,470,w,h,-Math.PI/2-yaw*Math.PI/180,tilt,scale,X(x),Y(y))
  }
  g.putImageData(image,0,0)
 }
 return canvas
}
function comparisons(){
 const c=createCanvas(1632,1790),g=c.getContext('2d')
 g.fillStyle='#0b1719';g.fillRect(0,0,c.width,c.height)
 for(let i=0;i<2;i++){
  let x=12+812*i
  g.fillStyle='#f6cf89';g.font='bold 24px "Microsoft YaHei"'
  g.fillText((i?'升级后':'升级前')+'    /    第二区  ·  俯视全景',x+4,42)
  g.drawImage(terrain(796,948,-16,4560,.199,Math.PI/2,i),x,64)
  g.fillText('游戏斜视角   /   西北遗迹',x+4,1064)
  g.drawImage(terrain(796,628,-1100,5620,.447,.91,i),x,1089)
 }
 g.fillStyle='#9dbfc0';g.font='20px "Microsoft YaHei"'
 g.fillText('离线模拟    /    地表按贴片编号着色，原生树木与杂物用占位图形。阴影、新增装饰及其位置取自地图和 MDX。',24,1763)
 fs.writeFileSync(out+'Forest.png',c.toBuffer('image/png'))
}
if(require.main===module)comparisons()
module.exports={terrain,comparisons}
