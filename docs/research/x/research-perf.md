# X 语料 × DS.Motion：动效参数精确校准

> 作者 research-perf ｜ 2026-12-10 ｜ 语料：docs/research/x-corpus/

## 0. 取证说明（先说清来源，避免「有帖子提到」式泛指）

| 事实 | 证据 |
|---|---|
| 弹簧参数原文 | `X-汇总-去重清单.md:101`（「Motion: Apple-like springs. Morphs response 0.45 damping 0.86. Presses 0.25 / 0.72…」） |
| Banned 清单原文 | `X-汇总-去重清单.md:102` |
| 该 Prompt 归属 | `X-汇总-去重清单.md:86`：vlad **@motion_conquest — 2026-09-25**，帖子 `status/2103510103622308152`，Prompt 回复 `status/2103777971534495911`；完整版 10,362 字符 |
| **反向证据（重要）** | `X-173帖全文.md`（1,466 行）里 `0.45 / 0.86 / 0.25 / 0.72 / spring / damping / overshoot` **全部 0 命中**（python 逐词统计）。参数只存在于去重清单转引的 Prompt，173 帖正文没有。本文数值溯源到 `清单:101` + 上述 status id |
| 冲突源（同文件） | `X-汇总-去重清单.md:145` Ping 的 Prompt：「按压缩到 **0.97** 再 **250ms** 弹回」+ `backdrop-filter: blur(12px) saturate(190%) brightness(1.08)` |

---

## 1. 必答 1：哪条最接近 Morphs 0.45/0.86？差多少？

**DS.Motion.smooth（0.42 / 0.86）**：阻尼完全相同，只有 response 差 0.03s。

| 项 | smooth | Morphs | 差 |
|---|---|---|---|
| response | 0.42 | 0.45 | **+0.03s** |
| ζ | 0.86 | 0.86 | 0 |
| ω₀ | 14.96 | 13.96 | −1.00 |
| 过冲 | 0.50% | 0.50% | **0** |
| 稳态 ±2% | **304ms** | **326ms** | **22ms** |

22/304 = 7.2%，在韦伯阈（约 8%）之下 → 视觉不可辨。**建议不改**：改动要动 11 处调用点，只换一个看不出来的 22ms；而且我们更快，触摸端方向正确。

---

## 2. 必答 2：按压该不该有回弹？

**规范自己打架。** `清单:101` 同一段里：
- `Presses 0.25 / 0.72` → 过冲 = e^(−π·0.72/√(1−0.72²)) = **3.84%**
- `Overshoot at most 3%` → 要求 ζ ≥ **0.745**

Presses 这条自己就破了 Overshoot 那条（超 0.84pp）。必须由我们裁定。

**裁定：要有回弹，但不超过 3%，且方向必须是「涨」不是「缩」。**

拆成两件正交的事：
1. 速度/阻尼（0.25 / 0.72 → 216ms + 3.84%）：传达「按进去有弹性」。
2. 形变方向（`On press glass lifts and swells scale 1.06-1.12`）：玻璃被挤压鼓起，**永不缩小**。

我们现在两条都错：

| 位置 | 现值 | 问题 |
|---|---|---|
| `CategoryTiles.swift:113` | `scaleEffect(isPressed ? 0.96 : 1)` | 缩小 ✗ |
| `PlayerView.swift:2631` | `0.95` | 缩小 ✗ |
| `MultiSourceSearch.swift:461` | `0.97` | 缩小 ✗（Ping 的 0.97 同属缩小派，冲突源） |
| 曲线 | `snappy` 0.28/0.90（0.15%） | 几乎无回弹，偏「塑料」 |

改法：
```swift
.scaleEffect(isPressed ? 1.06 : 1)                                          // 涨，不缩（1.06 = 1.06–1.12 下沿）
.animation(.spring(response: 0.25, dampingFraction: 0.75), value: isPressed) // 2.78% 过冲，合规
```
再加 brighter rim：按下时 `coverRing` 的 alpha 0.20 → **0.32**（不新增图层）。

---

## 3. 必答 3：Overshoot ≤3%，capsuleLead 3.84% 压不压？

精确解：≤3% 需 **ζ ≥ 0.745**；2.8% 需 **ζ ≥ 0.7513**。

| 方案 | 参数 | 过冲 | 稳态 | 评价 |
|---|---|---|---|---|
| 现状 | 0.30 / 0.72 | 3.84% | 259ms | 违规 |
| **保 response、提阻尼** | **0.30 / 0.751** | **2.84%** | **232ms** | ✅ 推荐，且快 27ms |
| 保阻尼、拉长 | 0.315 / 0.72 | 3.84% | 272ms | ✗ 只变慢 |
| 卡边界 | 0.30 / 0.745 | 3.00% | 230ms | ✗ 浮点会破线 |

**结论：改 (0.30, 0.751)**，留 0.16pp 余量。改动面：DesignTokens.swift 一行。

---

## 4. 必答 4：Banned 逐条扫（6 犯 / 5 清白）

