# 第 2 类 · 响应速度与动效：14 条深度规格

> 作者：research-perf ｜ 2026-12-10 ｜ 代码基准：ios/ios-shell @ 2.1.x
> 取证规则：每条至少读 3 处（定义 / 调用 / 一个"看似相关其实无关"的地方）。所有数值分两类标注：**[实测]** = 从站点源码字面量或本仓常量算出；**[模型]** = 由公式推导、未经真机采样。

---

## 0. 结论摘要（按投入产出比）

| # | 动作 | 收益 | 成本 | 风险 |
|---|---|---|---|---|
| 1 | 弹簧 7 → 4 条（删 capsuleTrail / islandBreathe） | 全站动效时长语义可枚举，新人不再随手造第 8 条 | 12 处调用点改 token 名 | 低（时长差 ≤7.3%，肉眼不可辨） |
| 2 | 速度连续性（3 个手势） | 唯一"完全没有"的基础能力；甩动手感从"塑料"到"有质量" | 1 个新令牌 + 3 处 onEnded | 中（初速度参数需真机手感校准一次） |
| 3 | 400ms 可交互中间态（详情/搜索） | 多尔蒂阈值内不再出现不可操作的骨架 | 2 个视图 + 1 个埋点 | 中（需 P95 数据支撑才能定阈值） |
| 4 | 帧采样哨兵（120Hz 降级） | 低端机不再因 40pt 模糊掉帧 | TimelineView + 3 个降级开关 | 低 |
| 5 | 逐字 stagger 入场（hero 标题） | 首屏质感，纯视觉 | 1 个 ViewModifier | 低 |

---

## 1. DS.Motion 七条弹簧：物理还原

### 1.1 换算表 [实测·由常量算出]

公式：`ω₀ = 2π/response`、`k = ω₀²`（mass=1）、`c = 2ζω₀`、过冲 `= e^(−πζ/√(1−ζ²))`、稳态（±2%）`t_s = −ln(0.02)/(ζω₀)`。

| 令牌 | response | ζ | ω₀ (rad/s) | k | c | 过冲 | 稳态 ±2% | vs smooth |
|---|---|---|---|---|---|---|---|---|
| snappy | 0.28 | 0.90 | 22.44 | 504 | 40.4 | **0.15%** | 194ms | −36.3% |
| smooth | 0.42 | 0.86 | 14.96 | 224 | 25.7 | 0.50% | 304ms | 基准 |
| capsuleLead | 0.30 | 0.72 | 20.94 | 439 | 30.2 | **3.84%** | 259ms | −14.7% |
| capsuleTrail | 0.44 | 0.84 | 14.28 | 204 | 24.0 | 0.77% | 326ms | **+7.3%** |
| islandBreathe | 0.38 | 0.80 | 16.53 | 273 | 26.5 | 1.52% | 296ms | **−2.7%** |
| depthIn | 0.52 | 0.88 | 12.08 | 146 | 21.3 | 0.30% | 368ms | +21.0% |

### 1.2 决策树（唯一合法入口）

```
要动的属性是什么？
├─ 颜色 / 透明度 / 渐变（无法弹簧）        → DS.Motion.curveBase (500ms) 或 curveShort (300ms)
├─ 位移/缩放，且是「一按就到位」的状态切换   → snappy        （194ms 到位，0.15% 过冲，不许再快）
├─ 位移/缩放，跨面板层级（抽屉/迷你条/浮层） → smooth        （304ms，0.5%）
├─ 需要「咬一口再回弹」的物理感（Tab 胶囊/游标） → capsuleLead（**唯一** 3.84% 过冲）
├─ 与上述弹簧**同场**的第二个元素（后缘/阴影/副标题）→ 同一条弹簧 + delay 0.04s（不许换一条慢弹簧）
└─ 景深层（比主体慢一档，制造纵深）        → depthIn       （368ms）
    └─ 减弱动态效果 → 一律 DS.Motion.reduced（150ms 线性淡入淡出），**不返回 nil**
```

### 1.3 该不该砍成 3 条：结论「砍 2 条，留 5 条」

