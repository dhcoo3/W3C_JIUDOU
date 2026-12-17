-- Display metadata shared by TAB and the six-slot War3 GM panel.
local M={}
local extraGroups={
    {"成长属性",{
        {attributeId="level",name="等级"},
        {attributeId="experience",name="经验"},
        {attributeId="experience_bonus_percent",name="经验加成",displayFormat="percent"},
    }},
    {"经济属性",{
        {attributeId="gold_drop_bonus_percent",name="金币掉落加成",displayFormat="percent"},
        {attributeId="special_spawn_bonus_percent",name="特殊怪生成概率加成",displayFormat="percent"},
        {attributeId="normal_monster_spawn",name="普通怪召唤"},
        {attributeId="elite_monster_spawn",name="精英怪召唤"},
    }},
}
local extras={}
for _,group in ipairs(extraGroups) do
    for _,row in ipairs(group[2]) do
        row.group=group[1]
        extras[row.attributeId]=row
    end
end

function M.label(id)
    local row=JiuDou.config.attributes.attributes[id] or extras[id]
    return assert(row,"Missing TAB attribute "..id).name
end

function M.configured()
    local rows={}
    for _,row in pairs(JiuDou.config.attributes.attributes) do rows[#rows+1]=row end
    table.sort(rows,function(left,right)
        if left.displayOrder~=right.displayOrder then return left.displayOrder<right.displayOrder end
        return left.attributeId<right.attributeId
    end)
    return rows
end

function M.comparison_rows()
    local configured=M.configured()
    local rows={}
    local function add_group(name)
        for _,row in ipairs(configured) do
            if row.group==name then rows[#rows+1]=row end
        end
    end
    add_group("战斗属性")
    add_group("主属性")
    for _,row in ipairs(extraGroups[1][2]) do rows[#rows+1]=row end
    local economy=extraGroups[2][2]
    rows[#rows+1]=economy[1]
    add_group("经济属性")
    for i=2,#economy do rows[#rows+1]=economy[i] end
    return rows
end

function M.contribution(attrs,id)
    if id=="primary_total" then return (attrs.strength or 0)+(attrs.agility or 0)+(attrs.intelligence or 0) end
    return attrs[id] or 0
end

function M.value(row,amount)
    if amount==0 then return "—" end
    local suffix=row.attributeId=="mana_regen" and " 点/秒" or row.displayFormat=="percent" and "%" or ""
    return amount..suffix
end

return M
