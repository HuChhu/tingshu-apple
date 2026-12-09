# MASTER-INDEX · X 语料与研究产出总索引

生成：2026-12-10 05:15（research-db）｜用途：回答"是不是全部吃透了"
核对方式：每个文件都跑了 `wc -l` + `grep '^## '` 取真实行号；报告清单由脚本遍历 `docs/research/**/*.md` 生成，**不凭记忆**。

**读过的标记**：`db` = research-db 本会话逐行读过；`◐` = 其他 agent 的报告主题相关但**未逐行核对**；`?` = **没有任何报告引用过这一节**。

---

## 1. 四份语料 × 每一节

### 1.1 `x-corpus/X-173帖全文.md`（1465 行）

无章节，只有 **173 个 `##` 帖块**：169 条带完整 `@作者 | 日期 | likes | status id`，4 条为已删帖镜像（`@None`，无正文，见 `:3-18`）。

| 行号区间 | 章节 | 谁读过 | 核心结论 | 报告 |
|---|---|---|---|---|
| 3-18 | 4 条 @None 镜像（2106396375269134597 等） | **db** | 已删帖只剩 id，无正文；引用时必须标"仅镜像" | `x2/research-db.md` §缺口1 |
| 19-52 | 早期（2025-11 ~ 12）shadcn / xah_lee / emilylambert 起手 | db（53-110 段含 53） | emilylambert 那条只有 "Prompt below 👇" 链接，**正文无 Prompt** | `x3/research-db.md` |
| 53-110 | emilylambert / karpathy / kloss_xyz / viktoroddy | **db** | kloss_xyz 长 Prompt 被截断在 `<role>`，但正文给出「audit → phased plan → approve」四段流程 | `x2/research-db.md` §四 |
| 111-791 | 中段 100+ 条（含 Shuding、motion_conquest 复跑、中文出片周） | ? | **只有 `X-汇总` §六 的转载摘要引用过**，原帖正文未逐条读 | — |
| 792-860 | @showheyohtaki 四份词典 + @Voxyz_ai | **db** | 四帖只给图片词典；文字里能确认的名字是 parallax/sticky/scroll snap、drawer/accordion/toast、FPV/rack focus/whip pan、stagger/overshoot/mask transition | `x/research-db.md` §三 |
| 861-1465 | 尾段（2026-10 ~ 12） | ? | 未读 | — |

### 1.2 `x-corpus/X-汇总-去重清单.md`（373 行）

| 行号区间 | 章节 | 谁读过 | 核心结论 | 报告 |
|---|---|---|---|---|
| 5-11 | 先说清边界 | **db** | X 不开放全量搜索；80+ 条带链接 + ~10 条线索；5 条已删帖；**Glisse 的 GLSL 说法"按存疑写"** | `x/research-db.md` §一 |
| 12-23 | 怎么用（4 层结构） | **db** | L1 叫名字 / L2 给数字 / L3 定边界 / L4 给结构（六段） | `x/research-db.md` §二 |
| 24-84 | §一 液态玻璃核心项目（12 条） | ? | 只被 `x3` 间接引用（Glisse / Bilal）；**未逐条读** | — |
| 85-153 | §二 Opus 5.5 Prompt 模板（16-22） | **db** | 完整 `<direction>` 含弹簧 0.45/0.86、0.25/0.72、0.3/0.9、overshoot≤3%、tint 10-16%、shadow `0 10 30 @12%` | `x/research-db.md` §二 |
| 154-210 | §三 排版/布局词典 | ◐ `x2/impl-queue.md`（标题写明覆盖 154-210） | 21 处圆角 / 82 个图标已核 | `x2/impl-queue.md` |
| 211-262 | §四 教 AI 做具体功能 | ◐ `x2/impl-logging.md`（detents 纠错复核） | 与 7 模板重叠，detents 已纠错 | `x2/impl-logging.md` |
| 263-292 | §五 规则类（46-50） | **db** | kvnkld 两条贝塞尔、ZacharyZhang 5 规则模块、karpathy 声明式、Jakubantalik、viktoroddy | `x2/research-db.md` §缺口1 |
| 293-331 | §六 出片周（51-57） | **db**（300 起） | showreel 模板族；对我们不适用（视频渲染） | `x/research-db.md` §八 |
| 332-343 | §七 没找回 status id 的线索 | **db** | itsandrewgao 的"组件词汇量"帖无 id（16,928 赞）；component.gallery | `x/research-db.md` |
| 344-355 | §八 非 X 来源 Prompt 库 | **db** | 9 个里只有 3 个可用（ui-style-gallery / yanchen 四句 / linyi 244 动效） | `x2/research-db.md` §缺口1b |
| 356-360 | §九 超一年已剔除 | **db** | felixhhaas 那条 Prompt 质量高但超期 | `x/research-db.md` |
| 361-367 | 统计口径 | **db** | 去重后 ~85 条独立帖，其中 ~60 条含完整/核心 Prompt | 同上 |
| 368-373 | 建议先抄 5 条 | **db** | 1/3/4 可抄；2 抄 3/5 句；5（Glisse）不适用 | `x/research-db.md` §三 |

