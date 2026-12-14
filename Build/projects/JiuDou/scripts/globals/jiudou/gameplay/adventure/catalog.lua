--- 遗物索引同时用于掉落、图鉴、组合和云档。已有编号只追加，不按界面排序重排。
local M = {}
M.areas = {"雷霆","猎杀","生命","烈焰","冰霜","破坏","召唤","守护","奥术"}
M.pools = {{1,17,18,19},{3,4,20,21},{5,13,14,22},{7,8,23,24},{9,10,25,26},
    {11,12,27,28},{29,30,31,32},{6,15,16,33},{2,34,35,36}}
local function all(n) return {strength=n,agility=n,intelligence=n} end
M.items = {
    {"雷霆核心","攻速 +4% · 每 4 次普攻落雷",{attack_speed_percent=4}},
    {"双生魔镜","智力 +10 · 施法后追加震波",{intelligence=10}},
    {"猎手印记","普攻 +4% · 连击同一目标 3 次追击",{basic_attack_bonus_percent=4}},
    {"穿云箭袋","敏捷 +10 · 普攻溅射",{agility=10}},
    {"复苏之种","力量 +10 · 每 10 杀回血",{strength=10}},
    {"岩甲护符","护甲 +15 · 受击反震，冷却 3 秒",{armor=15}},
    {"赤焰灯芯","技能伤害 +6%",{skill_damage_percent=6}},
    {"余烬法典","智力 +16",{intelligence=16}},
    {"霜羽","敏捷 +16",{agility=16}},
    {"冬夜之瞳","攻速 +6%",{attack_speed_percent=6}},
    {"断岳钉","普攻伤害 +7%",{basic_attack_bonus_percent=7}},
    {"重铸铜印","攻击 +55",{attack=55}},
    {"青藤玉佩","生命 +360",{health=360}},
    {"春泉琉璃","移速 +10",{moveSpeed=10}},
    {"玄铁心","力量 +16",{strength=16}},
    {"镇山鼓","护甲 +22",{armor=22}},
    {"引雷砂","攻击 +25 · 智力 +8",{attack=25,intelligence=8}},
    {"风鸣珠","攻速 +3% · 技能伤害 +3%",{attack_speed_percent=3,skill_damage_percent=3}},
    {"霹雳石","每 6 次普攻在目标处震击",{}},
    {"鹰眼石","每 5 次普攻追加一次精准打击",{}},
    {"疾风弦","攻速 +4% · 移速 +5",{attack_speed_percent=4,moveSpeed=5}},
    {"不凋花","生命上限加成 +4%",{health_amplification_percent=4}},
    {"熔岩心","每 6 杀在阵亡处引爆火焰",{}},
    {"焚风羽","智力 +8 · 技能伤害 +3%",{intelligence=8,skill_damage_percent=3}},
    {"寒晶","每 4 次施法触发一次冰爆",{}},
    {"雪原靴","移速 +8 · 敏捷 +8",{moveSpeed=8,agility=8}},
    {"裂甲锥","对首领伤害 +4%",{}},
    {"巨人牙","攻击 +35 · 力量 +8",{attack=35,strength=8}},
    {"兽王旗","分身及食尸鬼伤害 +12%",{}},
    {"群星哨","召唤物每 5 击触发一次震击",{}},
    {"灵契印","每 4 次施法引发灵兽扑击",{}},
    {"归巢铃","召唤物每 8 击为英雄回血",{}},
    {"荆棘盾","每受击 8 次反震，冷却 2 秒",{}},
    {"星辰沙漏","每 5 次施法获得一次额外奥术冲击",{}},
    {"法力棱镜","智力 +12 · 生命 +120",{intelligence=12,health=120}},
    {"奥术符文","全属性 +6",all(6)},
}
-- 前九组沿用原有主题。静态组合通过第四列投影，触发型组合按编号独立结算。
M.bonds = {
    {"二次闪电",{1,2},"核心落雷在 1 秒后再落一次。"},
    {"穿云追击",{3,4},"普攻溅射从主属性的 0.3 倍升至 0.7 倍。"},
    {"岩甲反击",{5,6},"护符反震伤害变为三倍，反震时回血。"},
    {"燎原",{7,8},"每 3 次施法留下 3 段火焰。"},
    {"霜刃",{9,10},"施法后的下一次普攻击中时冰爆。"},
    {"破岳",{11,12},"连续普攻同一目标，每 5 击落锤。"},
    {"长青",{13,14},"每击杀 8 个敌人回复生命。"},
    {"镇山",{15,16},"受击后下次施法在自身周围震击。"},
    {"风雷交替",{17,18},"每 4 次普攻蓄雷，下次施法落下双雷。"},
    {"引雷入阵",{1,17},"核心落雷有 40% 概率连锁至附近 3 个敌人。"},
    {"风驰电掣",{1,18},"每次普攻有 15% 概率额外落雷。"},
    {"雷神降临",{1,2,17,18},"每 10 道核心或额外落雷引发持续 4 段的雷暴。"},
    {"裂空弦",{20,21},"精准打击变成范围分裂箭。"},
    {"春回",{5,22},"生命上限额外提高 6%。",{health_amplification_percent=6}},
    {"焚天",{23,24},"熔岩心每 4 杀触发，爆炸范围扩大。"},
    {"寒潮",{25,26},"寒晶冰爆额外触发一次并减速。"},
    {"斩巨人",{27,28},"对首领伤害额外提高 6%。"},
    {"百兽齐鸣",{29,30},"召唤震击每 3 击触发，伤害翻倍。"},
    {"灵兽护主",{31,32},"灵兽扑击时也为英雄回血。"},
    {"铁壁",{6,33},"荆棘反震只需 5 次受击，额外护甲 +18。",{armor=18}},
    {"星河回响",{34,35},"奥术冲击额外触发两次。"},
    {"元素共振",{36,19},"全属性 +12，技能伤害 +5%。",{strength=12,agility=12,intelligence=12,skill_damage_percent=5}},
    {"霜雷",{1,25},"核心落雷使周围敌人减速，冷却 3 秒。"},
    {"冰火碎裂",{7,25},"每次寒晶冰爆后追加一次火焰爆炸。"},
    {"雷兽",{29,1},"召唤物每 4 击引发落雷。"},
    {"血棘",{33,22},"荆棘反震时回复生命。"},
    {"贯星",{4,20},"分裂箭额外溅射，普攻伤害 +5%。",{basic_attack_bonus_percent=5}},
    {"九曜齐明",{19,21,22,24,26,28,32,33,36},"九区信物集齐，普攻与技能伤害各 +10%。",{basic_attack_bonus_percent=10,skill_damage_percent=10}},
}
M.milestones = {
    {3,"全属性 +30",all(30)}, {6,"肉鸽刷新 +1"}, {9,"技能伤害 +15%",{skill_damage_percent=15}},
    {12,"额外一次肉鸽三选一"}, {18,"获得本专精稀有卡，已有则补一次三选一"},
    {24,"远古回响 · 每 4 次施法追加三段星落"}, {30,"最终伤害 +10%"},
    {36,"九域共鸣 · 全属性 +60，额外最终伤害 +10%",all(60)},
}
M.region,M.related = {},{}
for area, pool in ipairs(M.pools) do
    assert(#pool==4)
    for _,id in ipairs(pool) do
        assert(M.items[id] and not M.region[id])
        M.region[id],M.related[id] = area,{}
    end
end
for k,row in ipairs(M.bonds) do
    for _,id in ipairs(row[2]) do table.insert(M.related[id],k) end
end
for i=1,36 do assert(#M.related[i]>0) end

function M.complete(owned, k)
    for _,id in ipairs(M.bonds[k][2]) do if not owned[id] then return false end end
    return true
end

-- 36 件 + 28 组，每 4 项打包为一位十六进制，避免浮点精度和有符号位问题。
function M.encode(items,bonds)
    local codes = {}
    for i=1,64,4 do
        local value=0
        for k=0,3 do
            local n=i+k
            if (n<=36 and items[n]) or (n>36 and bonds[n-36]) then value=value+2^k end
        end
        codes[#codes+1]=string.format("%x",value)
    end
    return table.concat(codes)
end
function M.decode(text)
    if text=="" then text=string.rep("0",16) end
    if type(text)~="string" or #text~=16 or not text:match("^%x+$") then return nil end
    local data={items={},bonds={},count=0,groups=0}
    for i=1,64 do
        local k=math.ceil(i/4)
        if math.floor(tonumber(text:sub(k,k),16)/2^((i-1)%4))%2==1 then
            if i<=36 then data.items[i],data.count=true,data.count+1
            else
                if not M.complete(data.items,i-36) then return nil end
                data.bonds[i-36],data.groups=true,data.groups+1
            end
        end
    end
    data.power=data.count*10+data.groups*25
    return data
end
function M.merge(old,run)
    local a,b=M.decode(old),M.decode(run)
    if not a or not b then return nil end
    for id in pairs(b.items) do a.items[id]=true end
    for id in pairs(b.bonds) do a.bonds[id]=true end
    return M.encode(a.items,a.bonds)
end
JiuDou.publish("gameplay.adventure.catalog",M)
return M
