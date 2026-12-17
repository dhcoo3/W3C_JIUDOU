-- 由正式配置、变体索引、首领计算及原生投影器共同验证 20 关。
local globals = "Build/projects/JiuDou/scripts/globals/"
local function load(path) return dofile(globals .. path .. ".lua") end
local values = {}
local function yes() return true end
local j = {
    UNIT_STATE_MAX_LIFE="max", UNIT_STATE_LIFE="life",
    GetUnitState=function(u,field) return u[field] end,
    SetUnitState=function(u,field,v) u[field]=v end,
    UnitAddAbility=function(u,ability)
        u.levels=u.levels or {}
        u.levels[ability]=1
        return true
    end,
    UnitRemoveAbility=function(u,ability)
        u.levels[ability]=nil
        return true
    end,
    GetUnitAbilityLevel=function(u,ability) return u.levels and u.levels[ability] or 0 end,
    SetUnitAbilityLevel=function(u,ability,level)
        if values[ability] then u.max=u.max+values[ability]*(level-1) end
        u.levels[ability]=level
        return level
    end,
}
J={Common=j}
load("jiudou/core/00_namespace")
for _,name in ipairs({"units","regions","abilities","buffs","boss_affixes","equipment","roguelike","items","mystery_shop"}) do
    load("config/"..name)
end
local slk={}
function slk_unit(row)
    local id=assert(row._id_force)
    assert(not slk[id],id)
    slk[id]=row
end
dofile("Build/projects/JiuDou/slk/generated_unit.lua")
local c=JiuDou.config
local cfg=load("jiudou/gameplay/runMode/config")
local monster=load("jiudou/gameplay/monster/config")
local disaster=load("jiudou/gameplay/adventure/disaster")
local projector=load("jiudou/gameplay/hero/attribute/native_projector")
local abilities=c.equipment.statAbilities
local objects={}
for raw,row in pairs(slk) do objects[projector.rawcode_to_integer(raw)]=row end
function j.CreateUnit(_, raw)
    local object=assert(objects[raw], "不能使用未打包的物编编号创建单位")
    return {object=object,max=object.HP,life=object.HP}
end
function j.RemoveUnit(unit) unit.removed=true end
local function digits(unit, codes)
    local value=0
    for i,raw in ipairs(codes) do
        local level=j.GetUnitAbilityLevel(unit,projector.rawcode_to_integer(raw))
        value=value+math.max(0,level-1)*10^(i-1)
    end
    return value
end
for _,raw in ipairs({"ED04","EDN4","EA04","EAN4"}) do assert(c.abilities[raw],raw) end
for i,raw in ipairs(abilities.healthIncrease) do values[projector.rawcode_to_integer(raw)]=10^(i-1) end
for i,raw in ipairs(abilities.healthDecrease) do values[projector.rawcode_to_integer(raw)]=-10^(i-1) end
local function assert_projected(hp,target)
    local unit={max=hp,life=hp*0.5}
    assert(projector.apply_life_projection(unit,abilities,target-hp,0,hp))
    assert(unit.life==target*0.5 and unit.max==target)
    assert(projector.apply_life_projection(unit,abilities,0,target-hp,hp))
    assert(unit.life==hp*0.5 and unit.max==hp)
