# X 语料对照：视觉工艺（排版 / 间距 / 圆角 / 图标 / 质感）

> 作者：impl-queue　｜　日期：2026-12-10　｜　语料：`docs/research/x-corpus/`（173 帖全文 + 2 份汇总）
> 每条结论带出处：`@作者 status id` 或 `文件:行号`；方案带数值；区分「适合 / 不适合」并给原因。

## 0. 先纠正一个前提（诚实标注）

你提到语料里「mismatched corner radii」「mismatched icon weights」是 banned。**这两句在语料里不存在**：

```
grep -in 'mismatched' X-173帖全文.md        → 0 命中
grep -in 'icon weight|corner radi' X-173帖全文.md → 0 命中
```

语法里能对应的只有三条间接约束：**只用既有令牌、不新增圆角/字号**（@Mnilax article 2065161044587426265，`X-帖子汇总.md:93`）、**克制圆角**（@AdrianPunk115 status 2084538166577602899，`X-汇总-去重清单.md:163`）、**12px 圆角 + 充足留白**（@sairahul1 article 2112850602950869348，`X-帖子汇总.md:92`）。
所以下文把「不一致」按可量化的形态来找（同屏两种曲率、圆角值不在令牌上、图标字重组合数），而不是引用并不存在的原句。

## 1. 「UI 设计排版词典」那节提了哪些概念 → 逐个对照我们

那节（`X-汇总-去重清单.md:154-210`）实际是两个来源：@AdrianPunk115 的 82 条布局词典上/下篇（清单:156-170）+ @Mnilax/@ZayvenKnox 的设计系统 prompt（清单:197-207）。概念逐条对表：

| 语料概念 | 出处 | 我们 | 判定 |
|---|---|---|---|
| 8pt 间距栅格 | @chris_bgp status 2129467125962027048（`全文:1386`） | `DS.Space` 8 档：2/4/8/12/16/24/32/48（`DesignTokens.swift:70-88`），注释已声明「除 2 为发丝级外全部落在 4pt 网格」 | **已对齐口径**：不是 8pt 而是 4pt 网格（Material 同款）；12 合法。剩下要补的是 proximity 规则，不是数值 |
| 邻近/分组（组间距 > 组内距） | @longhaiqwe123 article 2106216781174251724（`汇总:137`） | 组间 `gapSection=24`、标题间距 `gapTitle=8`、行内 `PanelRow.gap=12`、列表行间 **也是 12**（`PlayQueueSheet.swift:14-37`） | **做错一处**：行内 12 = 行间 12，违反 proximity |
| 对齐 / 光学对齐 | 同上 @chris_bgp（`全文:1390`） | `firstTextBaseline` 全仓 5 处；其余图标+文本用默认 `.center` | **半成品**（详见上一份深挖文档 §9.2） |
| 视觉节奏 | 同上 @chris_bgp（`全文:1391`） | 行高统一 `PanelRow.minHeight=64`；字号 7 个尺寸 / 9 个档位 | **有** |
| Typography 9 levels | @ZayvenKnox status 2037736864854225345（`清单:207`） | `DS.Font` 9 档（`DesignTokens.swift:34-50`）：hero36/display28/headline22/title18/body18/subheadline15/footnote13/caption13/minimum11 | **刚好 9 ✓**（title/body 同 18、footnote/caption 同 13，靠字重分层） |
| 只用既有 tokens，不新增颜色/圆角/字号 | @Mnilax（`清单:197`、`汇总:93`） | 61 处圆角里 21 处非 `.continuous`；15 处 `dsGlass` 里 6 处半径不在令牌上（22/22/26/38/29/24） | **违反**：见 §2 |
| 卡片：细边框 + 克制圆角 + 轻微阴影 | @AdrianPunk115（`清单:163`） | `dsGlass` 1pt 描边 + 双层阴影（0.18/12pt + 0.08/2pt，`DesignTokens.swift:451-452`） | **有 ✓** |
| 不要把所有元素都做成玻璃 | @AdrianPunk115 下篇（`清单:170`） | `dsGlass` 15 处，全部是控件/容器（工具条、面板、播放键），列表行与卡片不用玻璃 | **做对 ✓** |
| Empty State / 骨架屏 / Loading Button | @AdrianPunk115（`清单:170`） | `PanelEmptyState` 3 处 vs 系统 `ContentUnavailableView` **6 个文件** | **不统一** |
| 审计顺序：先盘点再改 | @LimestoneHQ status 2129625428126322803（`全文:1404-1409`） | 本文档即按此顺序（盘点 → 差异 → 方案） | **对齐 ✓** |
| Drawer 40% / 0.4s / 遮罩 40% | @showheyohtaki status 2108769747953488004（`清单:217`） | 我们用系统 `.sheet` + `presentationDetents([.medium,.large])`（`PlayerView.swift:1035`） | **不适用**：系统 sheet 自带 0.4s 级转场与遮罩，自绘反而丢手势 |
| Modal 焦点管理 / Esc | 同上（`清单:161`） | iOS 无 Web 焦点模型，`.sheet` 由系统处理 | **不适用** |
| Scroll Reveal：16px 上移 + 400–600ms + 错峰 | @AdrianPunk115 下篇（`清单:170`） | 队列 25ms 错峰淡入（`PlayQueueSheet.swift` appearAnimation） | **有，但幅度不同**：我们只淡入不位移，时长 0.22s（见 §5 说明） |