| Banned | 犯没犯 | 证据 |
|---|---|---|
| bouncy / elastic easing | **犯**（唯一） | capsuleLead ζ=0.72 → 3.84% |
| overshoot over 3% | **犯**（同一处） | 同上 |
| particle bursts | 清白 | grep particle/CAEmitter = 0 |
| neon glows | 清白 | 无发光外阴影；最亮只有 discRing 白 0.9 的 1px 描边（环，不是 glow） |
| colored gradients on chrome | **犯 1 处** | `PlayerView.swift:2449` SheetPrimaryButtonStyle：LinearGradient(accent → accent 0.72) 铺在**按钮**上。其余 6 处渐变都在内容层（封面占位/海报/横幅压暗），不违规 |
| heavy drop shadows | **犯 2 处** | `AlbumView.swift:1289`、`PlayerView.swift:388`：contentShadow = 黑 **30%** / radius **24** / y **12**；规范 0 10 30 @12% → SwiftUI opacity **0.12** / radius **15** / y **5** |
| glass on glass | **疑似 2 处** | `BottomDock.swift:428`（lens）套在 `:935`（container）内；`MiniPlayerBar.swift:14` 与 `:256` 同文件两层。需真机截图确认双重高光 |
| mismatched corner radii | 清白（机制上） | `DS.Radius.concentric(inner:padding:)` 已存在并被分类卡使用；但无 lint 强制 |
| mismatched icon weights | **犯** | chevron.right 共 8 处、3 种规格：caption ×2、caption+tertiary ×3、DS.Font.minimum ×2、无字体 ×1 |
| emoji | 清白 | EmojiText 只在评论/正文内容，chrome 上无 emoji |
| crossfades | **犯，需分类** | DSCrossfade 24 处引用 / 13 处实际使用（见 `5） |
| dead time > half a beat | **犯** | 120 BPM → 半拍 **250ms**；详情 2–3s、搜索 ≤4s 远超 |

---

## 5. 必答 5：全 banned crossfade，要不要全改？

**不全改。这条 ban 针对「形变连续性」，不是「数据到达」。**

语境（`清单:101` 前句）：When glass shapes split/merge, join like droplets, never crossfade —— ban 的是**同一元素两种形态之间**用淡入淡出蒙混（丢掉「它是同一个物体」）。我们的 13 处分两类：

| 类别 | 处数 | 例子 | 判定 |
|---|---|---|---|
| 数据到达（骨架→内容、空态→列表、换批） | 11 | HomeView .skeleton/.content；BrowseView .skeleton/.content/.row | **保留**：没有「同一个物体变形」，只有旧数据离场/新数据到场；骨架不是可形变实体 |
| 形态替换（同一控件两种形态） | 2 | `BrowseView.swift:459`（搜索栏收起/展开）、`BrowseView.swift:896`（浏览模式切换） | **改**：改成 size/position 弹簧形变 |

改法数值：搜索栏收起用 `withAnimation(.spring(response: 0.35, dampingFraction: 0.86))` 驱动 frame(width:) 0 → 屏宽−32；模式切换用 matchedGeometryEffect（`BrowseView:873` 已有 lens 成熟用法）。代价 2 处、约 1 小时、风险中（TextField 焦点）。

---

## 6. 四条 vs 规范三条

| 令牌 | response/ζ | 过冲 | 稳态 | 规范对应 | 差 |
|---|---|---|---|---|---|
| smooth | 0.42/0.86 | 0.50% | 304ms | **Morphs 0.45/0.86** | **−22ms**（快，合规） |
| snappy | 0.28/0.90 | 0.15% | 194ms | Presses 0.25/0.72（216ms/3.84%） | 慢 22ms、过冲少 3.7pp（**偏硬**） |
| capsuleLead | 0.30/0.72 | **3.84%** | 259ms | 同 Presses 族 | **超上限 0.84pp** |
| depthIn | 0.52/0.88 | 0.30% | 368ms | 规范无对应 | 我们 FLIP 三层的自造需求，保留 |

**建议新增 press（0.25 / 0.75）**：205ms、**2.78% 过冲**，专供按压缩放；snappy 保持只管「状态切换」（播放/暂停、选中），那个场景不该弹。

---

## 7. 落地清单（按投入产出比）

| # | 动作 | 数值 | 收益 | 成本 |
|---|---|---|---|---|
| 1 | 按压改「涨不缩」 | 1.06 + spring(0.25, 0.75)，3 处 | 命中规范主句；现在的「缩小」最显廉价 | 3 行 |
| 2 | capsuleLead ≤3% | (0.30, 0.751) → 2.84% | 消除唯一 overshoot 违规 | 1 行 |
| 3 | 重投影减重 | 30%/24/12 → **12%/15/5**（2 处） | 从「重投影」变「接触阴影」 | 2 行 |
| 4 | 按钮渐变去色 | PlayerView:2449 渐变 → 实色 | 消除 chrome 彩色渐变 | 1 行 |
| 5 | chevron 统一 | 8 处 → DS.Font.minimum + onSurfaceVariant | 消除 icon weight 不匹配 | 8 行 |
| 6 | 2 处形态替换去 crossfade | 弹簧形变替代淡入淡出 | 兑现真正适用的那条 ban | ~1 小时 |
| 7 | 详情/搜索 400ms 中间态 | 见 docs/research/deep/research-perf.md `3 | 兑现 dead time | ~3 小时 |

**不做**：smooth 改 0.45（22ms 不可辨，动 11 处不值）；11 处数据到达 crossfade（规范不适用，且会破坏骨架屏正确用法）。