### 1.3 `x-corpus/X-帖子汇总.md`（143 行）

| 行号区间 | 章节 | 谁读过 | 核心结论 | 报告 |
|---|---|---|---|---|
| 5-16 | 7 个需求模板（滑动卡片/轮播/抽屉/动画规格/滚动叙事/玻璃/状态） | **db** | 与 4 层结构互补：4 层是"指令骨架"，7 模板是"需求样例"；动画规格那条给了 150–250ms、只动 transform/opacity | `x2/research-db.md` §四 |
| 17-42 | §1 Liquid Glass（1.1/1.2） | ? | 未读 | — |
| 43-56 | §2 AI UI 总提示（11 条） | **db** | 比 4 层多一条**回路**：AGUI 闭环（截图→骨架→tokens→状态→脚本检查→回喂 1-2 轮） | `x2/research-db.md` §四 |
| 57-69 | §3 动画缓动微交互（10 条） | ◐ | 只在 `research-perf` / `ui-audit-motion` 里被间接引用 | `deep/research-perf.md` |
| 70-86 | §4 滑动拖拽 / §5 抽屉弹层 | ? | 未读 | — |
| 87-97 | §6 排版字体间距（8 条） | ◐ | `deep/impl-logging.md` 覆盖字体排版类 | `deep/impl-logging.md` |
| 98-111 | §7 滚动吸顶视差转场（11 条） | ◐ | `research-db` 的滚动锚定/恢复与他部分重叠 | `deep/research-db.md` |
| 112-117 | §8 菜单 Popover Tooltip Dialog Accordion Tabs | ? | 未读 | — |
| 118-122 | §9 按钮/加载/空/错误（2 条） | **db** | gabriell_lab：结构已知用 skeleton、可测量用 progress、即操作用 optimistic feedback | `x3/research-db.md` |
| 123-132 | §10 组件库/模板/资源（7 条 → 16 仓库） | **db** | 16 个仓库全核 star/license/最近提交；**0 个能当代码依赖**（全 Web），5 个文本可抄；2 个 License 未标 | `x2/research-db.md` §缺口2b |
| 133-140 | §11 视觉精修（5 条） | ◐ | motion_conquest/jakevin 的玻璃参数被 `research-glass` 引用 | `deep/research-glass.md` |
| 141-143 | 覆盖与规模 | **db** | 声明是"分类汇总"，不是去重清单 | — |

### 1.4 `x-corpus/X-合集-液态玻璃AI-UI.md`（471 行，质量最高）

| 行号区间 | 章节 | 谁读过 | 核心结论 | 报告 |
|---|---|---|---|---|
| 10-21 | §一 只看 5 个 | ? | 未逐条读 | — |
| 22-64 | §二 开源项目一览（2.1 Web/2.2 原生/2.3 原理） | ? | 只有 Glisse 行被引用过（`x3` §八） | — |
| 65-81 | §三 Skill / 文档 / 设计令牌 | ? | 未读 | — |
| 82-101 | §四 动效名词库 | ◐ | 与 `research-glass` 的"操作手感"部分重叠 | `deep/research-glass.md` |
| 102-161 | §五 术语表（材质/动效/交互/排版 + 动效五法则） | ? | **未读**（本文件最该补的一节：术语表可直接进 `00-词汇表`） | — |
| 162-300 | §六 11 个可复制 Prompt | **db** | 逐个判定：1/4/5/6/7/8/11 可用，2/9 部分，3/10 不行；#4 是 DESIGN.md 骨架，#6 是动效表，#8 是反 AI 味七条 | `x3/research-db.md` |
| 301-311 | §七 可执行工作流（6 步） | **db** | 4 步可照走；"选库"→"查 DS"，"装 skill"→"贴 DESIGN.md" | `x3/research-db.md` §五 |
| 312-452 | §八 X 帖子索引（约 140 行表格） | ◐ | 只 grep 过 Glisse 相关 6 行 | — |
| 453-471 | §九 检索方法与局限 | ? | 未读 | — |

