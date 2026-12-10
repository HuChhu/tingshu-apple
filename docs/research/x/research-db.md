# X 语料 → Prompt 工程方法论（research-db）

语料：`docs/research/x-corpus/` 三份（173 帖全文 1465 行 / 去重清单 373 行 / 分类汇总 143 行）
引用格式：@作者 + 日期 + status id + 文件:行号，可逐条回查。

---

## 一、语料的自我边界（先抄下来，避免把它当全网真理）

`X-汇总-去重清单.md:5-11` 自己写明：X 不开放全量搜索、`browser.open` 直开 x.com 被拦，只能靠转载站/GitHub/设计周刊交叉核对；**能找回 80+ 条带真实链接 + ~10 条无线索**；5 条已删帖只有镜像；Glisse 的「反编译 macOS 着色器、GLSL 1:1」**在仓库里看不到 GLSL 文件，存疑**。
→ 我们引用时只引这 80+ 条里**带 status id 且句子可验证**的，其余标注「线索」。

---

## 二、4 层结构（逐层给证据）

清单 `:12-23` 的原文结构，加上每条对应的可验证帖子：

| 层 | 清单原文（行号） | 代表帖子（id + 日期） | 关键内容 |
|---|---|---|---|
| **L1 先叫名字** | `:14` | @showheyohtaki 2026-10-08 `2108065874511077598`；2026-10-10 `2108769747953488004` | 「パララックス／スティッキー／スクロールスナップ」「ドロワー／アコーディオン／トースト」——**用名字而不是形容词**要求 AI |
| **L2 给具体数字** | `:15` | @kvnkld 2026-06-16 `2066863634949779464` | 过渡统一 `cubic-bezier(0.22,1,0.36,1)`，弹出 `cubic-bezier(0.35,1.55,0.65,1)`；「抽屉左侧打开宽 40%、0.4s、页面变暗」 |
| **L3 定边界** | `:16` | @ZacharyZhang 2026-11-25 `2125643199158817074` | 「九成黑白灰 + 一成单色；间距常规 1.5 倍；4px 栅格只用 4/8/12/16/24/32；24px 外框装 18px 图标、线 1.5px；**平时藏次要按钮**」 |
| **L4 给结构** | `:17-18` | @motion_conquest 2026-09-25 `2103510103622308152`（Prompt 回复 `2103777971534495911`）；全文 `X-汇总-去重清单.md:87-104` | `<role> / <inputs> / <direction> / <structure> / <build> / Banned` 六段，10,362 字符 |

**L4 的 `<direction>` 才是真正的规格来源**（`X-汇总-去重清单.md:100-102` 原文），可直接量化：

- 玻璃：`backdrop blur 12px + saturate 190% + brightness 1.08` 只是起点；**边缘折射最强、10–16% 白 tint、1px 左上 rim + 右下反向高光、接触阴影 `0 10 30 @12% black`**
- 弹簧：**morphs `response 0.45 / damping 0.86`；presses `0.25 / 0.72`；pointer snap `0.3 / 0.9`；overshoot ≤3%**
- 硬规则：**glass never sits on glass**、同心圆角 `inner = outer - padding`、玻璃合并像水滴**不做 crossfade**
- Banned：bouncy/elastic、overshoot>3%、particles、neon、UI chrome 上用彩色渐变、重阴影、glass-on-glass、圆角/图标粗细不匹配、emoji、crossfade、超过半拍的 dead time

**对照我们**（`DesignTokens.swift`）：`snappy = spring(0.28, 0.90)`（:234）、`smooth = spring(0.42, 0.86)`（:236）、`capsuleLead(0.30, 0.72)`、`capsuleTrail(0.44, 0.84)`、`islandBreathe(0.38, 0.80)`、`depthIn(0.52, 0.88)`。
→ 三组比对：**pointer snap 0.3/0.9 ≈ 我们的 snappy 0.28/0.90（Δresponse 0.02）**；**morphs 0.45/0.86 ≈ smooth 0.42/0.86（Δ0.03）**；**presses 0.25/0.72 ≈ capsuleLead 0.30/0.72（damping 完全一致，response 差 0.05）**。
结论：**令牌层不需要改**，我们缺的不是数值，是「哪个场景用哪个令牌」的映射表（见 §四）。

---

## 三、必答 1：@showheyohtaki 四份词典，哪些该进设计系统

四份原始帖（都是图片词典）：
- 动画名 `2108065874511077598`（2026-10-08）
- UI 部件名 `2108769747953488004`（2026-10-10）
- 摄像机运动/切换 `2109112248832503895`（2026-10-11）
- 动效演出名 `2109840044554891464`（2026-10-13）

