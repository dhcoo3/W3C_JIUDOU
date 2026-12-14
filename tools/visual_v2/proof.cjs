const fs=require('fs'),{createCanvas,ImageData}=require('../../.codex_tmp/node_modules/@napi-rs/canvas')
const {binary,blp,frame,matrices}=require('../visual_v1/engine.js')
const out='outputs/JiuDou-Visual-V2/',gray=process.argv.includes('--clay')
const models={},tex={},src={}
function load(name,v1=false){
 const path=(v1?'':gray?'.codex_tmp/v2-clay/':out)+'Build/vendor/assets/'
 const data=fs.readFileSync(path+'war3mapModelNew/'+name+'.mdx')
 let m=binary(data)
 if(!v1)src[name]=data.toString('base64')
 for(const k of m.tex){
    const raw=fs.readFileSync(path+'war3mapTexturesNew/'+k)
    if(!v1)src[k]=raw.toString('base64')
    if(!gray||v1)tex[(v1?'old':'')+k]=blp(raw)
    else tex[k]={n:128,pixels:new Uint8Array(Array.from({length:16384},()=>[165,178,185,255]).flat())}
 }
 if(v1)m.tex=m.tex.map(k=>'old'+k)
 if(gray&&!v1)for(let mat of m.mats){mat.flags=16;mat.mode=0;mat.alpha=1;delete mat.KMTA}
 return models[(v1?'old':'')+name]=m
}
function panel(g,m,idx,ms,yaw,tilt,z,x,y,w,h){
 const c=createCanvas(w*2,h*2),img=frame(m,tex,m.seq[idx][1]+ms,w*2,h*2,yaw,tilt,false,z)
 c.getContext('2d').putImageData(new ImageData(img,w*2,h*2),0,0);g.drawImage(c,x,y,w,h)
}
function text(g,str,x,y,size=18,col='#dae8ee'){
 g.fillStyle=col;g.font='bold '+size+'px "Microsoft YaHei"';g.fillText(str,x,y)
}
function shots(n){
 const sun=n==='jdv_sun',m=load(n),w=500,h=390
 const c=createCanvas(3*w,2*(h+42)),g=c.getContext('2d')
 g.fillStyle='#081316';g.fillRect(0,0,c.width,c.height)
 const poses=sun?[[0,0,-.56,.14,'待机'],[3,190,-.65,.2,'点射 · 最大拉幅'],[3,260,-.65,.2,'释放随动'],[0,0,2.82,.7,'背面俯视'],[4,180,-1.45,.12,'转胯 · 拉满'],[4,258,-1.22,.25,'转胯 · 放箭']]:
 [[0,0,-.92,.18,'待机'],[6,1560,-1.57,0,'低伏'],[7,245,-1.57,0,'扑击'],[0,0,2.38,.8,'背面俯视'],[3,184,-1.57,.17,'疾奔'],[8,800,-.7,.18,'仰啸']]
 for(let [i,[idx,ms,yaw,el,txt]] of poses.entries()){
    const x=i%3*w,y=Math.floor(i/3)*(h+42)
    text(g,(sun?'后羿':'啸月狼王')+'  /  '+txt,x+18,y+29,18,'#ffce93')
    text(g,ms+' ms',x+w-100,y+29,15)
    panel(g,m,idx,ms,yaw,el,sun?.945:1.115,x+2,y+42,w-4,h)
 }
 fs.writeFileSync(out+(sun?'Sun':'Moon')+(gray?'-Clay':'')+'.png',c.toBuffer('image/png'))
}
if(require.main===module)for(const n of ['jdv_sun','jdv_moon']){
 if(fs.existsSync((gray?'.codex_tmp/v2-clay/':out)+'Build/vendor/assets/war3mapModelNew/'+n+'.mdx'))shots(n)
}
module.exports={load,panel,models,tex,src,out,createCanvas,ImageData,matrices,text}
