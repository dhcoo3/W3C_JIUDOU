# 《九斗》Windows 沙盒后台测试

需要 War3 实机结果时，使用独立 Windows Sandbox 会话。宿主仅发脚本命令、读取结果。**禁止切换宿主桌面、激活宿主游戏、接管键盘鼠标、注入键鼠或借用剪贴板。** 视觉结论必须附沙盒内的游戏截图。自动脚本跑完只能判定流程走通。

## 运行前

- 从仓库根目录执行。使用本机 Windows PowerShell 5.1 和 Windows Sandbox CLI。通过 `wsb list --raw` 确认没有其他会话。若已有会话，保留它并稍后测试。后台会话无法启动时，记录错误并保留离线结果，不在宿主直接运行 Warcraft III 或 KKWE。
- 准备专用的只读运行目录。当前为 `.codex_tmp\pve-c\stage`，包含 `War3\war3.exe`、`War3\Game.dll`、`KKWE\bin\YDWEConfig.exe` 及其运行依赖。不要在此目录保存账号、存档或旧的 `Logs\RunVisual*.txt`。本机目录不随 Git 提交，可用 `-Stage` 指定已有的等价目录。
- 只运行禁用进度结算的单人 QA 副本。先核对来源和哈希。保留原包，不在源地图里写入自动选将、时间推进或调试命令。本入口默认检查 Visual 路线，其他路线需要相应的日志判定。
- 宿主有过异常重启记录，优先一次一个短场景。沙盒异常、系统异常或资源不足时停止，保存已有日志。不要自动切换到前台或循环重启。

## 复测命令

在项目根目录运行以下命令。第一条只准备文件，第二条执行完整后台测试，两者使用不同的运行编号。

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File tools\sandbox\verify_visual.ps1 -PrepareOnly
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File tools\sandbox\verify_visual.ps1
```

默认输入为 `outputs\JiuDou-Visual-V1\JiuDou-Visual-V1-Quicklook.w3x`。要检查改动后的新包，先用项目原有流程构建正常地图，再用以下命令生成测试副本。把生成器输出的实际文件路径传给 `-Map`。

```powershell
$base = 'outputs\JiuDou-Visual-V1\JiuDou-Visual-V1.w3x'
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File tools\verify_pve.ps1 -Map $base
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File tools\visual_v1\quicklook.ps1 -Map $base
```

`quicklook.ps1` 在 `.codex_tmp/opening-tests` 生成 `Visual<时间戳>.w3x`，并复制到源地图同目录。命令示例中的路径应换成本次生成器实际输出，避免复用其他人的同名地图。

```powershell
$qa = 'outputs\JiuDou-Visual-V1\JiuDou-Visual-V1-Quicklook.w3x'
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File tools\sandbox\verify_visual.ps1 -Map $qa
```

## 检查原生界面和选将

将上一步生成的 Visual 副本传给 `-Map`，加 `-UiProbe`。该选项只修改本次专用输入目录内的 QA 副本。测试会先打开原生模式选择框，自动进入普通第 1 关，展示 6 秒选将界面，再让后羿打开和收起属性面板。原生弹框在单人模式可能暂停游戏计时，因此按渲染帧关闭。测试不会模拟点击或使用键盘。

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File tools\sandbox\verify_visual.ps1 -Map $qa -UiProbe -PrepareOnly
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File tools\sandbox\verify_visual.ps1 -Map $qa -UiProbe
```

在 `game.log` 中核对 `UI_SAMPLE mode`、`select`、`attributes`、`battle` 四个检查点。查看 p0 中的菜单背景、三张英雄卡和技能边框，再看 p1 的属性标题、左上信息条和上下栏。用 p2 补查面板收起后的战斗。脚本通过后仍需检查截图。各类 Probe 每次只选一项。

## 后羿和狼王动作专项

