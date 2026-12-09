# X 语料补漏：showreel 规格 / 滚动转场可行性 / Banned 全量取证

> research-perf ｜ 2026-12-10 ｜ 补齐上一轮漏读的两节 + 重做 Banned 审计（带代码原文）

## 0. 本轮读到的范围（先说清读了什么）

| 文件 | 行段 | 内容 |
|---|---|---|
| `X-汇总-去重清单.md` | **293–331**（第 51–57 条） | 六、Opus 5.5 出片周 showreel 一句话 Prompt |
| `X-帖子汇总.md` | **57–69**（`## 3`，10 条） | 动画、缓动与微交互 |
| `X-帖子汇总.md` | **98–111**（`## 7`，11 条） | 滚动、吸顶、视差、滚动显现与页面转场 |

---

## 1. 缺口 1：showreel 的「锁死规格」逐条提取

| 作者 / 日期 / status | 时长 | BPM | 分辨率 | fps | 循环 | 其它硬约束 |
|---|---|---|---|---|---|---|
| @stephanlivera 2026-09-25 / 2103315922098470926（源头，1.6 万赞） | **15s** | — | — | — | — | 体裁锁死「résumé showreel」，强度锁死「go all out」 |
| @ajith_io 2026-09-25 / 2103449416325890146 | 15s（复跑同题） | — | — | — | — | 渲染器指定 Remotion |
| @ajith_io Distilbook / 2103541149709615243 | **30s** | — | — | — | — | — |
| @itisRazak Distilbook / 2103517930424332386 | **40s** | — | — | — | — | — |
| @sudo_kiran 2026-09-27 / 2104194783178785203 | **40s** | — | — | — | — | 产品演示 |
| @twoclipping 2026-09-23 / 2102554209166000267 | **20s** | 由「Song with a clear drop」隐含 | — | — | — | **one move per bar**；the drop 时「circle opens out of the button into a dark scene」 |
| @notdwd / 2104138101102621133 | **7.5s** | — | — | — | — | prompt-to-website 揭示 |
| @notdwd / 2104401208958230764 | **12s** | — | — | — | — | 方形产品 sting |
| @elie2222 2026-10-05 / 2107186094777434454 | 未锁死 | — | — | — | — | 每帧 = time t 的纯函数；headless Chrome 截图 + ffmpeg 编码；单条成本 <$1 |
| 中文区 @dotey 2103683057689522564 / @AxtonLiu 2102827887732932956 / @aiwarts 2103419586964316483 | 12 分钟 / 83s / 30s | — | — | — | — | 讲解类，非 UI 动效 |
| **Liquid Glass 主 Prompt**（`清单:96`，@motion_conquest 2103510103622308152） | 16s 无缝循环 | **120** | **1440×1440** | **60** | **seamless loop，8 bars** | 「something happens on every beat」；「slow parallax drift **12px per bar max**」 |

### 可复用句式（我从 11 条里归纳的模板，不是抄某一条）

```
Make a {DURATION}-second {GENRE} at {W}×{H}, {FPS}fps, {BPM}BPM × {BARS} bars, seamless loop.
One action per bar; nothing happens off-beat. Max drift {N}px per bar.
Each beat = {EVENT}. Banned: {LIST}.
```

映射到我们 app：**我们的「一拍」是 0.5s（120BPM）**，所以「一件事/拍」= 每 500ms 允许一个视觉事件；「半拍」= 250ms 是 dead-time 上限（与 `清单:102` 的 dead time 规则一致）。这条给了上一轮 Doherty 模型一个出处。

---

## 2. 缺口 2 `## 3` 动画/缓动/微交互（10 条）

