# SiteMark 动效 / 材质规范（Phase E）

> 版本：2026-09-23（2026-12-27 更新 Flutter 组件、悬浮材质及导航）。导航新样式本批只在 Flutter 实现，鸿蒙不自动同步；其他跨平台既有参数仍按原规范。
> 对标：小米澎湃OS「生命感美学」。**重要前提**：小米未公开第三方 App 的动效数值规范；本文所有数值均为**工程选择**（★），不是小米官方要求。可直接引用的一手依据只有 MiSans 授权与 MiHaptic 触感体系（★★★）。
> 跨项目调研原文（可信度分级、许可细节、MiHaptic 映射表）：交接机桌面 `小米澎湃OS设计规范调研-2026-09.md`（不在仓库内）。

## 1. 可信度标记

| 等级 | 含义 |
| --- | --- |
| ★★★ | 官方一手（MiSans 授权 / MiHaptic / 大屏与深浅色合规） |
| ★★ | 官方场合表述的媒体转述（「生命感美学」定性） |
| ★ | 工程自选数值，上线前须真机验证手感 |

## 2. 设计语言（★★）

「生命感美学」六要点在本应用的落点：

1. **全局圆角** → `AppRadius` 六档（见 §4）。
2. **模糊混色** → `GlassChrome` 集中定义材质角色（见 §5）。
3. **柔和阴影** → `AppShadow` 集中定义悬浮与透镜深度（见 §4）。
4. **环境色感知** → `DynamicColorBuilder` + `ColorScheme.fromSeed`（既有）。
5. **灵动光效** → 玻璃顶部高光 + overlay 微光泽（`GlassSurface.enableOverlay`）。
6. **动效「舞台艺术」** → 三档弹簧曲线 + 统一弹窗/面板转场（见 §3）。

## 3. 动效 token（★，`lib/motion.dart`）

### 3.1 时长

| Token | 值 | 用途 |
| --- | --- | --- |
| `short4` | 180ms | 图标/透明度微交互、弹窗退出 |
| `pageTransition` / `medium2` | 316ms | 路由转场、面板进出 |
| `medium4` | 320ms | 缩放动画、列表 entrance |
| `long2` | 500ms | 惯性收尾、大位移 |
| `rootSwitch` / `dockTravel` | 333ms | 页面与镜片统一时序，拖动时镜片直接跟手 |
| `segmentTravel` | 266ms | 水平分段底托滑动 |
| `themeReveal` | 500ms | Android 在外观页面切换主题，从点按位置展开 |
| `scrollChrome` | 400ms | 顶栏与底栏同步收放 |

主页面采用边缘相接的不透明横向滑动，连续点按时从上一帧相同曲线的当前位置继续。Android 下级页面只渐变背景遮罩，不让前后两层文字叠化。iOS 分段控件及页面侧滑返回保留原生路径。减少动画时跳过自定义转场和主题扩散。

项目水印页仅以该项目最近一张保留原图的已完成记录做预览。空项目、文件不可读时使用中性网格，不借用别的项目或已加水印的成片。透明度仅作用于衬底，标题为项目名，不显示示例编号。预览不改动原图或成片。

### 3.2 曲线与弹簧

Flutter iOS 默认弹簧族（mass 0.5 / stiffness 100–140），三档阻尼比：

| Token | 参数 | 用途 |
| --- | --- | --- |
| `springSnap` → `springSnapBack` | mass .5 / stiff 100 / ratio 1 | 消失回弹、chrome 滑入滑出、弹窗转场 |
| `springSettle` → `springScaleSettle` | mass .5 / stiff 100 / ratio .92 | 缩放落点（按压释放、双击缩放） |
| `springRise` → `springSlideRise` | mass .5 / stiff 140 / ratio .85 | pill/面板上升（toast、dock、列表 entrance） |

派生 cubic（与 M3 对齐，用于非弹簧场景）：`emphasized` / `emphasizedDecelerate` / `emphasizedAccelerate` / `standard` 三件套。

**端点精确**：`SpringCurve` 对采样值做端点归一，0/1 精确落在目标上。Dock 使用 `dockGlide`，滚动工具栏使用 `scrollChromeGlide`：两者采用端点精确的 cubic，让位移贯穿可感知的时间段，避免归一弹簧过早贴近终点造成突收。其他既有弹簧不变。

### 3.3 统一弹窗 / 面板（`AppMotion.dialogStyleOf` / `sheetStyleOf`）

