# 文件 2 剩余 5 节：逐行提取 + 三文件交叉核对

> research-perf ｜ 2026-12-10 ｜ 语料 docs/research/x-corpus/X-帖子汇总.md（143 行）
> 本轮读完：§1(17–42)｜§4(70–77)｜§5(78–86)｜§6(87–97)｜§8(112–117)。加上此前已读的 §3/§7/§9/§10/§11，**文件 2 已 100% 覆盖**。

---

## 1. §1 Liquid Glass（17–42）：10+8 条里只有 3 条给参数

| # | 帖 | 提取到的数值 | 用途 |
|---|---|---|---|
| 1 | **@Kubai087 2026-11-04 / status 2117782337698324846** | `blur(2px) saturate(180%) brightness(1.06)`；边缘折射区约 **44px**；SVG `feDisplacementMap`；**5×3 背景采样**；reduced-transparency 降级 | 全站**唯一**给出完整 CSS 玻璃配方的帖子 |
| 2 | @shushant_l 2026-06-19 / 2067940564356776140 | 「**禁止 gradients**，只用 solid dark colors、monochromatic tones、subtle transparency」；fluid hover / parallax / morphing containers | 比清单:102 的「禁 chrome 彩色渐变」**更严** |
| 3 | @thetirthparmar 2026-06-25 / 2070221314041036928 | 「不要只用 `backdrop-filter`，用 WebGL 做 real refraction / chromatic aberration」 | 与 #1 方法论直接对立（见 §6 C3） |
| 4 | @sougata_x 2026-11-21 / 2124242132634665185 | 参数轴 8 个：**edge / thickness / refraction / colour fringe / frost / rim light / shadow / light angle** | 这 8 个词应进 vocab |
| 5-10 | jaimintf / willchen500 / gmi_cloud / kitesmotion / ZX2023225 / lwssfxhj / 0xjackkk / ios_app_builder | 无逐字数值（「参考 Apple 风格」「真实折射+动态高光」意译） | 不可用作参数 |

**对我们的意义**：我们已有 `frost`（默认 **0.55**，dock 实测调到 **0.12**）。@Kubai087 的 `blur(2px)` 说明「厚玻璃板」= **低模糊 + 强折射**，与 dock 的 0.12 一致；而 `dsGlass` 默认 0.55 属于「磨砂卡片」。两者是**两种材质**，不要互相调 —— 见 §6 C1。

---

## 2. §4 滑动/拖拽/轮播（70–77）：5 条，3 个可用参数

| 帖 | 参数/机制 | 可用性 |
|---|---|---|
| @AdrianPunk115 2026-09-14（article 2099485951701721585） | 手势四段（drag start/move/end、swipe、pinch、rotate）；**卡片跟随指针、松手吸附最近位**；**快速左滑切下一张**（速度判定）；**处理与纵向滚动冲突**（方向消歧） | ✅ 全可做；「快速滑动」正是我们缺的**速度判据** |
| @AdrianPunk115 2026-09-16（article 2100209733567430964） | 轮播：当前卡**左离**、下一张**右入并吸附中央**；显示位置；**操作后暂停自动播放** | ✅ 与 @viktoroddy「3 秒隐藏」互补 |
| @0x00_Krypt 2026-11-07 / 2118906891955052819 | 下拉卡片能量涟漪 + 左右碰撞回弹 + 阻尼；**迭代 91 次** | ⚠️ 无数值，只有「手感靠调」这一事实 |
| @heyrimsha 2026-11-02 / 2117220322164555827 | Bottom Sheet：draggable panels / smooth snapping / scrolling / **keyboard handling** | ✅ 我们 PlayQueueSheet 有前三，**缺 keyboard handling** |
| @framer 2026-12-03 / 2128533579332554953 | Carousel snapping / swiping / 自定义控件 | ⚠️ Framer 专有 |

---

## 3. §5 抽屉/弹层/导航（78–86）：最贴我们的播放页面板