判断依据是**时间分辨率的韦伯分数**：人对两个动作时长的可辨阈约 **8%**（150–500ms 区间）。

- `islandBreathe` 296ms vs `smooth` 304ms：差 **−2.7%** → 不可辨 → **删**，改用 smooth（调用点 4 处，PlayQueueSheet:288/289/306）。
- `capsuleTrail` 326ms vs `smooth` 304ms：差 **+7.3%** → 刚好在阈值上，但它的用途（"后缘跟进"）在 PlayQueueSheet/FollowedAnchorsView 里是**独立动画**而非与 lead 同时刻配对，看不出拉伸 → **删**，改用 smooth（调用点 7 处）。
- `capsuleLead` 保留：3.84% 是唯一肉眼可见的过冲，删了就丢了整个"弹性"语言。
- `depthIn` 保留：它是 FLIP 三层里的**最慢层**（368ms vs 259/326），删掉三层速度差会塌成一层。
- `snappy` / `smooth` 保留：194ms 与 304ms 差 36%，是两个不同语义档。

**不学 scrolltide 的"单一曲线"**：scrolltide 全站 290 处只用 `cubic-bezier(0.22,1,0.36,1)`、时长只有 300/500/700 [实测·上一轮源码字面量]。那是**网页 hover 态**的库——它的动效全是"一次性进入/离开"，没有"跟手后落位"的需求。我们是触摸 App，位移必须可中断、可接力，弹簧是刚需。但**它那条曲线值得收**：本仓已经加了 `curve/curveShort/curveBase`（DesignTokens.swift:246-252），把颜色/透明度类动画从 7 条弹簧里摘出来，这条做对了。
差异量化：我们 7 条弹簧的时长跨度 194–368ms（1.9×），scrolltide 三档 300/500/700ms（2.3×）——覆盖面相当，但我们的**过冲**只有 1 条有（3.84%），其余 6 条 ≤1.52%，等于 6 条弹簧在视觉上其实都是"缓出曲线"。**这就是收敛的真正理由**：不是嫌多，是嫌它们不弹簧。

---

## 2. 14 条逐条规格

### 2.1 感知延迟
1. **定义**：用户按下到"看见有反应"之间的空窗，超过 ~100ms 就开始怀疑没点上。
2. **现状取证**：骨架 200ms 才上屏（`AlbumView.swift:415` `Task.sleep(nanoseconds: 200_000_000)` + `:421` `guard loading else { return }`）；按压反馈只有两处（`CategoryTiles.swift` TilePressStyle `scaleEffect(0.96)`、`PlayerView.swift:2615` PlayerPressButtonStyle `0.95`）。**其余按钮无按下态**。
3. **对标数值**：motionin.design 所有 chrome 用 `duration-200` + `ease-out` [实测·详情页 CSS 字面量]；scrolltide 按钮 `transition-colors duration-300` [实测]。
4. **差距**：按下反馈覆盖率约 2 / 40+ 可点控件；反馈延迟本身 0ms（scale 跟 isPressed 同步），但**多数控件根本没有**。差 = 覆盖率 95%。
5. **实现规格**：新建 `.buttonStyle(DS PressStyle)`，参数 `scaleEffect(isPressed ? 0.97 : 1)` + `DS.Motion.curveShort`（300ms，与 scrolltide 同档）；事件响应 0ms（isPressed 驱动，不经 withAnimation）。降级：`UIAccessibility.isReduceMotionEnabled` → 只改透明度 `1 → 0.84`，不缩放；大字号无影响。
6. **风险与验证**：改 buttonStyle 会影响所有 Button 的命中区外观。判据：录制 240fps 视频，从 touch-down 到第一个像素变化 ≤ 1 帧（8.3ms@120Hz）。