## 2. 圆角：语料的要求 + 我们的真实不一致

**语料说的是什么**
- 只用既有令牌，不引入新圆角：@Mnilax（`汇总:93`）；
- 克制圆角 + 12px：@sairahul1（`汇总:92`）、@AdrianPunk115（`清单:163`）；
- 连续曲率（continuous corners）出现在液态玻璃配方里：@uilingo 风格关键词（`X-汇总-去重清单.md:148`，属附录非 X 帖）。

**我们的实测**（`grep RoundedRectangle(cornerRadius`）

| 指标 | 数值 | 问题 |
|---|---|---|
| 圆角令牌档位 | **8 档**：4/6/8/12/14/16/28/full（`DesignTokens.swift:90-107`） | 偏多；`thumb=6` 仅被 `Layout.radiusThumb` 6 处间接使用，`bar=14` 仅 1 处（MiniPlayerBar，迷你条已撤 → 实际死档） |
| 使用分布 | xs 13 / s 7 / m 13 / l 9 / xl 5 / full 13 / thumb **0** / bar **0**（直用） | 两档近乎死值 |
| 曲率一致性 | 61 处里 **40 用 `.continuous`、21 漏写**（默认 `.circular`） | **同屏两种曲率** = 语料意义上的 mismatched |
| 玻璃层半径 | 15 处 `dsGlass` 中 6 处不在令牌上：22/22/26/38/58÷2=29/48÷2=24（`PlayerView.swift:359,375,517,557`、`BottomDock.swift:599`、`PlayerView.swift:344`） | **玻璃圆角自成一档**，与卡片 12/16 不同心 |

**方案（按 ROI）**

| # | 动作 | 数值 | 适合/不适合 |
|---|---|---|---|
| 1 | 21 处补 `style: .continuous`（12 骨架屏 + 9 可感知） | 无 | **适合**：机械替换、零视觉回归 |
| 2 | 圆角收敛 **8 → 5 档**：保留 4/8/12/16/28，删 6 与 14 | 6→8（6 处）、14→12（1 处） | **适合**：两档近乎单点，收益是「令牌可被记住」 |
| 3 | 玻璃半径改走令牌：22→`DS.Radius.m`(12)？**不适合** | — | **不适合**：22/26/38 是「直径÷2 的圆形按钮」，不是容器圆角，套令牌反而破圆。正确做法是**用 `size/2` 并注明是圆形**，别和容器圆角混为一谈 |

> 结论：真正该修的是 #1 与 #2；#3 的 6 处是「圆形控件」，应显式写成 `size / 2` 并删掉魔法数 22/26/38。

## 3. 图标字重：语料要求 + 我们的组合数

**语料**：没有 mismatched icon weights 原句；相关的是「先灰度建立字重/尺寸层级」（@longhaiqwe123 `汇总:137`）与「不引入新字号」（@Mnilax）。

**我们的实测**（81 个 `Image(systemName:)`）

| 指标 | 数值 |
|---|---|
| 不同字体表达式 | **29 种** |
| 字重种类 | **4 种**：bold（display）、semibold（title/headline/explicit）、medium（caption/minimum）、regular（body/subheadline/footnote/系统默认） |
| 用系统语义字体（非 DS 令牌）的图标 | **23 个**（`.title3`×6、`.subheadline`×3、`.caption`×6、`.headline` 等） |

**方案：收敛到 2 档**

| 档 | 定义 | 数值 | 适合/不适合 |
|---|---|---|---|
| `icon-inline` | 行内图标 = 相邻文字字号，字重跟随文字 | 例：13pt/medium 文字 → 13pt/medium 图标 | **适合**：一眼看不出差，但滚动时行高稳定 |
| `icon-block` | 块级图标（按钮/圆形容器内）= 容器直径 ×0.30，字重固定 semibold | 58→17.4pt，44→13.2pt（`BottomDock.swift:627` 已用 0.30） | **适合**：与容器等比，不随字号变化 |
| 23 处系统语义字体 | 改回 `DS.Font.*` | — | **适合**：消除 29 种组合里一半的来源 |

## 4. 视觉精修：`.dsGlass` 对照语料五件套

语料配方（@jakevin status 2120416309859021185，`汇总:136`；@motion_conquest status 2103777971534495911，`汇总:135`）：`blur(2px) saturate(180%) brightness(1.06)`、44px 边缘折射、±15% 色散（≤1px）、5×3 背景采样、1px 左上 specular rim、10–16% white tint、contact shadow；禁 neon glow / 厚阴影 / crossfade / 过度弹性。

