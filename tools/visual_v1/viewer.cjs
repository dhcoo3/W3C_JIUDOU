const fs=require('fs'),path=require('path'),{load,panel,src,tex,mdls,out,dir,createCanvas,ImageData}=require('./proof.cjs')
const {terrain}=require('./scene.cjs'),combat=require('./combat.js'),{matrices,frame}=require('./engine.js')
const names=Object.fromEntries(Object.entries({
 sun:'后羿',moon:'啸月狼王',shot:'普攻 · 日羽',sunrise:'Q · 金乌展翼',quill:'Q · 贯日箭',echo:'Q · 回穿',return:'Q · 返程闪光',trace:'W · 弹射',spark:'W · 命中',
 day:'E · 一层',zenith:'E · 二层',burst:'E · 灼痕引爆',orbit:'R · 日轮法阵',fall:'R · 天火',eclipse:'R · 第九击',ascend:'觉醒 · 九日凌空',
 howl:'狼王 · 月光',spirit:'狼王 · 狼影',dust:'狼王 · 尘浪',zone:'圆形预警',lane:'冲锋预警',bolt:'幽冥落锤',rime:'极寒霜袭',
 stone:'遗迹 · 晶石台',fern:'遗迹 · 蕨丛',ruin:'遗迹 · 残墙',mist:'遗迹 · 萤火',sun_Portrait:'后羿 · 头像模型',moon_Portrait:'狼王 · 头像模型'
}).map(([k,v])=>['jdv_'+k,v]))
const old={jd_thunder_hit:'旧版 · 落锤',jd_frost_hit:'旧版 · 霜袭',jd_warning_ring:'旧版 · 圆环',jd_warning_arrow:'旧版 · 冲锋'}
Object.assign(names,old)
const manifest=[]
for(const name of Object.keys(names)){
 const m=load(name)
 const tris=m.geo.reduce((n,g)=>n+g.ids.length/3,0)
 for(const [s,a,b] of m.seq){
  for(let j=0;j<=8;j++){
   let mats=matrices(m,a+(b-a)*j/8)
   if(!mats.flat().every(Number.isFinite))throw Error(name+s)
   for(let g of m.geo)if(!g.points.every(p=>mats[p[8]]&&p[6]>=0&&p[6]<=1&&p[7]>=0&&p[7]<=1))throw Error(name+' UV')
  }
 }
 if(name.startsWith('jdv_'))manifest.push({name,tris,animations:m.seq,bones:m.bones.length,attachments:m.att.map(a=>a[0]),textures:m.tex})
}
fs.writeFileSync(out+'models.json',JSON.stringify(manifest,null,2))
const {blp}=require('./engine.js'),{root}=require('./proof.cjs')
const sheet=createCanvas(1336,532),sg=sheet.getContext('2d')
sg.fillStyle='#071316';sg.fillRect(0,0,1336,532)
function stamp(k,x,y){
 const {pixels,n}=blp(fs.readFileSync(root+'war3mapImage/selectHero/'+k+'.blp'))
 sg.putImageData(new ImageData(new Uint8ClampedArray(pixels),n,n),x,y)
}
stamp('portraits/h0n0',10,10)
for(let i=0;i<4;i++)stamp('skills/a0n'+(i+1),532,10+i*128)
for(let i=0;i<2;i++){
 const name=i?'jdv_moon_Portrait':'jdv_sun_Portrait'
 if(!mdls[name].camera)throw Error('missing camera')
 panel(sg,name,670,10+258*i,656,254,-.33,.16,507)
}
fs.writeFileSync(out+'Portraits.png',sheet.toBuffer('image/png'))
const c=createCanvas(1490,1340),g=c.getContext('2d')
g.fillStyle='#071316';g.fillRect(0,0,c.width,c.height)
const frames=['jd_thunder_hit','jdv_bolt','jd_frost_hit','jdv_rime','jd_warning_ring','jdv_zone','jd_warning_arrow','jdv_lane','jdv_sunrise','jdv_quill','jdv_zenith','jdv_burst','jdv_spirit','jdv_fall','jdv_eclipse','jdv_ascend']
for(let i=0;i<frames.length;i++){
 let x=10+i%4*370,y=6+Math.floor(i/4)*334,n=frames[i]
 let t=n.includes('warning')||['jdv_zone','jdv_lane','jdv_quill','jdv_zenith'].includes(n)?427:n==='jdv_spirit'?1440:1300
 g.fillStyle=old[n]?'#abc0bf':'#ffda96';g.font='bold 21px "Microsoft YaHei"';g.fillText(names[n],x+9,y+31)
 panel(g,n,x,y+46,360,278,-Math.PI/2,.88,t,n==='jdv_spirit'?1.36:.99)
}
fs.writeFileSync(out+'Effects.png',c.toBuffer('image/png'))
const ground=terrain(768,512,-987,5668,.675,.86,true).getContext('2d').getImageData(0,0,768,512).data
const paired=createCanvas(1550,1076),p=paired.getContext('2d')
p.fillStyle='#071316';p.fillRect(0,0,1550,1076)
for(let i=0;i<4;i++)p.putImageData(new ImageData(combat([1850,5880,8270,10300][i],mdls,tex,ground,i===3),768,512),5+i%2*773,5+Math.floor(i/2)*517)
p.fillStyle='#efceb0';p.font='18px "Microsoft YaHei"';p.fillText('离线编排演示   /   贯日箭、狼魂扑击、射日与落锤、雪地霜袭     ·     使用地图资源，非实机截图',20,1064)
fs.writeFileSync(out+'Combat.png',paired.toBuffer('image/png'))
const read=n=>fs.readFileSync(path.join(__dirname,n),'utf8')
const data='const assets='+JSON.stringify(src)+',labels='+JSON.stringify(names)+',soil="'+Buffer.from(ground).toString('base64')+'";\n'
const html=read('viewer.html').replace('/*engine*/',()=>read('engine.js')+'\n'+read('combat.js')+'\n'+data)
new Function(html.split('<script>')[1].split('</script>')[0])
fs.writeFileSync(out+'preview.html',html)
console.log(manifest.length,'models; all animation and geometry checks passed')