在仓库根目录运行以下命令。只想检查临时包时，在末尾加 `-PrepareOnly`。每轮只选一种专项，保留其他正在运行的沙盒。

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File tools\sandbox\verify_visual.ps1 -ActorProbe
```

[准备脚本](../tools/sandbox/actor_probe.lua) 验证禁结算前缀，只在本次临时副本替换 `qa.lua` 中的演出段。[角色场景](../tools/sandbox/actor_scene.lua) 使用近景镜头，在第二片区隐藏并暂停附近无关敌人，给后羿学习一级 Q。英雄无敌，普通攻击与 Q 测试期间暂时固定受击目标，随后恢复狼王行动。镜头和无怪条件只用于定位问题，标准距离及怪群遮挡另看默认路线。

| 分段 | 游戏时钟 | 检查证据 |
|---|---|---|
| p1 | 0–1.5 秒 | 后羿原生移动指令，查看腿、髋、发束和飘带 |
| p2 | 1.5–4 秒 | 指定攻击狼王，按 `ATTACK_START` 前后连续截图对照。该事件只表示起手 |
| p3 | 4–6 秒 | 发出 `shockwave` 点目标命令，同时要求收到 A0N1 的 `Q_EFFECT`。查看生效前、箭离手、身体收势三段 |
| p4 | 6–10.5 秒 | 狼王移动，核对 `MOVE_X`、`STRIDE` 和 `MOVED_X`，随后通过项目的 `boss_spawn` 播放登场 |
| p5 | 10.5–15 秒 | 查看 `ZONE_true` 到 `ZONE_false` 的时间与坐标，核对低伏、预警消退、扑击和狼影 |
| p6 | 15 秒 | 检查 `ACTOR_DONE`、`DONE` 和宿主 `SCRIPT PASS`，确认本轮会话已关闭 |

来宾记录每个事件的游戏时钟和日志首次被读到的截图序号，后者可能晚于画面。取证时向前、向后各看数帧。进入角色场景后，抓图间隔中的等待由 125 毫秒缩至 25 毫秒，另需加上采集、编码、磁盘及同步时间。不能用截图序号相减测帧率或证明 200 毫秒释放精度。狼王由测试场景创建，本轮没有完整刷怪槽 AI、真实追击中断和多人同步覆盖。

### 角色专项实测记录

2026 年 12 月 12 日，War3 1.27.0.52240，普通 1，种子 328732123。两次均由宿主脚本回收本次创建的断网会话。中途有其他沙盒占用时，入口在连接前退出，待空闲后再补测。未运行的准备目录不计入结果。

| 会话 | 结果与截图 |
|---|---|
| [b171d161f003](../outputs/Visual-Sandbox/b171d161f003/guest.log) | 脚本通过，136 张截图。两次普攻、一次真实 Q 生效。[移动及普攻](../outputs/JiuDou-Visual-V1/Review/Attack01.png)、[Q 连续图](../outputs/JiuDou-Visual-V1/Review/Cast01.png)、[冲锋连续图](../outputs/JiuDou-Visual-V1/Review/Charge01.png)。首轮狼王受击后跑出镜头，不能单凭移动指令评价步态。 |
| [9b22485b0c3e](../outputs/Visual-Sandbox/9b22485b0c3e/guest.log) | 调整受击和移动分段后，脚本通过，143 张截图。[地图事件](../outputs/Visual-Sandbox/9b22485b0c3e/game.log)记录三次攻击起手，4.300 秒 Q 生效，6–7 秒狼王横坐标由 −48 变到 −304，11.50–13.25 秒出现冲锋预警。[步态八帧](../outputs/JiuDou-Visual-V1/Review/Stride.png) · [战斗六帧](../outputs/JiuDou-Visual-V1/Review/Sandbox.png) |

**角色美术验收未通过。** 两轮都能辨出展翼和狼魂，角色本身的收势和低伏承重仍有问题。见[模型对抗审查](后羿与啸月狼王模型对抗审查.md)与[可拖动的动作复核页](../outputs/JiuDou-Visual-V1/Review/Review.html)。下方默认路线的 p1–p6 时间表不适用于本专项。

## 单独检查特效

当怪群挡住命中特效时，加 `-EffectProbe`。此命令只修改本次输入目录内的临时 QA 副本，原始文件哈希与探针副本哈希分开核对。

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File tools\sandbox\verify_visual.ps1 -EffectProbe
```

[探针脚本](../tools/sandbox/effect_probe.lua) 在第二区固定位置每 4 秒切换一个模型，连续播放三次。依次为落雷、冰晶、金乌展翼、弹射光轨、灼痕引爆、九曜末击、觉醒、回穿闪光、狼影。用 `guest.log` 的 FX_SAMPLE 和起始帧定位。此项只检查资源渲染，不证明实际技能伤害、弹道或触发次数。

## 命令与隔离边界

1. [宿主调度](../tools/sandbox/verify_visual.ps1) 生成唯一运行目录，复制测试地图和两个来宾脚本，保存 SHA-256。每个沙盒配置为 4096 MiB，关闭网络、剪贴板、音视频输入与 vGPU。运行环境和输入目录只读，只有本轮结果目录可写。
2. `wsb start` 创建新实例。[后台显示会话](../tools/sandbox/SandboxDesktop.cs) 把 `wsb connect` 放到未激活的独立桌面，供 OpenGL 渲染。脚本没有切换桌面，也不会向游戏发送键鼠消息。
3. [登录检查](../tools/sandbox/ready.ps1) 确认来宾账户后，宿主发送下列命令。调度脚本已经执行这一步，手动重复发送会导致多开。

```powershell
wsb exec --id $session --run-as ExistingLogin --command 'powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy RemoteSigned -File C:\JDInput\guest.ps1' --raw
```