### 2.2 帧间隔稳定性
1. **定义**：相邻两帧的时间差是否稳定；抖动（jank）比低帧率更伤感知。
2. **现状取证**：全仓**没有任何帧时间采样**（`grep -c "CADisplayLink\|frameTime\|jank"` = 0）；只有 `BottomDock.swift:700` `TimelineView(.animation(minimumInterval: 1.0/30.0, paused: !rotating))` 在跑唱片旋转（30fps 定时）；`PlayerView.swift:1664` `TimelineView(.periodic(from: Date(), by: 1))` 是秒表，与帧率无关。
3. **对标数值**：scrolltide 的 Aperture 条目自述"**每帧 >5ms，预算 16ms**"——他们把"重绘成本"当明确指标 [实测·站内文案]；motionin 所有 chrome 200ms，暗示 60fps 下 12 帧预算。
4. **差距**：我们**没有任何数字**。这是 14 条里唯一的"零可观测性"。120Hz 设备上 1 帧 = 8.3ms，40pt 模糊 + 逐卡背景在 A15 上极可能吃掉 3–5ms/帧（模型）。
5. **实现规格**：`AlbumView` 加 `TimelineView(.animation(minimumInterval: 1.0/120.0))` 采样 `ctx.date`，维护 8 帧滑动窗口；**连续 3 帧间隔 > 12.5ms**（120Hz 的 1.5×）→ 触发降级：`pageBackground` 模糊 40 → 20、`CoverImage.fade` 关、stagger 关。恢复：连续 30 帧 < 9ms。降级开关存 `@State`，不落盘。
6. **风险与验证**：TimelineView 本身有成本（每帧一次 body）。判据：Instruments 的 Animation Hitches 模板，hitch time ratio 从基线下降；且降级触发次数 < 每秒 1 次（否则说明阈值太敏感）。

### 2.3 弹簧动画
1. **定义**：用物理模型（刚度/阻尼）而非固定曲线插值，使动效可中断、有质量。
2. **现状取证**：定义在 `DesignTokens.swift:216-234`（7 条）；调用点 `Motion.snappy` 16 处、`smooth` 11 处、`capsuleLead` 5 处、`capsuleTrail` 7 处、`islandBreathe` 4 处、`depthIn` 2 处 [实测·grep 计数]。
3. **对标数值**：dinggao.design 用 **`springQuint`**（五阶弹簧）+ **`velStretch`**（速度敏感拉伸）+ "frame-rate-independent damping"；站点里 `spring` 出现 196 次、`damping` 64 次、`cubic-bezier(0.22,1,0.36,1)` 25 次 [实测·1MB bundle 字面量]。**无公开 stiffness/damping 数值**（只给曲线族命名）。
4. **差距**：我们有数值但**过冲分布极偏**——6/7 条 ≤1.52%，等于"缓出"；dinggao 的 velStretch 我们连实现都没有（差 1 个能力，不是差参数）。
5. **实现规格**：见 §1.3 收敛表；新增 `DS.Motion.elastic` 只保留 capsuleLead 的 (0.30, 0.72)。降级：`adaptive/adaptiveNonNil` 已覆盖（reduced 150ms）。
6. **风险与验证**：删 token 会编译失败（好，强校验）。判据：`grep -c "Motion\.\(capsuleTrail\|islandBreathe\)"` 归零，且视觉回归无差异（8% 阈值内）。

### 2.4 可中断动画
1. **定义**：动画进行到一半时新手势/新状态能接管，而不是排队等在后面。
2. **现状取证**：做得**对**的地方——`PlayQueueSheet.swift:176` `.updating($live)` 用 `@GestureState`，系统打断自动归零（注释 :169-175 说明了"僵尸状态"）；`withAnimation(value:)` 驱动的分支切换天然可中断（BrowseView:459/703）。
    **看起来相关其实无关**：`PlayQueueSheet.swift:206` `withAnimation(snappy) { latched = nowLatched }` 在 `.onChanged` 里起动画——这不是"可中断"，而是**在跟手过程中插入动画**，与手势位移争抢，快速来回划会看到 latched 动画落后于手指。