| # | 帖（作者/日期/status） | 提取到的数值 | 类型 | iOS 17 可否 |
|---|---|---|---|---|
| 1 | @shao__meng 2026-07-13 / **2076466672911970772** | 入场 **ease-out**、移动 **ease-in-out**、hover **ease**、匀速 **linear**；总时长 **≤300ms**；**按钮 100–160ms**、**tooltip 125–200ms**、**下拉 150–250ms**；**stagger 30–80ms**；禁 **scale(0)**；只动 transform/opacity | 可执行规则 | ✅ 全可用。对照我们：`snappy` 194ms 落在**按钮档 100–160 之外**（慢 34–94ms）；`DSCrossfade.skeleton` 的 240ms 淡入 + 100ms 延迟 = **340ms**，超 ≤300ms 上限 |
| 2 | @AdamFard_ 2026-11-09 / 2119810626415370571 | **5s** 1:1 无缝 loop；**16px 圆角**；spring easing；书签数字 **171→172**；禁镜头移动/Logo/额外文字 | 视觉约束 | ✅ 圆角 16 = 我们 `DS.Radius.l`；数字滚动我们已有 `.contentTransition(.numericText())` |
| 3 | @twoclipping 2026-09-24 / 2103273003555402193 | springs + **轻微 overshoot**；**beat grid**；**4× subframes**；ffmpeg **tmix**；禁 bouncy/粒子/glow/渐变 | 视频渲染工艺 | ⚠️ **subframes 与 tmix 是离线渲染专用**，iOS 实时动画不需要也不该有；beat grid 可映射（见 `1 句式） |
| 4 | @GitHub_Daily 2026-11-22 / 2124291793898574196 | Animation Handbook：176 种可试玩动画；方法「什么动/何时动/怎么动」 | 资源 | ⚠️ 资源，非参数 |
| 5 | @shao__meng 2026-07-11 / 2075764484027932963 | 指名动效类型：Push Slide / Staggered Entrance / Scroll-driven Transform / Sliding Indicator + Drawer / **FLIP Reorder** / **Drag + Spring** / 3D Card Flip | 命名法 | ✅ 我们已有 FLIP（`PlayerView:2593`）、Drag+Spring（`PlayQueueSheet`）、Sliding Indicator（`BrowseView:873` matchedGeometryEffect） |
| 6 | @xin_pai88825 2026-12-07 / 2129788708459254109 | 术语表：触摸容差 / 滞回 / 输入缓冲 / 手势消歧 / 指针捕获取消 / 惯性滚动 / 吸附 / 橡皮筋 / 悬停意图 / 感知延迟 / 帧间隔 / **可中断弹簧** | 词典 | ✅ 我们 `PlayQueueSheet:176` `.updating($live)` 已是「指针捕获取消」的正确实现 |
| 7 | @chris_bgp 2026-12-06 / 2129467125962027048 | 词汇：microinteractions / easing curves / spring physics / **duration scale** / stagger / **shared element** / **interruptible** / hover intent / **scroll-linked** | 词典 | ✅ 「duration scale」= 我们缺的那层（7 条弹簧没有档位命名） |
| 8 | @Janm_uiux 2026-11-26 / 2125790947179159610 | 一句话：`Apply a smooth [animation type] effect … natural easing, refined timing, and fluid transitions.` | 反例 | ❌ **这是空话模板**，正是 `清单:263` 批评的「别说好看一点」。我们落规格时不能用这种句式 |
| 9 | @meow2149 2026-11-23 / 2124761539991548288 | UI Moments：1065 个可调参示例，可导出 HTML/CSS/React 或带参数的 prompt | 资源 | ⚠️ 取参工具，非参数本身 |
| 10 | @panera4 2026-11-22 / 2124347432351760468 | 推荐 Motion / DesignBookmark / Emil Kowalski skills | 资源 | ⚠️ 同上 |

**本节唯一可直接落地的硬数字**：@shao__meng 的 **100–160 / 125–200 / 150–250 / ≤300 / stagger 30–80ms**。它比我们现有的 `DS.Motion` 粒度更细（按控件类型分档），而且与 `清单:101` 的 spring 规范**不冲突**（一个是时长上限，一个是曲线形状）。

---

## 3. 缺口 2 `## 7` 滚动/吸顶/视差/转场（11 条）

