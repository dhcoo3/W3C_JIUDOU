# 九斗｜KK 云存档与局外成长接入方案

2026-12-12 · Warcraft III 1.27 / xlik

## D12 已接入候选地图

以 [D 版记录](../outputs/JiuDou-D-20261212/README.md) 和 [云存档适配层](../Build/projects/JiuDou/scripts/globals/jiudou/platform/archive.lua) 为准。每账号共用一个整数键，范围 0–20。房主根据最高连续通关关数选关，队员各自只在赢得下一关时前进一步。KK 自测键为 `JT1PVE`，正式键为 `JD1PVE`，候选包正式写入关闭。离线练习自由选关，读档失败时保护旧档，详细验收见 [实机验收](../outputs/JiuDou-D-20261212/实机验收.md)。

## 历史设计稿，保留供后续图鉴设计参考

下文的分英雄位图、八个键及局外奖励未启用。没有需要从该草案迁移的已部署存档。

**建议首版用 KK 的玩家服务器存档记录每位英雄通关过的难度。** 从记录计算首通、图鉴和英雄熟练度。四名英雄、普通和困难各十级，共需每人 8 个键。每位玩家每局最多改 1 个键，重复通关不写。继续保留当前选将和局内经济，先验证两局之间的进度能准确继承。

例如后羿第一次通关普通 3 级，下一局显示「普通 3 级已通关，熟练度 1/20」。普通 1、2 级仍未点亮。之后补过普通 1 级，熟练度变为 2/20。多人同局各记各的英雄，队伍胜利由现有胜负逻辑判定。

## 一、平台能提供什么