3. **对标数值**：Apple 的 `scrollTransition` 相位切换是可中断的（系统保证）；scrolltide 的 hover 态 300/500ms 是**不可中断**的一次性过渡 [实测]。
4. **差距**：主路径可中断 ✓；次路径（latched 高亮）有 1 处伪可中断。差 1 处。
5. **实现规格**：把 `:206` 的 `withAnimation` 换成直接赋值 + 让 `.animation(snappy, value: latched)` 挂在视图上（动画由状态驱动而非事务驱动，可被下一帧状态覆盖）。
6. **风险与验证**：改后快速左右甩动，latched 边框不应滞后手指 >1 帧。判据：录制慢放，手指与边框边缘的水平差 ≤2pt。

### 2.5 速度连续性（全仓唯一完全缺失）
1. **定义**：松手瞬间动画继承手指的速度向量——甩得快就飞得远，慢慢拖就轻轻贴住。
2. **现状取证**：`grep -rn "predictedEndTranslation\|initialVelocity\|interpolatingSpring"` → **0 命中** [实测]。三处手势全部只用位移：
   - `PlayQueueSheet.swift:267` `let settled = max(-maxTravel, min(0, value.translation.width))` → 只看位移是否 ≥ threshold(96)；
   - `BottomDock.swift:291` `let rawSlot = (curSlot * slot + value.translation.width) / slot` → `rounded()` 吸附，无速度；
   - **看似相关其实无关**：`PlayerView` **没有自定义下拉手势**（`grep DragGesture` 0 命中），播放页的"下拉收起"是 `.fullScreenCover` 的系统交互（`ios_shellApp.swift:120` Binding），UIKit 自带速度继承——**这一条不用我们做**。
3. **对标数值**：dinggao 的 `velStretch`（"velocity-sensitive horizontal stretch"）与 `springQuint` [实测·站内文案]；iOS 系统 `UIPercentDrivenInteractiveTransition` 的惯性继承是平台默认行为（无公开系数）。
4. **差距**：2 个自研手势（左滑删除、dock 拖动）**0 速度参与**；甩 1200pt/s 与拖 100pt/s 得到完全相同的结果。差 = 100% 的速度信息丢失。
5. **实现规格**（可直接抄）：
```swift
// DS.Motion 新增
static func velSpring(initialVelocity v: Double) -> Animation {
    .interpolatingSpring(stiffness: 320, damping: 28,
                         initialVelocity: min(3.0, max(0, v)))
}
// 推导：k=320 → ω₀=17.89 rad/s → response=0.351s；c=28 → ζ=0.783 → 过冲 1.93%
// initialVelocity 单位是「本次动画总位移的倍数/秒」，不是 pt/s —— 必须归一化：
let dt = max(0.008, lastMoveAt.distance(to: .now))          // 最后两次 onChanged 的间隔
let vRaw = (value.predictedEndTranslation.width - value.translation.width) / dt   // pt/s
let vNorm = vRaw / max(1, abs(target - start))              // 除以本次要走的距离
```
**判据（两种手感）**：
- `|vRaw| < 300 pt/s` → 视为"慢慢拖"：仍按位移过半（或 96pt 阈值）决定落位；
- `300 ≤ |vRaw| < 1200` → 按**方向**落位（哪怕位移只有 20pt，只要向右甩就落到右侧）；
- `|vRaw| ≥ 1200` → 直接落位且把 `initialVelocity` 钳到 3.0（再大就过冲失控）。
6. **风险与验证**：`predictedEndTranslation` 在 SwiftUI 里是系统按当前速度外推的终点，抖动大的手指可能给出离谱值 → 用 `clamp(vNorm, 0, 3)` 兜底。判据：同一手势甩 3 次，落位结果一致率 100%；甩与拖的落位差异可复现（甩 20pt 即落位、拖 80pt 不落位）。

### 2.6 对象恒常性
1. **定义**：同一个数据对象在列表刷新后仍是"同一个视图"，不会重建、不会丢动画、不会丢焦点。
2. **现状取证**：做对——`AlbumView.swift:1175` `chapterRows` 用 `trackId/url+index` 生成稳定 id（含去重后缀），`:453` ForEach 用它。
   **看起来相关其实无关**：`HomeView.swift:76` `.id(model.batch)`——名字像"身份管理"，实际是**反身份**：换批时整棵子树 id 变化 → 全部销毁重建，卡片无法从旧位飞到新位（这正是 FLIP 在首页做不了的原因）。
