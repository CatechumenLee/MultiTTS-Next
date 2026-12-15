# MultiTTS Next UI 设计系统速查

涉及 `ui/` 的新增或修改时，先读本页，优先复用公共骨架和 Token 档位。

## 视觉风格

延续 Fintech 体系。浅色用浅灰蓝画布 `#F3F5F9` 与白色浮卡，极夜深色用深蓝画布
`#080E17` 与深蓝浮卡。柔和阴影、细边界、iOS 风格控件及弹簧动效按相应语义使用。
禁止引入 Material 3 默认紫灰 Tonal 配色和裸原生控件外观。

## 色彩

从 `LocalFintechColors.current` 读取 `FintechColors`。

| 用途 | Token |
|---|---|
| 实心按钮、选中胶囊、品牌底色 | `brandSolid`（`navy` 为过渡别名） |
| 文本和图标强调、聚焦、光标、滑块、选中菜单项 | `brandAccent`（浅色深靛蓝，极夜冰蓝 `#8ECAFF`） |
| 画布和表面 | `canvasBg`、`surfaceWhite`、`surfaceSubtle` |
| 正文、辅助信息、细边界 | `textPrimary`、`textSecondary`、`textTertiary`、`hairline` |
| 引擎与设置 Hero 渐变 | `heroGradientStart`、`heroGradientEnd` |
| 浮层与交互反馈 | `scrim`、`shadowAmbient`、`shadowSpot`、`cardBorder`、`pressOverlay`、`snackbarSurface` / `snackbarContent` |
| 特殊表面与控件 | 对话卡和调音台使用各自的主题渐变，开关轨道用 `switchOn`，不可用文字用 `textDisabled` |
| 在线、离线、就绪、警告 | `onlineDot` / `onlineLabelBg` / `onlineLabelFg`，对应的 `offline*`、`ready*`、`warn*` |
| 旁白、对话、置顶 | `narratorHighlight`（翠绿）、`dialogueHighlight`（靛蓝）、`pinnedHighlight`（琥珀金），各有 `background`、`foreground`、`border` |

卡片、菜单、弹窗和抽屉用 `cardBorder` 描边。极夜使用较清晰的边线。
`springBounce` 默认使用主题 `pressOverlay`，浅色微暗、极夜微亮。实心品牌底和深色渐变可显式用 `lightPressOverlay`。
角色和置顶的底色、文字与边线成组读取。固定头像渐变集中在 `Theme.kt`。

## 档位

| `FintechTypography` | 字号 / 行高 | 字重和用途 |
|---|---|---|
| `PageTitle` | 22 / 28 sp | Bold，字距 −0.4 sp，仅主页面顶栏 |
| `DialogTitle` | 18 / 24 sp | Bold，弹窗与抽屉标题 |
| `CardTitle` | 15 / 20 sp | SemiBold，卡片标题 |
| `Body` / `BodySemiBold` | 14 / 19 sp | Regular / SemiBold，正文、设置行和主按钮 |
| `Subhead` / `SubheadSemiBold` | 13 / 18 sp | Regular / SemiBold，列表总览栏与次级标题 |
| `Caption` / `CaptionSemiBold` | 12 / 16 sp | Regular / SemiBold，副标题、分组说明 |
| `Label` / `LabelSemiBold` | 11 / 15 sp | Regular / SemiBold，双卡角标与状态副文 |
| `Micro` / `MicroMedium` | 10 / 14 sp | Bold / Medium，底栏标签 |
| `Pill` / `SpecTag` | 9.5 / 9 sp | Bold / Medium，`SoftPill` 与 `MiniSpecTag` |
| `MonoCaption` | 12 / 16 sp | 同 `Caption` 档位，Monospace，日志 |

| 类别 | 档位 |
|---|---|
| `FintechSpacing` | `Xs` 4、`Sm` 8、`Md` 12、`Lg` 16、`Page` 20 dp |
| `FintechRadii` | `Tag` 6、`Control` 12、`Row` 16、`Card` 20、`Sheet` 28 dp，弹窗复用 `Sheet`，胶囊用 `Pill` |
| `ControlSize`、`FintechDimensions` | 常规和紧凑控件、共享尺寸与点击热区 |
| `FintechStroke`、`FintechElevation` | 分隔线及卡片描边统一为 0.5 dp `Hairline`，普通卡片阴影 6 dp，突出卡片阴影 8 dp |
| `FintechMotion` | `Snappy` 用于按压、开关和菜单，`Smooth` 用于折叠和浮层进退，`Gentle` 用于越界与列表入场 |

## 公共组件