| # | 帖 | 提取到的机制/数值 | web-only? | iOS 17 做法 |
|---|---|---|---|---|
| 1 | @yupi996 2026-10-07 / 2107735426769551691 | 六术语：Scroll-triggered / Scroll-linked / **Parallax** / **Sticky** / **Scroll Snap** / **Horizontal Scroll** | 概念层 | ✅ Sticky = `LazyVStack(pinnedViews: .sectionHeaders)`；Snap = `.scrollTargetBehavior(.viewAligned)`（iOS 17）；Horizontal = `ScrollView(.horizontal)`；Parallax = `.scrollTransition`（iOS 17） |
| 2 | @CY160909 2026-12-05 / 2129082110518383009（Scrolltide skill） | 滚动控制**影片进度**、多层视差 + 空间纵深、路径动画、**纵向驱动横向**、电影式镜头/文字 | 部分 web-only | ⚠️ 影片进度 = `AVPlayer.seek` 由滚动偏移驱动，但 iOS 17 无 `onScrollGeometryChange`（18+），只能 `GeometryReader + PreferenceKey` 每帧算 → **能，但掉帧风险高**；纵向驱动横向同理 |
| 3 | @awe0_io 2026-11-25 / 2125518437959229762（scroll-craft） | 视频随滚动推进、**固定区块 + 横向滚动**、视差/景深、文字逐行出现 | 部分 web-only | ✅ 固定区块 = pinnedViews；逐行出现 = stagger 30–80ms；❌ 视频 scrub 同 #2 |
| 4 | @awe0_io 2026-11-29 / 2126892475155648869（Oil Motion） | 滚动拆解、鼠标跟随转头、进度条前后控制、**手机倾斜改变朝向**（陀螺仪） | web 交互 | ⚠️ 鼠标跟随→iOS 无 hover；手机倾斜 = CoreMotion（我们有权限吗？**目前 Info.plist 无 motion 权限**）→ **不可直接照搬** |
| 5 | @vintcessun 2026-12-04 / 2128741852253913385 | 用 Playwright 在桌面/移动按滚动段落截图验收 | 验收方法 | ✅ 方法可移植：我们用 XCUITest 截图 + 分段 scroll 校验（不是代码能力） |
| 6 | @LiuweijiaVip 2026-11-10 / 2120113638535225571 | 固定 Canvas 单视口、滚动驱动 **12 步**序列、3D 卡片透视倾斜翻转、转场用**硬切 + 局部像素涂抹**、**避免滚动劫持** | 否（但有 shader 部分） | ✅ 12 步序列 = 12 个 `scrollTransition` 阈值；3D 倾斜 = `rotation3DEffect`；**硬切**与 @motion_conquest 的「禁止 crossfade」同向；❌ 像素涂抹需 Metal shader |
| 7 | @shushant_l 2026-08-10 / 2086753705203040316 | **3500–4500px sticky stage**、分前中后景、深度视差、指针响应；**rAF + smoothstep**；reduced motion；滚动控制平移/缩放/透明度/模糊/亮度/饱和度 | web-only（px 尺度） | ⚠️ sticky 可；**3500–4500px 在手机上 = 5–9 屏**，照搬会变成超长滚动 → 折算成「**1.2–1.5 屏**的 hero stage」才合理；smoothstep 用 `.timingCurve(0.45,0,0.55,1, duration:)` 近似 |
| 8 | @sairahul1 2026-08-14 / 2088225023115047135 | 原文：`Add scroll-reveal and hover states. Subtle. 200–300ms. Nothing bounces. Touch nothing else.` | 否 | ✅ **最可直接落地的一条**：scroll-reveal 200–300ms、**Nothing bounces**（= ζ≥0.9）；hover 在 iOS 改按压 |
| 9 | @SolhawkGo 2026-12-08 / 2130224097334620443 | 把「高级一点」换成：便当网格 / 玻璃拟态 / 弹簧动画 / 滚动显现 / 视差 / 吸附 / 滚动驱动 / 粘性 / 横向 / 逐帧 / 滚动叙事 | 词典 | ✅ 词汇层 |
| 10 | @FinanceYF5 2026-11-12 / 2120768373386612793 | GSAP Skills 处理 easing/timeline/scroll animation；联动参考 Oil Motion | 资源 | ⚠️ GSAP 是 web 库，**不可用**；但它的 easing 命名（power/expo/back）可映射到 `.timingCurve` |
| 11 | @xulijian1994 2026-12-02 / 2127956105028608168 | Vibe Coding UI 动效教程：页面转场、卡片展开、列表重排 | 资源 | ⚠️ 与我们 `CardZoomTransition` / FLIP 同题 |

**结论**：11 条里真正 **web-only** 的是 3 条（#2 影片 scrub、#4 陀螺仪、#7 3500px 尺度）；其余 8 条的概念 iOS 17 都有对应 API。**没有一条需要 Lenis**——Lenis 只在「接管滚动惯性」这一件事上不可替代，而我们从来不需要它。

---

## 4. 缺口 3：Banned 全量取证（带代码原文，修正上轮错数）

### 4.0 先认错：上轮我写「chevron 8 处 3 种规格」是错的

全量 grep 后是 **14 处 / 7 种规格（含 1 处未设字体）**，跨 7 个文件。上轮只看了 AlbumView 一个文件就下了结论。

### 4.1 icon weight 不匹配 —— 完整清单（14 处）

