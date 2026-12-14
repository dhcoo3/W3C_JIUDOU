# JiuDou xlik 工作目录

本目录是 JiuDou 的 xlik-jade 工作区。地图输入目录只有：

```text
projects/JiuDou/w3x
```

常用命令：

```text
tools\xlik.exe run JiuDou -l
tools\xlik.exe run JiuDou -l!
tools\xlik.exe run JiuDou -t!
tools\xlik.exe run JiuDou -d!
tools\xlik.exe run JiuDou -r!
```

### 直接编译时的原生界面资源

从本目录使用项目自带的 `tools\xlik.exe`。`-l!` 生成本地调试包，`-t!` 生成可独立运行的测试包。第一次验证新皮肤时请完整编译，带 `~` 的命令只复用上次缓存。

[项目资源声明](projects/JiuDou/assets/native_ui.lua) 在编译时读取 [原生界面清单](projects/JiuDou/assets/ui/native.json)，用 xlik 原有的 `assets_image` 和 `assets_model` 导入文件。直接执行 xlik 和通过 `runmap.bat` 构建使用同一套声明，不需要预复制或重新编译工具。普通 UIKit、英雄头像和技能图标仍由原有的 Lua 声明管理。

清单里 `from` 相对于项目的 `assets/ui`，`to` 是包内目标目录，`.` 表示地图根目录。xlik 默认以 `war3mapImage`、`war3mapModel` 为目录基准，声明用一级相对路径定位到同级目录。游戏内继续按 War3 的固定路径读图，例如 `UI\JiuDou\button.blp`。当前日志会打印 `[native-ui] 42 files`。xlik 可能对这类只由原生界面读取的别名提示“可能未曾使用”，请以实际包内校验为准。

在仓库根目录运行下面两条命令，检查实际地图包。独立包将路径中的 `_local` 换成 `_test`。

```powershell
Build\vendor\w3x2lni\bin\w3x2lni-lua.exe tools/check_console_skin.lua Build/.tmp/_local/JiuDou/pack.w3x
Build\vendor\w3x2lni\bin\w3x2lni-lua.exe tools/check_forest_ui.lua Build/.tmp/_local/JiuDou/pack.w3x
```

Excel 配置由工作区外的 `generate_lua_config.bat` 生成，旧工程基线保存在根目录 `legacy/Build` 和本目录 `legacy/`。

目录约定：`projects/JiuDou/scripts` 存放 JiuDou 的业务 Lua，当前业务模块位于
`scripts/globals/jiudou`，地图流程入口位于 `scripts/process`；
`projects/JiuDou/library` 仅用于项目级 xlik 扩展库。