**该纳入（12 个）**——判据：我们代码里已有对应实现或已有需求，缺的只是「名字」：

| 术语 | 我们的对应实现 | 纳入形式 |
|---|---|---|
| Drawer / Bottom Sheet | `PlayerView` 9 个 sheet、`PlayQueueSheet` | 规范里统一叫 **Bottom Sheet**，分 detents `.medium/.large` |
| Tab Bar | `BottomDock`（5 格 + 中央圆钮） | 叫 **Tab Bar + Center Action**，不叫「底栏」 |
| Accordion | `facetRow` 的 12 行展开（`BrowseView`） | 叫 **Accordion Row**，展开 0.28s |
| Toast | `CrashLog` 分享、`playerToast`？ | 叫 **Toast**，1.8s 自动消失 |
| Scroll Snap | 无（未做） | 章节横向翻页若做，叫 **Scroll Snap**（`.scrollTargetBehavior(.viewAligned)`） |
| Parallax | 专辑页 hero 背景（若有） | 叫 **Parallax Header**，位移 ≤ 12% 高度 |
| Sticky | `AlbumView` 的分页条 | 叫 **Sticky Bar** |
| Skeleton | `gridSkeleton`/`tileSkeleton`（`BrowseView`） | 叫 **Skeleton**，shimmer 2.0s |
| Stagger | 播放页 FLIP 三元素 | 叫 **Stagger**，间隔 25ms（`PlayQueueSheet:215` 已用） |
| Overshoot | `DS.Motion.bouncy` | 统一 ≤3%（对齐语料禁令） |
| Mask transition | 无 | 不做（成本高、收益低） |
| Crossfade | `DSCrossfade`（本轮已建） | 保留，但**只用于内容替换**，玻璃合并禁用 |

**不纳入（4 个）**：摄像机运动整套（FPV / rack focus / whip pan / dolly zoom）——我们是音频 App，没有镜头语言；只有「rack focus」能勉强映射到「模糊→清晰」，但那正是我们不该做的（每屏 layerEffect 上限 2）。**理由：词库的价值在于"省去 AI 猜"，这类词在我们域内猜错概率 100%。**

---

## 四、必答 2：@kloss_xyz 的 premium UI/UX architect Prompt

出处：`X-173帖全文.md:69-77`（2026-02-04，`2018869093789728799`，likes 4310）。原文只留到 `<role>`（长 Prompt 被 X 截断，清单 `:5` 也提醒过），但帖子正文把**流程**说全了：

> "It **audits every screen, every component, every pixel**, and then delivers you a **phased design plan to review and approve**."

可提炼的**四段检查清单**（这就是我们要复用的部分，不是它的文案）：

```
A. 审计（Audit）     逐屏 → 逐组件 → 逐像素；每条问题必须给"位置 + 证据 + 建议"
B. 分级（Classify）  每条问题标 崩溃/错误/卡顿/审美（我们已有这套分级）
C. 计划（Phased）    按"改动风险 × 用户可见度"排序，**先做不改变结构的高收益项**
D. 闸门（Approve）   计划先给 Lead 看，批准后才动手；每阶段独立可回滚
```

**与我们上一轮体检报告的对照**：我们已经在 A/B 做了（`docs/research/pre-release-audit.md` 的三档分级），**缺 C 的显式排序与 D 的审批闸门**——报告里没有"先做哪条"的代价/收益栏，也没有"批准后才改"的流程位。这是可以立刻内化的部分。

---

## 五、必答 3：用 4 层结构组织我们自己的设计规范（目录树）

```
docs/design/
├── 00-词汇表.md              ← L1：只放名字 + 一句定义 + 反例（Drawer/Bottom Sheet/Toast/Skeleton…）
├── 01-令牌表.md              ← L2 数值层：颜色/字号/间距/圆角/时长/弹簧/阴影，每行"令牌名 | 值 | 用在哪 | 禁止用在哪"
├── 02-动效映射.md            ← L2：场景 → 令牌（按按钮/面板/列表/Z 轴四类，见下表）
├── 03-边界与禁令.md          ← L3：固定项 / 可变项 / 禁止项（每条带阈值，能 CI 的标 [CI]）
├── 04-组件规格/
│   ├── bottom-dock.md        ← L4：结构 + 尺寸 + 状态 + 降级 + 验收判据
│   ├── player-sheet.md
│   ├── album-header.md
│   └── list-row.md
├── 05-Prompt 模板.md         ← L4：<role>/<inputs>/<direction>/<structure>/<build>/Banned 六段骨架
└── 06-验收清单.md            ← 每页 10 条可勾选，含"禁止项已扫"一行
```

