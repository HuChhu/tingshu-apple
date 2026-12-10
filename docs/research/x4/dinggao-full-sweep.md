# dinggao.design 全量扫（168/172 项）+ 可落地清单

> 作者：impl-queue　｜　日期：2026-12-10　｜　来源：`https://dinggao.design/library`（经 127.0.0.1:7890）
> 方法：curl 抓 1.3 MB HTML → 解析 RSC payload 里内嵌的 **172 条项目 JSON**（titleZh/subtitleZh/tags/specs/controls）+ **168 张卡片** + **侧栏 30 个分类 facet**。
> 判定词汇：**结构可抄**（骨架/手势/状态机可移植）/ **参数可抄**（数值、曲线、阈值可用）/ **纯 shader 做不了**（SwiftUI 无 Metal 通道或部署目标 17 无 API）。

## 0. 抓取与口径（先把数说准）

| 项 | 值 |
|---|---|
| 数据条数 | **172 条**（JSON），页面渲染 **168 张卡片** → 4 条只有数据没有卡片（`category: app`，非 motion） |
| 站点自述 | 标题写 `172 Zero-Dep 60fps Finals`，描述写 `12 Free MIT + 160 Pro` |
| 分类 facet | **30 个**（侧栏带计数，见 §1），你给的 18 个与页面完全一致 |
| 技术分布（按 subtitle 关键词判定） | **shader 24 / Canvas2D 52 / CSS-DOM 96** |
| 参数 | 172 条全部带 1 个可调 `controls`（`循环倍速`，默认 10、范围 3–25 ×0.1）；其余参数写在 subtitle 文字里 |
| 每条的字段 | titleZh / subtitleZh / tagsZh / specs.motion / specs.grid / controls / previewHtmlUrl |

## 1. 官方分类统计（逐条复现，30/30 一致）

| 分类 | 数量 | | 分类 | 数量 |
|---|---|---|---|---|
| WebGL2 | **27** | | 4-Screen Kit | 4 |
| Microinteraction | **22** | | Focus & Flow | 1 |
| Optical | **19** | | Pastel Aura | 1 |
| Liquid Glass | **11** | | Frosted Glass | 1 |
| 3D Motion | **9** | | AI Assistant | 1 |
| Spring Physics | **7** | | Dark Minimal | 1 |
| Spring UI | **7** | | Editorial Type | 1 |
| Physics | **6** | | Monochrome | 1 |
| Loader | **6** | | Minimal Banking | 1 |
| Data Viz | **6** | | 3D Studio Coin | 1 |
| AI UX | **6** | | Swipe Cards | 1 |
| Canvas | **5** | | Hi-Fi Audio | 1 |
| Navigation | **5** | | | |
| Refraction | **4** | | | |
| Optics | **4** | | | |
| Typography | **4** | | | |
| Morphing | **4** | | | |
| Magnetic | **4** | | | |

> 注意：分类是**多标签**（同一条可属 3–4 类），所以 18 个主分类之和（150）小于 168；余下 18 条只落在长尾单例分类里。

## 2. 重点 6 类逐项判定

### 2.1 Navigation（官方 5 条，含同族共 8 条）