---

## 2. 173 条帖子 · 主题分布

口径：脚本解析 `## @作者 | 日期 | likes | id`，得 **169 条结构化 + 4 条镜像**；主题按正文关键词**首命中**归类（一条只进一个桶，故为粗分，非人工精分）。

| 主题 | 条数 | 代表帖（@作者 / 日期 / status id） |
|---|---|---|
| Prompt / 方法论 / Agent | **67** | @emilylambert 2025-12-28 `2005113433780617713`；@karpathy 2026-01-26 `2015883857489522876`；@kloss_xyz 2026-02-04 `2018869093789728799` |
| 液态玻璃 / 玻璃材质 | **28** | @shuding 2026-04-05 `2040887923189694863`；@bilalgursen777 2026-11-23 `2124806474492723244`；@kelvinzhg 2026-12-01 `2127449712064172086` |
| 动效 / 动画 / 缓动 | **16** | @stephanlivera 2026-09-25 `2103315922098470926`；@AdrianPunk115 2026-09-14 `2099485951701721585` |
| AI UI / 产品稿 | **11** | @viktoroddy 2026-06-10 `2064703131808584116`；@thejohnnyhuy 2026-09-27 `2104149060588282154` |
| 设计系统 / 令牌 / 排版 | **6** | @AZLnfvp 2026-04-21 `2046468976092533180`；@CarsonYangk8s 2026-09-04 `2095768840005439592` |
| 组件 / 库 / 开源项目 | **6** | @shadcn 2025-12-12 `1999530406744293593`；@magicpatterns 2026-01-30 `2017295357462421589` |
| 其他（视频/3D/杂项） | **35** | — |
| **合计** | **169 + 4 镜像** | 日期跨度 2025-11-11 → 2026-12-08 |

---

## 3. 全部报告清单（`docs/research/**/*.md`）

