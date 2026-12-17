--- 开局专精的附加卡。常规英雄技能与通用卡仍由 roguelike.xlsx 生成。
--- 每行依次是修正键、卡名、描述和各级累计值。单级金卡只触发一次机制变化。
local paths = {
    H0N0 = {
        {"万箭齐发", "A0N1", "侧箭爆破 · 分散清场", {"R_H_Q_TARGET", "R_H_W_PROJECTILE"},
            {"wing_power", "金羽", "两翼扇箭伤害提高 {value}%。", {15,30,45}},
            {"wing_width", "展翅", "两翼扇箭命中半径 +{value}。", {25,50,75}},
            {"fan_speed", "疾风", "贯日箭飞行速度提高 {value}%。", {15,30,45}},
            {"wing_burst", "金乌裂羽", "两翼扇箭各自首次命中时爆炸，对周围敌人造成半箭伤害。", {1}}},
        {"穿云追日", "A0N1", "直线回穿 · 往返引爆", {"R_H_Q_DAMAGE", "R_H_E_PROC_DAMAGE"},
            {"return_power", "回锋", "主箭回程伤害提高 {value}%。", {20,40,60}},
            {"return_width", "云廊", "主箭回程命中半径 +{value}。", {30,60,90}},
            {"return_speed", "逆风", "主箭回程速度提高 {value}%。", {25,50,75}},
            {"return_brand", "回日烙印", "主箭去程留印，原箭回穿同一目标时引爆，额外造成半箭范围伤害。", {1}}},
    },
    H0W0 = {
        {"震地", "A0W2", "落点重击 · 起跳震波", {"R_W_W_AREA","R_W_Q_AREA"},
            {"slam_power", "千钧", "突进落地伤害提高 {value}%。", {15,30,45}},
            {"slam_center", "定海", "距落点 180 内的敌人额外受到 {value}% 落地伤害。", {25,50,75}},
            {"slam_range", "腾云", "筋斗突进最大距离 +{value}。", {80,160,240}},
            {"slam_origin", "两界震", "起跳处也产生一次半伤震波。近距离突进可让两次震波重叠。", {1}}},
        {"追影", "A0W2", "落地分身 · 群猴合击", {"R_W_R_DURATION","R_W_R_COUNT"},
            {"clone_time", "留影", "突进分身持续时间 +{value} 秒。", {2,4,6}},
            {"clone_power", "灵猴", "猴群普攻追加伤害提高 {value}%。", {15,30,45}},
            {"clone_count", "猴阵", "突进额外召出 {value} 个分身。", {1,2,3}},
            {"clone_assist", "百影随行", "突进提前触发分身合击，最多 2 只。觉醒后改为最多 5 只。", {1}}},
    },
    H0B0 = {
        {"地裂", "A0B4", "群体反击 · 连环地震", {"R_B_R_AREA","R_B_Q_AREA"},
            {"rift_power", "撼地", "践踏反击伤害提高 {value}%。", {15,30,45}},
            {"rift_crowd", "围攻", "践踏命中至少 3 人时，追加 {value}% 伤害的震波。", {15,30,45}},
            {"rift_width", "裂谷", "践踏反击半径 +{value}。", {40,80,120}},
            {"rift_after", "余震不息", "每次反击命中后，原地在 0.5 秒和 1 秒后各震击一次，伤害各为 35%。", {1}}},
        {"蓄势", "A0B4", "交替重踏 · 主动蓄力", {"R_B_R_ECHO","R_B_W_DURATION"},
            {"heavy_power", "崩山", "蓄势重踏的倍率增加 {value} 个百分点。", {40,80,120}},
            {"heavy_width", "崩裂", "蓄势重踏半径 +{value}。", {60,120,180}},
            {"heavy_heal", "回元", "蓄势重踏命中时恢复 {value} 点生命。", {120,260,420}},
            {"heavy_prime", "战吼蓄势", "施放怒吼立即蓄势并解除践踏冷却。未消耗的蓄势不会叠加。", {1}}},
    },
    H0E0 = {
        {"极寒领域", "A0E2", "持续封场 · 冰心爆破", {"R_E_W_TORNADO","R_E_E_SPLASH"},
            {"storm_time", "长冬", "龙卷持续时间 +{value} 秒。", {1,2,3}},
            {"storm_power", "冻土", "龙卷每跳伤害提高 {value}%。", {12,24,36}},
            {"storm_width", "冻原", "龙卷半径 +{value}。", {30,60,90}},
            {"storm_core", "极地冰核", "主龙卷每 3 跳在内圈再爆发一次，造成两跳伤害。", {1}}},
        {"冰箭追猎", "A0E2", "追踪冰箭 · 提前齐射", {"R_E_W_BOLT","R_E_Q_BOUNCE"},
            {"bolt_power", "碎冰", "龙卷冰箭和觉醒冰爆伤害提高 {value}%。", {15,30,45}},
            {"bolt_range", "雪线", "冰箭射程和追击搜索范围 +{value}。", {120,240,360}},
            {"bolt_count", "霜簇", "主龙卷消散时追加 {value} 支追击冰箭。", {1,2,3}},
            {"bolt_open", "寒潮先至", "主龙卷出现时立即追射 3 支冰箭，消散时仍会追射。", {1}}},
    },
}
for hero, routes in pairs(JiuDou.module("gameplay.rogue.skills.trial_paths")) do
    paths[hero] = routes
end
local module = {paths = paths, effects = {}}
for hero, routes in pairs(paths) do
    for branch, path in ipairs(routes) do
        path.ids, path.focus = {}, {}
        for _, id in ipairs(path[4]) do path.focus[id] = true end
        for i = 5, #path do
            local key, name, desc, values = table.unpack(path[i])
            local id = "T_" .. key
            assert(not module.effects[id], id)
            if #values == 1 then path.rareName = name end
            path.ids[#path.ids+1] = id
            module.effects[id] = {
                effectId = id, hero = hero, skill = path[2], branch = branch,
                type = "Skill", operation = "add", name = name, description = desc,
                icon = (JiuDou.config.abilities and JiuDou.config.abilities[path[2]] or {}).Art
                    or "war3mapImage\\selectHero\\skills\\" .. path[2]:lower() .. ".blp",
                modifierKey = key, values = values, maxLevel = #values,
                rare = #values == 1, weight = #values == 1 and 24 or 100,
            }
        end
    end
end
function module.path(code, branch)
    return paths[code] and paths[code][branch]
end
JiuDou.publish("gameplay.rogue.talents", module)
return module
