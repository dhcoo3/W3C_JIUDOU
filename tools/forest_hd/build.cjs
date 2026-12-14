// From repo root: node tools/forest_hd/build.cjs .codex_tmp/hdui/stage
const {sharp,encode}=require('./blp.cjs')
const path=require('node:path')
const fs=require('node:fs')
// The native game reads DIS<basename> under CommandButtonsDisabled when a
// menu opens. Keep indices and every mip identical to the normal image.
function disabled(stage,file) {
  const buf=fs.readFileSync(file+'.blp')
  if(buf.readUInt32LE(4)!==1 || buf.readUInt32LE(8)!==0) throw Error(file)
  for(let k=156;k<1180;k+=4) {
    const l=.11*buf[k]+.59*buf[k+1]+.30*buf[k+2]
    for(let c=k;c<k+3;c++)buf[c]=Math.round(.31*buf[c]+.14*l)
  }
  const dir=stage+'Build/projects/JiuDou/assets/ui/disabled/'
  fs.mkdirSync(dir,{recursive:true})
  fs.writeFileSync(dir+'DIS'+path.basename(file)+'.blp',buf)
}
async function images(stage,onlySun=false){
  const root=stage+'Build/vendor/assets/war3mapImage/selectHero/'
  const source='Art/ui/selectHero/source/'
  const sheets={n:'Art/VisualV1/icons',b:source+'skills-niumo',e:source+'skills-erlang',w:source+'skills-wukong'}
  for(const [id,sheet] of Object.entries(sheets)){
    if(onlySun&&id!=='n')continue
    const portrait=id==='n'?'Art/VisualV1/portrait.png':source+'portrait-h0'+id+'0.png'
    const art=sharp(portrait).removeAlpha()
    await encode(root+'portraits/h0'+id+'0',art.clone().resize(1024,1024),true)
    if(id==='n'){
      await encode(root+'portraits/jdv_sun',art.clone().resize(512,512),true)
      disabled(stage,root+'portraits/jdv_sun')
    }
    const icons=sharp(sheet+'.png').removeAlpha()
    const {width,height}=await icons.metadata(),w=Math.floor(width/2),h=Math.floor(height/2)
    for(let j=0;j<4;j++){
      const icon=icons.clone().extract({left:(j%2)*w+2,top:(j>>1)*h+2,width:w-4,height:h-4})
      await encode(root+'skills/a0'+id+(j+1),icon.resize(256,256),true)
      disabled(stage,root+'skills/a0'+id+(j+1))
    }
  }
}
async function build(){
  if(!process.argv[2])throw Error('Please provide the staging folder')
  const stage=path.resolve(process.argv[2])+'/'
  const atlas=await require('./console.cjs')(stage)
  await require('./kits.cjs')(stage,atlas)
  await images(stage)
  await encode(stage+'Build/projects/JiuDou/assets/ui/loading/map-loading-forest-v1',
    sharp('Art/ui/loading/source/map-loading-forest-v1.png').removeAlpha().resize(1024,1024,{fit:'fill'}),true)
}
if(require.main===module)build().catch(e=>{console.error(e);process.exitCode=1})
module.exports={images,disabled}