| 文件（docs/research/…） | 行数 | 解决什么问题（文件首标题） |
|---|---|---|
| `x/impl-grdb.md` | 140 | X 语料功能挖掘：除 UI 之外，什么值得做成产品功能 |
| `x/impl-logging.md` | 103 | X 语料 × 本项目：UI 组件对照与缺口清单 |
| `x/impl-queue.md` | 140 | X 语料对照：视觉工艺（排版 / 间距 / 圆角 / 图标 / 质感） |
| `x/research-db.md` | 202 | X 语料 → Prompt 工程方法论（research-db） |
| `x/research-glass.md` | 106 | Liquid Glass 技术实现：从 X 语料到我们的 DS.Glass |
| `x/research-perf.md` | 139 | X 语料 × DS.Motion：动效参数精确校准 |
| `x2/impl-grdb.md` | 256 | x2 补漏与验证：状态设计、玻璃数值、本地意图找书 |
| `x2/impl-logging.md` | 119 | X 语料全量分类 + detents 纠错复核 |
| `x2/impl-queue.md` | 163 | 补漏 + 验证：154-210 排版词典 / 21 处圆角 / 82 个图标 |
| `x2/research-db.md` | 182 | X 语料补漏 · 规则 / 资源 / 执法（research-db） |
| `x2/research-glass.md` | 259 | 补漏：语料 24–84 / 154–210 + glass-on-glass 自证 + 折射证据链 |
| `x2/research-perf.md` | 175 | X 语料补漏：showreel 规格 / 滚动转场可行性 / Banned 全量取证 |
| `x3/DESIGN.md` | 123 | DESIGN.md（草案 v0 · 2026-12-10） |
| `x3/impl-grdb.md` | 181 | x3 五资源核实、检索局限与动画天花板 |
| `x3/impl-logging.md` | 77 | 液态玻璃术语对照：§5.1 材质与光学 + §5.3 交互与可用性 |
| `x3/impl-queue.md` | 122 | X3 语料：§5.4 排版与布局 逐条对照 + §八 索引核对 |
| `x3/research-db.md` | 111 | X 语料 §6/§7 深读：11 个 Prompt + 工作流（research-db） |
| `x3/research-glass.md` | 207 | §2+§3 深挖：液态玻璃开源项目选型 + 规范喂给 AI |
| `x3/research-perf.md` | 140 | X 合集 v3：动效名词库 / 物理参数 / 五法则 —— 逐条对照 |
| `deep/impl-grdb.md` | 266 | 深度研究：无障碍（第 10 类）+ AI 交互映射（第 11 类）+ 设计系统结构 |
| `deep/impl-logging.md` | 335 | 深挖报告 · 感知与注意力（4–7）+ 视觉工艺与字体排版（9） |
| `deep/impl-queue.md` | 350 | 深度研究：视觉工艺与字体排版（第 9 类）+ 容错与反馈设计（第 12 类） |
| `deep/research-db.md` | 349 | 深挖 · 第 3 类（状态与连续性）+ 第 8 类（人体工学） |
| `deep/research-glass.md` | 424 | 深挖：操作手感与交互精度（第 1 类 16 条）+ dinggao.design 拆解 |
| `deep/research-perf.md` | 267 | 第 2 类 · 响应速度与动效：14 条深度规格 |
| `design-audit-perception.md` | 114 | 设计审计（第 4–7 类）：感知与注意力 |
| `design-audit-state-continuity.md` | 61 | 设计审计 · 第 3 类：状态管理与体验连续性（2026-12-10 01:10 CST） |
| `ui-audit-a11y.md` | 149 | UI 无障碍（VoiceOver）审计 |
| `ui-audit-motion.md` | 329 | UI 连续性与动效审计（只读 · 02:24 基线） |
| `ui-audit-visual.md` | 297 | UI 视觉一致性审计（只读） |
| `refs-affectui-neaticons.md` | 82 | 参考站拆解 · affectUI + Neat Icons（2026-12-10 01:30 CST） |
| `refs-number-ticker-neaticons-deep.md` | 75 | 深挖 · affectUI number-ticker + Neat Icons（2026-12-10 02:05 CST） |
| `core-audit-player-state.md` | 93 | 核心层体检 · Player.swift 状态机 + 播放/暂停调用契约（2026-12-09 20:45 CST） |
| `core-audit-player.md` | 154 | 核心层体检 · Player.swift（播放引擎）（2026-12-09 09:10 CST） |
| `player-cover-open-audit.md` | 89 | 播放页打不开 · Player 侧确认（2026-12-09 23:50 CST） |
| `pre-release-audit.md` | 164 | 发版前静态体检报告（2026-12-09 07:35 CST） |
| `x-corpus/X-173帖全文.md` | 1466 | 173 条 X 原帖全文（syndication API 实抓） |
| `x-corpus/X-合集-液态玻璃AI-UI.md` | 472 | 液态玻璃 × AI UI Prompt：近一年 X 精选汇总 |
| `x-corpus/X-帖子汇总.md` | 144 | X 上的 Liquid Glass 与 AI UI 实践汇总 |
| `x-corpus/X-汇总-去重清单.md` | 374 | X 液态玻璃 + UI 设计排版 + 教 AI 做功能 — 去重汇总 |
| `FINAL-STATUS.md` | 41 | 听书三款逆向最终状态索引 |
| `android-source-model.md` | 135 | 安卓书源模型 · 只读调研结论 |
| `audit-delivery.md` | 213 | 全量交付 / 隐私 / 仓库审计（task-72） |
| `audit-feiniao.md` | 154 | 飞鸟听书 2.2612 全量复核审计 |
| `audit-moyu.md` | 226 | 摸鱼听书全量复核报告（task-70） |
| `audit-wuyu.md` | 98 | 唔语 1.3.14 全量复核审计 |
| `feiniao-aesutil-data-clues.md` | 159 | 飞鸟 AesUtil / StubApp.getString2 数据侧线索 |
| `feiniao-aesutil-final.md` | 136 | 飞鸟听书 2.2612：AesUtil 参数与 sysUserStr/infoac 明文 |
| `feiniao-apk-deep-analysis.md` | 392 | 飞鸟听书 V2.2612 深度逆向报告 |
| `feiniao-data-inventory.md` | 286 | 飞鸟听书（cn.longniu.pages）应用数据清单 |
| `feiniao-data-model.md` | 255 | 飞鸟听书（cn.longniu.pages）数据模型 |
| `feiniao-dex-final.md` | 66 | 飞鸟听书 2.2612：主 DEX 最终捕获 / AesUtil 收尾 |
| `feiniao-dex-ptrace.md` | 111 | 飞鸟听书 2.2612：ptrace 捕获完整主 DEX 与 AesUtil |
| `feiniao-jiagu-data-clues.md` | 116 | 飞鸟 .jiagu / KeyVo / DBHelper 数据侧对照 |
| `feiniao-jiggu-native.md` | 299 | 飞鸟听书 2.2612：Jiagu 外壳 / 真实 DEX / native 分析 |
| `feiniao-network.md` | 58 | 飞鸟听书 2.2612 动态抓包 / API 报告 |
| `feiniao-plugin-analysis.md` | 193 | 飞鸟听书 2.2612 业务插件 33.19out.jar 全量逆向报告（task-41） |
| `feiniao-sysuser-key-clues.md` | 151 | 飞鸟听书 infoac / sysUserStr 解密线索（数据侧） |
| `feiniao-ui-map.md` | 85 | 飞鸟听书 2.2612 UI / 功能地图 |
| `feiniao-vmp-closed.md` | 130 | 飞鸟听书 2.2612：VMP 主 DEX / infoac / sysUserStr 收尾 |
| `feiniao-vmp-final.md` | 141 | 飞鸟听书 2.2612：VMP 主 DEX / 类方法 / infoac 解密补全 |
| `final-acceptance-v2.md` | 35 | 三款听书逆向最终验收（v2） |
| `final-acceptance-v3.md` | 28 | 三款听书逆向最终验收（v3） |
| `final-acceptance.md` | 145 | 三款听书逆向交付总验收（task-62） |
| `lanren-hot-tags.md` | 408 | 懒人听书与热门/细分题材接口实测（task-13） |
| `liquid-glass-native-ios26.md` | 458 | iOS 26 Liquid Glass / UIGlassEffect 调研报告 |
| `moyu-actual-kdf-final.md` | 45 | 摸鱼听书 0x5a0bc / 0x720f0 实际 KDF 收口 |
| `moyu-apk-analysis.md` | 509 | 摸鱼听书 V1.29 APK 逆向分析报告（task-25） |
| `moyu-apk-deep-analysis.md` | 391 | 摸鱼听书 V1.29 深度逆向分析报告（完整版） |
| `moyu-data-inventory.md` | 246 | 摸鱼听书 应用数据清单（root 取证） |
| `moyu-dynamic-capture.md` | 395 | 摸鱼听书 动态取证报告（Frida / 内存 / API 抓包） |
| `moyu-dynamic-plain-all.md` | 99 | 摸鱼听书 V1.29 全接口明文动态采集 |
| `moyu-final-all.md` | 139 | 摸鱼听书 KDF/147 条最终报告（task-55） |
| `moyu-jni-harness-final.md` | 84 | 摸鱼听书 ptrace 注入实际 App 进程 JNI harness（task-68） |
| `moyu-kdf-final.md` | 126 | 摸鱼听书 KDF / 流密码最终报告（task-51） |
| `moyu-kdf-ptrace-final.md` | 186 | 摸鱼听书 0x14372c 静态 + ptrace KDF 还原报告（task-57） |
| `moyu-keystream-final.md` | 215 | 摸鱼听书 keystream / 密码原语独立分析（task-59） |
| `moyu-native-crypto.md` | 455 | 摸鱼听书 Native 加密链与 MYTSDC01 逆向报告 |
| `moyu-plugin-decrypt-final.md` | 79 | 摸鱼听书 PluginEnv.decryptData 与响应密钥最终报告 |
| `moyu-plugin-xiaolan.md` | 62 | XIAOLAN 插件缓存摘要 |
| `moyu-ptrace-final.md` | 124 | 摸鱼听书 ptrace 0x14372c 最终报告（task-53） |
| `moyu-ptrace-inject-final.md` | 86 | 摸鱼听书 ptrace 注入实际 App 进程 JNI harness（task-68） |
| `moyu-response-closed.md` | 141 | 摸鱼听书响应 data KDF/解密闭环报告（task-49） |
| `moyu-response-deep.md` | 194 | 摸鱼听书 HTTP 响应 data 解密与 API 明文报告（task-46） |
| `moyu-response-final.md` | 132 | 摸鱼听书响应解密最终报告（task-63） |
| `moyu-source-plugin-matrix.md` | 35 | 摸鱼听书 · 8 书源插件矩阵 |
| `moyu-ui-trigger-map.md` | 73 | 摸鱼听书 task-58：UI 触发顺序与 flow_id 映射 |
| `moyu-xor-arx-data-clues.md` | 57 | 摸鱼 0x43480 / XOR-ARX 数据侧核对（task-60） |
| `moyu-xor-arx-final.md` | 132 | 摸鱼听书 0x43480 / XOR-ARX 最终报告 |
| `wuyu-account-audio-capture.md` | 101 | 唔语自有账号/会员接口 + 音频播放链路抓包报告 |
| `wuyu-aot-deep.md` | 453 | 唔语 Flutter AOT 方法级恢复报告（task-37） |
| `wuyu-apk-deep-analysis.md` | 388 | 唔语 1.3.14 深度逆向分析报告（完整版） |
| `wuyu-audio-ipv6-capture.md` | 85 | 唔语 IPv6 音频流 TPROXY 抓取报告 |
| `wuyu-data-inventory.md` | 429 | 唔语 应用数据清单（root 取证） |
| `wuyu-data-model.md` | 301 | 唔语 1.3.14 数据模型（root 数据取证） |
| `wuyu-dynamic-ui-network.md` | 158 | 唔语动态 UI / 网络抓包报告 |
| `wuyu-final-closed.md` | 112 | 唔语最后闭环：login POST + Shark 权益 |
| `wuyu-final-gaps.md` | 77 | 唔语最终缺口补全报告（音频直链 / 登录 POST / Shark 权益） |
| `wuyu-login-final-v2.md` | 40 | 唔语 login POST / Shark 最终补充（v2） |
| `wuyu-login-final-v3.md` | 38 | 唔语 login POST 最终闭环（v3） |
| `wuyu-login-shark-final.md` | 59 | 唔语 login 与 Shark 权益最终闭环报告 |
| `wuyu-memory-analysis.md` | 372 | 唔语运行时内存分析（78MB strings + interesting 子集） |
| `wuyu-native-assets.md` | 422 | 唔语 1.3.14 Native/Assets 逆向分析报告 |
| `wuyu-static-analysis.md` | 442 | 唔语 1.3.14 静态分析报告（task-33） |
| `x4/corpus-verify.md` | 141 | 独立复核：173 条帖子是否「已榨干」 |
| `ximalaya-discover-endpoints.md` | 547 | 喜马拉雅匿名接口调研：发现页推荐流 / 分类页 / 海报显示 |