end
local base_life={18000,32400,55040,99000,157320,207900,300960,427140,726000}
local contracts={[3]=true,[4]=true,[6]=true,[7]=true,[8]=true}
local variants, bosses, signed, shared, seen=0,0,0,0,{}
local grid={}
for s=1,20 do
    local k=s-1
    local choice={category="PVE", modeId=math.floor(k/10)+1, level=k%10+1}
    local difficulty=assert(monster.create_difficulty(choice))
    assert(cfg.stage(choice)==s and difficulty.variantIndex==s)
    grid[s]={}
    local reward=100+5*math.min(k,9)+2*math.max(0,k-9)
    for raw,base in pairs(c.units) do
        if base.modeId==1 and base.difficultyLevel==1 then
            local code=assert(monster.get_variant_rawcode(raw,difficulty))
            assert(not seen[code],code)
            seen[code]=true
            local u=assert(c.units[code])
            assert(u.baseUnitId==raw and u.modeId==choice.modeId and u.difficultyLevel==choice.level)
            local family=raw:match("^N[1-9]([MR])1$")
            local physical=family and ("N1"..family.."1") or raw
            local object=assert(slk[physical],code)
            assert(monster.get_spawn_rawcode(code)==physical,code)
            if physical~=code then
                assert(u.spawnRawcode==physical and slk[code]==nil,code)
                shared=shared+1
            end
            assert(object.dice1==u.dice1 and object.sides1==u.sides1,code.." dice")
            local unit=assert(monster.create_variant_unit(12,code,0,0,270))
            assert(unit.object==object and unit.max==u.HP and unit.life==u.HP,code.." HP")
            local attack=digits(unit,abilities.attack)-digits(unit,abilities.attackDecrease)
            local armor=digits(unit,abilities.armor)-digits(unit,abilities.armorDecrease)
            assert(object.dmgplus1+attack==u.dmgplus1,code.." attack")
            assert(object.def+armor/10==u.def,code.." armor")
            assert(u.HP==math.ceil(base.HP*(10+k)/10) and u.dmgplus1==math.ceil(base.dmgplus1*(10+k)/10),code)
            assert(u.def==base.def+math.floor(4*k/10) and u.dice1==base.dice1 and u.sides1==base.sides1)
            assert(u.goldRep==math.floor(base.goldRep*reward/100) and u.expReward==math.floor(base.expReward*reward/100),code)
            local kind,id=raw:sub(1,1),tonumber(raw:sub(2,2))
            local function loot(lo,hi,chance)
                assert(u.dropLevelMin==lo and u.dropLevelMax==hi and u.dropChancePercent==chance and u.maxDrops==1,code)
            end
            if kind=="N" then loot(1,id<=3 and 1 or 2,8)
            elseif kind=="E" then
                loot(2,id<=3 and 2 or 3,30)
                for _,veteran in ipairs({false,true}) do
                    local baseHP = veteran and math.floor(u.HP*1.25) or u.HP
                    local expected = math.floor(baseHP*({129,138,147,156,165,174,183,192,201})[id]/100+.5)
                    assert(monster.elite_life(u.HP,id,veteran)==expected)
                    assert_projected(u.HP,expected)
                end
            elseif kind=="B" then
                loot(id<=6 and 3 or id<=8 and 4 or 5,id<=3 and 3 or id<=6 and 4 or 5,100)
                for people=1,10 do
                    local solo = id == 9 and 660*(1100+87*k) or base_life[id]*(10+k)/10
                    local expected=math.floor(solo*(10+7*(people-1))/10)
                    local hp=disaster.target_life(id,u.HP,people,false,s)
                    assert(expected==hp,code.." team "..people)
                    assert_projected(u.HP,hp)
                    bosses=bosses+1
                    if contracts[id] then
                        local extra=disaster.target_life(id,u.HP,people,true,s)
                        assert(extra==math.floor(solo*(10+7*(people-1))*125/1000))
                        assert_projected(u.HP,extra)
                        signed=signed+1
                    end
                    if people==1 then grid[s][id]=hp end
                    if s==20 and people==10 and id==9 then assert(hp==13263954) end
                end
            else assert((u.dropChancePercent or 0)==0) end
            variants=variants+1
        end
    end
    for id=1,9 do assert(grid[s][id] and (s==1 or grid[s][id]>grid[s-1][id])) end
    print("STAGE",s,reward,table.concat(grid[s],","))
