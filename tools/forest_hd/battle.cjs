// Original forest console ornaments, packed as BLP1 with the project's mip generator.
// From the repository root: node tools/forest_hd/battle.cjs
const {sharp, encode} = require('./blp.cjs')
const dir = 'Build/vendor/assets/war3mapUI/jiudou_hud_bottom/assets/'
function gradient(id, colors, horizontal=false) {
  return '<linearGradient id="'+id+'" x2="'+(horizontal?1:0)+'" y2="'+(horizontal?0:1)+'">'+colors.map((color,i)=>'<stop offset="'+i/(colors.length-1)+'" stop-color="#'+color+'"/>').join('')+'</linearGradient>'
}
const defs = gradient("bronze",["543922","fcdf9f","94704a","392716","c4a064","fff1bf","664024"]) +
  gradient("light",["fff4c7","eac484","a86930"]) +
  gradient("leaf",["c2cf65","577e37","224633"]) +
  gradient("bark",["18221c","3b392a","161f19","0a0d0a"]) +
  gradient("stone",["174342","092526","0c221e","061617"]) +
  gradient("jade",["cffff3","49e5d1","247e7d","103b47"]) +
  '<radialGradient id="well"><stop stop-color="#123938"/><stop offset="1" stop-color="#041113"/></radialGradient>'+
  '<linearGradient id="veil" x2="0" y2="1"><stop stop-color="#021714" stop-opacity="0"/><stop offset=".7" stop-color="#021714" stop-opacity=".95"/><stop offset="1" stop-color="#07100e"/></linearGradient>'