| # | 文件:行 | 代码原文 | 字体档 | 颜色 |
|---|---|---|---|---|
| 1 | `ShelfView.swift:529` | `Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)` | caption | tertiary |
| 2 | `ShelfView.swift:573` | 同上 | caption | tertiary |
| 3 | `PlayerView.swift:371` | `Image(systemName: "chevron.down").font(DS.Font.body.weight(.semibold))` | body+semibold | 继承 |
| 4 | `PlayerView.swift:2311` | `Image(systemName: "chevron.right").font(.caption)` | caption | 继承 |
| 5 | `BrowseView.swift:742` | `Image(systemName: "chevron.left")` + `Text("全部分类")` | **未设字体** | 继承 |
| 6 | `SourcesView.swift:324` | `Image(systemName: "chevron.up.chevron.down").font(.caption2)` | caption2 | 继承 |
| 7 | `MiniPlayerBar.swift:154` | `Image(systemName: "chevron.down").font(DS.Font.footnote.weight(.semibold))` | footnote+semibold | 继承 |
| 8 | `MiniPlayerBar.swift:222` | `Image(systemName: "chevron.up").font(DS.Font.footnote.weight(.semibold))` | footnote+semibold | 继承 |
| 9 | `AlbumView.swift:719` | `Image(systemName: "chevron.down").font(DS.Font.minimum.weight(.semibold))` | minimum+semibold | heroSecondary |
| 10 | `AlbumView.swift:1234` | `Image(systemName: "chevron.right").font(DS.Font.minimum)` | minimum | 继承 |
| 11 | `AlbumView.swift:1304` | `.font(DS.Font.minimum)` + `.foregroundStyle(DS.Palette.onSurfaceVariant)` | minimum | onSurfaceVariant |
| 12 | `HqBooksView.swift:168` | `Image(systemName: "chevron.right").font(.caption)` | caption | 继承 |
| 13 | `HqBooksView.swift:203` | `Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)` | caption | tertiary |
| 14 | `FollowedAnchorsView.swift:102` | `Image(systemName: "chevron.right").font(DS.Font.minimum)` | minimum | 继承 |

**7 种规格**：`.caption` ×5、`.caption2` ×1、`DS.Font.minimum` ×3、`DS.Font.minimum.weight(.semibold)` ×1、`DS.Font.footnote.weight(.semibold)` ×2、`DS.Font.body.weight(.semibold)` ×1、**未设** ×1。颜色 4 种（tertiary ×3 / onSurfaceVariant ×1 / 继承 ×9 / heroSecondary ×1）。

**统一规格建议**：`.font(DS.Font.minimum)` + `.foregroundStyle(DS.Palette.onSurfaceVariant)`，8 行要改（1/2/3/4/5/6/7/8/12/13 → 10 处需动，因为 minimum 已是 11pt，比 caption 小 1pt；chevron.down 在播放页/迷你条是**动作按钮**不是 disclosure，应归入 `DS.Font.body` 档而不是最小档——所以真正要统一的是 **disclosure 类 9 处**）。

### 4.2 colored gradients on UI chrome —— 全仓 10 处渐变，chrome 上 2 处

| # | 文件:行 | 代码原文（截断） | 层级 | 判定 |
|---|---|---|---|---|
| 1 | `ShelfView.swift:672` | `LinearGradient(colors: [Color(hue:…0.82), Color(hue:…0.58)])` | 封面占位（content） | ✅ 合规 |
| 2 | `PlayerView.swift:2156` | `LinearGradient(colors: [Theme.accent.opacity(0.7), .black])` | 播放页背景兜底（content） | ✅ 合规 |
| 3 | `PlayerView.swift:2170` | `LinearGradient(stops: [.black 0.35 → clear 0.22 → clear 0.72 → .black 0.72])` | 背景压暗（content） | ✅ 合规 |
| 4 | `PlayerView.swift:2198` | `LinearGradient(colors: [Theme.accent, Color.indigo, Color.black])` | 海报占位（content） | ✅ 合规 |
| 5 | **`PlayerView.swift:2449`** | `LinearGradient(colors: [Theme.accent, Theme.accent.opacity(0.72)])` 填在 `SheetPrimaryButtonStyle` 的按钮底 | **按钮 = chrome** | ❌ **违规** |
| 6 | **`BottomDock.swift:432`** | `strokeBorder(LinearGradient(colors: [DS.Palette.primary.opacity(0.55), DS.Palette.primary.opacity(0.12)]))` 描边 dock 胶囊 | **dock = chrome** | ❌ **违规**（描边也是彩色渐变） |
| 7 | `BottomDock.swift:795` | `LinearGradient(colors: [Theme.accent, Color.black])` | 唱片封面占位（content） | ✅ 合规 |
| 8 | `AlbumView.swift:1414` | `LinearGradient(stops: [surfaceDim 0 → 0.55 → 1])` | 内容区与背景融合带（单色） | ✅ 合规（非彩色） |
| 9 | `CategoryTiles.swift:216` | `LinearGradient(colors: [palette.top, palette.bottom])` | 分类插画（content） | ✅ 合规 |
| 10 | `CategoryBanner.swift:85` | `LinearGradient(colors: [.black.opacity(0), .black.opacity(0.5)])` | 横幅压暗（content） | ✅ 合规 |

