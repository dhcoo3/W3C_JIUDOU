const fs=require('fs'), {load,panel,createCanvas,out,text}=require('./proof.cjs')
const data={current:{},prior:{}}
for(const old of [false,true]){
 for(const stem of ['sun','moon'])for(const tail of ['','_Portrait']){
    const path=old?'Build/vendor/assets/':out+'Build/vendor/assets/'
    const k='jdv_'+stem+tail,m=load(k,old),dict=old?data.prior:data.current
    dict[k]=fs.readFileSync(path+'war3mapModelNew/'+k+'.mdx').toString('base64')
    for(let t of m.tex){t=t.replace(/^old/,'');dict[t]=fs.readFileSync(path+'war3mapTexturesNew/'+t).toString('base64')}
 }
}
const {models}=require('./proof.cjs')
const c=createCanvas(1320,1028),g=c.getContext('2d')
g.fillStyle='#071419';g.fillRect(0,0,c.width,c.height)
for(let j=0;j<2;j++){
 let y=514*j,k=j?'jdv_':'oldjdv_'
 text(g,j?'V2    /    成年比例与新动作':'V1    /    原样板',24,y+38,23,j?'#f7cb85':'#aac0c8')
 text(g,'后羿 · 动态头像',402,y+37,17)
 text(g,'啸月狼王 · 低伏',819,y+37,17)
 panel(g,models[k+'sun'],0,0,-.41,.12,.95,4,y+55,390,451)
 panel(g,models[k+'sun_Portrait'],0,0,-.31,.11,.91,399,y+55,400,451)
 panel(g,models[k+'moon'],6,1600,-1.43,.17,1.05,804,y+55,512,451)
}
fs.writeFileSync(out+'Compare.png',c.toBuffer('image/png'))
const html=fs.readFileSync(__dirname+'/viewer.html','utf8').replace('@@ENGINE@@',()=>fs.readFileSync(__dirname+'/../visual_v1/engine.js','utf8')).replace('@@DATA@@',()=>JSON.stringify(data))
fs.writeFileSync(out+'preview.html',html)
console.log('Standalone comparison',html.length)
const portraits=createCanvas(1440,800),detail=portraits.getContext('2d')
for (const [i,n] of ['sun','moon'].entries())for(let j=0;j<3;j++){
 const m=models['jdv_'+n+'_Portrait']
 panel(detail,m,0,0,[-.3,0,-.86][j],.13,1,480*j,i*400,480,400)
}
fs.writeFileSync(out+'faces.png',portraits.toBuffer('image/png'))
const angles=createCanvas(1344,808),view=angles.getContext('2d')
for(let j=0;j<6;j++)panel(view,models.jdv_sun,j>2?3:0,j>2?180:0,[-1.57,0,1.37][j%3],.03,.978,448*(j%3),404*(j>2),448,404)
fs.writeFileSync(out+'side.png',angles.toBuffer('image/png'))
