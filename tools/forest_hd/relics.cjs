// Run node tools/forest_hd/relics.cjs at the repository root.
const {sharp,encode}=require('./blp.cjs')
const dir='Build/vendor/assets/war3mapUI/jiudou_rogue_reward/assets/relic-'
const src='Art/ui/relics/source/'
const sheets=[
  [[1,17,18,19,3,4,20,21,5,13,14,22],[0,340,694,1086]],
  [[7,8,23,24,9,10,25,26,11,12,27,28],[0,340,679,1086]],
  [[29,30,31,32,6,15,16,33,2,34,35,36],[0,346,677,1086]],
]
async function run(){
  for(const [n,[ids,ys]] of sheets.entries()){
    const image=sharp(src+(n+1)+'.png')
    const {width,height}=await image.metadata()
    if(width!==1448 || height!==1086)throw Error('Check sheet boundaries '+width+'x'+height)
    for(const [i,id] of ids.entries()){
      const y=i>>2
      const icon=image.clone().extract({left:362*(i%4)+2,top:ys[y]+2,width:358,height:ys[y+1]-ys[y]-4})
      await encode(dir+String(id).padStart(2,'0'),icon.resize(256,256,{fit:'fill'}),true)
    }
  }
  for(const [key,edge,light] of [['rim','#725032','#dfbe80'],['current','#12f078','#bdffcc'],['linked','#ffce08','#fffbb3']]){
    const svg='<svg xmlns="http://www.w3.org/2000/svg" width="256" height="256">'+
      '<rect width="256" height="256" fill="#031210"/>'+
      '<rect x="7" y="7" width="242" height="242" fill="none" stroke="'+edge+'" stroke-width="'+(key==='rim'?5:13)+'"/>'+
      '<path fill="none" stroke="'+light+'" stroke-width="4" d="M5 56V5H56M200 5H251V56M251 200V251H200M56 251H5V200"/>'+
      [0,90,180,270].map(r=>'<path transform="rotate('+r+' 128 128)" fill="'+light+'" d="M0 0L34 5L17 10L5 34Z"/>').join('')+'</svg>'
    await encode(dir+key,sharp(Buffer.from(svg)))
  }
}
run().catch(err=>{console.error(err);process.exitCode=1})