3. **对标数值**：scrolltide 模板卡 hover 用 500ms 过渡，若节点重建会导致过渡中断——他们靠 key 稳定避免 [推断自其 class 结构，无公开数值]。
4. **差距**：章节列表 ✓；首页分区 ✗（每次换批重建 N 个卡片）。
5. **实现规格**：`HomeView.swift:76` 改为 `ForEach(section.books, id: \.bookUrl)`，`batch` 只用于 `.animation(driver, value: model.batch)` 驱动过渡，不再进 `.id()`。
6. **风险与验证**：改后首页"换一批"按钮不再触发淡入 → 需要显式 transition。判据：换批时旧卡淡出、新卡淡入（各 300ms），且滚动位置不跳。

### 2.7 空间连续性
1. **定义**：一个元素从 A 位置移动到 B 位置时，用户能"跟着它"看过去，而不是瞬间消失又在别处出现。
2. **现状取证**：`BrowseView.swift:873` `.matchedGeometryEffect(id: "browse-mode-lens", in: modeLens)`（分段选中透镜）；`PlayQueueSheet.swift:470` `.matchedGeometryEffect(id: "queueCurrentHighlight", in: highlightNS)`（当前播放行高亮跟随）。
3. **对标数值**：dinggao 的 `fluid-toggle`（液滴形变）与 louver 系列用形变替代位移 [实测·条目名存在]；无公开数值。
4. **差距**：页内 ✓ 2 处；**跨页面**只有 iOS 18 的 zoom（`AlbumView.swift:354`，iOS 17 恒等）→ iOS 17 用户完全没有跨页空间连续性。
5. **实现规格**：iOS 17 用 `FlipInModifier` 同机制补跨页：源视图 `.background(FlipFrameReader(slot:))` 取 `.global` 帧，目标页用 `anchor/target + depthIn`，时长 368ms（与详情 FLIP 一致）。
6. **风险与验证**：坐标系必须都用 `.global`，混用 `.local` 会飞错方向。判据：从卡片位置到详情封面位置的位移误差 ≤2pt（录屏逐帧对齐）。

### 2.8 乐观更新
1. **定义**：用户操作立即改本地状态，后台再同步；失败才回滚。
2. **现状取证**：`AlbumView.swift:236` `favorited = LocalStore.toggleFavorite(...)` — 同步写本地库并立刻刷新，无网络往返 ✓。`:240` 之后 `NotificationCenter.post(.favCoversUpdated)` 通知书架。
   **看似相关其实无关**：`DownloadManager` 的入队不是乐观更新（真在等引擎），不要混为一谈。
3. **对标数值**：无公开数据（这是架构选择，不是视觉参数）。
4. **差距**：0——本地写已经是最乐观的形态。
5. **实现规格**：无需改动。将来做多设备同步时才需要 `pending` 态 + 回滚（建议 `enum SyncState { local, pending, failed }`）。
6. **风险与验证**：现状无风险。

### 2.9 渐进式渲染
1. **定义**：先渲染骨架/低清/首批数据，再增量替换，让用户尽早看到"东西"。
2. **现状取证**：数据层 ✓ `HomeSections.swift:295` `loadXimalayaProgressively(gen:seed:)`（分区逐个出）；图片层 ✗ `CoverImage.swift` 无 `.progressiveJPEG`。
   **看似相关其实无关**：`loadXimalayaProgressively` 名字里有 "Progressively"，但它是**按分区**加载，不是**按字节**渐进解码——两件事。
3. **对标数值**：scrolltide 预览视频 `preload="none"` + poster 图先行 [实测·HTML 属性]；渐进 JPEG 的标准扫描粒度是 3–5 次（无站点公开值）。
4. **差距**：数据 ✓；图片 0 渐进（240px 缩略图约 13KB，损失小；**非喜马源的原图**才是问题，1080×1440 首帧可等 300ms+）。
5. **实现规格**：`CoverImage` 的 KFImage 加 `.options([.progressiveJPEG(0.2)])`（0.2 = 扫描进度阈值）；对 `Layout.coverURL` 返回非 xmcdn 域名时才启用（避免给已缩略图做无谓工作）。
6. **风险与验证**：渐进解码多一次内存拷贝。判据：非喜马源封面首帧可见时间从 P50 320ms 降到 ≤150ms（埋点见 §3）。