**合计 106 个 .md**（不含本索引；含语料 4 份）。其中 UI/设计相关 43 个，逆向考古（飞鸟/摸鱼/唔语）63 个。

---

## 4. 矛盾清单（逐条裁定）

| # | 矛盾 | 双方证据 | 裁定 |
|---|---|---|---|
| C1 | **Glisse 是否用 GLSL 反编译 macOS 着色器** | `X-汇总-去重清单.md:10`：「仓库里看不到 GLSL/WebGL 文件，实际是 SVG 滤镜 + CSS，**按存疑写**」 vs `X-合集-液态玻璃AI-UI.md:15/29`：「作者反编译 macOS Metal 着色器用 GLSL 重写」「GLSL 复刻」 | **采信"存疑"**。核过 `0kzh/glisse` 元数据（MIT、2.4k★）但未核仓库文件树；任何"1:1 着色器"说法不得进规范。X-合集 那两行应加「存疑」标注 |
| C2 | **UIGlassEffect 是不是"默认关"** | 我在 `x2/research-db.md:67`、`x3/research-db.md:35` 写「默认关」 vs 代码 `LiquidGlass.swift:66` `LiquidGlassNative.isSupported && !reduceTransparency` | **代码为准：满足 iOS 26 + 未开「降低透明度」即启用**。两份报告已当场更正，本索引为更正记录 |
| C3 | **`DS.Space` 是否有 22 / 6 违规** | `x2/research-db.md` 说「有 22 和 6，违反 4px 栅格」 vs `DesignTokens.swift:64-85` 现为 8 档（gapBar=4、gapTitle=8、gapSection=24） | **代码为准：已重排**。x2 的 R7 结论**撤回**（x3 已记录） |
| C4 | **capsuleLead 过冲 3.84% 还是 2.81%** | `DesignTokens.swift:258` 注释「唯一 3.84% 过冲」 vs 代码 `dampingFraction: 0.751` | **算式为准：2.81%**（3.84% 是 0.72 时的旧值）。注释过期，代码合规 |
| C5 | **`Glass.Row` 是两档还是三档** | 三处文档写「32/40/48」 vs 枚举只有 `compact=32` / `md=40`（11 处调用全用 .md） | **代码为准：两档**。要么补 `lg=48`，要么删文档里的 48 |
| C6 | **173 条 vs "80+ 条"** | `X-173帖全文` 173 块 vs `X-汇总:7` 「80+ 条带真实 X 链接」 | **不矛盾**：173 是原始抓取块（含 4 镜像 + 同模板多账号），80+ 是去重合并后的独立事件数 |
| C7 | **4 层结构 vs 7 个模板** | `X-汇总:12-23` 4 层 vs `X-帖子汇总:5-16` 7 模板 | **不矛盾，互补**：4 层是"给 AI 的指令骨架"，7 模板是"需求样例"；合并后 = 我们 x2 的 6 步流水线 |
| C8 | **tab 要不要恢复** | `ios_shellApp.swift:66-69` 明确「不持久化（用户反馈）」 vs 设计审计「状态恢复应有」 | **产品决定优先**：tab 不恢复；列表位置/筛选用 ViewStateStore 恢复，两者不冲突 |
| C9 | **每屏 layerEffect 上限** | 我写「≤2」 vs `PlayerView` 实际已有 3 处 blur/mask | **口径要精确**：应为「新增不超过 2 处，已有 3 处需登记」；否则规则一发布就自相矛盾 |

