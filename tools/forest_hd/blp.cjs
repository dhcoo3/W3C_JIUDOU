// Offline only. Retain BLP1, straight alpha and full chains on classic War3.
const fs = require('node:fs')
const path = require('node:path')
const assert = require('node:assert/strict')
const sharp = require(require.resolve('sharp', {paths: [process.cwd(), '.codex_tmp']}))
const raw = (width,height) => ({raw:{width,height,channels:4}})
const clip = n => Math.max(0,Math.min(255,Math.round(n)))
// Bounded luminance compensation for bilinear filtering. Do not sharpen alpha,
// cross a cutout, or let a bright edge give its neighbour a halo.
function detail(src,w,h,amount) {
  const dst=Buffer.from(src)
  for (let y=1;y<h-1;y++) for (let i=(y*w+1)*4;i<((y+1)*w-1)*4;i+=4) {
    const dy=w*4
    if (Math.min(src[i+3],src[i-1],src[i+7],src[i+3-dy],src[i+3+dy])<248) continue
    let d=0
    for(let j=i;j<i+3;j++) d+=(j===i+1?.58:j===i?.30:.12)*
      (src[j]-(src[j-4]+src[j+4]+src[j-dy]+src[j+dy])*.25)
    const v=Math.max(-14,Math.min(16,d*amount))
    for(let j=i;j<i+3;j++)dst[j]=clip(src[j]+v)
  }
  return dst
}
async function palette(data,w,h){
  const rgb=Buffer.from(data)
  for(let i=3;i<rgb.length;i+=4)rgb[i]=255
  const png=await sharp(rgb,raw(w,h)).png({palette:true,colours:256,effort:7,dither:0,quality:100}).toBuffer()
  for(let n=8;n<png.length;n+=12+png.readUInt32BE(n)){
    if(png.toString('ascii',n+4,n+8)==='PLTE')
      return png.subarray(n+8,n+8+png.readUInt32BE(n))
  }
  throw Error('Missing palette')
}
async function encode(file,im,opaque=false) {
  const {data,info}=await im.toColourspace('srgb').ensureAlpha().raw().toBuffer({resolveWithObject:true})
  const {width:w,height:h}=info
  assert(info.channels===4 && w<=1024 && h<=1024 && !(w&(w-1)) && !(h&(h-1)),file)
  const first=detail(data,w,h,opaque?.22:.48)
  const colors=await palette(first,w,h),cache=new Map()
  function nearest(r,g,b) {
    const key=(r<<16)|(g<<8)|b
    const hit=cache.get(key)
    if(hit!==undefined)return hit
    let d=Infinity,best=0
    for(let j=0;j<colors.length;j+=3){
      const score=2*(r-colors[j])**2+3*(g-colors[j+1])**2+2*(b-colors[j+2])**2
      if(score<d){d=score;best=j/3;if(!d)break}
    }
    cache.set(key,best)
    return best
  }
  const head=Buffer.alloc(1180)
  head.write('BLP1')
  ;[1,opaque?0:8,w,h,opaque?5:3,1].forEach((n,i)=>head.writeUInt32LE(n,4+4*i))
  for(let j=0;j<colors.length;j+=3)head.set([colors[j+2],colors[j+1],colors[j],255],156+j*4/3)
  const chunks=[head]
  let off=head.length,x=w,y=h,l=0
  for(;;){
    // Use the unquantized master for every level, including the 64 and 32 px HUD icons.
    const pixels=l?detail(await sharp(data,raw(w,h)).resize(x,y,{fit:'fill',kernel:'lanczos3'}).raw().toBuffer(),x,y,.65):first
    const n=x*y,block=Buffer.alloc(n*(opaque?1:2))
    for(let i=0;i<n;i++){
      const j=i*4
      block[i]=nearest(pixels[j],pixels[j+1],pixels[j+2])
      if(!opaque)block[i+n]=pixels[j+3]
    }
    head.writeUInt32LE(off,28+l*4)
    head.writeUInt32LE(block.length,92+l*4)
    chunks.push(block);off+=block.length;l++
    if(x===1&&y===1)break
    x=Math.max(x>>1,1);y=Math.max(y>>1,1)
  }
  fs.mkdirSync(path.dirname(file),{recursive:true})
  fs.writeFileSync(file+'.blp',Buffer.concat(chunks))
  console.log(w+'x'+h,l+' mips',file)
}
module.exports={sharp,raw,encode}
