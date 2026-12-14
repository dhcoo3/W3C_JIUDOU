// Exercise the generated offline HTML, including both copies of the embedded assets.
const fs=require('fs'),vm=require('vm'),assert=require('node:assert/strict')
const {createCanvas,ImageData,out}=require('./proof.cjs')
const html=fs.readFileSync(out+'preview.html','utf8')
const scripts=Array.from(html.matchAll(/<script>([\s\S]*?)<\/script>/g),m=>m[1])
assert.equal(scripts.length,2);assert(!html.includes('@@'))
const nodes={}
function make(id){
  if(id==='v1'||id==='v2')return createCanvas(570,494)
  return {children:[],value:id==='rate'?'1':'0',add(x){this.children.push(x)},append(x){this.add(x)},
          setAttribute(k,v){this[k]=v},replaceChildren(){this.children=[]}}
}
let animate
const ctx=vm.createContext({document:{createElement:make,addEventListener(){},getElementById(id){return nodes[id]??=make(id)}},
 Math,Uint8ClampedArray,Float32Array,Number,Array,Uint8Array,atob,ImageData,performance,requestAnimationFrame(fn){animate=fn},Option:class{constructor(label,value){Object.assign(this,{label,value})}}})
vm.runInContext('(function(Math,Array,Number,Uint8Array,Uint8ClampedArray,Float32Array){'+scripts.join('\n')+'\n})(Math,Array,Number,Uint8Array,Uint8ClampedArray,Float32Array)',ctx)
let count=0
for(const [i,tab] of nodes.tabs.children.entries()){
 tab.onclick()
 assert.equal(nodes.motion.children.length,i<2?11:2)
 for(const action of nodes.motion.children){
   nodes.motion.value=action.value
   nodes.motion.onchange()
   nodes.seek.value=Math.round(nodes.seek.max*.42);nodes.seek.oninput()
   assert.match(nodes.time.textContent,/^\d+ \/ \d+ ms$/)
   count++
 }
 for(const b of nodes.steps.children)b.onclick()
 nodes.reset.onclick()
 for(const b of nodes.angles.children)b.onclick()
 nodes.snow.onclick()
 ctx.document.getElementById('rate').value='.25';nodes.play.onclick()
 animate(performance.now()+125)
 const buf=k=>Buffer.from(nodes[k].getContext('2d').getImageData(0,0,570,494).data)
 assert(Buffer.compare(buf('v1'),buf('v2'))!==0)
}
assert.equal(count,26)
console.log('PASS standalone preview, emulated DOM, real canvas rasterization, 4 tabs, 26 pairs, poses, views, seek, speed and snow')
