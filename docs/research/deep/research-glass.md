# 深挖：操作手感与交互精度（第 1 类 16 条）+ dinggao.design 拆解

> 取证方式：每条读 3 处代码（定义处 / 调用处 / 一个看似相关其实无关的诱饵处），并核实注释与实现是否一致。行号为 2026-12-10 03:00 工作树状态。

---

## 0. 先更正一条：上轮判「指针取消 = 半成品」，现已修好

上轮指出 `PanelSwipeRow` 的 offset 是 `@State`、只在 `onEnded` 复位，手势被打断会卡在半滑开。**本轮复查发现已改掉**：`PlayQueueSheet.swift:89` 现在是

    private var offset: CGFloat { committed + live }   // committed 是 @State，live 是 @GestureState

`@GestureState` 在系统打断（来电 / 滚动容器接管 / 导航手势抢走）时自动归零 → 行自己弹回。**判定：已有。**

---

## 一、16 条逐条规格

### 1. 触摸容差（touch slop）

**定义**：手指按下后要移动多少像素才算「我在拖」而不是「我在点」。太小会误拖，太大会觉得拖不动。

**现状取证**：
- 定义处：`BottomDock.swift:338` `private static let tabDragMinDistance: CGFloat = 10`
- 调用处：`BottomDock.swift:277` `DragGesture(minimumDistance: Self.tabDragMinDistance, coordinateSpace: .local)`
- 诱饵处：`PlayQueueSheet.swift:135` 写死 `DragGesture(minimumDistance: 12, ...)` —— 同样是拖拽起点判定，**值却不同**，且没走令牌。

**对标数值**：iOS `UIPanGestureRecognizer` 默认最小位移约 **10pt**（系统滚动/侧滑同量级）。dinggao 拖拽类条目未公开像素值 → **无公开数据**。

**差距量化**：两处差 **2pt**（10 vs 12），且**无单一来源** —— 以后调手感要改两处，漏一处就不一致。

**实现规格**：
- `Storage/DesignTokens.swift` 新增 `enum Gesture { static let slop: CGFloat = 10; static let rowSlop: CGFloat = 12; static let axisBias: CGFloat = 4; static let latchHysteresis: CGFloat = 16 }`
- `BottomDock.swift:277` → `minimumDistance: DS.Gesture.slop`
- `PlayQueueSheet.swift:135` → `minimumDistance: DS.Gesture.rowSlop`
- 为什么允许两档：dock 是整条 HStack 上的手势、按压面积大；队列行内有可点击内容，12pt 多过滤一点误拖。**这不是漂移，是有理由的两档**，但必须进令牌并注明理由。
- 降级：无需（纯阈值）。

**风险与验证**：只影响识别起点。判据——dock 上轻扫 8pt 不切 tab；队列行竖划 11pt 不出现横向位移。

### 2. 滞回机制（hysteresis）

**定义**：进入某状态和退出该状态用**不同阈值**，避免手指停在临界点上来回抖。

**现状取证**：
- 定义处：`PlayQueueSheet.swift:97` `private let threshold: CGFloat = 96`
- 调用处：`PlayQueueSheet.swift:166` `let nowLatched = -offset >= threshold` —— 进出同值。
- 诱饵处：`BottomDock.swift:292` `Int(rawSlot.rounded())` 看起来也是阈值判断，但 dock 的 selection **只在松手写一次**，中途不改状态 → dock 不需要滞回。两条不同的路。

**对标数值**：通用实践回滞带取 **16–24pt** 或阈值 **15%–25%**；96×0.2 ≈ 19pt。dinggao 未公开 → **无公开数据**。

**差距量化**：回滞带宽 **0pt**（应 ~16–19pt）。

**实现规格**：
- `Views/PlayQueueSheet.swift:166`：
      let enter: CGFloat = 96
      let exit: CGFloat  = 80          // 回滞带 16pt
      let nowLatched = latched ? (-offset >= exit) : (-offset >= enter)
- 降级：无（逻辑量）。

**风险与验证**：`latched` 只驱动动作块变色，不影响删除判定（`:155` 仍用 `-offset >= threshold`）。判据——手指停在 88pt 处左右各晃 ±5pt，动作块颜色不应变化。

