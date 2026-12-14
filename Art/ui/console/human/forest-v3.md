# 九斗 · 森林遗迹原生界面

上下栏沿用游戏自带的布局、点击位置、文字和昼夜模型。深青石、旧铜收边和树根集中在外框，物品、命令和属性保留原位。皮肤只随地图加载。

## 素材与位置

[第一张原画](source/forest-ruins-v3.png) 采用项目的 [第二版轮廓](source/HumanUITiles-forest-v2-preview.png) 作为布局参照。另一个参考是本轮森林遗迹概念图，取其木根、石料和青晶材质。[材质原画](source/forest-materials-v3.png) 提供无背包遮板、深色内容面和按钮铜面。下列文件已按原生控件的位置校准。

| 可编辑源图 | 游戏读取路径 | 用途 |
|---|---|---|
| [1600 × 512 总图](source/HumanUITiles-forest-v3.png) | `UI\Console\Human\HumanUITile01.blp` 至 `HumanUITile04.blp` | 横向切成 512、512、512、64 像素宽的四片，均高 512 |
| [时钟](source/HumanUITile-TimeIndicatorFrame-forest-v3.png) | `UI\Console\Human\HumanUITile-TimeIndicatorFrame.blp` | 256 × 128，仅替换时钟外框 |
| [菜单](source/human-console-buttonstates2-forest-v3.png) | `UI\Widgets\Console\Human\human-console-buttonstates2.blp` | 256 × 256，四种状态分别从第 0、64、128、192 行开始，各用 170 × 44 |
| [无背包遮板](source/HumanUITile-InventoryCover-forest-v3.png) | `UI\Console\Human\HumanUITile-InventoryCover.blp` | 256 × 512，未携带物品栏的单位使用 |

## 构建与检查

七张 BLP1 调色板贴图带有 8 位 Alpha 和完整缩放层，保存在 [原生皮肤资源目录](../../../../Build/projects/JiuDou/assets/ui/console/)。[地图皮肤表](../../../../Build/projects/JiuDou/w3x/map/war3mapSkin.txt) 绑定控制台路径。[构建脚本](../../../../tools/stage_loading.ps1) 同时暂存载入图与上下栏资源。无需改动 Warcraft III 安装目录。在仓库根目录执行下列命令可打包并检查。

```powershell
.\runmap.bat -t!
.\Build\vendor\w3x2lni\bin\w3x2lni-lua.exe tools/check_console_skin.lua Build/.tmp/_test/JiuDou/pack.w3x
```

离线检查覆盖归档字节、贴图尺寸、透明通道、缩放层、时钟开孔、小地图、头像、血蓝条及 12 格命令按钮。实机仍需检查切换昼夜、菜单悬停和按下、英雄与无背包单位切换、技能冷却和快捷键。战斗目标、奇遇和其他自定义界面没有随本次换肤修改。

## 原画生成记录

两张原画均使用内置 ImageGen 生成。主图使用透明背景，材质图使用不透明背景。游戏内文字由引擎绘制。

### 主图

```text
Create a production quality new painted texture atlas for a PC real-time strategy HUD, no screenshot. Image 1 is this project's own texture template, a 1600x512 wide image. REPAINT it in place. Follow image 1's proportions, cutout positions, sizes, margins and silhouette as precisely as possible, fixing the unfinished solid-black missing right edge by continuing the trim to the far right. Image 2 is only a material and rendering style reference, not a layout reference; DO NOT include the character, game world, menus or letters of image 2. New art for the "ancient woodland sanctuary" console.
Keep the composition ultra-wide aspect ratio 3 to 1, orthographic straight on, all the way to each image edge WITHOUT ANY extra margin. ONLY TWO HORIZONTAL STRIPS of realistic fantasy game UI. Top strip flush at the very top, less than 10 percent of total height with four VERY thin long empty rectangular button wells to the left, centered small round jewel socket in a carved arch, four more empty long resource wells to the right. Bottom strip all the way across flush to the bottom with raised shoulders on the outer left and right and lower carved central lintel, must align to the original template! Preserve the big clear area of fully TRANSPARENT background between the strips. Do not fill in transparent space. In bottom strip from left to right: a big plain square black minimap well, narrow column of 5 small empty square sockets, an arched portrait opening with two thin status rows at its foot, a very wide empty black central text field with a low horizontal intricately carved top lintel, an inventory of exactly TWO columns by THREE rows, then a large grid of exactly FOUR columns by THREE rows for commands, clear, evenly spaced neat empty dark slots. Preserve a closed rim all the way around the bottom right grid. NO icons, NO labels, NO letters, NO writing, NO numbers, NO characters or pictures, NO painted status colors, NO drawn map. All inset areas must be very dark quiet and empty.
The new look is premium, grounded highly realistic fantasy: cool blue-green deep slate and subtly cracked ancient masonry cut with intricate weathered bronze and old gold beveled reveals, twisting REALISTIC dark chestnut oak roots hugging the UPPER LIP of the bottom bar, just small clusters of finely detailed fresh green ivy leaves and a touch of moss at joints. Artisanal carved leaf reliefs. A single small luminous faceted aquamarine gem set in bronze as a centerpiece on the central low stone lintel, smaller cyan jewel details in the left and right shoulders. Light catches upper edges, rich patina, sharp crisp highlights, convincing hand crafted dimensional sculptural relief and ambient occlusion. Restrained, mature premium material rendering like image two. Clear contrast, don't make it muddy, yellow-green or noisy. NO excessive leaves, no heavy protruding ornament, no glow fog. A fine professional UI skin, legible even when viewed at 75 percent scale. Alpha outside the strips, no matte background.
```

### 材质图

```text
Production game UI TEXTURE SHEET of three adjacent MATERIAL SWATCHES, absolutely orthographic, isolated flat game texture art, no perspective. LANDSCAPE 3:1 very wide panorama, three square pieces abutting with NO whitespace and NO GUTTER between them. Image 1 only shows the style and materials of a new matching UI set. DO NOT render the whole UI, only the three specified texture swatches below, NO characters, NO text, NO icons, NO grid, NO slots. Full bleed edge to edge at every edge of image.
LEFT THIRD: one SQUARE full-bleed, premium illustrated EMBOSSED TABLET from an ancient forest shrine in realistic grounded fantasy style. Dark weathered cool teal slate relief carving of ONE elegant sacred tree of life with branches and roots arcing round to form a graceful circle in tarnished golden bronze inlay; a tiny subtle luminous blue-green gem set in the trunk. A few mossy ivy leaves on outer corners and border trim sculpted like oak boughs; fine polished highlights on the patina. Deep shadows. This square will be displayed as a dormant inventory panel.
MIDDLE THIRD: one SQUARE of uninterrupted uniform VERY DARK near-black blue green polished slate, extremely subtle understated cloudy micro texture, softly lit at the middle. NO visible illustration, NO symbols, NO dividers, NO pattern, NO ornament, NO edges, NO borders, FLAT and dark. This will be used as the quiet background under small text, should be almost black with a hint of detail.
RIGHT THIRD: one SQUARE of uninterrupted dark oxydized green-bronze metal with fine natural hammered metal texture mottled dark turquoise verdigris patina and subtle scratches. No illustrations, no symbols, no dividing lines, NO ornaments, NO border or frame. Somewhat brighter than middle panel. This will be the material fill of an active button.
Specular highlights on antique metal, clean 4K quality PC game art. Entire image taken up by exactly three side-by-side square swatches on one horizontal line.
```