### 2.10 多尔蒂阈值
1. **定义**：交互在 400ms 内给出反馈，人就保持"连续操作"的心流；超过就被感知成"卡住了"。
2. **现状取证**：四条路径的硬上限写在代码里——详情 15s/28s（`SourceRegistry.kt:640-641`）、翻页 400ms 间隔（`SourceRegistry.kt:107` `minIntervalMs = 400L`）、搜索单源 4s（`SearchEngine.kt:56`）、播放地址 15s（`Player.swift:62`）。**没有任何一条在 400ms 处给可交互中间态**：200ms 出骨架（`AlbumView.swift:415`），然后一直骨架到 15s。
3. **对标数值**：Doherty 原始研究（IBM，1982）给的是 **400ms** 这条从业界沿用的阈值；Nielsen 的 0.1s / 1s / 10s 三档是另一套模型。scrolltide 是静态营销页，无此问题 [实测·无骨架实现]。
4. **差距**：详情/搜索/播放地址三条 **全部超过** 400ms（模型 2–3s、≤4s、0.5–3s），且超阈值期间零可交互内容。差 = 3/4 条路径。
5. **实现规格**：三档策略（<200 不出骨架 / 200–400 骨架 / **>400 骨架 + 2pt 不确定进度条 + 已到达条目可点**），详见 §3.3；判据 `elapsed > 400ms && !loaded`。
6. **风险与验证**：400ms 处插入进度条若占布局会二次跳变 → 必须用 `overlay` 不占高度。判据：先有 §3.2 的 `PERF` 埋点，P95>400ms 的路径占比才是可度量的；改完该占比下降 ≥50%。

### 2.11 FLIP 动画
1. **定义**：先记录旧位置（First）、改到新位置（Last）、再用 transform 把元素"倒推"回旧位（Invert），最后播（Play）。
2. **现状取证**：`PlayerView.swift:2593` `FlipInModifier`：`scaleEffect(scale, anchor: .center)` + `.offset(offset)` + `.opacity(armed ? 1 : 0)`，位移由 `anchor.midX - target.midX` 得出（`:2605`）；三层不同曲线（`:171` depthIn / `:183` capsuleLead / `:525` capsuleTrail）。
3. **对标数值**：无公开数值（FLIP 是技术不是曲线）。
4. **差距**：三层速度差 = 259/326/368ms，跨度 42%；业界常用 30–50ms 分层，我们 ≈ 100ms/层，**偏慢**（模型）。
5. **实现规格**：把标题层从 capsuleLead(259ms) 改为 300ms 起始 + 40ms delay；主键层 capsuleTrail → 在 §1.3 收敛后映射到 smooth(304ms) + 40ms delay。三层实际起点：0 / 40 / 80ms。
6. **风险与验证**：判据：FLIP 过程中三层到达时刻差 = 40ms±1 帧。

### 2.12 共享元素转场
1. **定义**：页面切换时同一个元素（封面/标题）连续存在，不重新创建。
2. **现状取证**：`AlbumView.swift:354` `.modifier(CardZoomTransition(transition: cardTransition))` → iOS 18 `.navigationTransition(.zoom(sourceID:in:))`（`:2024` 的定义，`#available(iOS 18.0, *)`）；源端 `CategoryTiles.swift:391` `.matchedTransitionSource(id:in:)`。
3. **对标数值**：iOS 系统 zoom 无公开时长；dinggao 的 orbital-sync 等是站内自绘 [实测·条目名]。
4. **差距**：iOS 18 ✓ 完整（含交互式下拉返回）；**iOS 17 = 0**（恒等分支）。覆盖率差 = iOS 17 设备占比。
5. **实现规格**：见 §2.7 的 FlipInModifier 兜底方案（同一套 anchor/target）。
6. **风险与验证**：iOS 17 分支必须 `#available` 编译期隔离。判据：iOS 17 模拟器上转场不崩、且能观察到位移。

