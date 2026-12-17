--- 遗物索引同时用于掉落、图鉴、组合和云档。已有编号只追加，不按界面排序重排。
local M = {}
M.areas = {"雷霆","猎杀","生命","烈焰","冰霜","破坏","召唤","守护","奥术"}
M.pools = {{1,17,18,19},{3,4,20,21},{5,13,14,22},{7,8,23,24},{9,10,25,26},
    {11,12,27,28},{29,30,31,32},{6,15,16,33},{2,34,35,36}}
local function all(n) return {strength=n,agility=n,intelligence=n} end
M.items = {
    {"雷霆核心","攻速 +4% · 每普攻 4 次，遗物「雷霆核心」落下一道雷。",{attack_speed_percent=4}},
    {"双生魔镜","智力 +10 · 施法后，遗物「双生魔镜」追加一道震波。",{intelligence=10}},
    {"猎手印记","普攻伤害 +4% · 连续普攻同一目标 3 次，遗物「猎手印记」发动追击。",{basic_attack_bonus_percent=4}},
    {"穿云箭袋","敏捷 +10 · 普攻击中时，遗物「穿云箭袋」对目标周围造成溅射伤害。",{agility=10}},
    {"复苏之种","力量 +10 · 每击杀 10 个敌人，遗物「复苏之种」为英雄回血。",{strength=10}},
    {"岩甲护符","护甲 +15 · 受击时，遗物「岩甲护符」反震周围敌人，冷却 3 秒。",{armor=15}},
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
    {"霹雳石","每普攻 6 次，遗物「霹雳石」在目标处触发震击。",{}},
    {"鹰眼石","每普攻 5 次，遗物「鹰眼石」对目标发动一次精准打击。",{}},
    {"疾风弦","攻速 +4% · 移速 +5",{attack_speed_percent=4,moveSpeed=5}},
    {"不凋花","生命上限加成 +4%",{health_amplification_percent=4}},
    {"熔岩心","每击杀 6 个敌人，遗物「熔岩心」在敌人阵亡处引发火焰爆炸。",{}},
    {"焚风羽","智力 +8 · 技能伤害 +3%",{intelligence=8,skill_damage_percent=3}},
    {"寒晶","每施法 4 次，遗物「寒晶」在施法位置触发一次冰爆。",{}},
    {"雪原靴","移速 +8 · 敏捷 +8",{moveSpeed=8,agility=8}},
    {"裂甲锥","对首领伤害 +4%",{}},
    {"巨人牙","攻击 +35 · 力量 +8",{attack=35,strength=8}},
    {"兽王旗","分身及食尸鬼伤害 +12%",{}},
    {"群星哨","召唤物每命中 5 次，遗物「群星哨」在目标处触发震击。",{}},
    {"灵契印","每施法 4 次，遗物「灵契印」在施法位置触发灵兽扑击。",{}},
    {"归巢铃","召唤物每命中 8 次，遗物「归巢铃」为英雄回血。",{}},
    {"荆棘盾","每受击 8 次，遗物「荆棘盾」反震周围敌人，冷却 2 秒。",{}},
    {"星辰沙漏","每施法 5 次，遗物「星辰沙漏」在施法位置触发奥术冲击。",{}},
    {"法力棱镜","智力 +12 · 生命 +120",{intelligence=12,health=120}},
    {"奥术符文","全属性 +6",all(6)},
}
-- 前九组沿用原有主题。静态组合通过第四列投影，触发型组合按编号独立结算。
M.bonds = {
    {"二次闪电",{1,2},"遗物「雷霆核心」触发落雷后，1 秒后在原处再落一道雷。"},
    {"穿云追击",{3,4},"遗物「穿云箭袋」的溅射伤害从主属性的 30% 提高到 70%。"},
    {"岩甲反击",{5,6},"遗物「岩甲护符」的反震伤害变为 3 倍，每次反震还为英雄回血。"},
    {"燎原",{7,8},"每施法 3 次，组合「燎原」在施法位置造成 3 段火焰伤害。"},
    {"霜刃",{9,10},"施法后的下一次普攻击中时，组合「霜刃」在目标处触发冰爆。"},
    {"破岳",{11,12},"连续普攻同一目标时，每命中 5 次，组合「破岳」在目标处落锤。"},
    {"长青",{13,14},"每击杀 8 个敌人，组合「长青」为英雄回血。"},
    {"镇山",{15,16},"受击后再次施法时，组合「镇山」在英雄周围触发震击。"},
    {"风雷交替",{17,18},"每普攻 4 次，组合「风雷交替」蓄雷，下次施法时在同一位置落雷两次。"},
    {"引雷入阵",{1,17},"遗物「雷霆核心」的落雷有 40% 概率连锁攻击附近最多 3 个敌人。"},
    {"风驰电掣",{1,18},"每次普攻击中时，组合「风驰电掣」有 15% 概率追加一道落雷。"},
    {"雷神降临",{1,2,17,18},"遗物「雷霆核心」与组合「风驰电掣」的落雷合计每达 10 道，触发 4 段雷暴。"},
    {"裂空弦",{20,21},"遗物「鹰眼石」触发的精准打击变为范围更大的分裂箭。"},
    {"春回",{5,22},"生命上限额外提高 6%。",{health_amplification_percent=6}},
    {"焚天",{23,24},"遗物「熔岩心」改为每击杀 4 个敌人触发一次火焰爆炸，爆炸范围扩大。"},
    {"寒潮",{25,26},"遗物「寒晶」触发的冰爆会额外爆发一次，每次冰爆都能使周围敌人减速。"},
    {"斩巨人",{27,28},"对首领伤害额外提高 6%。"},
    {"百兽齐鸣",{29,30},"召唤物每命中 3 次即可触发遗物「群星哨」的震击，震击伤害翻倍。"},
    {"灵兽护主",{31,32},"遗物「灵契印」触发灵兽扑击时，还会为英雄回血。"},
    {"铁壁",{6,33},"遗物「荆棘盾」改为每受击 5 次触发反震，英雄额外获得 18 点护甲。",{armor=18}},
    {"星河回响",{34,35},"遗物「星辰沙漏」触发的奥术冲击额外释放两次。"},
    {"元素共振",{36,19},"全属性 +12，技能伤害 +5%。",{strength=12,agility=12,intelligence=12,skill_damage_percent=5}},
    {"霜雷",{1,25},"遗物「雷霆核心」触发的落雷可使周围敌人减速，减速冷却 3 秒。"},
    {"冰火碎裂",{7,25},"遗物「寒晶」每触发一次冰爆，就在同一位置追加一次火焰爆炸。"},
    {"雷兽",{29,1},"召唤物每命中 4 次，组合「雷兽」在目标处追加一道落雷。"},
    {"血棘",{33,22},"遗物「荆棘盾」触发反震时，还会为英雄回血。"},
    {"贯星",{4,20},"遗物「鹰眼石」触发精准打击时追加一次溅射，普攻伤害 +5%。",{basic_attack_bonus_percent=5}},
    {"九曜齐明",{19,21,22,24,26,28,32,33,36},"九区信物集齐，普攻与技能伤害各 +10%。",{basic_attack_bonus_percent=10,skill_damage_percent=10}},
}
M.milestones = {
    {3,"全属性 +30",all(30)}, {6,"肉鸽刷新 +1"}, {9,"技能伤害 +15%",{skill_damage_percent=15}},
    {12,"额外一次肉鸽三选一"}, {18,"获得本专精稀有卡，已有则补一次三选一"},
    {24,"远古回响 · 每 4 次施法追加三段星落"}, {30,"最终伤害 +10%",{final_damage_percent=10}},
    {36,"九域共鸣 · 全属性 +60，额外最终伤害 +10%",{strength=60,agility=60,intelligence=60,final_damage_percent=10}},
}
-- 作者用「」标记遗物名称，图鉴、状态提示和原生物品说明共用游戏色码。
local function color_relic_names(text)
    return (text:gsub("遗物「(.-)」", "遗物|cfff6d48b%1|r"))
end
for _,item in ipairs(M.items) do
    item[2] = color_relic_names(item[2])
end

M.region,M.related = {},{}
for area, pool in ipairs(M.pools) do
    assert(#pool==4)
    for _,id in ipairs(pool) do
        assert(M.items[id] and not M.region[id])
        M.region[id],M.related[id] = area,{}
    end
end
for k,row in ipairs(M.bonds) do
    row[3] = color_relic_names(row[3])
    for _,id in ipairs(row[2]) do table.insert(M.related[id],k) end
end
for i=1,36 do assert(#M.related[i]>0) end

function M.complete(owned, k)
    for _,id in ipairs(M.bonds[k][2]) do if not owned[id] then return false end end
    return true
end

-- 当局战报专用，36 件 + 28 组。双宝共鸣只看当前主线激活的组合。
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
    return data
end
JiuDou.publish("gameplay.adventure.catalog",M)
return M
