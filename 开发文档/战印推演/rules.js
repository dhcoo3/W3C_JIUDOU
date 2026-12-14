// 九斗战印设计推演。仅用于局外方案和掉落经济测算，不接入地图、账号或平台。
const Seals = (() => {
  const tiers=['精良','稀有','史诗','传说','神话'], sets=['破军','通玄','镇岳'], parts=['天','地','人']
  const main=['首领伤害','生命上限','普通怪与精英伤害']
  const rates=[[40,45,14,1,0],[20,45,28,6,1],[10,30,40,17,3],[0,20,45,28,7],[0,10,45,33,12]]
  const gradeRates=[[70,25,5,0,0],[35,45,18,2,0],[10,30,40,18,2],[0,10,35,45,10],[0,0,15,55,30]]
  const price=[6,8,10,12,16,20,24,28,36,40], salvage=[2,4,8,16,32], sand=[8,10,12,14,16]
  const lines=[['普攻直伤','技能直伤','召唤与装备直伤'],['首领','精英','普通怪'],['生命上限','有效治疗','有效回蓝']]
  const lineCount=[1,1,2,3,3], lineOdds=[[[50,30,20],[30,50,20],[40,40,20]],[[50,25,25]],[[50,25,25]]]
  const band=n=>n<=5?0:n<=10?1:n<=15?2:n<20?3:4
  const star=n=>n>=6?3:n>=3?2:n>0?1:0
  const primary=(item,counts,levels)=>[0,50,75,100][star(counts[item.id])]+20+10*item.q+4*levels[item.id%3]
  function rng(seed){
    let n=seed>>>0
    return ()=>{n=(Math.imul(1664525,n)+1013904223)>>>0;return n/4294967296}
  }
  function pick(weights,r){
    let n=r()*100
    for(let i=0;i<weights.length;i++)if((n-=weights[i])<0)return i
    return weights.length-1
  }
  const fresh=()=>({wins:0,pity:[0,0,0],counts:Array(9).fill(0),sand:0,order:[],choice:0,focus:0,contract:null})
  function nextId(a,j,r){
    const pos=a.wins*2+j
    if(pos>=54){
      if(!j)return a.focus
      const b=Math.floor(r()*8)
      return b>=a.focus?b+1:b
    }
    if(pos%9===0)a.order=[]
    if(pos%3===0){
      let set=[a.choice,0,1,2].find(i=>!a.order.includes(i))
      a.order.push(set)
    }
    return a.order.at(-1)*3+pos%3
  }
  function paidDrop(a,stage,r,ok=true){
    if(!ok)return []
    if(!Number.isInteger(stage)||stage<1||stage>20)throw Error('非法关卡')
    if(a.contract!==null){
      if(a.wins<27||a.sand<40||![0,1,2].includes(a.contract))throw Error('尚未满星、印砂不足或指定战法无效')
      a.sand-=40
    }
    const b=band(stage), q=[pick(rates[b],r),pick(rates[b],r)]
    const counters=[0,1,2], minBand=[0,1,2], after=[3,4,11], floor=after.map((n,i)=>a.pity[i]>=n&&b>=minBand[i]?i+2:0)
    if(a.wins===0)for(let j=0;j<2;j++)q[j]=Math.max(1,q[j])
    if(a.wins===1)q[0]=Math.max(2,q[0])
    const guarantee=Math.max(...floor)
    if(Math.max(...q)<guarantee)q[0]=guarantee
    for(const i of counters)if(b>=minBand[i])a.pity[i]=Math.max(...q)>=i+2?0:a.pity[i]+1
    const items=q.map((tier,j)=>{
      const id=nextId(a,j,r), set=Math.floor(id/3)
      a.counts[id]=Math.min(6,a.counts[id]+1)
      const sub=Array.from({length:lineCount[tier]},(_,i)=>{
        const kind=i===0&&j===0&&a.contract!==null?a.contract:pick(lineOdds[i][i===0?set:0],r)
        const grade=pick(gradeRates[tier],r)
        return {kind,grade,v:i===2?(20+5*grade)*(kind===0?1:5):10+5*grade}
      })
      return {uid:2*a.wins+j+1,id,q:tier,sub}
    })
    a.wins++;a.sand+=sand[b];a.contract=null
    return items
  }
  function strengthen(a,levels,i){
    const cost=price[levels[i]]
    if(cost===undefined||cost>a.sand)return false
    a.sand-=cost;levels[i]++;return true
  }
  function breakdown(a,item){a.sand+=salvage[item.q]}
  function stats(a,levels,worn,alt=false){
    const ids=[0,0,0],p=[0,0,0],v=[[0,0,0],[0,0,0],[0,0,0]]
    for(const it of worn)if(it){
      ids[Math.floor(it.id/3)]++
      p[it.id%3]=primary(it,a.counts,levels)
      it.sub.forEach((l,i)=>v[i][l.kind]+=l.v)
    }
    const pair=ids.findIndex(n=>n>=2), tr=alt&&ids[pair]===3
    const damage=(source,target)=>p[target===0?0:2]+Math.min(100,v[0][Math.min(2,source)]+v[1][target])+
      (pair===0&&source===0||pair===1&&source===1?(tr?200:300):0)+
      (tr&&((pair===0&&source===2)||(pair===1&&source===3)||(pair===2&&source<2&&target===0))?100:0)
    // 来源 0 普攻，1 技能，2 召唤，3 装备。后两者共用同一行随机词条。
    const dmg=damage
    return {pair,three:ids[pair]===3,tr,dmg,hp:p[1]+Math.min(100,v[2][0])+(pair===2?(tr?200:300):0),
      heal:Math.min(500,v[2][1]),mana:Math.min(500,v[2][2]),v}
  }
  return {tiers,sets,parts,main,rates,gradeRates,price,salvage,sand,lines,lineCount,lineOdds,band,star,primary,rng,pick,fresh,paidDrop,strengthen,breakdown,stats}
})()
if(typeof module!=='undefined')module.exports=Seals
