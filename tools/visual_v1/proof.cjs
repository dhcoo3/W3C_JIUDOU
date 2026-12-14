const fs=require('fs'),{binary,blp,frame,drawModel}=require('./engine.js')
const {createCanvas,ImageData}=require('../../.codex_tmp/node_modules/@napi-rs/canvas')
const root='Build/vendor/assets/',out='outputs/JiuDou-Visual-V1/',dir=root+'war3mapModelNew/'
const tex={},src={},mdls={}
function load(n,path=dir){
 const file=fs.readFileSync(path+n+'.mdx'),m=mdls[n]=binary(file)
 src[n]=file.toString('base64')
 for(let k of m.tex)if(!tex[k]){
  const b=fs.readFileSync(root+'war3mapTexturesNew/'+k)
  tex[k]=blp(b);src[k]=b.toString('base64')
 }
 return m
}
function panel(ctx,n,x,y,W,H,yaw,tilt,t=100,z=1,snow=false){
 const layer=createCanvas(W*2,H*2),p=frame(mdls[n],tex,t,W*2,H*2,yaw,tilt,snow,z)
 layer.getContext('2d').putImageData(new ImageData(p,W*2,H*2),0,0);ctx.drawImage(layer,x,y,W,H)
}
function turns(){
 const c=createCanvas(1500,1010),g=c.getContext('2d')
 g.fillStyle='#091316';g.fillRect(0,0,c.width,c.height)
 for(let j=0;j<2;j++){
  const n=j?'jdv_moon':'jdv_sun',m=load(n)
  g.fillStyle='#f7d09e';g.font='bold 24px "Microsoft YaHei"';g.fillText(j?'啸月狼王':'后羿',20,j*504+36)
  g.fillStyle='#c0cfd1';g.font='18px "Microsoft YaHei"';g.fillText(m.geo.reduce((v,k)=>v+k.ids.length/3,0)+' 三角面     /     '+m.bones.length+' 根骨骼     /     MDX 800',190,j*504+36)
  for(let i=0;i<3;i++)panel(g,n,8+498*i,54+j*504,490,444,[0,-Math.PI/2,Math.PI][i],.1)
 }
 fs.writeFileSync(out+'Characters.png',c.toBuffer('image/png'))
}
if(require.main===module)turns()
module.exports={load,panel,turns,src,tex,mdls,out,root,dir,createCanvas,ImageData,drawModel}