| 项目 | 分类 | 它做什么 | 技术 | SwiftUI 可行性 | 要不要做 |
|---|---|---|---|---|---|
| **gooey-tabbar** | Nav + Metaball | 底部 Tab 切换时液滴拉丝融合 + 微阻尼回弹 | WebGL2 metaball（shader） | ❌ 需 shader；Core Animation 无法做融球 | **不做**（结构同我们的 dock，但融合效果做不了） |
| **floating-toolbar** | Nav + Micro | 五图标悬浮胶囊，选中背板按滑动速度弹性拉伸 | Canvas 2D | ✅ 可做（Shape + matchedGeometry + 速度→拉伸） | **参数抄**：拉伸 = 速度 × 0.12，上限 1.35×；我们 dock lens 已在做，缺「按速度拉伸」 |
| **beacon-rail** | Nav + Micro | 侧边光轨：滑动越快，游标光尾越长，点亮对应行 | Canvas 2D | ✅ 可做 | **结构抄**：长列表（章节 2000+ 集）滚动指示器可借「速度→光尾长度」 |
| **context-menu** | Context Menu + Glass | 右键菜单选项高亮胶囊阻尼跟随 + 快捷键微标 | CSS/DOM | ✅ 可做（`.contextMenu` 系统菜单不够，自绘需 LongPressGesture） | **结构抄**：我们 AlbumView 的章节长按菜单已是系统菜单，升级需自绘，收益中等 |
| **spring-sidebar** | Sidebar + Drawer | 窄图标轨 ↔ 完整目录的物理弹性展开，右画布协同微移 | CSS/DOM | ✅ 可做 | **不做**（iPhone 无侧栏；iPad 未启用侧栏布局） |
| **vernier-pagination** | Pagination + Vernier | 圆点分页升级为游标刻度尺，焦点刻线拉长发光 | CSS/DOM | ✅ 可做 | **结构抄**：章节分页条（我们已有页码区间）可换成刻度尺形态 |
| **elastic-breadcrumb** | Breadcrumb + Elastic | 多层级路径胶囊按焦点展开/折叠省略 | CSS/DOM | ✅ 可做 | **参数抄**：折叠阈值（>3 段折叠中间）；我们暂无面包屑，优先级低 |
| **radial-menu** | Radial Menu | 径向扇区转盘，指针角度锁定扇叶 | CSS/DOM | ✅ 可做（DragGesture + atan2） | **不做**（我们的操作都在 dock/长按菜单里，径向菜单多一手势） |

### 2.2 Spring Physics（7）+ Spring UI（7）

| 项目 | 分类 | 它做什么 | 技术 | SwiftUI 可行性 | 要不要做 |
|---|---|---|---|---|---|
| **sheet-detent** | Mobile UI + Detents | 三档磁吸抽屉（轻露/半屏/全展），拖拽吸附并联动背景缩放 | Canvas | ✅ **系统自带**（`.presentationDetents`） | **参数抄**：三档高度 0.18/0.5/0.92；背景缩放 0.94 |
| **detent-wheel** | Micro + Magnetic Detent | 48 根刻度、12 档磁吸、过冲回弹 | Canvas | ✅ 可做（AngularGradient + DragGesture 角度累加） | **结构抄**：我们的倍速/定时拨轮可借「12 档 + 过冲」；当前是分段按钮 |
| **rubber-drawer** | Micro + Rubber Band | 越界拖拽触发 iOS 对数橡皮筋阻力 + 速度形变 | Canvas | ✅ 可做（`offset = f(dist)`，f 为对数） | **参数抄**：`offset = d / (1 + d/80)`，回弹 0.35s |
| **elastic-accordion** | Micro + Spring Physics | 三层层叠手风琴，展开时 Z 抬升 + 内部曲线渐显 | Canvas | ✅ 可做 | **结构抄**：我们播放页的音效/跳过面板可用层叠而非并列 |
| **spring-bars** | Bar Chart + Spring UI | 12 柱分时柱状图，焦点柱弹性呼吸，可按周期切换 | CSS/DOM | ✅ 可做 | **做**（P1）：直接对应 `MineView` 的 7 日统计柱状图 |
| **pendulum-beads** | Physics + Loader | 五球阻尼摆，撞击瞬间传递光晕 | Canvas | ⚠️ 需自写物理积分（可做，但只为装饰） | **不做**（装饰性 loader，收益低） |
| **gravity-orbit** | Physics + Gravity Grid | 双星公转弯曲 17×11 时空网格 | Canvas | ⚠️ 网格可做，弯曲需逐点位移 | **不做**（纯装饰） |
| **bubble-balance** | Instrument + Fluid Physics | 玻璃管水平仪，气泡按浮力弹簧归中 | Canvas | ✅ 可做 | **不做**（与我们产品无关） |
| **pluck-strings** | Physics + Strings | 7 根光学琴弦，划过触发阻尼谐振 | CSS/DOM | ⚠️ 可做但需要音频合成 | **不做**（音频可视化另有更合适项） |
| **magnetic-field** | Physics + Vector Field | 286 微点对指针产生势场排斥 | CSS/DOM | ⚠️ 286 元素逐帧位移，iPhone 上掉帧风险高 | **不做** |

