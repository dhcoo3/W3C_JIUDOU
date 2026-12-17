--- 本文件由 generate_lua_config.ps1 自动生成，请勿手工修改。
--- 数据源来自 excelCfg 配置表；请修改 Excel 后重新执行生成工具。
---@class ExperienceSettings
---@field maxLevel integer 英雄最大等级
---@field initialExpBonusPercent integer 初始经验加成百分比
---@field maxExpBonusPercent integer 经验加成上限百分比
---@class ExperienceLevelConfig
---@field levelId string 等级配置 ID
---@field level integer 英雄等级
---@field requiredExp integer 升到下一级所需经验
---@class ExperienceConfig
---@field version integer 配置版本
---@field settings ExperienceSettings
---@field levels table<string, ExperienceLevelConfig> 等级配置
JiuDou = JiuDou or {}
JiuDou.config = JiuDou.config or {}
JiuDou.config.experience = {
    ["version"] = 1,
    ["settings"] = {
        ["maxLevel"] = 50,
        ["initialExpBonusPercent"] = 0,
        ["maxExpBonusPercent"] = 100,
    },
    ["levels"] = {
        ["1"] = {
            ["levelId"] = "LEVEL_1",
            ["level"] = 1,
            ["requiredExp"] = 100,
        },
        ["2"] = {
            ["levelId"] = "LEVEL_2",
            ["level"] = 2,
            ["requiredExp"] = 120,
        },
        ["3"] = {
            ["levelId"] = "LEVEL_3",
            ["level"] = 3,
            ["requiredExp"] = 140,
        },
        ["4"] = {
            ["levelId"] = "LEVEL_4",
            ["level"] = 4,
            ["requiredExp"] = 160,
        },
        ["5"] = {
            ["levelId"] = "LEVEL_5",
            ["level"] = 5,
            ["requiredExp"] = 190,
        },
        ["6"] = {
            ["levelId"] = "LEVEL_6",
            ["level"] = 6,
            ["requiredExp"] = 220,
        },
        ["7"] = {
            ["levelId"] = "LEVEL_7",
            ["level"] = 7,
            ["requiredExp"] = 250,
        },
        ["8"] = {
            ["levelId"] = "LEVEL_8",
            ["level"] = 8,
            ["requiredExp"] = 280,
        },
        ["9"] = {
            ["levelId"] = "LEVEL_9",
            ["level"] = 9,
            ["requiredExp"] = 320,
        },
        ["10"] = {
            ["levelId"] = "LEVEL_10",
            ["level"] = 10,
            ["requiredExp"] = 360,
        },
        ["11"] = {
            ["levelId"] = "LEVEL_11",
            ["level"] = 11,
            ["requiredExp"] = 400,
        },
        ["12"] = {
            ["levelId"] = "LEVEL_12",
            ["level"] = 12,
            ["requiredExp"] = 450,
        },
        ["13"] = {
            ["levelId"] = "LEVEL_13",
            ["level"] = 13,
            ["requiredExp"] = 500,
        },
        ["14"] = {
            ["levelId"] = "LEVEL_14",
            ["level"] = 14,
            ["requiredExp"] = 550,
        },
        ["15"] = {
            ["levelId"] = "LEVEL_15",
            ["level"] = 15,
            ["requiredExp"] = 600,
        },
        ["16"] = {
            ["levelId"] = "LEVEL_16",
            ["level"] = 16,
            ["requiredExp"] = 660,
        },
        ["17"] = {
            ["levelId"] = "LEVEL_17",
            ["level"] = 17,
            ["requiredExp"] = 720,
        },
        ["18"] = {
            ["levelId"] = "LEVEL_18",
            ["level"] = 18,
            ["requiredExp"] = 780,
        },
        ["19"] = {
            ["levelId"] = "LEVEL_19",
            ["level"] = 19,
            ["requiredExp"] = 840,
        },
        ["20"] = {
            ["levelId"] = "LEVEL_20",
            ["level"] = 20,
            ["requiredExp"] = 900,
        },
        ["21"] = {
            ["levelId"] = "LEVEL_21",
            ["level"] = 21,
            ["requiredExp"] = 970,
        },
        ["22"] = {
            ["levelId"] = "LEVEL_22",
            ["level"] = 22,
            ["requiredExp"] = 1040,
        },
        ["23"] = {
            ["levelId"] = "LEVEL_23",
            ["level"] = 23,
            ["requiredExp"] = 1110,
        },
        ["24"] = {
            ["levelId"] = "LEVEL_24",
            ["level"] = 24,
            ["requiredExp"] = 1180,
        },
        ["25"] = {
            ["levelId"] = "LEVEL_25",
            ["level"] = 25,
            ["requiredExp"] = 320,
        },
        ["26"] = {
            ["levelId"] = "LEVEL_26",
            ["level"] = 26,
            ["requiredExp"] = 320,
        },
        ["27"] = {
            ["levelId"] = "LEVEL_27",
            ["level"] = 27,
            ["requiredExp"] = 320,
        },
        ["28"] = {
            ["levelId"] = "LEVEL_28",
            ["level"] = 28,
            ["requiredExp"] = 320,
        },
        ["29"] = {
            ["levelId"] = "LEVEL_29",
            ["level"] = 29,
            ["requiredExp"] = 320,
        },
        ["30"] = {
            ["levelId"] = "LEVEL_30",
            ["level"] = 30,
            ["requiredExp"] = 320,
        },
        ["31"] = {
            ["levelId"] = "LEVEL_31",
            ["level"] = 31,
            ["requiredExp"] = 320,
        },
        ["32"] = {
            ["levelId"] = "LEVEL_32",
            ["level"] = 32,
            ["requiredExp"] = 320,
        },
        ["33"] = {
            ["levelId"] = "LEVEL_33",
            ["level"] = 33,
            ["requiredExp"] = 320,
        },
        ["34"] = {
            ["levelId"] = "LEVEL_34",
            ["level"] = 34,
            ["requiredExp"] = 320,
        },
        ["35"] = {
            ["levelId"] = "LEVEL_35",
            ["level"] = 35,
            ["requiredExp"] = 320,
        },
        ["36"] = {
            ["levelId"] = "LEVEL_36",
            ["level"] = 36,
            ["requiredExp"] = 320,
        },
        ["37"] = {
            ["levelId"] = "LEVEL_37",
            ["level"] = 37,
            ["requiredExp"] = 320,
        },
        ["38"] = {
            ["levelId"] = "LEVEL_38",
            ["level"] = 38,
            ["requiredExp"] = 320,
        },
        ["39"] = {
            ["levelId"] = "LEVEL_39",
            ["level"] = 39,
            ["requiredExp"] = 320,
        },
        ["40"] = {
            ["levelId"] = "LEVEL_40",
            ["level"] = 40,
            ["requiredExp"] = 320,
        },
        ["41"] = {
            ["levelId"] = "LEVEL_41",
            ["level"] = 41,
            ["requiredExp"] = 320,
        },
        ["42"] = {
            ["levelId"] = "LEVEL_42",
            ["level"] = 42,
            ["requiredExp"] = 320,
        },
        ["43"] = {
            ["levelId"] = "LEVEL_43",
            ["level"] = 43,
            ["requiredExp"] = 320,
        },
        ["44"] = {
            ["levelId"] = "LEVEL_44",
            ["level"] = 44,
            ["requiredExp"] = 320,
        },
        ["45"] = {
            ["levelId"] = "LEVEL_45",
            ["level"] = 45,
            ["requiredExp"] = 320,
        },
        ["46"] = {
            ["levelId"] = "LEVEL_46",
            ["level"] = 46,
            ["requiredExp"] = 320,
        },
        ["47"] = {
            ["levelId"] = "LEVEL_47",
            ["level"] = 47,
            ["requiredExp"] = 320,
        },
        ["48"] = {
            ["levelId"] = "LEVEL_48",
            ["level"] = 48,
            ["requiredExp"] = 320,
        },
        ["49"] = {
            ["levelId"] = "LEVEL_49",
            ["level"] = 49,
            ["requiredExp"] = 320,
        },
        ["50"] = {
            ["levelId"] = "LEVEL_50",
            ["level"] = 50,
            ["requiredExp"] = 0,
        },
    },
}
return JiuDou.config.experience