| 帖 | 参数/规则 | 对我们的映射 |
|---|---|---|
| **@Kubai087 2026-11-02 / 2117314198430757283** | ① 按任务选组件：**长表单/保留页面参照 → Drawer（从所属边缘进入）**；② **触屏不能依赖 hover**；③ **改代码前先给逐项决策表并等批准** | ①② 直接可用；我们的播放页面板是 **sheet（底部）**，符合「从所属边缘进入」 |
| @pootlepress 2026-01-29（article 2016893471873798505） | 底部导航 + **safe-area**；通知 **slide-up bottom sheet**（未读徽章/相对时间/批量已读）；筛选器横向滚动并**吸顶** | ✅ safe-area 已做；**筛选吸顶没做**（CategoryBrowse 筛选区随内容滚走） |
| @viktoroddy 2026-02-21 / 2025106644703805750 | 底部导航 `1 / 5` + 进度点 + **当前点展开为胶囊** + 翻页；**控制条 3 秒隐藏**；方向键/空格/F/Esc | ⚠️ 视频播放器范式；「3 秒隐藏控制」可借给全屏播放页（现在常驻） |
| @jackzhang123vip 2026-09-11 | 底部四项导航 + 业务信息与导航文字分离 | ✅ 我们 5 格已有 |
| @mattiapomelli 2025-12-11 | 银行单屏 + Y2K + 亮色渐变 + 拟物 | ❌ 视觉方向相反（我们禁 chrome 渐变） |
| @qg7777 2026-04-06 | X iOS 侧边栏 rollout 案例 | ⚠️ 参考图 |

---

## 4. §6 排版/字体/间距（87–97）：8 条，2 条有直接价值

| 帖 | 规则 | 我们现状 |
|---|---|---|
| **@Mnilax 2026-06-11（article 2065161044587426265）** | 先建 tokens/components/guidelines 再生成屏幕；**只用现有 tokens，不引入新颜色/圆角/字号；遇缺口先问** | ✅ 与「DS 令牌唯一来源」一致，可作为 lint 依据 |
| **@sairahul1 2026-10-21（article 2112850602950869348）** | 主题参数示例：**#2563EB**、**12px 圆角**、充足留白 | 12px = `DS.Radius.m`；#2563EB 可作主色候选 |
| @alwayspriyesh 2026-10-14 / 2110243620737745008 | 三栏：主场景占 **70–80%** 注意力；克字体/细边框/宽松间距 | ⚠️ iPad regular 宽度可参考 |
| @kloss_xyz 2026-02-04 / 2018869093789728799 | UI audit 七项 + **先出 Critical/Refinement 两阶段计划，不改代码** | ✅ 可作审计流程模板 |
| @techwith_ram 2026-06-02 | 排除 **purple gradients**、blob | ⚠️ 与「禁彩色渐变」同向但更窄 |
| @0xbisc / @rryssf / @DanKornas | DesignPrompts / DESIGN.md / Agent 合集 | ⚠️ 资源 |

---

## 5. §8 菜单/Popover/Dialog/Tabs（112–117）：3 条，1 条是状态矩阵

| 帖 | 内容 | 可用性 |
|---|---|---|
| **@LimestoneHQ 2026-12-06 / 2129625428126322803** | 审计每个 button/input/card/modal/dropdown/table 的 **9 态**：default / hover / focus / active / disabled / loading / error / success / empty；**优先标缺 focus**；先报告→独立分支→截图→测试 | ✅ 直接可用：我们 dsGlass 控件只有 default/pressed/disabled，**缺 focus/loading/error** |
| @nonzeroexitcode 2026-11-27 / 2126410123187028461 | 模糊指令生成 **20–30 个变体**，坏模式出现→改 lint | ⚠️ 探索方法，非规格 |
| @magicpatterns 2026-01-30 / 2017295357462421589 | MUI preset + 生成期排队 | ⚠️ 平台功能 |

---

## 6. 三文件交叉核对：8 处矛盾 + 裁定