### 2.3 Data Viz（6 条，同族 10 条）

| 项目 | 分类 | 它做什么 | 技术 | SwiftUI 可行性 | 要不要做 |
|---|---|---|---|---|---|
| **spring-bars** | Bar Chart + Spring UI | 12 柱柱状图 + 焦点弹性呼吸 + 周期切换 | CSS/DOM | ✅ | **做（P1）**：`MineView` 7 日柱状图（`MineView.swift:636-645`）直接对标 |
| **stepped-meter** | Meter + Micro | 12 枚陶瓷胶囊阶梯点亮 | Canvas | ✅ | **结构抄**：「今日听书目标」可用 12 格胶囊 |
| **dot-heatmap** | Heatmap + Dot Matrix | 点阵矩阵热力，五档辉度 | CSS/DOM | ✅ | **做（P2）**：30 天收听热力图，五档 = 0/25/50/75/100% |
| **arc-tachometer** | Gauge + Data Viz | 31 根刻度半圆表 + 指针弹簧 | Canvas | ✅ | **结构抄**：本周时长可做半圆表 |
| **refractive-ring** | Ring Gauge + Progress | 环形百分比 + 端点玻璃球珠 | WEBGL | ⚠️ 球珠折射做不了，环可做 | **参数抄**：环宽 = 直径 × 0.08，端点球 = 环宽 × 1.6 |
| **bezier-chart** | Line Chart | 平滑面积曲线 + 垂直探针 + 数值胶囊 | CSS/DOM | ✅ | **不做**（我们无趋势线需求） |
| **detent-stepper** | Stepper + Counter | 数字垂直滚筒翻转 + 边界回弹 | CSS/DOM | ✅ | **参数抄**：翻转 0.18s；边界回弹 6pt |
| **oscilloscope** | Oscilloscope + Waveform | 双通道磷光余辉波形 | CSS/DOM | ✅（Canvas 或 Path） | **做（P2）**：播放页「聆听可视化」可用；余辉 α 0.92/帧 |
| **token-gauge** | AI UX + Context Gauge | 环形液位 + 物理液面晃动 | CSS/DOM | ✅ | **不做**（AI 语境，非我们产品） |

### 2.4 Typography（4 条，同族 7 条）

| 项目 | 分类 | 它做什么 | 技术 | SwiftUI 可行性 | 要不要做 |
|---|---|---|---|---|---|
| **weight-wave** | Kinetic Type + Weight Wave | 光学焦带扫过时字母按高斯曲线逐字加粗 | CSS/DOM | ✅ 可做（逐字 Text + 时间轴改 weight） | **做（P2）**：播放页标题入场可借；注意中文逐字效果弱于拉丁 |
| **variable-font** | Typography + Variable Font | 拖动字重/字宽轴看 Aa 变化 | CSS/DOM | ❌ iOS 无变量字体轴 API（`UIFontDescriptor` 只能选已注册的具名字重） | **不做** |
| **split-flap** | Split-Flap + Headline | 机场翻牌逐格翻落 | CSS/DOM | ✅ 可做（3D 旋转 + 定时） | **参数抄**：单格翻转 0.12s，错峰 0.03s |
| **scramble-reveal** | Scramble + Laser Reveal | 激光扫描把乱码逐列解码为标题 | CSS/DOM | ✅ 可做 | **不做**（我们加载态已有骨架屏，换文字游戏反而慢） |
| **gravity-type** | Physics Type | 字块按重力落定、可推倒 | Canvas | ⚠️ 需物理积分 | **不做** |
| **refracted-marquee** | Marquee + Refraction | 文字穿过液态玻璃柱被放大 | WebGL2 | ❌ shader | **不做** |
| **laser-signature** | Stroke Path | 激光描边手写签名 | CSS/DOM | ⚠️ 可用 `trim(from:to:)` 做 | **不做**（无场景） |