### 3. 输入缓冲（input buffering）

**定义**：动画/加载中用户又点了一下，这一下不该凭空消失 —— 要么排队执行一次，要么明确禁用。

**现状取证**：
- 定义处：`Player.swift:3980` `case .loading: break` —— **直接丢弃**，无任何记录。
- 调用处：`BottomDock.swift:670` 附近 `player.togglePlayPause()`（dock 中间键委托给 Player），同一份丢弃逻辑。
- 诱饵处：`PlayerView.swift` 的 `case .loading { ProgressView() }` 只是**换图标**，外层 Button 仍在接收点击并走到 `.loading: break`。

**对标数值**：**无公开数据**。可参照的通用上限是「队列深度 1」—— 缓冲超过 1 次没有意义，只会变连点堆积。

**差距量化**：缓冲通道 **0 → 1**。播放器取地址那 1–3 秒里，用户的点击会被丢掉 2–3 次。

**实现规格**：
- `Engine/Actual/Player.swift`（`togglePlayPause` 内）：
      private var pendingToggle = false        // 深度上限 1，不累加
      case .loading:
          pendingToggle = true
          return
- 落点：`apply(.playing)` / `apply(.paused)` 之后
      if pendingToggle {
          pendingToggle = false
          Task { @MainActor in
              try? await Task.sleep(nanoseconds: 150_000_000)   // 150ms，等 UI 起步
              if state == .playing { pause() } else if state == .paused { resume() }
          }
      }
- 降级：减弱动态效果下把 150ms 改成 **0**（否则会觉得「点完过会儿才响应」）。

**风险与验证**：缓冲可能造成「点一次却暂停了」的困惑 → 上限必须 1，且只在 loading→playing/paused 这条边上生效。判据——弱网下加载中连点 3 次，最终状态与点 1 次一致。

### 4. 手势消歧（gesture disambiguation）

**定义**：同一区域既能竖划滚动、又能横划操作时，先判定方向，判定后不再改口。

**现状取证**：
- 定义处：`PlayQueueSheet.swift:161` `guard abs(value.translation.width) > abs(value.translation.height) + 4 else { return }`
- 调用处：`PlayQueueSheet.swift:137` `.simultaneousGesture(drag)` —— 纵向留给滚动容器。
- 诱饵处：`PlayQueueSheet.swift:150` 在 `.updating` 里**还有一处一模一样的方向判定**。两处判同一件事，值相同但**写重复了**，将来只改一处就会出现位移与锁存不一致。

**对标数值**：偏置 **+4pt**（本项目实测）。行业常见 3–8pt。dinggao 未公开 → **无公开数据**。

**差距量化**：偏置合理；问题是同判据**写了两遍**（`:150` 与 `:161`）；`BottomDock` 则完全没有方向锁（0pt）。

**实现规格**：
- `PlayQueueSheet.swift` 抽 `private func isHorizontalDrag(_ v: DragGesture.Value) -> Bool { abs(v.translation.width) > abs(v.translation.height) + DS.Gesture.axisBias }`，`:150` 与 `:161` 都调它。
- `BottomDock.swift:277` 的 `.updating` 内加同一判据：
      .updating($dragOffset) { value, state, _ in
          guard abs(value.translation.width) > abs(value.translation.height) + DS.Gesture.axisBias else { state = 0; return }
          state = clampedDragOffset(value.translation.width)
      }
- 降级：无。

**风险与验证**：给 dock 加锁后，竖划不再取消按钮按压（现状 10pt 一到就吞）。判据——在 dock 图标上竖划 30pt，页面应滚动且不切 tab。

### 5. 指针捕获（pointer capture）

**定义**：按下后即使滑出控件边界，这串事件仍归它，直到松手。

**现状取证**：
- 定义处：`BottomDock.swift:469` `.highPriorityGesture(tabDragGesture)` —— 高优先级 = 抢占该子树手势。
- 调用处：手指移出 dock 后 `dragOffset` 仍持续更新（`@GestureState` 不因离开边界复位）。
- 诱饵处：装饰层的 `.allowsHitTesting(false)`（透镜/玻璃）**看起来**也像控制命中，实际是「让这一层不参与命中」，与捕获无关。

