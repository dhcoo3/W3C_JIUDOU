// 项目根目录执行 node 开发文档/战印推演/verify.cjs
const A=require('node:assert/strict'),S=require('./rules.js')
const sum=x=>x.reduce((a,b)=>a+b,0)
for(const table of [S.rates,S.gradeRates,...S.lineOdds])for(const row of table)A.equal(sum(row),100)
A.equal(sum(S.price),200)
const a=S.fresh(),r=S.rng(78)
A.deepEqual(S.paidDrop(a,20,r,false),[]); A.deepEqual(a,S.fresh())
for(let i=0;i<27;i++){
  const d=S.paidDrop(a,1,r)
  if(!i){A.deepEqual(d.map(x=>x.id),[0,1]);A.ok(d.every(x=>x.q>=1))}
  if(i===1)A.ok(d[0].q>=2)
  if(i===4)A.ok(a.counts.every(x=>x>=1))
}
A.ok(a.counts.every(x=>x===6));a.focus=8;a.contract=2
const balance=a.sand;S.paidDrop(a,20,r,false);A.equal(a.sand,balance);A.equal(a.contract,2)
const again=S.paidDrop(a,20,r);A.equal(again[0].id,8);A.notEqual(again[1].id,8);A.equal(a.sand,balance-40+16)
A.equal(again[0].sub[0].kind,2);A.equal(a.contract,null)
for(let id=0;id<9;id++)for(let b=0;b<8;b++){
 const x={...S.fresh(),wins:27,focus:id}
 const d=S.paidDrop(x,10,()=> (b+.5)/8);A.equal(d[0].id,id);A.notEqual(d[1].id,id)
}
for(const [stage,cap,min] of [[1,4,2],[6,5,3],[11,12,4]]){
 const x=S.fresh();x.wins=27
 for(let i=1;i<=cap;i++){
   const q=Math.max(...S.paidDrop(x,stage,()=>0).map(it=>it.q))
   if(i<cap)A.ok(q<min);else A.ok(q>=min)
 }
}
const test=S.fresh();test.pity=[3,4,11];S.paidDrop(test,1,()=>0);A.deepEqual(test.pity,[0,4,11])
A.equal(S.paidDrop(test,11,()=>0)[0].q,4);A.deepEqual(test.pity,[0,0,0])
let levels=[0,0,0];const purse={sand:600}
for(let i=0;i<3;i++){for(let j=0;j<10;j++)A.ok(S.strengthen(purse,levels,i));A.equal(S.strengthen(purse,levels,i),false)}
A.equal(purse.sand,0);A.equal(S.strengthen(purse,[0,0,0],1),false)
let bounds=0
for(let seq=0;seq<27;seq++)for(let kind=0;kind<3;kind++)for(let c=0;c<3;c++)for(const alt of [true,false]){
 const w=[0,1,2].map(i=>({id:i+3*(Math.floor(seq/3**i)%3),q:4,sub:[{kind,v:30},{kind:0,v:30},{kind:c,v:c?200:40}]}))
 const out=S.stats(a,levels,w,alt)
 for(let src=0;src<4;src++)for(let tgt=0;tgt<3;tgt++){A.ok(out.dmg(src,tgt)<=600);bounds++}
 A.ok(out.hp<=600&&out.mana<=500&&out.heal<=500)
}
const N=10000
const qt=(xs,p)=>[...xs].sort((a,b)=>a-b)[Math.ceil(xs.length*p)-1]
function simulate(name,route){
 let firstO=[],firstR=[],cap=[],runs=[],orange=[],red=[],mats=[],caps=0
 for(let i=0;i<N;i++){
   const a=S.fresh(),r=S.rng(995217+i*9973),held=Array(9).fill(null),lv=[0,0,0]
   let no=0,nr=0,hasO=0,hasR=0,max=0,earned=0
   for(let k=1;k<=110;k++){
     const stage=route(k);const d=S.paidDrop(a,stage,r)
     earned+=S.sand[S.band(stage)]
     for(const it of d){
       if(it.q>=3){no++;hasO=hasO||k}
       if(it.q===4){nr++;hasR=hasR||k}
       const prev=held[it.id]
       if(!prev){held[it.id]=it;continue}
       const old=prev.q>=it.q?it:prev
       if(old===prev)held[it.id]=it
       S.breakdown(a,old);earned+=S.salvage[old.q]
     }
     if(!max){
       while(S.strengthen(a,lv,lv.indexOf(Math.min(...lv)))){}
       if(sum(lv)===30)max=k
     }
     if(k===27){orange.push(no);red.push(nr);mats.push(earned);runs.push(sum(lv));if(max)caps++}
     if(k>=27&&max&&hasO&&(hasR||stage<=5))break
   }
   firstO.push(hasO||111);firstR.push(hasR||111);cap.push(max||111)
 }
 const report=x=>[.1,.5,.9].map(p=>{const n=qt(x,p);return n===111?'—':n}).join(' / ')
 if(route(1)===6&&route(110)===6)A.ok(Math.abs(qt(firstR,.5)-Math.ceil(Math.log(.5)/Math.log(.99**2)))<=2)
 const mean=x=>(sum(x)/N).toFixed(2)
 return '| '+[name,report(firstO),report(firstR),report(cap),mean(orange),mean(red),mean(mats),mean(runs),(caps/N*100).toFixed(1)+'%'].join(' | ')+' |'
}
console.log('# 九斗战印 · 掉落与强化测算\n')
console.log('每条路线模拟 '+N.toLocaleString('en-US')+' 个独立样本。次数均指合格击杀铸印尊者的次数。斜线依次为第 10、50、90 百分位，均包含新手保底和连续保底。横线表示观察到第 110 次仍未达到该百分位或该档不产出。\n')
console.log('| 路线 | 首橙及以上 | 首红 | 三槽 +10 | 前 27 次橙及以上均数 | 其中红均数 | 27 次总印砂均值 | 27 次三槽等级和均值 | 27 次已强化满 |')
console.log('|---|---|---|---|---:|---:|---:|---:|---:|')
for(const [n,f] of [['普通 1 固定',()=>1],['普通 6 固定',()=>6],['困难 1 固定',()=>11],['困难 6 固定',()=>16],['困难 10 固定',()=>20],['顺推后重刷困难 10',k=>Math.min(k,20)]])console.log(simulate(n,f))
console.log('\n顺推样本每次均通关下一关并击杀战印首领，第 20 次起固定在困难 10。固定路线假设已解锁对应难度并从零战印档开始。每种模板只留最高品质的一件，同品质保留旧件，其他立即分解。按天、地、人顺序优先强化最低等级，不购买定向词条。总印砂包含已花掉的强化费。未计入仓库管理、掉线、实际作战成败、玩家留双份装备或真实 KK 随机性。结果用于比较材料节奏。')
console.log('\n规则检查通过。覆盖概率表、无资格零收益、新手掉落、星级上限、满星后定向、保底冻结与重置、强化成本，以及 '+bounds.toLocaleString('en-US')+' 组伤害边界。')
console.log('\n复跑命令为 `node 开发文档/战印推演/verify.cjs`，使用同目录 rules.js，按固定种子模拟。')