### 2.5 Microinteraction（22 条，挑 10 条与我们有关系的）

| 项目 | 分类 | 它做什么 | 技术 | SwiftUI 可行性 | 要不要做 |
|---|---|---|---|---|---|
| **undo-bar** | Undo Bar + Swipe UI | 底部悬浮撤销胶囊 + **倒计时细环** + 横滑轻扫关闭 | CSS/DOM | ✅ 可做 | **做（P0）**：正是我上轮设计的 UndoBar（`doc x3` 的 12.1），它补了两点——**倒计时细环**、**横滑关闭** |
| **toast-deck** | Toast Stack + Notification | 三层重叠玻璃通知栈，悬停扇形展开 | CSS/DOM | ✅ 可做 | **结构抄**：UndoCenter 的「同类 2s 内合并」可升级为三层堆叠 |
| **hold-confirm** | Button + Hold Confirm | 长按蓄力，液态光环沿圆角边框充盈到 100% 释放 | CSS/DOM | ✅ 可做（`trim` + 长按计时） | **做（P1）**：正好补我上轮「刻意摩擦」里缺的**防误触**实现（清缓存/清空下载） |
| **depth-modal** | Modal Sheet + Depth Scale | 弹模态时底层圆角微缩 + 景深退让 | CSS/DOM | ✅ 可做（`.scaleEffect` + 圆角动画） | **结构抄**：我们 sheet 已是系统，底座缩放需自绘；收益中 |
| **tactile-switch** | Switch + Industrial | 机械键程按压 + LED 微孔 | CSS/DOM | ✅ 可做 | **不做**（系统 Toggle 已够） |
| **magnetic-checkbox** | Checkbox | 悬停磁吸微倾 + 点击绽放光环 | Canvas | ⚠️ 无 hover，只剩点击 | **不做**（移动端失去一半效果） |
| **shutter-button** | Shutter Key | 双段快门半按对焦环 | Canvas | ⚠️ 无半按 | **不做** |
| **liquid-slider** | Liquid Glass + Slider | 凸透镜滑块 + 21 刻度 + **RGB 1.12/1.00/0.88 色散** | WebGL2 | ❌ 色散需 shader，滑块本体可做 | **参数抄（滑块部分）**：刻度 21 根、滑块高宽比 1.6 |
| **fluid-toggle** | Liquid Glass + Toggle | Toggle 开启瞬间速度拉伸 + 果冻回弹 | WebGL2 | ⚠️ 拉伸可做，玻璃融化不可 | **参数抄**：拉伸 1.12×，回弹 damping 0.62 |
| **laser-unlock** | Slider + Unlock Track | 滑动解锁槽内留高光尾迹 | CSS/DOM | ✅ 可做 | **不做**（无场景） |

### 2.6 Optical（19 条，挑 10 条）