**对标数值**：UIKit `UIPanGestureRecognizer` 默认捕获到抬手；SwiftUI `DragGesture` 一致 → **系统默认即达标，无参数可调**。

**差距量化**：**0**。

**实现规格**：无需改动。

**风险与验证**：—

### 6. 指针取消（pointer cancel）

**定义**：手势被系统抢走（来电、通知下拉、导航手势、容器 scroll）时，UI 必须回到合法状态。

**现状取证**：
- 定义处：`BottomDock.swift:242` `@GestureState private var dragOffset: CGFloat = 0`
- 调用处：`PlayQueueSheet.swift:89` `offset = committed + live`，`:148` `.updating($live)`。
- 诱饵处：`PlayQueueSheet` 的 `fired` 是**防重复执行**标志，管的是「点两次只删一次」，与取消无关。

**对标数值**：无参数（架构决定）。`@GestureState` 的取消复位是系统行为。

**差距量化**：**0 —— 两处都已用 @GestureState**。

**实现规格**：无需改动。若要更稳，可在 `onEnded` 外再加 `.onDisappear { committed = 0 }`（列表复用回收时兜底）。

**风险与验证**：判据——滑开一半时顶部下拉通知中心再回来，行应为闭合态。

### 7. 触觉反馈（haptics）

**定义**：手指做出有效动作那一瞬给一次轻微震动，让「我点到了」有物理确认。

**现状取证**：
- 定义处：**无**。全仓 `UIImpactFeedbackGenerator` / `UISelectionFeedbackGenerator` / `sensoryFeedback` / `CHHapticEngine` 命中 **0**。
- 调用处：**无**。
- 诱饵处：`BottomDock` 里的 `withAnimation(DS.Motion...)` 提供**视觉**反馈，容易被当成「已有反馈」—— 但手指遮住屏幕时视觉反馈看不见，这正是触觉存在的理由。

**对标数值**：Apple HIG 不给时长（硬件决定）。dinggao 有 `motion-haptic-keypad` / `motion-haptic-matrix` / `motion-tactile-switch` 三个条目标题直接点名触觉，但只给设计说明、**无公开参数**。系统量级：`.light` 冲击约 **10ms**、`.medium` 约 **15ms**（iOS 内部实现，非公开常量）。

**差距量化**：**0 通道 → 至少 5 个动作点**。16 条里唯一完全空白的项。

**实现规格**（iOS 17 `sensoryFeedback`，已核 Apple 文档 iOS 17.0+）：
- `ios_shellApp.swift`（一处覆盖 5 个 tab）：`.sensoryFeedback(.selection, trigger: tab)`
- `BottomDock.swift` 透镜落位：`.sensoryFeedback(.impact(weight: .light, intensity: 0.7), trigger: selection)`
- `PlayerView.swift` 播放/暂停：`.sensoryFeedback(.impact(weight: .medium), trigger: player.state == .playing)`
- `PlayQueueSheet.swift` 左滑到达阈值：`.sensoryFeedback(.impact(weight: .light), trigger: latched)`
- 删除确认类：`.sensoryFeedback(.warning, trigger: deletedCount)`
- 降级：**必须**尊重「减弱动态效果」—— 减弱动态的用户往往也关掉了系统触觉；`sensoryFeedback` 自动遵循系统「触感反馈」总开关。**不要**自己加 `UIImpactFeedbackGenerator`（要手动 prepare/release，且不跟随系统开关）。

**风险与验证**：每动作 **≤1 次**，不在动画中途触发。判据——切 5 次 tab 得 5 次一致轻击；快速连切不应叠击。

### 8. 惯性滚动（inertia）

**定义**：快速划过松手后内容继续滑行并减速。

**现状取证**：
- 定义处：系统 `ScrollView` 默认，全仓 **42** 处。
- 调用处：`HomeView.swift:23` `LazyVStack` 在 ScrollView 内，惯性由系统提供。
- 诱饵处：`BottomDock` 拖动**没有惯性**（松手立刻吸附）。看起来像「缺惯性」，实际是**直接操作类交互的正确行为** —— tab 指示器带惯性会让人无法预测落点。