4. [来宾执行器](../tools/sandbox/guest.ps1) 只允许在 WDAGUtilityAccount 和指定来宾目录下运行。它在沙盒内部复制 War3 与 KKWE，核对地图哈希，调用 KKWE 的 `-launchwar3 -loadfile`，使用窗口、后台不停顿、无声和 OpenGL 模式。注册表与配置调整仅发生在来宾内部。
5. [副本生成器](../tools/build_opening_test.lua) 写入 `qa.lua`，[场景脚本](../tools/opening_visual.lua) 调用选将、首领、进化等接口，按 PVE 时钟发出 `JD_Evo` 同步命令。新增测试优先直接调用业务接口、原生单位命令或项目同步事件，通过 `JDTestLog` 输出可判定的开始、检查点和完成行。
6. 来宾按启动器返回的 PID 和路径定位游戏，只截取其客户区。运行时约每 125 毫秒尝试截一张，实际间隔包含编码和写盘。宿主在 `finally` 中只关闭本次启动的沙盒。意外中断时，先将 `wsb list --raw` 的 ID 与该轮 `.codex_tmp/visual-sandbox/<运行编号>/start.log` 核对，确认一致再用 `wsb stop --id <本轮ID>` 清理。

## 判定与证据

`outputs/Visual-Sandbox/<运行编号>/` 保存当轮证据。以控制台输出的 RUN 编号为准。读取 `guest.log` 的版本、哈希、进程、阶段起始帧，结合 `game.log` 的 BOOT、种子、VISUAL 顺序和错误记录定位截图。`result.txt` 为 DONE 且宿主返回 SCRIPT PASS 后，再检查下列画面。各场景按日志分段，不能用文件名推断精确游戏时间。

| 截图前缀 | 参考游戏时间 | 检查项 |
|---|---|---|
| p0 | 加载至进入对局 | 加载、黑屏或异常弹窗。快速副本跳过自定义加载界面和手动选将 |
| p1 | 0–2 秒 | 后羿本体、头像、图标、小地图、地表和装饰 |
| p2 | 2–13 秒 | 狼王登场、低伏、六段冲锋方向、狼魂残影及收尾 |
| p3 | 13–24 秒 | 圆形预警与紫白落雷，留意密集怪群遮蔽 |
| p4 | 24–38 秒 | 霜圈、三次冰晶和消散，35 秒后开始进化 |
| p5、p6 | 38–41 秒 | 九曜、觉醒余光、结束提示与最终状态 |

短促特效至少对照预警、命中和消散三帧。记录白模、黑块、方形贴片、遮挡及漏帧。截图未捕获的瞬间标为待核，不依据单张图片推断命中次数或完整动画。脚本未覆盖的手动选将、技能全分支、KK 存取、多人同步与帧率需要单独验证。关闭 vGPU 的沙盒截图速度不能作为实际 FPS。

## 画质样板实测记录

2026-12-12，War3 1.27.0.52240，KKWE，OpenGL 窗口模式。测试均在断网 Windows 沙盒内完成，使用普通 1、后羿、固定种子 328732123。截图来自来宾游戏客户区，链接指向原始 JPEG。宿主没有启动游戏或编辑器，没有发送键鼠操作。

| 轮次 | 脚本结果与视觉结论 |
|---|---|
| [首轮日志](../outputs/Visual-Sandbox/12e5a10b3ae8/game.log) | 跑完 41 秒，189 张截图。[开局](../outputs/Visual-Sandbox/12e5a10b3ae8/p1-0032.jpg)左下角小地图全黑。[冲锋预警](../outputs/Visual-Sandbox/12e5a10b3ae8/p2-0062.jpg)和[移动狼影](../outputs/Visual-Sandbox/12e5a10b3ae8/p2-0068.jpg)可见。[冰晶](../outputs/Visual-Sandbox/12e5a10b3ae8/p4-0162.jpg)与[觉醒](../outputs/Visual-Sandbox/12e5a10b3ae8/p5-0187.jpg)出现明显的方形底色。流程通过，画面未通过。 |
| [隔离对照日志](../outputs/Visual-Sandbox/a3278d5bd8b4/game.log) | 114 张截图。对照包仅改两个特效图集的 BLP1 透明类型标记，补入工程已有的小地图。其余 430 个清单文件逐字节相同。[左下角小地图](../outputs/Visual-Sandbox/a3278d5bd8b4/p1-0033.jpg)已显示，[冰晶](../outputs/Visual-Sandbox/a3278d5bd8b4/p4-0097.jpg)和[九日凌空](../outputs/Visual-Sandbox/a3278d5bd8b4/p5-0109.jpg)未见原先的方形色块。 |

