# 九斗 KK 后台联测清单

2026-12-13 · 地图 213287 · 1.0.1

[联测包、图标、后台键值及验收用例](../outputs/JiuDou-KK-Test-1.0.1/README.md) · [版本管理](https://create.kkdzpt.com/map/213287/versions_mng)

## 实施状态

- [x] 保留大师级存档及原有两个 Key。仅自测服可写 `JT1PVE`，正式档 `JD1PVE` 只读。关闭 Key 列表会清空配置。
- [x] [服务器存档](https://create.kkdzpt.com/map/213287/archive/server) 已保存一个展示栏「最高通关」`JDCLEAR`。选择 PVE 后使用本局读回的进度上报。
- [x] [埋点管理](https://create.kkdzpt.com/map/213287/buriedpoint) 已逐项回读 12/50。按本人每局每键一次去重。
- [x] 选将界面已支持月卡额外免费次数和英雄刷新券确认。库存在平台背包，通关档不保存数量或到期时间。
- [x] 结算已接入胜负上报，继续保留游戏内结算。联测包通过本地验包及离线模拟。
- [x] [道具管理](https://create.kkdzpt.com/map/213287/props) 已创建并核对 2 件。英雄刷新券 `JDHERO0001` 按数量消耗，九斗月卡 `JDMONTH001` 按时间消耗。均未关联商品，未配销售周期。
- [x] 已更新自测包，未提审、未上架。KK 首次自测仍显示 1.0.0，重新进入必要配置已核对联测包 1.0.1 的文件大小 31.15 MB 和 MD5 `42C8A59305D7214601EE9998A8B82FE6`。[旧包备份](../outputs/KK-213287-before-1.0.1/1718EB003B00720D2C677E463EAE7454.w3x) 来自本地与原 KK 记录匹配的文件。
- [ ] 作者自测服实测存档、手动用券、双人同步、胜负战绩、房间展示和次日报表。本轮未启动游戏。

## 源码和验证入口

| 模块 | 文件 | 核对要点 |
| --- | --- | --- |
| 账号进度 | [archive.lua](../Build/projects/JiuDou/scripts/globals/jiudou/platform/archive.lua) | 先读档，多人快照一致才使用。胜利后本人未离场、击杀 9 个首领、顺序通关才提交。 |
| 背包与统计 | [kk.lua](../Build/projects/JiuDou/scripts/globals/jiudou/platform/kk.lua) | 月卡增量由 `settings.monthRefresh` 控制。原始请求 42 保留扣券布尔回执。请求 34 发事件，69 发 GameResultNoEnd。 |
| 联测面板 | [kk_panel.lua](../Build/projects/JiuDou/scripts/globals/jiudou/platform/kk_panel.lua) | 左上「KK 联测」可折叠。区分调用、服务器读回和实际报表。 |
| 开局选将 | [selectHero/main.lua](../Build/projects/JiuDou/scripts/globals/jiudou/gameplay/selectHero/main.lua) | 基础免费 1 次优先，有效月卡再加 1 次，之后每次用券单独确认。最后 3 秒不接受新用券请求。 |
| 离线回归 | [verify_pve.ps1](../tools/verify_pve.ps1) · [道具模拟](../tools/test_kk.lua) · [布局模拟](../tools/test_kk_layout.lua) | 不启动客户端。核查扣券归属、连点、回执延迟、加载错误、训练和正式环境隔离。 |

## 已保存的埋点

| KK 键 | 已保存名称 | 本局触发条件 |
| --- | --- | --- |
| `JDMODE` | 确认关卡 | 接受 PVE 选关 |
| `JDWUKONG` | 选择孙悟空 | 最终选定 H0W0 |
| `JDHOUYI` | 选择后羿 | 最终选定 H0N0 |
| `JDBULL` | 选择牛魔王 | 最终选定 H0B0 |
| `JDARTHAS` | 选择阿尔萨斯 | 最终选定 H0E0 |
| `JDSTART` | 正式开战 | 战斗初始化完成 |
| `JDROGUE` | 首次获得肉鸽强化 | 本人首次成功应用强化 |
| `JDSHOP` | 首次局内商店购买 | 本人首次发生 shop. 开头的局内金币扣减 |
| `JDBOSS` | 击杀首个首领 | 队伍首领击杀数首次达到 1 |
| `JDWIN` | 本关胜利 | 击杀 9 个首领并获胜 |
| `JDWIPE` | 全队阵亡 | 结算结果为 WIPE |
| `JDTIME` | 挑战超时 | 结算结果为 TIMEOUT |

## 联测注意事项

按 [KK 测试管理](https://create.kkdzpt.com/help/function_guide/测试管理) 和 [道具管理](https://create.kkdzpt.com/help/function_guide/道具管理) 的说明，开发者账号使用 `-maptest` 进入作者自测服，在自定义房间等待地图同步。开发者初始拥有该地图全部道具。未持有场景需另行核实，普通测试大厅的库存也需分别确认。

用 [背包加载](https://create.kkdzpt.com/kkapidoc/#/kkapi/DzAPI_Map_PlayerLoadedItems)、[月卡持有](https://create.kkdzpt.com/kkapidoc/#/kkapi/DzAPI_Map_HasMallItem)、[数量](https://create.kkdzpt.com/kkapidoc/#/kkapi/DzAPI_Map_GetMallItemCount) 和 [扣减回执](https://create.kkdzpt.com/kkapidoc/#/kkapi/DzAPI_Map_ConsumeMallItem) 分别核对库存。玩家确认用券后若回执丢失，先核实下局余额，避免重复消耗。双人房需由非房主实际确认，检查房主库存不变。

[房间数据](https://create.kkdzpt.com/kkapidoc/#/kkapi/DzAPI_Map_Stat_SetStat) 使用开局已读回的整数文本。[胜负战绩](https://create.kkdzpt.com/kkapidoc/#/kkapi/DzAPI_Map_GameResult_CommitGameResultNoEnd) 在存档处理后、暂停前上报。[埋点](https://create.kkdzpt.com/kkapidoc/#/kkapi/DzAPI_Map_Statistics) 只传次数 1。若同一人同一统计日开战两局、一胜一团灭，且无其他测试者，报表收录后预计 JDSTART 为 2 次、1 人，JDWIN 和 JDWIPE 各 1 次、1 人。自测服是否收录待验证。

## 同日调研记录

以下功能本轮未调整。

| 入口 | 当时页面显示 | 使用建议 |
| --- | --- | --- |
| [存档查询](https://create.kkdzpt.com/map/213287/dataquery) | 可按昵称加 # 数字查询基础档或只读随机档，查看时剩 20 次 | 未确认这里覆盖作者自测服，优先用下一局读档验收 |
| [数据中心](https://create.kkdzpt.com/map/213287/data/map/new) | 行为、留存、画像、来源、交易、商品、异常分析。行为页提示昨日数据最晚上午 11 点更新 | 有效局、时长、复玩率可看平台指标。自定义事件另看埋点管理，两个页面刷新时间不能混用 |
| [活动运营](https://create.kkdzpt.com/map/213287/panelactivity) | 地图会员未设置、黑曜 SVIP 未开通，可见玩家热评、预约、回流。[预约](https://create.kkdzpt.com/map/213287/panelactivity/prebook_acts) 显示 500、1000、2000、3000 四档，可配至六档，活动仍显示未设置 | 奖励规则和领取记录确定后再接，现有通关档不存领奖状态 |
| [存档扩展](https://create.kkdzpt.com/map/213287/archive)、[玩法运营](https://create.kkdzpt.com/map/213287/panelplay)、[地图设置](https://create.kkdzpt.com/map/213287/setting) | 防刷分、防刷装备、全局、只增、随机只读、普通匹配、结算页素材、地图公会和自定义排行榜当前显示灰色。地图设置提示上架后开放 | 暂不作为首轮依赖 |