---

## 5. 未覆盖清单（明确标出）

| 未读部分 | 为什么没读 | 要不要补 |
|---|---|---|
| `X-173帖全文.md` 111-791、861-1465（约 1250 行 / 约 145 帖） | 分发到其他 agent 的章节不在我的范围；且这批多为视频/3D/出片内容 | **不补**（与 iOS UI 无关），但**"全部吃透"这个说法不能成立**——本文件只有 4 个行段被逐行读过 |
| `X-汇总` §三（154-210 排版词典）、§四（211-262 功能词典） | 未分到我的轮次 | **建议补**：§四是"抽屉/弹窗/标签栏"的直接写法，与 `X-帖子汇总 §5/§8` 重复度高，补一份即可 |
| `X-合集` §五 术语表（102-161） | 未分到我的轮次 | **优先补**：术语表 + 动效五法则可直接进 `00-词汇表`，是目前唯一还没被任何报告消化的大块 |
| `X-合集` §一/§二/§三（10-81） | 项目选型表，我们是原生 iOS，选型无可选项 | 不补（结论已定：原生 SwiftUI + DS.Glass） |
| `X-帖子汇总` §1/§4/§5/§8（17-42、70-117） | 未分到我的轮次 | 可补，与 `X-合集 §四` 高度重叠，**补一处即可** |
| 语料外的三个站（dinggao.design / inspora / scrolltide） | 属其他 agent 范围 | 见 `deep/research-glass.md` / `deep/research-perf.md` |

**一句话回答"吃透了吗"**：**没有全吃透，但已吃透的部分是可核对的**——4 份语料共 2452 行，被逐行读过的约 **420 行**（`173帖` 的 58 行 + `汇总` 的 130 行 + `帖子汇总` 的 40 行 + `合集` 的 190 行），其余为按节跳读或未读。上面每一行都标了状态，不靠印象。