**复测要点**　`jdv_flare.blp`、`jdv_prism.blp` 使用调色板压缩、8 位透明平面和类型 3。之前离线预览读取了透明数据，却未核对类型字段，未能检出类型 5 的方形底色。新检查同时约束两者。小地图必须在 MPQ 根目录含 `war3mapMap.blp`，仅有 `war3map.mmp` 标记文件不足以通过验收。

### 最终版复测

[正常地图](../outputs/JiuDou-Visual-V1/JiuDou-Visual-V1.w3x)通过静态验包和 19 项离线回归。[最终快速观察副本](../outputs/JiuDou-Visual-V1/JiuDou-Visual-V1-Quicklook.w3x)在沙盒内实际运行。两份成品的 63 个美术文件一致，单位、技能、地形、通行数据及区域一致。副本的 SHA-256 为 `06E46E11CD3C42B5143DA6FEB34FF38DF65B404DFD01580E7FD6B6201974C1FE`。

[会话 0c7e1f0513f1](../outputs/Visual-Sandbox/0c7e1f0513f1/guest.log)回传 209 张截图，[地图日志](../outputs/Visual-Sandbox/0c7e1f0513f1/game.log)六个阶段齐全，无脚本报错。该会话已经关闭。

| 阶段 | 截图与结论 |
|---|---|
| 开局 | [后羿、动态头像与小地图](../outputs/Visual-Sandbox/0c7e1f0513f1/p1-0031.jpg)可见 |
| 狼王 | [登场](../outputs/Visual-Sandbox/0c7e1f0513f1/p2-0037.jpg) · [本体](../outputs/Visual-Sandbox/0c7e1f0513f1/p2-0040.jpg) · [方向预警](../outputs/Visual-Sandbox/0c7e1f0513f1/p2-0058.jpg) · [扑击狼影](../outputs/Visual-Sandbox/0c7e1f0513f1/p2-0065.jpg) |
| 雷 | [圆形预警](../outputs/Visual-Sandbox/0c7e1f0513f1/p3-0109.jpg)可见，密集怪群遮挡[雷击中心](../outputs/Visual-Sandbox/0c7e1f0513f1/p3-0114.jpg)，该镜头无法确认完整电弧 |
| 冰 | [预警](../outputs/Visual-Sandbox/0c7e1f0513f1/p4-0156.jpg) · [第一跳](../outputs/Visual-Sandbox/0c7e1f0513f1/p4-0163.jpg) · [第二跳](../outputs/Visual-Sandbox/0c7e1f0513f1/p4-0168.jpg) · [第三跳](../outputs/Visual-Sandbox/0c7e1f0513f1/p4-0173.jpg)。冰晶不再带方形底色 |
| 觉醒 | [九日凌空](../outputs/Visual-Sandbox/0c7e1f0513f1/p5-0200.jpg) · [余光](../outputs/Visual-Sandbox/0c7e1f0513f1/p5-0203.jpg) · [结束](../outputs/Visual-Sandbox/0c7e1f0513f1/p6-0214.jpg)。未见原有橙色方块 |

### 空地复核

[会话 0629f1320b30](../outputs/Visual-Sandbox/0629f1320b30/guest.log)产生 202 张客户区截图。[日志](../outputs/Visual-Sandbox/0629f1320b30/game.log)记录了 9 组 FX_SAMPLE。本次只向临时副本的 qa.lua 追加独立演出，成品哈希保持不变。

| 资源 | 单独播放截图 |
|---|---|
| 天灾 | [幽冥落锤](../outputs/Visual-Sandbox/0629f1320b30/p1-0039.jpg) · [冰晶](../outputs/Visual-Sandbox/0629f1320b30/p2-0058.jpg) · [狼魂](../outputs/Visual-Sandbox/0629f1320b30/p4-0182.jpg) |
| 后羿 | [Q 展翼](../outputs/Visual-Sandbox/0629f1320b30/p2-0075.jpg) · [W 短轨迹](../outputs/Visual-Sandbox/0629f1320b30/p3-0090.jpg) · [E 引爆](../outputs/Visual-Sandbox/0629f1320b30/p3-0107.jpg) · [R 末击](../outputs/Visual-Sandbox/0629f1320b30/p3-0125.jpg) |
| 进化与觉醒 | [回穿闪光](../outputs/Visual-Sandbox/0629f1320b30/p4-0165.jpg) · [觉醒纹样](../outputs/Visual-Sandbox/0629f1320b30/p4-0147.jpg) |

空地能看清雷电分叉，密集怪群仍可能盖住英雄、落雷中心和部分预警线。W 短轨迹与回穿闪光在默认视角下较细，单次瞬发容易漏帧。后续画质验收需在相同镜头下复查密集交战的可读性。四次沙盒运行均已结束，本轮共保留 714 张原始截图。