| 用途 | KK 接口或项目封装 | 九斗的用法 |
| --- | --- | --- |
| 个人跨局数据 | [读档](https://create.kkdzpt.com/kkapidoc/#/kkapi/DzAPI_Map_GetServerValue)、[写档](https://create.kkdzpt.com/kkapidoc/#/kkapi/DzAPI_Map_SaveServerValue) | 以玩家句柄和键读写。不同玩家共用同一份键表，键名不拼昵称、座位号或 UID。普通接口的键和值各按最多 63 位设计，方案仅用 ASCII。 |
| 开局检查 | [加载状态](https://create.kkdzpt.com/kkapidoc/#/kkapi/DzAPI_Map_GetPlayerServerValueSuccess) | 逐玩家检查加载错误码，数值 0 才继续读取。读取失败与空档分开处理。 |
| 多键提交 | [开始](https://create.kkdzpt.com/kkapidoc/#/kkapi/KKApiBeginBatchSaveArchive)、[添加](https://create.kkdzpt.com/kkapidoc/#/kkapi/KKApiAddBatchSaveArchive)、[结束](https://create.kkdzpt.com/kkapidoc/#/kkapi/KKApiEndBatchSaveArchive) | 后续有多个变更时按玩家独立提交。添加时普通键传 `false`。开始成功后，任意添加失败就用 `End(true)` 放弃，全部成功用 `End(false)` 提交。文档没有承诺多键同时落库。 |
| 防刷与排查 | [写入错误码](https://create.kkdzpt.com/kkapidoc/#/kkapi/Error_Server)、[限制余额](https://create.kkdzpt.com/kkapidoc/#/kkapi/KKApiGetServerValueLimitLeft) | 在开发者后台配置规则。查询天、周剩余额度需要额外授权，首版不依赖此能力。 |

个人进度用普通玩家存档即可。全局存档供多局共享公共状态，存档组用于同一开发者多张地图互通，房间展示和战绩上报只承担展示或统计。随机只读存档可在后续研究永久随机奖励时单独评估。参见[项目内 KKAPI 汇总](KKAPI接口汇总.md)。

## 二、首版键表和奖励规则

这是建议配置，尚未在 KK 后台创建。键格式为 `JD` + 版本 `1` + 模式 `N/H` + 两位固定英雄编号，无分隔符。英雄编号永久映射到下表，禁止按候选池顺序动态编号。旧编号停用后不复用。

| 角色 | 单位 ID | 普通（模式 1） | 困难（模式 2） |
| --- | --- | --- | --- |
| 孙悟空 | H0W0 | JD1N01 | JD1H01 |
| 后羿 | H0N0 | JD1N02 | JD1H02 |
| 牛魔王 | H0B0 | JD1N03 | JD1H03 |
| 阿尔萨斯 | H0E0 | JD1N04 | JD1H04 |

当前[难度菜单](../Build/projects/JiuDou/scripts/globals/jiudou/gameplay/runMode/dialog.lua#L114)允许直接选 1–10 级。每键用一个十进制整数表示十个难度的通关状态，每级占一位，范围为 `0–1023`。例如 `5 = 1 + 4` 表示已过 1 级和 3 级。下列示意函数只接收已校验的整数，返回要写入的完整十进制字符串。重复通关返回 `nil`，跳过写入。

```lua
local weights = { 1, 2, 4, 8, 16, 32, 64, 128, 256, 512 }
local function record_clear(old, level)
    local weight = weights[level]
    if math.floor(old / weight) % 2 == 1 then return nil end
    return string.format("%d", old + weight)
end
```

- **通关与解锁**　英雄首通看自己的位。账号首通看同模式同难度下四名英雄是否已有任意一名通过。图鉴和称号由记录推导，避免另存一份领取状态。单独打过高难度不会自动补齐低难度。
- **英雄养成**　每位英雄两个键中已点亮的位数之和就是熟练度，范围 0–20。首版可用于称号、图鉴或选将卡展示。若希望重复打同一关也有成长，第二期再按英雄增加独立累计经验键，配置每局和每日上限，专门验证重复结算及部分写入失败。
- **保留局内成长**　等级、金币、装备实例 UID、祝福、天灾能力和肉鸽选择随本局结束。首版不新增可消费货币，不让一次首通依赖多个键同时更新。

**后台配置注意**　先开通该地图的服务器存档，在测试环境配置并核对 8 个键、整数类型、只增规则和可用额度。若已绑定存档列表，键名必须匹配。首次通过 10 级会让该键增加 512，不能把位图的单局增量上限设成 1。只增规则只能限制数值回退，无法证明每一位都合法。若平台规则不适合该跨度，优先将首版缩减为每模式最高通关等级，界面也只承诺显示最高等级。

## 三、接到九斗的哪些位置

按[项目的 Lua 规则](lua代码规则.md#L124)，建议新增 `jiudou/platform/archive.lua` 封装原生调用，新增 `jiudou/gameplay/archive/` 管理键表、校验、会话和结算。使用 `JiuDou.publish` 与 `JiuDou.module` 注册和获取模块，业务层只读取已校验的档案。以下路径均相对于 [jiudou](../Build/projects/JiuDou/scripts/globals/jiudou/)。

| 时机 | 现有入口 | 建议改动 |
| --- | --- | --- |
| 模式选择前 | [runMode/main.lua · M.start](../Build/projects/JiuDou/scripts/globals/jiudou/gameplay/runMode/main.lua#L331) | 在 `dialog.show_root` 前准备档案，按固定玩家顺序、固定键序读取并缓存。先只展示个人进度，读取异常不阻断开局。 |
| 选择模式与英雄 | [runMode/main.lua · apply_selection](../Build/projects/JiuDou/scripts/globals/jiudou/gameplay/runMode/main.lua#L249)、[selectHero/main.lua · encode_init](../Build/projects/JiuDou/scripts/globals/jiudou/gameplay/selectHero/main.lua#L484) | 将来若限制难度，房主菜单与同步接收端使用同一规则。若限制英雄，首次抽取、刷新、接收候选、提交与最终创建都校验同一份可选集合。 |
| 建立对局 | [runMode/match.lua · start](../Build/projects/JiuDou/scripts/globals/jiudou/gameplay/runMode/match.lua#L303) | 在摘要保留 `category / modeId / level`，在 [snapshot](../Build/projects/JiuDou/scripts/globals/jiudou/gameplay/runMode/match.lua#L115) 的每位玩家行保留 `result.hero.rawcode`。当前行中的 `name` 是本地化英雄名。 |
| 统一裁决 | [runMode/match.lua · tick](../Build/projects/JiuDou/scripts/globals/jiudou/gameplay/runMode/match.lua#L372)、[finish](../Build/projects/JiuDou/scripts/globals/jiudou/gameplay/runMode/match.lua#L175) | 给胜利、团灭、超时和中止分别增加稳定结果码 `WIN / WIPE / TIMEOUT / ABORT`。沿用已有的重复结算保护。只在胜利时更新档案，不解析中文提示，不在单个 Boss 死亡时写档。 |
| 发起保存 | [core/60_procedure.lua · enter](../Build/projects/JiuDou/scripts/globals/jiudou/core/60_procedure.lua#L47) | 用常驻监听器处理 `procedure.enter` 的 `result`，从 `context.data` 读取完整快照。此时 [lifecycle.finish](../Build/projects/JiuDou/scripts/globals/jiudou/core/99_bootstrap.lua#L56) 已执行，随后可见退出框并暂停游戏。监听器及缓存须跨越战斗清理，提交不等计时器或退出点击。 |

**结算资格建议**　只处理正式 PVE 胜利、读档有效且仍在场的真人参战者。复活耗尽转为队内观战的参战者仍计团队胜利。平台观战、录像、AI、训练、调试、离场、房主中止和启动异常均不写正式档。按 `id = 0..11` 访问 `summary.players[id]` 并跳过空行，用 `jass.Player(id)` 取句柄。该表以 0 开始且可能缺号，`ipairs` 会漏掉房主。

**多人一致性**　首版档案不干预战斗。要让解锁影响玩法，先用两个账号验证各客户端对每个玩家的加载状态和数据一致，按统一事件确定本局可用权益。若存在差异，统一退回基础玩法并冻结受影响的写入。禁止本地 UI 回调直接发奖励，或接受客户端自报的完整档案。[当前英雄池](../Build/projects/JiuDou/scripts/globals/jiudou/gameplay/selectHero/data/hero_pool.lua#L7)仅四人，[选将配置](../Build/projects/JiuDou/scripts/globals/jiudou/gameplay/selectHero/data/config.lua#L14)每次三选一并可刷新一次。首版保留四人开放。将来若只剩三人可选，必须禁用无效刷新，少于三人还需调整抽取逻辑。

## 四、接口选择与防丢档

[九斗运行时](../Build/projects/JiuDou/scripts/globals/jiudou/core/00_namespace.lua#L4)的 `JiuDou.runtime.japi` 指向 `J.Japi` 原生表。[xlik 的全局 japi](../Build/library/japi/_japi.lua#L48)另有一层封装。建议按现有 `platform/` 风格在适配层检测原生函数，并对照本仓库实现调用。下表中的数字是 xlik 当前映射，接入前须在 KK 自测服核对。

| 操作 | 原生入口与编号 | 处理规则 |
| --- | --- | --- |
| 环境和身份 | `RequestExtraBooleanData` 的 [90 正常游戏](https://create.kkdzpt.com/kkapidoc/#/kkapi/KKApiIsGameMode)、[74 自测服](https://create.kkdzpt.com/kkapidoc/#/kkapi/DzAPI_Map_IsMapTest)、[55 真人](https://create.kkdzpt.com/kkapidoc/#/kkapi/DzAPI_Map_IsPlayer) | 正式写入另设发布开关。自测服用独立测试键，离线用内存数据。原生缺失或异常时关闭正式写入，避免把接口不可用误判成正式服。 |
| 加载和取值 | [Integer 6 和 String 5](../Build/library/japi/dz.lua#L2746) | 先查加载状态，再读字符串。只接受 `0–1023` 的规范十进制整数。只有在加载成功且实测明确了未创建键返回值时，才把缺键视为 0。载入时不回写默认值。 |
| 单键写入 | [Boolean 4](../Build/library/japi/dz.lua#L2742) | 参数依次为 `4, player, key, value, false, 0, 0, 0`。按已加载旧值计算新值，只提交发生变化的完整字符串。保留原生返回值供诊断。 |
| 后续多键写入 | [Boolean 102 / 103 / 104](../Build/library/japi/kk.lua#L363) | 固定键序，每名玩家独立开始和结束。任一步返回异常都记录阶段，不用部分成功的结果推断已发奖。 |

**避免直接复用便捷封装。** [ServerSaveValue 和 Roulette](../Build/library/japi/lk.lua#L842) 会给数值加 `N:` 前缀，按键名合并待写请求，并依赖计时器逐项执行。两名玩家都写 `JD1N02` 时可能只保留后一项。[ServerLoadValue](../Build/library/japi/lk.lua#L926) 将空字符串和加载失败都返回为 `nil`。底层 [DZ_Map_SaveServerValue](../Build/library/japi/dz.lua#L2742) 也未转交原生布尔值。

**故障时保留旧档。** 加载错误、格式损坏或未知编码时，该玩家本局只玩基础模式并提示「未能读取进度，本局不保存」。写入失败不循环重试，不清空原值。发出请求后最多提示「已提交」，下一局重新读取后才确认进度已保存。若实测快速退出会丢写入，先调整结算等待流程再开放正式奖励。不能用同局缓存回读代替跨局验证。

## 五、验证记录和上线条件

**本次已做的本地验证**

- 项目自带 Lua 5.4 执行 [tools/test_match.lua](../tools/test_match.lua) 通过。加内存监听后，13 次结算均在战斗清理之后、暂停之前收到结果事件。其中 5 次有 0 号玩家但 `#players == 0`，另有 3 次中止快照没有 0 号行。
- 加载 xlik 实际队列、数组与 JAPI 封装，模拟原生接口及定时器。两名玩家在同一轮写同名键只触发一次底层保存。分玩家调用批量接口时，模拟端分别收到两组 102、103、104。原生模拟返回成功时，单键便捷封装仍返回 `nil`。
- 对照当前英雄池检查 8 个键无冲突。遍历 1024 个旧值与 10 级，5120 种首次通关只增对应位，另外 5120 种保持原值。上述测试不涉及 KK 线上账号或真实存档。

**建议先做一个自测服案例**　开通独立测试键 `JT1N02`，用后羿普通 3 级胜利验证「缺键 → 4 → 退出重开仍为 4」。再次通关 3 级不写，补过 1 级变为 5。通过后再扩展到全部键。

| 自测服场景 | 必须观察到的结果 |
| --- | --- |
| 两个真人都用后羿，同场前已有不同进度 | 两端对每人读取结果一致，核实 KK 要求的调用端和提交次数。结算后换座重开，各自继承自己的记录，无漏写或串档。 |
| 新号、读档失败、错值、平台拒写 | 区分缺键与加载失败 1190。未开通 1750、数据不一致 1753、列表缺键 10322 或限频 1941 时，排查平台日志，不显示保存成功。 |
| 最高级首次通关、快速退出、重复回调 | 增量 512 可正常保存，退出重进仍有效。重复结算不二次发奖。若能同账号并行开局，验证旧快照不会覆盖新进度。 |
| 房主离开、队员提前离开、超时、团灭、训练、录像 | 中止局和非正式场景不写正式档。提前离场者无通关记录，其余在场玩家正常结算。 |

尚未确认九斗账号后台权限、实际键额度、缺键返回值、联机调用约定和退出前的落库时机。以上自测服结果是开放正式写入前的验收项。