| # | 矛盾点 | 甲方 | 乙方 | 差多少 | 裁定 |
|---|---|---|---|---|---|
| **C1** | 玻璃模糊量 | 文件2 §1.1 @Kubai087：**blur(2px)** + saturate 180% + brightness 1.06 + 44px 折射区 | 文件3:145 Ping：**blur(12px)** + saturate 190% + brightness 1.08 | **6 倍** | **两者都对，是两种材质**：2px = 厚玻璃板（靠折射），12px = 磨砂蒙版（靠模糊）。我们 dsGlass 默认 frost 0.55 走后者、dock 0.12 走前者 —— 可并存，但**同一屏只用一种** |
| **C2** | 按压方向 | 文件3:101：「swells **scale 1.06–1.12**，**never shrinks**」 | 文件3:145 Ping：「按压缩到 **0.97** 再 250ms 弹回」 | 方向相反 | **判 1.06–1.12**：前者是规范正文（@motion_conquest 2103510103622308152），后者是别家实现细节。我们现有 0.95/0.96/0.97 **三处全错** |
| **C3** | 真折射路线 | 文件1:249「real WebGL refraction…**not usual backdrop-filter css hack**」 | 文件2 §1.1（CSS+SVG）/ 文件3:145（纯 backdrop-filter） | 路线对立 | **对我们是伪命题**：SwiftUI 两者都没有。真折射 = Metal+layerEffect（实验开关默认关）；否则系统材质。**维持现状** |
| **C4** | 时长上限 | 文件2 §3 @shao__meng：**≤300ms**、按钮 **100–160ms** | 文件3:101 Morphs **response 0.45**（settle **326ms**） | 26ms / 口径不同 | 不矛盾但并读会越界：300ms 是「视觉总时长」，0.45 是「弹簧 response」。裁定 **总时长优先**，response 上限 **0.42**（297ms） |
| **C5** | 渐变禁令强度 | 文件3:102：禁 **chrome 上**彩色渐变 | 文件2 §1.2 @shushant「禁所有渐变」；文件2 §6 @techwith_ram「只禁紫色」 | 三档 | **取中点**：chrome 禁彩色（我们 2 处违规）；内容层允许单色/同色系渐变（我们 8 处内容渐变 ✅） |
| **C6** | scrolltide 体量 | 文件3 §4（x-合集:97）「300+ 组件 / 600+ 整站 prompt」；站点宣传 140 components / 177 shaders | **我实测 payload 297 条**（template 184 / component 30 / shader 30 / section 30 / ui 23） | 宣传夸大 **4.7×／5.9×** | **以实测为准**，以后引用 scrolltide 一律写 297 |
| **C7** | Dinggao 体量 | Lead 简报 **172 项** | 文件3 §4（x-合集:94）**168 个**交互动效（12 个 MIT） | 4 项 | **168 = 动效数，172 = 总项**，可并存；引用写「168 动效 / 172 总项」 |
| **C8** | glass on glass | 文件3:101「Glass never sits on glass」 | 文件2 全文未提 | — | **不是矛盾，是我们违规**：BottomDock.swift:428 lens 叠在 :935 container 内 |

### 不构成矛盾、但容易误读的 2 处

| 点 | 说明 |
|---|---|
| 触屏 vs hover | 文件2 §5「触屏不能依赖 hover」与 §3 大量 hover 规格**不冲突**（后者是 web）。对我们的含义：所有 hover 参数要**映射成按压** |
| 44px 折射区 vs 1px 高光 | 不冲突：44px 是**折射带宽度**，1px 是 specular rim **线宽**（文件3:101） |

---

## 7. Top 5（本轮新增可落地）

| # | 动作 | 数值/规则 | 出处 |
|---|---|---|---|
| 1 | 控件状态矩阵补齐 | 9 态（default/hover/focus/active/disabled/loading/error/success/empty），**先补 focus** | @LimestoneHQ 2129625428126322803（文件2:114） |
| 2 | 玻璃分两种材质、别互相调 | 厚玻璃 frost **0.12**（dock）/ 磨砂卡片 frost **0.55**（dsGlass 默认），同屏只用一种 | 文件2:20 vs 文件3:145（C1） |
| 3 | 速度判据落地 | 松手吸附按**速度**而非只看位移（快速左滑直接切下一张） | @AdrianPunk115 article 2099485951701721585（文件2:72） |
| 4 | 全屏播放页控制条 3 秒自动隐藏 | 触摸后 3s 隐藏，常驻改临时 | @viktoroddy 2025106644703805750（文件2:82） |
| 5 | 筛选区吸顶 | 分类页筛选条改 pinned | @pootlepress article 2016893471873798505（文件2:79） |