- 进：`springSnapBack`，dialog 220ms / sheet 316ms。
- 出：`standardAccelerate`，`short4`。
- reduce-motion：`AnimationStyle.noAnimation`。

### 3.4 禁止事项

- 业务代码不得写死 `Duration` / `Curves.xxx`；一律取 `AppMotion.*`。
- 图片手势松手（回弹 / 惯性）走 `SpringSimulation` / 物理采样；Dock 离散入口归位按独立的 `dockGlide` 执行，不投射快速甩动以免误切页。
- reduce-motion 下：按压缩放完全静止（跳变闪烁比动画更刺激），转场塌缩为无动画，触感承载反馈。

### 3.5 场景落点（Phase A–D 已迁移）

| 场景 | 行为 |
| --- | --- |
| 全屏看图双击 | 以实际解码的图片宽高计算填宽倍率（上限 4x）；尚未出图或已填宽时回退 2x。切换清晰度不重新淡出 |
| 全屏看图拖拽 | 橡皮筋 0.25；松手惯性 ×0.18 + 边界弹簧收尾 |
| 列表行进出场 | `capturePagedItemEntrance`：fade + 4% 上移，`springSlideRise`；冷启动顶部 `entranceSettledCount` 行不动 |
| 照片 Hero | 列表缩略图长边限制 192–512 px；点开后从缩略图交接到详情图，一次只绘制一张，按真实比例从 cover 过渡到 contain |
| 按压缩放 | `PressScale` / `PressScaleView`，`kInteractivePressScale = 0.982` |
| 弹窗 / 面板 | `dialogStyleOf` / `sheetStyleOf` |

## 4. 形状与深度 token（★，`lib/design_tokens.dart`）

### 4.1 圆角 `AppRadius`（六档）

| Token | 值 | 用途 |
| --- | --- | --- |
| `xs` | 8 | 缩略图、chip、进度条 |
| `sm` | 12 | 预览图、banner、菜单行 |
| `md` | 16 | 输入框、按钮、分段控件 |
| `lg` | 20 | 卡片、设置组、面板头 |
| `xl` | 24 | dock、批量条、toast、FAB |
| `pill` | 999 | 全圆 pill / 圆形 |

规则：表面尺寸与角色选档，禁止散落魔数。相邻档差 2px 光晕，保持一个形状家族。

### 4.2 普通悬浮阴影 `AppShadow.chrome`

| 模式 | color | blur | offset |
| --- | --- | --- | --- |
| light | shadow @ 8% | 12 | (0, 3) |
| dark | shadow @ 14% | 14 | (0, 3) |

只有悬浮 chrome 带阴影；卡片内容保持扁平。

### 4.3 Dock 外形（2026-10-23，v1.0.33）

`AppDock`：外壳高 64dp，最大宽 360dp，居中悬浮；外壳与指示器均使用 `AppRadius.pill`。
图标和文字作为一组居中；每个目标区域高 54dp。保留三个导航入口及原有页面滑移，不改返回逻辑。
`AppShadow.navigation` 是外壳柔和悬浮影，`glassLens` 只给透明镜片细小接触边，不嵌套卡片级阴影。

## 5. 玻璃材质（★，`lib/shared/ui/glass_surface.dart`）

**集中配方 `GlassChrome`**：标准材质 opacity **0.58** / blurSigma **20** 保持不变。
页面不得复制配方；Dock 通过 `GlassSurfaceStyle.navigation/lens` 使用下述明确角色，悬浮拍摄按钮和批量栏用 `floating`，固定内容用 `content`（实底、无模糊），普通提示仍为 `standard`。

| 层 | 说明 |
| --- | --- |
| 填充 | surface @ 0.58 |
| 模糊 | BackdropFilter sigma 20 |
| 高光 | 顶部细高光线（增加厚度感） |
| 描边 | 内描边 |
| overlay | 极低透明 `BlendMode.overlay`（可关） |

**Android 性能红线**：`BackdropFilter` 是每帧 saveLayer。列表卡片禁用实时 blur（`blurOnAndroid: false` 默认）；仅常驻 chrome（dock 等）可 `blurOnAndroid: true`。v1.0.20 掉帧教训。

**reduce-motion**：关 live blur，保留同色填充与描边；调用方不得依赖 blur 做内容对比度。

### 5.1 无色玻璃灵动指示器（2026-10-23，v1.0.33）