**02-动效映射表**（把语料数值直接落成表，这是最能防"越改越花"的一张）：

| 场景 | 令牌 | 值（response / damping） | 依据 |
|---|---|---|---|
| 按下 / 松手回弹 | `snappy` | 0.28 / 0.90 | 语料 pointer snap 0.3/0.9（`X-汇总:101`） |
| 面板展开 / 收起 | `smooth` | 0.42 / 0.86 | 语料 morphs 0.45/0.86 |
| 强调出现（成功） | `bouncy` | 0.50 / 0.80 | overshoot ≤3% |
| Z 轴下沉（进播放页） | `depthIn` | 0.52 / 0.88 | 现实现 |
| 内容替换 | `DSCrossfade` | 出 0.18 / 入 0.30+0.30 | 本项目已定 |
| 减弱动态 | `reduced` | easeInOut 0.15 | 系统要求 |

---

## 六、必答 4：我们现有 docs 和这套结构差在哪（逐条举证）

| 差距 | 证据（文件:行号） | 语料对应 | 修法 |
|---|---|---|---|
| **有过时事实没标注** | `LIQUID-GLASS-SPEC.md:158`「迷你播放条 展开 60pt」——2.1.0 已撤掉悬浮迷你条 | 语料 `:5` 明确"删帖要标镜像"，即**状态可追溯** | 每条规格加 `状态: 有效/已废弃(日期,原因)` |
| **数量对不上** | `LIQUID-GLASS-SPEC.md:173`「4 个 Tab」——现在 5 格（首页/分类/中央播放器/书架/我的） | — | 组件规格里写"格子数由 `BottomDock.tabCount` 单一来源" |
| **Z 轴参数与实现不符** | 规格 `:150-154` 写 `scaleEffect(0.94) + opacity(0.7)`；实现是 `ios_shellApp.swift:108` `0.96` + `:111` scrim 遮罩（注释解释过：opacity 会变灰雾） | 语料 `:100` 的 "10-16% tint" 是**区间**而非单值 → 规格应写区间 + 取值理由 | 规格改成 `0.96（0.94 在 375pt 上位移感过强）+ scrim 0.30` |
| **缺 L2 数值表** | 规格 §7 只有三行"场景→令牌"，没有「值 / 用在哪 / 禁止用在哪」 | 语料 L2 是"每个场景给数" | 建 `01-令牌表.md`（见 §五） |
| **禁令不可执行** | `LIQUID-GLASS-SPEC.md:180-193` 反面清单 9 条，全是"❌ 玻璃套玻璃"，**没有阈值、没有 CI 标记** | 语料 `Banned` 段带阈值（overshoot>3%、gap<8pt） | 每条补阈值 + `[CI]` 标记，见 §七 |
| **无 Prompt 模板** | docs 里没有任何"怎么写需求给 AI"的文件 | 语料 L4 六段 | 新建 `05-Prompt 模板.md` |

---

## 七、必答 5：禁止清单草案（防"越改越花"）

设计原则：**每条必须有阈值或机械判据；能进 CI 的标 `[CI]`，否则 `[人]`。** 现成执法器：`tools/check-token-drift.py:54-68`（禁裸 `Color.x.opacity` / `.system(size:)`）、`ios/precheck-swift.sh`、`ios/check-whitelist.sh`。

### A. 视觉（11 条）

```
V1  [CI] 禁止裸色值：Views/ 下出现 Color.white|black|gray… .opacity 即失败        （已有，check-token-drift.py:57）
V2  [CI] 禁止裸字号：.font(.system(size:)) 无同行注释即失败                        （已有，:66）
V3  [CI] 玻璃叠玻璃：同一子树内 dsGlass 嵌套深度 > 1 即失败                        （需新增 AST/正则扫描）
V4  [人] 一个屏幕最多 2 处 layerEffect / blur / mask                               （性能红线）
V5  [人] overshoot 一律 ≤3%（弹簧 damping ≥0.72），禁止 bouncy/elastic 外部曲线
V6  [人] UI chrome（dock/面板/按钮）上禁止彩色渐变；渐变只允许出现在封面/背景
V7  [人] 禁止重投影阴影：Y 偏移 ≤12、blur ≤30、黑 ≤14%
V8  [人] 同心圆角：inner = outer − padding，误差 ≤1pt
V9  [人] 玻璃与玻璃间隙 ≥8pt；玻璃高度只允许 32/40/48 三档
V10 [人] 图标 weight 只允许 regular/medium/semibold 三档；尺寸只 16/20/24/32
V11 [CI] emoji 禁止出现在 Swift 字符串里（UI 文案与注释都不允许，避免风格漂移）
```