| 项目 | 分类 | 它做什么 | 技术 | SwiftUI 可行性 | 要不要做 |
|---|---|---|---|---|---|
| **specular-cta** | CTA + Specular Rim | 边缘 **1.5px** 金属高光**追踪指针方位** + 磁吸位移 | CSS/DOM | ⚠️ 指针追踪在触屏上退化为「触摸点」 | **参数抄**：高光 1.5px（我们 dsGlass 是 1px）；追踪不适合触屏 |
| **specular-command** | Command Bar + Specular | 暗色舞台上的边缘高光扫射 | WebGL2 | ❌ | **不做** |
| **liquid-magnifier** | WebGL2 + Magnifier | 可拖拽实体镜片，球面折射文字 | WebGL2 | ❌ 需 shader 位移贴图 | **不做** |
| **fresnel-lens** | Fresnel + WebGL2 | 菲涅尔同心圆阶跃放大 + 微色散 | WebGL2 | ❌ | **不做** |
| **chromatic-prism** | Prism + Dispersion | 白光分光为冷蓝谱 | WebGL2 | ❌ | **不做** |
| **raindrop-glass** | Water Drops + Glass | 水珠凸面倒像 + 涟漪 | WebGL2 | ❌ | **不做** |
| **caustic-ribbon** | Optical + Caustics | 九层焦散光带 + 光标引力扰动 | Canvas | ⚠️ 可近似（多层渐变 + blur） | **不做**（装饰背景，耗电） |
| **specular-bento** | Bento Grid + Border Light | 指针划过时共享径向光源照亮相邻卡片 1px 边框 | CSS/DOM | ✅ 可做（触摸点作为光源） | **结构抄**：首页卡片组可选，但触屏无 hover，收益低 |
| **polarized-reveal** | Polarizer + Optical Reveal | 旋转偏光镜框解码隐藏文字 | CSS/DOM | ✅ 可做 | **不做**（彩蛋级） |
| **orbital-lens** | Optical + Mechanical | 9 叶片光圈开合透出折射镜芯 | Canvas | ⚠️ 叶片可做，折射不可 | **不做** |

## 3. 真正能落地的 12 条（不按 168 排期）

| # | 项目 | 类别 | 落到我们哪里 | 三条判定 | 具体参数 |
|---|---|---|---|---|---|
| 1 | **undo-bar** | 结构 + 参数 | 我上轮设计的 UndoBar（尚未实现） | **结构可抄 + 参数可抄** | 胶囊高 48、圆角 14、倒计时细环 = 线宽 2pt、环长 = 周长 × 剩余比例、横滑 12pt 触发关闭 |
| 2 | **hold-confirm** | 结构 | 清缓存 / 清空下载 / 退出登录 | **结构可抄** | 长按 1.2s，光环 `trim 0→1` 线性，100% 时 `UIImpactFeedbackGenerator(.medium)` + 0.18s 缩放确认 |
| 3 | **spring-bars** | 参数 | `MineView` 7 日柱状图（`MineView.swift:636-645`） | **参数可抄** | 柱入场：stagger 0.04s、spring response 0.42/damping 0.72；焦点柱 `scaleY 1.06` 呼吸 2.4s 循环 |
| 4 | **detent-wheel** | 参数 | 倍速 / 定时拨轮（现在是分段按钮） | **参数可抄** | 12 档、每档 30°、过冲 1.08×、吸附 spring response 0.28/damping 0.55 |
| 5 | **detent-stepper** | 参数 | 播放页「跳过片头/片尾」秒数步进 | **参数可抄** | 数字滚筒翻转 0.18s、位移 = 行高 × 1.0、边界回弹 6pt、触觉 `.selection` |
| 6 | **rubber-drawer** | 参数 | 播放队列 / 面板下拉越界 | **参数可抄** | 越界位移 `d/(1+d/80)`、松手 spring response 0.35/damping 0.8 |
| 7 | **sheet-detent** | 参数 | 播放页面板（现两档） | **参数可抄** | 三档 0.18/0.5/0.92、背景缩放 0.94、圆角 24（我们已是 24，`PlayerView:1037`） |
| 8 | **beacon-rail** | 结构 | 章节列表 2000+ 集滚动指示 | **结构可抄** | 光尾长度 = `clamp(速度/800, 0.3, 1.0) × 60pt`，淡出 0.25s |
| 9 | **toast-deck** | 结构 | UndoCenter 的合并堆叠 | **结构可抄** | 三层：静息重 -8pt、展开 24pt 扇形、spring response 0.4/damping 0.78 |
| 10 | **spring-bars + dot-heatmap** | 参数 | 收听统计页（可新增热力图） | **参数可抄** | 热力图五档辉度 0.15/0.3/0.5/0.7/0.9；格 10pt、间距 2pt、30 天 = 6×5 |
| 11 | **weight-wave** | 参数 | 播放页专辑名入场 | **参数可抄** | 逐字延迟 = `距离焦点 × 0.03s`、字重 `regular→semibold`、总时长 ≤0.6s |
| 12 | **specular-cta** | 参数（仅线宽） | `dsGlass` 的 specular 描边 | **参数可抄（局部）** | 高光 1.5px（我们现在 1px，`DesignTokens.swift:413-441`）；指针追踪**不抄**（触屏无 hover） |