end
for id,u in pairs(c.units) do if u.baseUnitId then assert(seen[id],id) end end
assert(variants==760 and shared==738 and bosses==1800 and signed==1000)
assert(slk.N1M1.Name=="妖域近卫" and slk.N1R1.Name=="妖域射手")
local regionalObjects={}
for block=1,9 do
    local region=c.regions["Map_Block_"..block]
    for _,role in ipairs({"melee","ranged"}) do
        local raw=assert(region[role.."Object"])
        assert(not regionalObjects[raw],raw)
        regionalObjects[raw]=true
        local template=assert(slk[raw],raw)
        local base=role=="melee" and slk.N1M1 or slk.N1R1
        for _,key in ipairs({"_parent","HP","dmgplus1","def","rangeN1","cool1","spd","collision","dice1","sides1","abilList"}) do
            assert(template[key]==base[key],raw.." "..key)
        end
        if role=="ranged" then
            assert(template.weapTp1=="missile" and template.Missilespeed_1==900,raw)
            assert(template.MissileHoming_1==1 and template.Missileart_1:find("Abilities",1,true),raw)
        else
            assert(template.weapTp1==slk.N1M1.weapTp1,raw)
        end
        local code=role=="melee" and "N9MJ" or "N9RJ"
        local logical=c.units[code]
        local unit=assert(monster.create_variant_unit(12,code,0,0,270,nil,raw))
        assert(unit.object==template and unit.max==logical.HP,raw)
        assert(template.dmgplus1+digits(unit,abilities.attack)==logical.dmgplus1,raw)
        assert(template.def+digits(unit,abilities.armor)/10==logical.def,raw)
    end
end
local guard=assert(monster.create_variant_unit(12,"N1MJ",0,0,270,{HP=100,dmgplus1=0,def=0}))
assert(guard.max==100 and guard.life==100)
assert(digits(guard,abilities.attackDecrease)==slk.N1M1.dmgplus1)
assert(digits(guard,abilities.armorDecrease)==slk.N1M1.def*10)
local create=j.CreateUnit
local rejected
j.CreateUnit=function(...)
    rejected=create(...)
    return rejected
end
local add=j.UnitAddAbility
j.UnitAddAbility=function() return false end
assert(monster.create_variant_unit(12,"N1MJ",0,0,270)==nil and rejected.removed)
j.CreateUnit,j.UnitAddAbility=create,add
assert(grid[10][9]==1242780 and grid[11][9]==1300200 and grid[20][9]==1816980)
local cards=c.roguelike
assert(#cards.commonIds==8)
for _,hero in ipairs({"H0B0","H0N0","H0W0"}) do assert(#cards.skillIdsByHero[hero]==8) end
assert(#cards.skillIdsByHero.H0E0==9)
local army=cards.skillRuntime.H0E0.A0E4
local wyrm=cards.effects.R_E_R_FROST_WYRM
assert(table.concat(army.summonCount,",")=="10,10")
assert(wyrm.hero=="H0E0" and wyrm.skill=="A0E4" and wyrm.modifierKey=="frost_wyrm_count_add")
assert(wyrm.maxLevel==3 and table.concat(wyrm.values,",")=="1,2,3")
assert(c.units[army.frostWyrmRawcode]._parent=="ufro" and c.units[army.frostWyrmRawcode].weapTp1=="missile")
for id,expected in pairs({ATTACK="100,220,360",HEALTH="800,1700,2700",ARMOR="50,100,150",MOVE="10,20,35",
    STR_GROWTH="20,40,60",AGI_GROWTH="20,40,60",INT_GROWTH="40,80,120",SKILL_DAMAGE="15,30,45"}) do
    assert(table.concat(cards.effects["R_C_"..id].values,",")==expected)
end
local count=0
for _,row in pairs(c.mystery_shop.stock) do
    if row.productKind=="box" then
        assert(row.price==({300,650,1350})[row.boxLevel] and c.items[row.itemRawcode].goldcost==row.price)
        count=count+1
    end
end
assert(count==12)
for _,v in ipairs({c.equipment.autoSkills.AUTO_THUNDER_PROC,c.equipment.passives.PASSIVE_ATTACK_PROC}) do
    assert(v.eventType=="on_attack_hit" and v.description:find("普攻命中",1,true),v.rawcode)
end
for _,v in pairs(c.equipment.levels) do assert(v.statMultiplierPercent==100) end
print("Stage balance OK: 760 variants, 1800 bosses + 1000 contracts, life projection / restore, cards, prices")