### B. 动效（6 条）

```
M1  [CI] 所有 withAnimation 必须包 DS.Motion.adaptive(_:)，裸 .easeIn/.spring 即失败
M2  [人] 时长只允许 150/280/420/520ms 四档（= reduced/snappy/smooth/depthIn），新值要立令牌
M3  [人] 禁止 crossfade 用于「玻璃合并/拆分」；合并必须 droplet（本项目暂无此场景，锁死）
M4  [人] 列表 stagger 间隔 25ms、总时长 ≤400ms
M5  [人] 阻尼动画结束后不得有 1px 抖动（回弹位移 ≤ 目标值 3%）
M6  [人] 切 tab / 进前台的首帧动画禁止超过 1 个（避免"一进来就在动"）
```

### C. 结构（5 条）

```
S1  [CI] 新增 .swift 必须登记 pbxproj 且登记到 Sources（precheck 已有文件数校验，需扩展）
S2  [CI] import 白名单外即失败                                                     （已有 check-whitelist.sh）
S3  [人] 一个页面最多 2 个 .sheet / 1 个 .fullScreenCover；同时呈现必须走 pendingAction 串行（PlayerView:233 已实现）
S4  [人] 新增 @State 必须能回答"冷启动后它应该是多少"，否则进 ViewStateStore
S5  [人] 禁止在 body 里做 I/O：Data(contentsOf:)/JSONDecoder/UserDefaults 读
```

### D. 文案（3 条）

```
T1 [人] 禁止在 UI 里出现「设计说明式」文案（"流畅的动画""优雅地"），只写用户能做的动作
T2 [人] 数字必须有单位与等宽字体（.monospacedDigit()）
T3 [人] 错误文案必须给"下一步动作"，禁止只有「失败了」
```

**这 25 条怎么落地**：并入 `03-边界与禁令.md`；每条加 `[CI]/[人]` 与阈值；CI 三条（V1/V2/V11 + M1 + S2）先在 `check-token-drift.py` 扩展，其余靠 code review 勾选。

---

## 八、明确「不适合我们」的部分（附理由）

| 语料内容 | 为什么不适用 |
|---|---|
| 15 秒 motion showreel 模板（@stephanlivera `2103315922098470926` 等） | 那是**视频渲染**任务（Remotion/WebGL 出 mp4），我们是常驻 App，没有"成片"概念 |
| WebGL2 / SVG `feDisplacementMap` 三通道色散（@bilalgursen777 `2124806474492723244`；@twoclipping `2103835273813496100`） | iOS 17 SwiftUI 无 `layerEffect` 的色散管线；Metal shader 可做但违反「每屏 ≤2 layerEffect」 |
| Glisse「反编译 macOS 着色器 GLSL 1:1」（@kelvinzhg `2127449712064172086`） | 清单 `:10` 自己标为**存疑**（仓库无 GLSL 文件）；且我们已有原生 `UIGlassEffect`（iOS 26 分支） |
| Opus 5.5 长 Prompt 里的 32 拍分镜 `<structure>` | 面向视频时间轴，我们的"帧"是交互事件不是拍子 |
| 35 种艺术风格动画 skill（@Voxyz_ai `2109690569563746755`） | 艺术风格包，与音频工具类 App 的信息密度要求相反 |

---

## 九、Top 5（按投入产出比）

1. **建 `docs/design/01-令牌表.md` + `02-动效映射.md`**（各 ~60 行）：把 `DesignTokens.swift` 的 8 个 Motion 令牌映射到"场景→令牌→值→禁止用在哪"。零代码改动，直接消灭「规格写了 0.94、代码是 0.96」这类漂移。
2. **扩展 `check-token-drift.py` 三条新规则**（V1/V2 已有，加 V11 emoji、M1 裸动画、S3 同屏 sheet 数）：CI 时段内完成，把"越改越花"挡在合并前。
3. **把禁止清单 25 条并入 `LIQUID-GLASS-SPEC.md` §10**：现在 9 条无阈值；补阈值 + `[CI]/[人]` 标记，1 个文件。
4. **修 3 处过时规格**（迷你条 60pt / dock 4 Tab / Z 轴 0.94）：每条加「状态: 已废弃(2.1.0)」，避免下一个人照着废弃规格改。
5. **新增 `05-Prompt 模板.md`**：直接搬 `X-汇总-去重清单.md:87-104` 的六段骨架，把 `<inputs>` 换成我们的字段（设备 393×852 / iOS 17 / 令牌表路径 / 禁止清单路径），让 AI 一次就能读懂约束。