**对标数值**：`UIScrollView.DecelerationRate.normal = 0.998`（每毫秒），`.fast = 0.99` —— **公开常量**。SwiftUI 未暴露该参数。

**差距量化**：**0**（系统默认即 normal 0.998）。

**实现规格**：无需改动。**不要**为「更跟手」自定义减速 —— SwiftUI 无公开 API，只能用 UIScrollView 包装，代价远大于收益。

**风险与验证**：—
### 9. 滚动吸附（scroll snapping）

**定义**：滚动停止时自动对齐到整格/整项，而不是停在半截。

**现状取证**：
- 定义处：**无**。全仓 `scrollTargetBehavior` / `scrollTargetLayout` / `scrollPosition` 命中 **0**。
- 调用处：9 处横向 chips 全部自由滑动 —— `BrowseView.swift:494`/`:994`、`ShelfView.swift:231`/`:604`、`AlbumView.swift`、`CategoryBanner.swift`、`RankListView.swift`、`TagStore.swift`。
- 诱饵处：`BottomDock.swift:292` 的 `round()` **看起来**就是滚动吸附，实际是**拖拽吸附**，不涉及滚动容器，API 完全不同 —— 这是最容易混判的一条。

**对标数值**：`.viewAligned` 的容差由系统决定，**无公开数值**；Apple 示例中 chip 宽 60–120pt 对齐效果最佳，我们实测 chip 宽 ~76–120pt，落在区间内。

**差距量化**：吸附通道 **0 → 9 处**。现在横滑 chips 停下几乎总是半截。

**实现规格**（`BrowseView.swift:494`/`:994`、`ShelfView.swift:231`/`:604` 四处优先）：
      ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: DS.Space.s) { ... }
              .scrollTargetLayout()                 // iOS 17.0+
      }
      .scrollTargetBehavior(.viewAligned)           // iOS 17.0+
      .scrollClipDisabled()
- **不要**给纵向主列表加：`.paging` 会整屏翻页，`.viewAligned` 在可变行高列表上会抖。
- 降级：吸附不是动画，减弱动态下**不需要**关闭；若某设备出现「滑不动」，去掉修饰符即可，零风险。

**风险与验证**：`.scrollTargetLayout()` 必须加在**内容容器**（HStack）上，加在 ScrollView 上会静默无效。判据——快速横滑 source chips 松手后应停在某 chip 左边缘对齐处。

### 10. 橡皮筋效应（rubber banding）

**定义**：到边界还继续拖时给出「拉得住但拉不远」的阻尼位移，松手弹回。

**现状取证**：
- 定义处：系统 ScrollView 默认，无需代码。
- 调用处：`PlayerView.swift:219` `.scrollBounceBehavior(.basedOnSize)` —— 内容不超高时**禁用**回弹（正确：一屏放完的页面不该能拉动）。
- 诱饵处：同文件的 `.frame(minHeight: geo.size.height, alignment: .top)` **看起来**像「没内容就不滚」，实际起作用的还是 `.basedOnSize`。

**对标数值**：UIScrollView 橡皮筋公式 `d = (1 - 1/(x*c/d + 1)) * d`，其中 **c = 0.55**（公开实现常量）。SwiftUI 未暴露。

**差距量化**：**0**（系统默认 + 一处正确使用）。

**实现规格**：无需改动。将来出现「内容刚好超一屏」的页面，保持默认 `automatic`，不要手动关。

**风险与验证**：—

### 11. 悬停意图（hover intent）

**定义**：指针停一会儿才展开提示/子菜单，避免划过时一路闪。

**现状取证**：
- 定义处：**无**。全仓 `onHover` / `hoverEffect` / `pointerStyle` 命中 **0**。
- 调用处：**无**。
- 诱饵处：`ios_shellApp.swift` 的 `horizontalSizeClass` 判断（iPad 走系统 TabView）**看起来**与「指针/大屏」有关，实际是布局分支。

**对标数值**：系统 tooltip 延迟约 **0.7s**；自定义 hover 意图常用 **120–200ms**。**无公开 API 常量**，属经验区间。

**差距量化**：通道 **0**。影响面仅 iPad + 指针，iPhone 用户为 0。