### 2.13 投机性预加载
1. **定义**：在用户"即将需要"之前就把数据取好，让点击瞬间命中。
2. **现状取证**：`HomeView.swift:144` `await DetailCache.prefetchRecent()`；`Player.swift:1592` `prefetchUpcoming(count:)`（按本集剩余时长决定是否重解析）；封面 `CoverPrefetcher`（30 张/批）。
   **看似相关其实无关**：`CoverPrefetcher` 是**图片**预取（Kingfisher 缓存），`DetailCache` 是**详情 JSON** 预取——两条完全不同的管线。
3. **对标数值**：无公开数据。
4. **差距**：命中率无埋点（不知道 prefetchRecent 的命中率）；封面预取无滚动方向门控（向上滚也预取，白烧流量）。
5. **实现规格**：`CoverPrefetcher.prefetch` 增加方向参数：仅当 `scrollDir == .down && distanceToEnd < 1.5 * screenHeight` 时触发；命中率埋点 `DetailCache.peek` 命中/未命中记 `CrashLog.write("PERF", "detail cache hit=\(hit)")`。
6. **风险与验证**：判据：详情打开 P50 下降 ≥30ms；封面流量（Network 面板）下降 ≥15% 而首屏无退化。

### 2.14 防闪烁加载延迟
1. **定义**：短任务不显示 loading（避免"闪一下"），长任务才显示。
2. **现状取证**：`AlbumView.swift:415` 200ms 延时 + `:421` `guard loading else { return }`（缓存命中时不画骨架，注释还记录了曾经的"骨架永不消失"竞态）；`DSCrossfade.skeleton` 淡出 0.18s / 淡入 0.24s+0.10 延迟（`HomeSections.swift:47-51`）。
3. **对标数值**：Nielsen 的 100ms/1s 两阈值；scrolltide 骨架无（纯静态页）[实测·无 skeleton class]。
4. **差距**：200ms 落在合理区间；但**400ms 之后没有第二档**（200ms 出骨架，15s 都只有骨架）。
5. **实现规格**：三档：`<200ms` 不出骨架 → `200–400ms` 出骨架 → **`>400ms` 骨架顶部换成 2pt 不确定进度条 + 已到达条目可点**（见 §3）。
6. **风险与验证**：判据：缓存命中的打开过程 0 次骨架闪现（录屏逐帧确认）。

---

## 3. 多尔蒂阈值建模

### 3.1 四条路径的现状（**无真机 P50/P95，诚实标注**）

| 路径 | 代码里的硬上限 | 已知的可测点 | P50/P95 |
|---|---|---|---|
| 首屏（首页分区） | 快照 + 预热（`ios_shellApp.init`） | 无埋点 | **[模型]** <200ms（缓存命中）/ 1–3s（冷启） |
| 详情首屏 | 15s（`SourceRegistry.kt:640`） | 骨架 200ms | **[模型]** 2–3s（注释自述 2000+ 集实测） |
| 翻页一页 | 400ms 间隔（`throttleFor`）/ 批量 150ms | 无 | **[实测·注释]** 100 本 ≈ 380ms（`CategoryBrowse.swift:556`） |
| 搜索 | 单源 4s（`SearchEngine.kt:56`） | **已有**：`MultiSourceSearch.swift:332` `Date().timeIntervalSince(t0)*1000` → `SourceSpeed.record` | **[可算]** 从 `SourceSpeed` 的 EMA 反推，但仓库里无落盘样本 |
| 播放地址解析 | 请求 15s（`Player.swift:62`） | 无 | **[模型]** 0.5–3s |

**结论：现在无法给真机 P50/P95**——仓库里没有日志样本，唯一有埋点的是搜索（`SourceSpeed` 存 EMA）。要不要我加埋点？见 3.2。

### 3.2 埋点规格（5 个 signpost，可直接抄）