- 用户明确要求无色玻璃，不使用淡绿色或主题主色填充指示器。
- 外壳中性冷白/炭灰，浅色填充 0.89、深色 0.875；只有外壳使用一次 σ20 背景模糊。
- 透镜使用中性半透明填充、一道随手势偏移的细边光和轻微接触影。内部亮度由上到下自然减弱，不叠加内圈、侧面折射或局部光斑，也不增加第二次模糊或 overlay 混合层。
- 指示器使用 `dockTravel` / `dockGlide`，页面保留 `rootSwitch` / `emphasized`；形变包络由 `AppMotion.dockLensDeformation` 提供，移动时横向拉伸、纵向轻压，结束恢复精确静态尺寸。
- 快速反向切换同时继承当前位置与形变；横向拖动指示器时跟手，松手归位并切换一次，取消不导航。按压当前项轻微压扁，取消后复原。不改变页面状态生命周期；可选 FAB 增删不能重建 Dock 状态。
- 减少动画：立即定位、无形变、关闭模糊；高对比度：关闭模糊，使用不透明中性表面。文字对比度覆盖黑/白背景和深浅主题。
- 此处是 Flutter 自绘玻璃观感，不宣称调用了 iOS 系统 Liquid Glass 或实现物理折射；真机流畅度需单独验证。

### 5.2 滚动收放（2026-10-23 修订）

同一次手指拖动累计 88dp 才隐藏，反向累计 42dp 显示；距顶部 64dp 内保持显示。每次开始/结束拖动清空累计量，不跨手势累加，惯性与程序滚动不改变隐藏意图。搜索、选择和打开筛选面板仍强制显示。顶栏与 Dock 同用 `scrollChrome` / `scrollChromeGlide`，减少动画时立即定位。

## 6. 按压与触感（★★★ MiHaptic 映射，★ 落地）

### 6.1 按压形态

- 指针驱动（`Listener` 原始指针，非 `GestureDetector`——后者有 ~100ms 死区）。
- 缩放 0.982；reduce-motion 下完全静止。
- 变暗 ≤8%（如用）。

### 6.2 触感契约（勿回退）

> **一次语义动作 = 恰好一次触感。** 校验失败静音（见 `capture_form_screen_test.dart`）。

| 交互 | API | 时机 |
| --- | --- | --- |
| 开关 / 勾选 | `lightImpact` | 切换成功时 |
| 分段 / 刻度 / dock 切换 | `selectionClick` | 切换成功时 |
| 破坏性确认 / 批量 | `heavyImpact` | 确认时 |
| 提交 / 保存 | `selectionClick` 或 `lightImpact` | 成功时 |

**禁止**：FAB、卡片导航等「只是去某处」的动作响触感；按压缩放本身不响，触感由动作语义持有。

## 7. 字体 MiSans（★★★ 授权 / ★ 嵌入）

- 授权：免费商用、可嵌入分发、**关于页署名**（"MiSans © Xiaomi"）、禁止改轮廓 / 单独出售。
- 嵌入：`pyftsubset` 子集化 Regular + Medium（GB2312 常用字 + 标点 + ASCII/数字），`assets/fonts/`，单字重目标 **&lt; 2MB**。
- `pubspec.yaml`：`fontFamily: MiSans` + 系统 fallback 链（生僻字 / emoji）。
- 关于页：双语署名 + LICENSE 副本入库。

详见同目录 `misans-attribution.md`（若已建）与 `assets/fonts/LICENSE-MiSans.txt`。

## 8. 合规（★★★）

- 断点：≥600dp 平板、≥840dp 大屏。
- 间距：4 / 8 / 12 倍数。
- 对比度：WCAG 2.1 AA（正文 4.5:1，大字 3:1）。
- 深色：跟随系统；非纯黑白，主色降饱和。

## 9. 验证纪律

1. 动效 / 触感 / 帧率结论**只认真机**（Android 真机 + 鸿蒙真机），模拟器与单测不得替代。
2. 上线前逐场景录屏 A/B（对照系统相机 / 一流 App）。
3. Android 中低端机必测列表滚动与弹窗 blur。
4. 千条记录基准需显式启用：`flutter drive --profile --no-dds -d <真机ID> --dart-define=SITEMARK_PROFILE_TEST=true --driver=test_driver/ui_audit_driver.dart --target=integration_test/performance_test.dart`。使用专用测试设备，分别检查有图、缺图两项报告；有图必须解码列表和详情两个尺寸。常规 `flutter test` 不包含该基准。

## 10. 预测返回

Android 已 `targetSdk 37` + `enableOnBackInvokedCallback="true"`（系统返回派发就绪）。**预测返回转场暂不接入**，理由与备忘见 `superpowers/handoffs/2026-09-23-predictive-back-evaluation.md`。
