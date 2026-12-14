# 九斗 · 画质样板 V1

在项目根目录运行命令。默认交付目录为 `outputs/JiuDou-Visual-V1`。源码包以本项目的目录结构保存资源、工具、物编表和接入脚本，依赖现有工程及工具链。将源码包作为开发快照，合并前核对其他人的同期修改。

## 地图与离线演示

- `JiuDou-Visual-V1.w3x` 保留选将和随机出生等正常规则。普通对局没有强制将狼王移到第二区，原有正式存档写入开关仍关闭。
- `JiuDou-Visual-V1-Quicklook.w3x` 专用于单人观察，自动选后羿，抵达第二区后无敌，可自由移动。第 2、13、24 秒安排狼王、落锤和霜袭，第 35 秒触发进化选择，第 38 秒触发觉醒，第 41 秒提示结束。受移动和升级弹窗影响，建议留在首领附近。只在副本中禁用存档结算。
- `preview.html` 可断网打开，查看合成战斗、拖动模型、切换动作、逐帧播放以及雪地预览。特效采用 Birth、Stand、Death 序列。瞬发特效的主体动画在 Death 内，只有被持续持有的特效使用 Stand 作主要展示。
- 使用 `powershell -NoProfile -File tools/visual_v1/quicklook.ps1` 从正常地图生成带时间戳的独立副本。加 `-Stress` 改用项目的 LoadRun 压力场景。两个入口只生成文件。
- 使用 [Windows 沙盒后台测试方法](../../开发文档/Windows沙盒后台测试.md) 验证实机画面。项目根目录运行 `powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File tools\sandbox\verify_visual.ps1`，脚本仅在独立会话中运行快速观察副本，输出游戏截图与日志。不得操作宿主前台键鼠。
- 稳定环境另测正常对局、300 特殊怪帧率和双客户端同步。记录平台、客户端、分辨率、设备与帧率低点，核对读图、选将、预警、复活、退出重进。

## 资源制作

1. `Art/VisualV1` 的 .blend 保存骨骼与带时间标记的关键帧、UV、内嵌贴图。角色使用自主构建的分件网格和分区纹理，统一在 50 FPS 时间轴制作。主贴图 1024²，装备 512²，亮部由独立材质叠加。角色立绘、四技能母图与森林概念图由内置图像生成工具原创建立，提示词保存在 `prompts.json`。立绘与原生经典版网格的细节密度不同。
2. 需要重新生成时在 Blender 后台按顺序运行 `blender --background --factory-startup --python-exit-code 1 --python tools/visual_v1/build.py` 和同目录的 `grove.py`。会重建同名 .blend 和贴图，手工修订前先另存。MDX 由建模脚本同源写出，手改 .blend 后不会反向自动同步生成脚本。
3. 使用 `node tools/visual_v1/effects.cjs` 生成特效和图集。狼影从狼王扑击的骨骼姿势提取。使用 `node tools/visual_v1/ui.cjs` 生成 UI 的 BLP1。工具使用现有 `.codex_tmp/node_modules` 中的 sharp、@napi-rs/canvas 和 Node 24。
4. `python -X utf8 tools/visual_v1/stage.py --promote` 在独立目录给每个 New 模型建图、解包和比对依赖。建图使用空的 offline 目录作为 WE 路径，xlik 在完成后尝试调用这个不存在的文件会记录错误。只有实际回读字节匹配才进入正式目录。不会启动编辑器或游戏。旧预览命中时仍会比较源文件及贴图。
5. `python -X utf8 tools/visual_v1/terrain.py` 读改造前的地图备份重建第二区。默认备份位于 `.codex_tmp/war3-model-import-visual-v1/before`，也可传同结构的备份根目录。需保留原始 w3e、shd、doo、wpm、w3r。
6. `runmap.bat -t!` 从 Excel 统一生成数据并静态打包。成品位于 `Build/.tmp/_test/JiuDou/pack.w3x`。将正常地图复制到交付目录后运行 `tools/verify_pve.ps1 -Map outputs/JiuDou-Visual-V1/JiuDou-Visual-V1.w3x -LogDirectory outputs/JiuDou-Visual-V1/logs`。用项目内 w3x2lni-lua.exe 执行 `tools/visual_v1/check_qa.lua` 校验指定名称的两份成品。
7. 依次用 Node 执行本目录下的 proof.cjs、scene.cjs、viewer.cjs、smoke.cjs。需要 New 中的原版 jd_ 冰雷预警素材、jd_fx_atlas.blp 及 terrain.json。最后用 `python -X utf8 tools/visual_v1/bundle.py` 从原始备份和当前文件生成源包、分项回退包及资源清单。

## 回退

`VisualV1-Rollback.zip` 按功能分目录，内部路径从工程根目录开始。先在单独副本中对照 after.sha256 确认文件未继续修改。若已修改，仅合并相关差异。以下各项都是恢复源文件后重新打包，原始版本的 UI 文件在 Actors 内保留。备份校验清单 before.sha256 覆盖开始工作前的更大范围，压缩包只附本次改动涉及的文件。

- 恢复角色时合并 Actors，含物编、普攻投射物引用、立绘、图标。若继续使用新版特效，同时合并 NativeAnimation，避免用新动作索引控制旧模型。
- 恢复特效时合并 Effects，含场地特效别名、后羿技能、觉醒、天灾、Q 载体配置生成器与对应测试。若同时恢复角色，无需 NativeAnimation。
- 恢复第二区时合并 Forest，含原地表、原阴影与未挂载新装饰的冒险入口。forest.lua 可保留为未调用文件。
- 任一部分回退时先保留新增资源声明，避免其他部分缺失素材。若要全部还原，再合并 Shared，停用新增的 forest.lua 和 opening_visual.lua，保留 New 及美术源档作归档。回退后用原始版本的验收条件；V1 的完整验收会要求全部 47 件新版资源。