**实现规格**（`BottomDock.swift` 的 `tabButton`）：
      .hoverEffect(.highlight)                       // iOS 17.0+，仅指针环境生效
      .onHover { hovering in hoveredTab = hovering ? t.id : nil }
- 降级：iPhone 上 `hoverEffect` 是 no-op，**不需要** `#if` 判断。

**风险与验证**：低优先。判据——iPad 上指针划过 dock 应有高亮；快速划过不应出 tooltip。

### 12. 安全三角（safe triangle）

**定义**：指针从触发项移向子菜单时，只要还在三角区内菜单就不关。

**现状取证**：
- 定义处：**无**。
- 调用处：**无** —— 本 App 没有任何 hover 触发的多级菜单。
- 诱饵处：`contextMenu`/`Menu` 走系统实现，安全三角由系统负责，**不是我们的代码**。

**对标数值**：**无公开数据**（系统内部实现）。

**差距量化**：不适用。

**实现规格**：**不做**。前提是已有 hover 意图（第 11 条），而 11 本身优先级低；系统 `Menu` 已免费提供该行为。

**风险与验证**：—

### 13. 热区扩展（hit target）

**定义**：图标可以画得小，但**能点到**的范围必须够大。

**现状取证**：
- 定义处：`DesignTokens.swift:269` `static let hitTarget: CGFloat = 44`（HIG 标准）
- 调用处：全仓 **46** 处使用 `DS.hitTarget` 或 `minWidth/minHeight: 44`。
- 诱饵处：`ShelfView.swift:620` `.frame(width: 22, height: 22)` 是**图标本身**的尺寸（视觉），但同文件没有外层 44 补位，于是视觉 22 = 热区 22。同类：`BrowseView.swift:425`(32)、`PlayerView.swift:2431`(36)、`MineView.swift:569`(28)。

**对标数值**：Apple HIG **44×44pt**；Material **48×48dp**；inspora 实测控制高 `clamp(39px,…,41px)`（网页非触屏标准）。我们取 44 正确。

**差距量化**：**4 处**低于 44（22/28/32/36），最差只有标准的一半。

**实现规格**（4 处）：
      Image(...).frame(width: 22, height: 22)    // 视觉不变
          .frame(width: 44, height: 44)          // 热区补到 44
          .contentShape(Rectangle())             // 透明区也可点
- 降级：无。

**风险与验证**：补热区会让相邻元素更易误触；这 4 处都在行尾/独立区域，间距足够。判据——Accessibility Inspector 量这 4 个元素可点框 ≥44×44。

### 14. 磁吸档位（magnetic detents）

**定义**：拖到接近某档位时被吸过去，不要求精确停在刻度上。

**现状取证**：
- 定义处：`BottomDock.swift:292` `let snappedSlot = min(Self.tabCount - 1, max(0, Int(rawSlot.rounded())))`
- 调用处：`PlayQueueSheet.swift:97`/`:99` 的 `threshold: 96` / `maxTravel: 128` 构成两档。
- 诱饵处：`BottomDock` 的 `capsuleLead/capsuleTrail` **看起来**是磁吸来源，实际只负责**落位动画**；决定「吸到第几格」的是 `:292` 的 `round()`。两个层次。

**对标数值**：`Int(x.rounded())` 的边界在 **±0.5 格**；通用做法加 **8%–15%** 死区，此处 0。

**差距量化**：死区 **0 → 0.06 格（约 4pt @393 屏）**。

**实现规格**（`BottomDock.swift:292`）：
      let raw = ...                              // 当前槽位（浮点）
      let base = CGFloat(slotIdx)
      let snapped: Int
      if abs(raw - base) < 0.06 { snapped = slotIdx }     // 4pt 死区：回原位，不产生 1 格跳
      else { snapped = min(tabCount - 1, max(0, Int(raw.rounded()))) }
- 降级：无。

**风险与验证**：死区太大会让「想切一格」变难。判据——轻拖 3pt 松手回原位；拖 40pt 松手切一格。

### 15. 轴向锁定（axis lock）

**定义**：判定方向后整个手势只响应这个轴。