| 场景 | 组件 |
|---|---|
| 主页面顶栏 | `FintechTopBar` 最小高度 56 dp，水平边距 20 dp，垂直边距 10 dp。标题槽最小 36 dp，带 `heading()` 语义，可随系统字号增高。声音页用 `FintechTopBarTitle` 切换动态标题与搜索框。 |
| 滚动列表 | `FintechScrollList` 复用越界回弹，`contentPadding` 传目标视觉边距，左右默认各 20 dp。启用滚动条时，列表自动从右侧内容边距扣除已预留的 12 dp 通道，内容边距最低为 0 dp。 |
| 分组与语音包 | `FintechSectionCard` 接收分组名、可选右侧计数和各行内容，提供 20 dp 圆角、阴影、`cardBorder`、行间分隔线及首尾行按压形状。已安装语音包复用 `FintechSectionSurface`，保留独立拖动排序。 |
| 引擎与设置 Hero | `FintechHeroCard` 统一主题渐变、20 dp 圆角和阴影。卡内用 `FintechButtonStyle.Hero` 提供半透明白色弹簧按钮。 |
| 顶栏图标操作、搜索 | `CircleIconButton`、`SearchField`。搜索高 42 dp（`Standard`）或 36 dp（`Compact`），分别用于替换规则和声音顶栏。 |
| 表单与数值调节 | `FintechTextField` 保留 `OutlinedTextField` 的输入法、选择、多行及错误提示能力，使用 12 dp 圆角和 `surfaceSubtle`。聚焦边框、光标和 `FintechSlider` 的有效轨道与滑块使用 `brandAccent`。 |
| 复选框、按钮和开关 | `FintechCheckbox` 提供品牌色勾选动效与无水波纹触感。常规操作用 `FintechButton`，支持主、次、文字和胶囊样式。`IosSwitch` 热区统一为 48 × 48 dp，紧凑和常规轨道分别为 37 × 22 dp 与 46 × 27 dp。 |
| 弹窗、分段和菜单 | `FluidCardDialog`、`IosSegmentedControl`、`ActionMenu` / `RowActionMenu`。分组选择器复用 `ActionMenu`。行尾菜单视觉区 30 dp，声线试听视觉区 32 dp，点击热区均为 44 dp。 |
| 浮层拖拽把手 | `DragHandle` 用于声音面板、调音台和运行日志。运行日志遮罩淡入淡出，抽屉阻尼滑入滑出，收起时按可用高度限制日志区。 |

新增控件尺寸档位走 `ControlSize`。

纯图标操作提供可朗读的名称。引擎开关按当前状态读出「启用/停用 XX 引擎」，声线试听按合成、播放或静止状态调整操作名称。底栏和工坊分段提供 Tab 角色与选中状态。工坊列表共用每次切换 Tab 时记忆的入场时间。

## 禁止裸写清单

- 主题目录外禁止裸写 `Color(0x…)`、`Color.White`、根据 `.isDark` 分支配色，以及硬编码非 Token 缩放倍率。
- 页面里裸用 `OutlinedTextField`、`Slider`、`Checkbox`、`Button`、`TextButton`、`DropdownMenu` 等原生外观，或重新组装主页面顶栏、滚动条和越界容器。
- 共享尺寸、字号和动画优先复用设计 Token。组件局部的 `.dp`、`.sp`、`spring` 和 `tween` 可直接使用。

## 自动化验收

`UiDesignSystemGuardTest` 随 `:app:testDebugUnitTest` 扫描 `ui/` 的 Kotlin 源码，报告违规文件、行号和替换建议，并校验 `MultiTtsApp` 根入口的语义色读取位于 `MultiTtsTheme` 内容内。主题目录集中定义 Token。Fintech 控件包装可调用所封装的原生控件，仍检查语义色与缩放。

从仓库根目录用 PowerShell 7 执行：

```powershell
./MultiTTS-Next/run_mumu.ps1 -RunUnitTests
./MultiTTS-Next/verify_ui_alignment.ps1
```

MuMu 巡检对比声音、工坊、引擎、设置的主标题。标题左边缘须一致，垂直边界和高度偏差各不超过 2 px，主列表不得侵入底栏。脚本用设置页切换浅色和极夜，结束时恢复原主题和 Tab，并在 `scratch/` 生成 `ui_alignment_light.png` 和 `ui_alignment_dark.png`。几何断言或恢复失败时返回非零退出码。

调整顶栏后在 MuMu 以 `font_scale=1.0` 核对基准几何，再以 `font_scale=1.3` 检查四页标题上下缘，测完恢复系统字号。

## 弹窗按钮

- 短文案用 `FluidCardActions` 横排，左侧取消或返回预览用灰白，右侧确认用实心蓝。
- 长文案或多选项用 `FluidCardAction` 竖排，主推操作置顶用实心蓝，次选用灰白。

## 原型协作

复杂新交互或动效微调前，优先用单文件 HTML 做多档可操作原型。先确认节奏、几何和交互取舍，再实现 Compose 版本。
