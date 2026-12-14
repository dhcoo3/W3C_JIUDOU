// Execute the actual standalone document without opening the game or a browser.
const fs=require('fs'),vm=require('vm'),assert=require('assert')
const path='outputs/JiuDou-Visual-V1/preview.html'
const src=fs.readFileSync(path,'utf8').split('<script>')[1].split('</script>')[0]
let repaint,frames=0
const ids={}
const document={getElementById(k){
 if(!ids[k])ids[k]={options:[],selectedIndex:0,value:k==='speed'?1:null,
  add(option){if(this.value===null)this.value=option.value;this.options.push(option)},
  set length(n){this.options.length=n;this.value=null},getContext(){
   return {putImageData(f){frames++;assert(f.data.length===768*512*4)}}
  }}
 return ids[k]
}}
vm.runInNewContext(src,{document,atob,Option:class{constructor(label,value){this.value=value}},ImageData:class{constructor(data){this.data=data}},
 requestAnimationFrame(callback){repaint=callback}})
repaint(1)
for(const option of ids.model.options){
 ids.model.value=option.value;ids.model.onchange()
 for(let i=0;i<ids.action.options.length;i++){
  ids.action.selectedIndex=i;ids.action.onchange()
  repaint(20);ids.step.onclick();repaint(50)
 }
}
ids.model.value='battle';ids.model.onchange();ids.snow.onclick();ids.time.value=6500;ids.time.oninput()
repaint(75)
ids.play.onclick();repaint(120);repaint(160)
assert(ids.model.options.length===34&&frames>220)
console.log('PASS HTML with emulated controls:',frames,'frames, 34 views, every sequence, pause/step/seek and snow')