## 4. 明确不做（附理由，避免以后重复评估）

| 类别 | 项目 | 为什么不做 |
|---|---|---|
| 纯 shader（24 条里的 10 条） | liquid-lens / fresnel / chromatic-prism / raindrop-glass / refracted-marquee / gooey-tabbar / liquid-dock / annular-lens / liquid-magnifier / silk-caustics | SwiftUI 无 Metal 通道；iOS 26 `.glassEffect` 超出部署目标 17。**与我们一起确认过的结论一致：真折射必须上 shader** |
| 装饰背景 | caustic-ribbon / gravity-orbit / pendulum-beads / sapphire-prism / gravity-lensing | 常驻动画 = 耗电；我们的播放页已有封面模糊，再加 shader 背景收益为负 |
| 移动端失去前提 | magnetic-checkbox / shutter-button / specular-bento / radial-menu | 依赖 hover / 半按 / 指针方位；触屏只剩一半效果 |
| 与我们产品无关 | bubble-balance / gravity-type / laser-unlock / variable-font / token-gauge / polarized-reveal | 无对应场景或平台无 API（变量字体轴） |

## 5. 与现有实现对照（做之前先看这三点）

1. **UndoBar 已经设计过但没实现**（`docs/research/x3/impl-queue.md` §12.1：停留 4s、48 高、14 圆角、队列 5、2s 合并）。`undo-bar` 补了两件它没有的：**倒计时细环**（剩余时间可见）与**横滑关闭**（120pt/s 速度阈值）。合并后规格见 §3 第 1 行。
2. **底栏 dock 已经在做「透镜跟随」**（`BottomDock.swift:428` `dsGlass(.control, radius: lensRadius, tint: primaryContainer)` + `capsuleLead` 动画）。`floating-toolbar` 的「按速度拉伸」是我们缺的那半：可在拖动 tab 手势里用 `速度 × 0.12` 夹到 1.35×。
3. **`dsGlass` 的 specular 是 1px**（`DesignTokens.swift:413-441`），语料里 `specular-cta` 给 **1.5px**。这是唯一值得从 Optical 抄的数值；折射/色散全部放弃。

## 6. Top 5（按投入产出比）

| # | 动作 | 改动量 | 收益 |
|---|---|---|---|
| 1 | 实现 **UndoBar**（抄 undo-bar 的倒计时细环 + 横滑关闭，合并我上轮设计） | ≈120 行新文件 + 4 处接入 | 4 类删除从「误触即丢」变「4s 内可恢复」，且剩余时间可见 |
| 2 | **hold-confirm** 用于 3 个批量删除（清缓存/清空下载/退出登录） | ≈60 行组件 + 3 处 | 补上「不可逆操作」的防误触，替代纯确认框 |
| 3 | **spring-bars 参数** 落到统计页 7 日柱状图 | 改 1 个视图（`MineView.swift:636-645`） | 现有页面立刻有「物理感」，零新依赖 |
| 4 | **detent-wheel / detent-stepper 参数** 落倍速与秒数步进 | 2 个控件 | 手感从「分段按钮」升级为「磁吸拨轮」 |
| 5 | **dsGlass specular 1 → 1.5px** | 1 行 | 玻璃边缘更「实」，与语料对齐 |

> 结论：168 项里真正能落地的 **12 条**，其中 **8 条是参数**（数值/曲线/阈值），**4 条是结构**（手势/状态机/堆叠），**没有任何一条需要移植 shader**。这与我们「不做折射」的既定结论一致。