function paint(id) {return 'url(#'+id+')'}
function path(d,fill='none',stroke='none',w=1) {
  return '<path d="'+d+'" fill="'+fill+'" stroke="'+stroke+'" stroke-width="'+w+'" stroke-linejoin="round"/>'
}
function group(t,content){return '<g transform="'+t+'">'+content+'</g>'}
function rect(x,y,w,h,r,f,s='none',n=1){
  return '<rect x="'+x+'" y="'+y+'" width="'+w+'" height="'+h+'" rx="'+r+'" fill="'+f+'" stroke="'+s+'" stroke-width="'+n+'"/>'
}
function jewel(x,y,s) {
  return group('translate('+x+' '+y+') scale('+s+')',
    path('M-18 0 0 -20 18 0 0 20Z','#1b1e13',paint("light"),3)+path('M-13 0 0 -14 13 0 0 14Z',paint("jade"))+
    path('M-11 0 0 -12 0 1 10 0 0 12 0 1Z','#91fff1'))
}
function sprig(){
  let v=path('M0 0 Q45 18 113 0','none',paint('light'),2)
  for(let i=0;i<5;i++){
    v+=group('translate('+(7+i*17)+' '+(5+Math.sin(i)*3)+') rotate('+(-8-i*4)+') scale('+(1-i*.08)+')',
      path('M0 0 Q8 -17 30 -10 Q18 4 0 0Z',paint('leaf'),'#162014',1)+path('M0 0 L24 -9','none','#aebf68',1.1))
  }
  return v
}
function crest(){
  return group('translate(0 0)',sprig())+group('scale(-1 1)',sprig())+jewel(0,2,.86)
}
function ring(r,c,w){return '<circle cx="0" cy="0" r="'+r+'" fill="none" stroke="'+c+'" stroke-width="'+w+'"/>'}
function seal(i,x,y){
  const glyph=[
    'M-16 12 -12 16 13 -10 17 -18 8 -15Z M-18 2 -3 17 -7 19 -20 6Z M-18 13 -12 19 -18 22 -21 19Z',
    'M0 -20 Q6 -14 17 -14 L15 4 Q12 13 0 21 Q-12 13 -15 4 L-17 -14 Q-6 -14 0 -20Z M0 -13V13Q10 5 10 -8Z',
    'M-18 5 Q-7 -17 10 -17 L3 -9 19 -12 3 6 -8 7 1 0 -9 3 -17 18 -20 16 -8 0Z',
    'M-15 12 -13 -4 -8 -12 -3 -12 -6 -3 2 -6 6 -17 14 -18 18 -8 14 -7 10 -11 10 -4 17 2 17 12 8 17 -8 17Z',
    'M-17 18 Q-12 1 -2 -10 L20 -20 15 -7 4 -2 13 -2 9 7 -6 10 0 13 -10 14 -14 20Z',
    'M0 -21 7 -6 19 -3 9 5 11 18 0 11 -11 18 -9 5 -19 -3 -7 -6Z M0 -8 -4 1 0 7 4 1Z'
  ]
  const c=['#ffcd73','#bddbed','#7ee6d8','#ff9474','#a8e76d','#8fdcff'][i]
  return group('translate('+x+' '+y+')', '<circle r="32" fill="#040c0b"/>'+ring(30,paint("bronze"),4)+ring(24,c,1)+
    '<g fill-rule="evenodd">'+path(glyph[i],c,'#fff1c4',.7)+'</g>')
}
function board(){
  // The console already frames both sections. Keep the jade ground open at its edges.
  let b=rect(0,0,1024,352,0,paint('well'))+
    path('M33 84 H991 M512 90 V322','none',paint('bronze'),3)
  for(let i=0;i<3;i++){
    let y=127+i*79
    for(let x of [74,562]){
      b+=seal(i+(x>500?3:0),x,y)
      if(i<2)b+=path('M'+(x+27)+' '+(y+40)+'h377','none','#31504a',2)
    }
  }
  b+=group('translate(512 85)',crest())+jewel(512,240,.48)
  return b
}
function tile(key){
  return rect(0,158,256,98,0,paint('veil'))+
    rect(3,3,250,250,10,'none','#071512',7)+rect(6,6,244,244,10,'none',paint("bronze"),5)+
    path('M9 47V10H48 M209 10H247V47 M9 209V246H47 M209 246H247V209','none',paint('light'),4)+
    (key?path('M8 8 H77 V52 L44 71 8 52Z','#061d1b',paint('light'),3):'')
}
// Keep the count clear of the caption, at the native badge position.
function countTile(key){
  return tile(key)+rect(138,123,110,97,6,'#061614')+
    path('M139 189V143L152 127H245V190Z',paint('bark'),paint('light'),3)+
    rect(9,190,237,52,0,'#051514')+
    path('M10 191H245','none','#997f50',2)
}
function lock(){
  return rect(0,0,256,256,8,paint('well'))+ringAt(128,113,69)+
    group('translate(128 113)',path('M-22 -4V-26A22 22 0 0 1 22 -26V-4','none',paint('bronze'),10)+
      path('M-35 -7H35V34L0 49 -35 34Z',paint('bark'),paint('light'),5)+jewel(0,18,.74))+
    group('translate(128 170) scale(.72)',crest())+tile(true)
}
function ringAt(x,y,r){return group('translate('+x+' '+y+')',ring(r,'#39615a',2)+ring(r-9,'#254440',1))}
async function write(name,w,h,vw,vh,body){
  const svg='<svg xmlns="http://www.w3.org/2000/svg" width="'+w+'" height="'+h+'" viewBox="0 0 '+vw+' '+vh+'" preserveAspectRatio="none"><defs>'+defs+'</defs>'+body+'</svg>'
  await encode(dir+name,sharp(Buffer.from(svg)))
}
// The 12 socket centres use the same 0.207-wide strip as the Lua view.
function statusStrip(){
  let s=rect(0,0,1024,64,0,'#041113')+path('M30 1H994','none','#31504a',1.5)
  s+=path('M12 11H121L136 32 121 53H12Z',paint('stone'),'#947b4c',2)
  s+=group('translate(140 32) scale(.52)',jewel(0,0,1))
  for(let i=0;i<12;i++){
    const x=1024*(.337+.01465*i-.3005)/.207
    s+=group('translate('+x+' 32)',rect(-31,-25,62,50,6,'#041210','#474b38',1.5)+
      path('M-12 0L0 -9 12 0 0 9Z','#102b26','#25423a',1.8))
  }
  return s+group('translate(1016 57) rotate(-90) scale(.44)',sprig())
}
async function statusArt(){
  await write('status-strip',1024,64,1024,64,statusStrip())
  await write('status-rim',128,128,128,128,
    rect(4,4,120,120,9,'none','#061713',8)+rect(7,7,114,114,6,'none',paint('bronze'),7)+
    path('M9 32V9H32 M96 119H119V96','none',paint('light'),4))
  await write('status-gem',128,128,128,128,rect(0,0,128,128,0,paint('well'))+ringAt(64,64,49)+jewel(64,64,1.65))
  await write('status-card',512,128,512,128,rect(0,0,512,128,9,paint('well'))+
    rect(4,4,504,120,8,'none',paint('bronze'),4)+group('translate(256 6) scale(.45)',crest())+
    group('translate(256 122) scale(.45 -.45)',crest()))
}
async function statCard(){
  let s=rect(0,0,1024,512,22,'#031011')+rect(5,5,1014,502,22,paint("well"),paint("bronze"),8)+
    rect(15,15,994,482,16,'none','#486257',2)
  for(const [x,y,k,l] of [[10,12,1,1],[1014,12,-1,1],[10,500,1,-1],[1014,500,-1,-1]]){
    s+=group('translate('+x+' '+y+') scale('+k+' '+l+')',group('translate(0 10) scale(.92)',sprig())+
      group('translate(10 0) rotate(90) scale(.8)',sprig()))
  }
  s+=group('translate(512 17) scale(1.12)',crest())+group('translate(512 495) scale(.81 -.81)',crest())
  await write('stat-card',1024,512,1024,512,s)
}

async function build(){
  if(process.argv.includes('--stats-only')) {
    await write('status-strip',1024,64,1024,64,statusStrip())
  } else {
    await statusArt()
    if(process.argv.includes('--status-only')) return
  }
  await statCard()
  await write('hero-stone',1024,512,1024,352,board())
  if(process.argv.includes('--stats-only')) return
  for(const [name,content] of [['rune',tile(false)],['rune-key',tile(true)],['rune-learn',countTile(true)],['rune-plus',countTile(false)],['rune-lock',lock()],
    ['rune-empty',rect(0,0,256,256,4,paint('well'))+ringAt(128,128,51)+jewel(128,128,1.35)+tile(false)]])
    await write(name,256,256,256,256,content)
  await write('gauge',512,64,512,64,rect(0,0,512,64,0,'#030e10')+rect(4,4,504,56,8,paint('well'),paint('bronze'),5))
  for(const [name,colors] of [['life',['ed9274','b83a2c','76221f','491312']],['mana',['7bdbff','2471b9','113f78','0b2847']],['xp',['65d7b6','226951','134338','0a2829']]])
    await write(name,256,32,256,32,'<defs>'+gradient('meter',colors)+'</defs>'+rect(0,0,256,32,0,paint('meter')))
}
build().catch(e=>{console.error(e);process.exitCode=1})