| 五件套 | 我们（`DesignTokens.swift:541-593`） | 判定 |
|---|---|---|
| 背景模糊 | `DS.Glass.blur()` → 系统 `Material`（不可调 saturate/brightness） | **半有**：观感接近，但拿不到 180%/1.06 的数值控制 |
| 边缘折射（44px lensing） | 无 | **不适合做**：SwiftUI 无 shader 折射；iOS 26 `.glassEffect` 部署目标 17 用不了。强行近似只会变成「描边更粗」 |
| 色散 ±15%（≤1px） | 无 | **不适合做**：同上，需 Metal |
| specular rim | 1px 顶部弧线，水平内缩 `r*0.6`（`DesignTokens.swift:413-441`） | **有 ✓**，与语料「左上 rim」的差异可接受（Apple 自家也是顶部弧） |
| white tint | 浅色 **0.22** / 深色 0.10（`DesignTokens.swift:358-368`，数值在 `:360`） | **做错**：浅色超出语料 10–16% 区间 6–12 点 → 改 **0.16** |
| contact shadow | main 0.18/r12/y6 + contact 0.08/r2/y1（`DesignTokens.swift:451-452`） | **有 ✓**，且不厚（语料禁厚阴影） |
| 降级 | `reduceTransparency`（`:549`）→ 不透明底；`colorSchemeContrast`（`:552`）→ 描边/散射增强 | **有 ✓**，比语料要求更完整 |

另有一条我们做到了、语料强调的：**禁 crossfade**（@motion_conquest）—— 空态↔列表用的是 asymmetric（旧 150ms 淡出 → 新延后 120ms 淡入），不留重影。

## 5. 字号 10→7 档、间距 11→8 档：还要不要调

**字号：不用再调**。7 个尺寸 / 9 个档位，与 @ZayvenKnox（`清单:207`）的 9 levels 一致。唯一建议：`caption(13/medium)` 与 `footnote(13/regular)` 字重差太小（medium vs regular 在 13pt 下几乎看不出），把 caption 提到 **semibold**，让 13pt 这一档有真层级。

**间距：数值不用调，规则要补**。8 个值 2/4/8/12/16/24/32/48 全是 4 的倍数（2 是半格），且 `DesignTokens.swift:69` 的注释已经写明是「4pt 网格、2 为发丝级」——**口径已经对了**，别再对外说 8pt（12 会被抓）。必须补的规则是 **proximity**：

```
行内（图标↔文字、标题↔副标题）  DS.Space.m  = 12
行间（列表项↔列表项）          DS.Space.l  = 16   ← 现在也是 12，要改
组间（分区↔分区）              DS.Space.gapSection = 24  ✓ 已满足
```

## 6. 可检查清单（贴进 review 模板）

1. 圆角只能取 `DS.Radius` 的 5 档（4/8/12/16/28）；圆形控件写 `size / 2` 并注释「圆形」。
2. 每个 `RoundedRectangle` 必须 `style: .continuous`；骨架屏可豁免。
3. 图标字号只用 `deck-inline`/`deck-block` 两档；禁止 `.title3` 这类系统语义字体。
4. 间距满足「行内 < 行间 < 组间」：12 / 16 / 24。
5. 玻璃 tint：浅色 0.16、深色 0.10；只允许由 `DS.Glass.fill` 给出。
6. 空态只能用 `PanelEmptyState`（禁用 `ContentUnavailableView`）。
7. 一屏内字重 ≤2 种（regular + semibold）。

## 7. Top 5（按投入产出比）

| # | 动作 | 改动量 | 收益 | 语料依据 |
|---|---|---|---|---|
| 1 | 行间间距 12→16（`PanelRow` 列表 spacing） | 1~3 行 | 修 proximity，列表立刻「分组感」更强 | @longhaiqwe123（`汇总:137`） |
| 2 | 21 处圆角补 `.continuous` | 21 行 | 消灭同屏两种曲率 | @Mnilax（`汇总:93`） |
| 3 | 图标字体 29→2 档（23 处系统语义字体换 DS.Font） | ~23 行 | 图标不再「一屏四种字重」 | @chris_bgp（`全文:1390`）+ @longhaiqwe123 |
| 4 | 玻璃 tint 浅色 0.22→0.16 | 1 行 | 进入语料 10–16% 区间，浅色玻璃不再发灰 | @jakevin（`汇总:136`）、@motion_conquest（`汇总:135`） |
| 5 | 空态统一：6 个文件换成 `PanelEmptyState` | 6 处 | 三页已有统一空态，其余 6 个页面仍是系统样式 | @AdrianPunk115（`清单:170`） |

## 8. 本轮未取证 / 不适用

| 项 | 原因 |
|---|---|
| mismatched corner radii / icon weights 原句 | 语料 0 命中（见 §0） |
| 180% saturate / 1.06 brightness 的实测差 | 我们走系统 Material，不可控也不可量（无公开数据） |
| 44px 边缘折射 / ±15% 色散 | SwiftUI 无法实现（需 Metal / iOS 26 API），已判定不适合做 |
| 12 列栅格、Sticky Navbar、Command Palette | 移动端 App 不适用（语料主要面向 Web/落地页） |