→ 上轮我只点了 #5，**漏了 #6**。两条都要改：换成实色（`Theme.accent` / `DS.Palette.primary` 单色）。

### 4.3 heavy drop shadows —— 全仓 12 个 `.shadow(...)`，超重 2 处

| # | 文件:行 | 代码原文 | 参数 | 判定 |
|---|---|---|---|---|
| 1 | `PlayerView.swift:388` | `.shadow(color: DS.Palette.contentShadow, radius: 24, y: 12)` | 黑 **30%** / r24 / y12 | ❌ 超重（规范 12% / r≤15 / y5） |
| 2 | `AlbumView.swift:1289` | 同上 | 黑 30% / r24 / y12 | ❌ 超重 |
| 3-4 | `PlayerView.swift:2649-2650` | `DS.Glass.shadow()` 双层 | 18%/r12/y6 + 8%/r2/y1 | ✅（main 18% 略高于规范 12%，但属令牌级偏差） |
| 5-6 | `HomeView.swift:221-222` | `cardShadows.main/.contact` | 来自 `DS.Glass.shadow()` | ✅ |
| 7-8 | `HomeView.swift:315-316` | 同上 | 同上 | ✅ |
| 9-10 | `HomeView.swift:412-413` | 同上 | 同上 | ✅ |
| 11-12 | `HqBooksView.swift:210-211` | `bannerShadows.main/.contact` | 同上 | ✅ |
| 13-14 | `PlayQueueSheet.swift:59-60` | `shadow.main/.contact` | 同上 | ✅ |

→ 超重就是那 2 处（上轮结论正确），但它们共用 `DS.Palette.contentShadow = 黑 0.30`（DesignTokens），所以修法有两种：改令牌（影响 2 处）或就地覆盖。**建议改令牌为 0.12 / radius 改由调用点给 15 / y 改 5**。

### 4.4 其余 banned 项复核（结论不变，补证据）

| 项 | 结论 | 证据 |
|---|---|---|
| bouncy / elastic | 犯 1 | `DesignTokens` `capsuleLead = spring(response: 0.30, dampingFraction: 0.72)` → 3.84% |
| overshoot > 3% | 犯 1 | 同上 |
| particle bursts | 清白 | `grep -c "particle\|CAEmitter" = 0` |
| neon glows | 清白 | 最亮是 `discRing` = `Color.white.opacity(0.9)` 1px 环（描边） |
| glass on glass | 疑似 2 | `BottomDock.swift:428`（`.dsGlass(.control, tension…)`）与 `:935`（`content.dsGlass(.container)`）同一视图链；`MiniPlayerBar.swift:14` 与 `:256` 同文件两层 |
| crossfades | 犯（分类后 2/13） | 见 research-perf.md（x/）`5 |
| dead time > 半拍（250ms） | 犯 | 详情 2–3s、搜索 ≤4s（`SourceRegistry.kt:304,640-641`、`SearchEngine.kt:56`） |

---

## 5. 修正上轮结论（诚实记录）

| 上轮说法 | 实际 |
|---|---|
| chevron 8 处 3 种规格 | **14 处 7 种规格**（含 1 处未设字体） |
| chrome 渐变只 1 处 | **2 处**（`PlayerView:2449` + `BottomDock:432`） |
| 重投影 2 处 | ✅ 仍是 2 处，但根因是令牌 `contentShadow` 30% 而非调用点 |

---

## 6. 本轮新增可落地项（按 ROI）

| # | 动作 | 数值 | 出处 |
|---|---|---|---|
| 1 | 按控件分档时长 | 按钮 **100–160ms**、下拉 **150–250ms**、tooltip **125–200ms**、stagger **30–80ms**；总时长 **≤300ms** | @shao__meng 2076466672911970772 |
| 2 | 修 chrome 彩色渐变 2 处 | `accent` 单色 + `primary` 单色描边 | `PlayerView:2449` / `BottomDock:432` |
| 3 | chevron 统一（disclosure 9 处） | `DS.Font.minimum` + `onSurfaceVariant` | `4.1` 清单 |
| 4 | 重投影令牌 | 30%→**12%**、radius 24→**15**、y 12→**5** | `4.3` |
| 5 | scroll-reveal 规格 | **200–300ms**、**Nothing bounces**（ζ≥0.9）、只动 transform/opacity | @sairahul1 2088225023115047135 |