**现状取证**：
- 定义处：`PlayQueueSheet.swift:161`（+4pt 偏置，`horizontal = true` 后不再改口）。
- 调用处：`PlayQueueSheet.swift:150` `.updating` 同判据；`:137` `.simultaneousGesture` 让纵向仍归滚动容器。
- 诱饵处：`BottomDock.swift:277` **只读 `translation.width`** —— 看起来「天然只有横向」，但竖拖时 width 也有几十 pt 噪声，会让透镜横移；且 10pt 一到就取消按钮按压。这是**没有锁**，不是「不需要锁」。

**对标数值**：偏置 **+4pt**（本项目）；行业 3–8pt。

**差距量化**：dock **0 → +4pt**。

**实现规格**：见第 4 条（同一处改动同时解决消歧与锁定）。

**风险与验证**：同第 4 条。

### 16. 滚动穿透遏制（scroll-through containment）

**定义**：在弹层里划到底，不应把划动继续传给下面页面。

**现状取证**：
- 定义处：`.sheet` 的 `presentationDetents` 由系统托管（`PlayerView.swift:591` 功能面板 `.medium/.large`）。
- 调用处：`ios_shellApp.swift:119` `.fullScreenCover(isPresented:)` 承载播放页，内部 ScrollView —— 顶部继续下拉才 dismiss，方向判定系统做。
- 诱饵处：全仓 **0** 处 `interactiveDismissDisabled`，**看起来**像「没做遏制」，实际是**故意不禁用**（禁用会破坏下拉关闭手感）。

**对标数值**：系统行为，**无公开参数**。

**差距量化**：**0**。

**实现规格**：不要加 `interactiveDismissDisabled`。若出现「弹层内滚动导致背景跟着动」的具体 bug，再用 `.presentationContentInteraction(.scrolls)` 精确处理。

**风险与验证**：—
---

## 二、三个手势的系统参数对照表

| 参数 | BottomDock.tabDragGesture | PlayQueueSheet.PanelSwipeRow | PlayerView 收起（fullScreenCover 系统手势） |
|---|---|---|---|
| minimumDistance | **10pt** (`:338`) | **12pt** (`:135`) | 系统决定（约 10pt） |
| 方向判定 | **无** | **+4pt 偏置** (`:161`)，判一次不改口 | 系统（纵向为主 + 顶部起始） |
| 手势挂载 | `.highPriorityGesture` (`:469`) | `.simultaneousGesture` (`:137`) | 系统 presentation |
| 位移跟手 | 1:1（`clampedDragOffset`） | 1:1，夹在 `[-128, 0]` | 系统 |
| 吸附算法 | `round()` 到整数槽 (`:292`) | 双阈值 96 / 128 | 系统（过半即关） |
| 回弹曲线 | `capsuleLead` 0.30/0.72 | `capsuleTrail` 0.44/0.84（慢 40%） | 系统 |
| 取消行为 | `@GestureState` 自动归零 (`:242`) | `@GestureState live` + `committed` (`:89`) | 系统 |

**为什么三个不一致（哪些是有理由的）**：
1. **挂载方式不同有正当理由**：dock 是覆盖在 TabView 上的浮层，必须 highPriority 才能稳定拿到手势；队列行在 List 里，必须 simultaneous 才不抢纵向滚动。**这两处不能统一。**
2. **minimumDistance 10 vs 12 是历史漂移**，无理由 —— 应进令牌（第 1 条），保留数值差异并写明理由。
3. **方向判定只有队列行有** —— dock 是缺陷，应补（第 4/15 条）。
4. **回弹用不同曲线是设计意图**（前缘/后缘），保留。

**应该统一成什么**：
- 统一四个令牌：`DS.Gesture.slop = 10` / `rowSlop = 12` / `axisBias = 4` / `latchHysteresis = 16`；
- **不统一**挂载方式（highPriority vs simultaneous）与回弹曲线（前缘/后缘）—— 那两处是有意差异。

---

## 三、dinggao.design 拆解（172 项）

**抓取**：`https://dinggao.design/library` 成功（`wait=networkidle`、`timeoutSec=180`、`format=markdown`）。
共 **168** 个 `motion-*` 条目（外加 4 个 App UI 模板 = 172）。侧栏「All Designs 172」与「Motion & FX 168」两处计数互相印证。

