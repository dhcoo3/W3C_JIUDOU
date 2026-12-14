-- 由正式配置、变体索引、首领计算及原生投影器共同验证 20 关。
local globals = "Build/projects/JiuDou/scripts/globals/"
local function load(path) return dofile(globals .. path .. ".lua") end
local values = {}
local function yes() return true end
local j = {
    UNIT_STATE_MAX_LIFE="max", UNIT_STATE_LIFE="life",
    GetUnitState=function(u,field) return u[field] end,
    SetUnitState=function(u,field,v) u[field]=v end,
    UnitAddAbility=yes, UnitRemoveAbility=yes,
    SetUnitAbilityLevel=function(u,ability,level)
        u.max=u.max+assert(values[ability])*(level-1)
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
local variants, bosses, signed, seen=0,0,0,{}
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
            for _,field in ipairs({"HP","def","dmgplus1","dice1","sides1"}) do
                assert(slk[code][field]==u[field],code.." SLK mismatch "..field)
            end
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
assert(variants==760 and bosses==1800 and signed==1000)
assert(grid[10][9]==1242780 and grid[11][9]==1300200 and grid[20][9]==1816980)
local cards=c.roguelike
assert(#cards.commonIds==8)
for _,hero in ipairs({"H0B0","H0N0","H0E0","H0W0"}) do assert(#cards.skillIdsByHero[hero]==8) end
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
