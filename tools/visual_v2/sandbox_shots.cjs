// Crop only. All images come from game client captures, without colour edits or retouching.
const fs=require('fs'),{loadImage}=require('../../.codex_tmp/node_modules/@napi-rs/canvas')
const {createCanvas,out,text}=require('./proof.cjs')
const root='outputs/Visual-Sandbox/'
const runs=['9b22485b0c3e','f940520f92ba']
const labels=['普攻','贯日箭','冲锋前低伏','冲锋狼影']
const frames=[['p2-0042','p3-0063','p5-0130','p5-0137'],['p2-0041','p3-0054','p5-0112','p5-0117']]
async function sheet(){
 const c=createCanvas(1498,1072),g=c.getContext('2d')
 g.fillStyle='#09181c';g.fillRect(0,0,c.width,c.height)
 function crop(img,x,y,w,h,dx,dy,size){g.drawImage(img,x,y,w,h,dx,dy,size,size*h/w)}
 for(let j=0;j<2;j++){
    let x=12+j*745,col=j?'#f3ca81':'#bbd1d6'
    text(g,j?'V2　角色重制':'V1　原样板',x,38,24,col)
    text(g,'Warcraft III 1.27　 /　 Windows Sandbox　 /　 '+runs[j],x+251,37,14)
    let imgs=[]
    for(let name of frames[j]){
      const file=root+runs[j]+'/'+name+'.jpg'
      const im=await loadImage(file)
      if(im.width!==2263||im.height!==1107)throw Error('unexpected resolution')
      imgs.push(im)
    }
    crop(imgs[0],598,884,239,170,x,58,232)
    crop(imgs[0],758,245,256,236,x+238,58,182)
    text(g,'动态头像与普攻',x+445,112,20,col)
    text(g,frames[j][0]+'.jpg',x+445,145,16)
    text(g,'原始画面局部裁切',x+445,179,15,'#95b1b3')
    for(let i of [1,2]){
      const y=236+415*(i-1)
      text(g,labels[i],x,y+21,18,col)
      text(g,frames[j][i]+'.jpg',x+604,y+20,16)
      crop(imgs[i],645,237,960,488,x,y+32,729)
    }
 }
 fs.writeFileSync(out+'GameCompare.png',c.toBuffer('image/png'))
 const cmp=createCanvas(1248,1136),p=cmp.getContext('2d')
 p.fillStyle='#09181c';p.fillRect(0,0,1248,1136)
 for(const [i,key] of ['p2-0041','p3-0054','p4-0066','p5-0112','p5-0117','p5-0119'].entries()){
    const im=await loadImage(root+runs[1]+'/'+key+'.jpg'),x=i%2*624,y=Math.floor(i/2)*378
    text(p,key+'.jpg',x+10,y+23,16,'#f3ca81')
    p.drawImage(im,620,194,992,550,x+4,y+30,616,342)
 }
 fs.writeFileSync(out+'Sandbox.png',cmp.toBuffer('image/png'))
 const route=createCanvas(1256,1248),q=route.getContext('2d')
 q.fillStyle='#09181c';q.fillRect(0,0,1256,1248)
 for(const [i,[key,label]] of [['p1-0035','开局'],['p2-0040','狼王登场'],['p2-0060','冲锋预警'],['p3-0114','幽冥落锤'],['p4-0176','极寒霜袭'],['p5-0202','九日凌空']].entries()){
    const im=await loadImage(root+'20a4c7060049/'+key+'.jpg'),x=i%2*628,y=Math.floor(i/2)*416
    text(q,label,x+12,y+27,18,'#ffce93')
    text(q,key+'.jpg',x+482,y+27,15,'#baced3')
    q.drawImage(im,564,78,1014,612,x+6,y+38,616,372)
 }
 fs.writeFileSync(out+'Combat.png',route.toBuffer('image/png'))
}
sheet().catch(e=>{console.error(e);process.exitCode=1})