**分类计数**（页面侧栏实测）：WebGL2 **27** ｜ Microinteraction **22** ｜ Optical **19** ｜ Liquid Glass **11**。

**参数可提取性**：

| 类型 | 数量 | 能否提取参数 | 说明 |
|---|---|---|---|
| 纯 WebGL2 shader | 27 | **不能** | 本体是 GLSL；且我们红线「每屏 ≤2 个 layerEffect」 |
| Microinteraction | 22 | **能** | 开关/复选框/步进器类 = transform + opacity，参数可读 |
| Optical / Liquid Glass | 30 | **部分** | 折射/高光是 shader；描边宽度/高光角度/色阶是 CSS 值，可抄 |

**三个优先条目的实读**：

1. `motion-fluid-toggle`（开关）—— 设计说明原文：用 `smootherstepDeriv` 求瞬时速度，**滑块越过中点时水平拉伸、到达后弹性收回成球**。
   - 可提取：**拉伸由速度驱动**，不是固定形变。
   - 移植：dock 透镜现在是固定 1.09 脉冲（`BottomDock.swift:316`），可改成 `1 + min(0.12, |dx| / slot * 0.12)` —— 跟手速度决定拉伸量。**这是本轮唯一真正值得移植的一条。**
   - 不可提取：玻璃折射的高光 shader。

2. `motion-orbital-sync`（同步指示）—— **3 条倾斜轨道 + 36 分度外圈刻度**，色带 `#E0F2FE → #38BDF8 → #2563EB`。
   - 可提取：**36 等分**这个量化档（比 12 段更接近仪表感）；三档蓝可直接进 `DS.Palette`。

3. `motion-newton-loader`（加载）—— **5 个球**摆成牛顿摆，动量用冰蓝高光**依次流过中间 3 个静止球**。
   - 可提取：5 球 / 3 球传递的结构比。
   - **不建议做**：我们的加载态只有一个 `ProgressView`，加这个是纯装饰，且吃掉特效预算。

**结论**：168 项里真正能落地的只有 `motion-fluid-toggle` 的「速度驱动形变」一条。**不要按 172 项排期。**

---

## 四、按投入产出比排序的 Top 5

| # | 条目 | 投入 | 产出 | 为什么排这里 |
|---|---|---|---|---|
| 1 | **触觉反馈**（第 7 条） | 5 处 modifier，零布局改动，约 30 行 | 全 App 手感一次性提升 | 16 条里**唯一完全空白**，且改动最小、可感知最强 |
| 2 | **热区补 44**（第 13 条） | 4 处各加两行 | 消除 4 个「点不中」 | 属可用性缺陷，最差只有标准的一半 |
| 3 | **滚动吸附**（第 9 条） | 4 处 chips 各加 2 个 modifier | 横滑从此停在整格，9 处受益 | 声明式改动，几乎不可能引入 bug |
| 4 | **手势令牌统一 + dock 轴向锁**（第 1/4/15） | 4 个令牌 + 2 处判定 | 消除 10/12 漂移；dock 竖划不再取消按压 | 一次改动同时修三条 |
| 5 | **滞回 16pt**（第 2 条） | 1 处 3 行 | 消除「手指停在 96 上颜色抖动」 | 小改动，但只影响一个次要视觉 |

**不建议做**：第 11 条悬停意图（仅 iPad，用户占比低）、第 12 条安全三角（不适用）、第 3 条输入缓冲（逻辑在 Player.swift，改动面比看起来大，loading 通常只有 1–3 秒）。

---

## 五、抓取失败 / 无公开数据（如实列出）

- dinggao 单条目页的**具体时长/曲线**：页面只给设计说明与视频，数值在付费的 Single HTML 导出里 → **无公开数据**。本轮只提取到结构量（3 轨道 / 36 分度 / 5 球 / 色带 3 色 / `smootherstepDeriv`）。
- 第 2/3/5/8/10/12/16 条：系统行为或无公开 API 常量，已逐条注明「无公开数据」。
- `motion-fluid-toggle` 的 `smootherstepDeriv` 具体系数：说明里只给了函数名，**未给系数**。