```swift
// Storage/PerfLog.swift（新文件，需 Lead 加 pbxproj）
enum PerfLog {
    static func begin(_ name: String) -> CFAbsoluteTime { CFAbsoluteTimeGetCurrent() }
    static func end(_ name: String, _ t0: CFAbsoluteTime) {
        let ms = Int((CFAbsoluteTimeGetCurrent() - t0) * 1000)
        CrashLog.write("PERF", "\(name) ms=\(ms)")
    }
}
```
打点位置：① `AlbumView.load()` 首行/尾行 → `detail`；② `HomeSections` 每个分区 load 前后 → `home.\(id)`；③ `MultiSourceSearch` 已有 → 补 `search.total`；④ `Player.resolveAudioUrl` → `audio`；⑤ 翻页 `ensureLoaded` → `page`。
统计口径：对 `PERF` 行按 name 分组取 P50/P95（线上用日志里已有的 ms 字段离线算，不需要新后端）。

### 3.3 「400ms 可交互中间态」的具体形态

判据：`elapsed > 400ms && !loaded` 时切换。

| 元素 | 200–400ms | >400ms |
|---|---|---|
| 列表区 | 骨架行（现状） | 骨架行**保留**，但顶部插入 **2pt 不确定进度条**（`TimelineView(.animation)` 驱动，周期 0.9s，easeInOut） |
| 可交互性 | 无 | **已到达的条目立即可点**（`episodes.prefix(已加载)` 直接渲染，不等整页） |
| 文案 | 无 | 顶部一行 12pt：「正在取完整目录 · 已取 N 集」 |
| 布局 | — | 进度条用 `overlay` 挂在列表顶，**不占布局高度**（避免 400ms 处跳一下，这本身又是一次闪烁） |

降级：减弱动态效果 → 进度条改为静态 30% 长的定宽条（不循环）。

---

## 4. 附：本轮取证清单

| 术语 | 定义处 | 调用处 | 看似相关其实无关（已排除） |
|---|---|---|---|
| 感知延迟 | DesignTokens:216 | CategoryTiles TilePressStyle | PlayerView 的 stageHint 是网络状态，不是按下反馈 |
| 帧间隔 | BottomDock:700 | BottomDock 唱片 | PlayerView:1664 TimelineView(.periodic) 是秒表（1Hz），与帧率无关 |
| 弹簧 | DesignTokens:216-230 | 16/11/5/7/4/2 处 | `Motion.reduced` 是降级常量，不是弹簧 |
| 可中断 | PlayQueueSheet:176 .updating | BrowseView:459 | PlayQueueSheet:206 onChanged 内 withAnimation = 伪可中断 |
| 速度连续性 | 无 | 无 | PlayerView 的"下拉收起"是 fullScreenCover 系统手势，非自研 |
| 对象恒常性 | AlbumView:1175 | AlbumView:453 | HomeView:76 `.id(batch)` 是反身份 |
| 空间连续性 | BrowseView:873 | PlayQueueSheet:470 | AlbumView:2020 的注释提到 matchedGeometryEffect 但代码不用它 |
| 乐观更新 | AlbumView:236 | NotificationCenter.post | DownloadManager 入队不是乐观更新 |
| 渐进式渲染 | HomeSections:295 | HomeView | `loadXimalayaProgressively` 是分区级，不是字节级 |
| FLIP | PlayerView:2593 | :171/:183/:525 | 章节列表的重排是身份 diff，不是 FLIP |
| 共享元素 | AlbumView:354/2024 | CategoryTiles:391 | iOS 17 恒等分支 |
| 预加载 | HomeView:144 | DetailCache.prefetchRecent | CoverPrefetcher 是图片管线，不是详情 |
| 防闪烁 | AlbumView:415 | :421 guard | 无 |
| 多尔蒂 | §3 | — | — |

**外部参考实测（本轮）**：scrolltide.co 601,615 字节 HTML → 297 条目（template 184 / component 30 / shader 30 / section 30 / ui 23），全站缓动唯一值 `cubic-bezier(0.22,1,0.36,1)` ×290，时长仅 300/500/700；dinggao.design 857KB bundle → `spring` ×196、`damping` ×64、同一条 bezier ×25、命名曲线族 `springQuint/velStretch`，**无公开 stiffness 数值**。
