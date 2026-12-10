# X 语料全量分类 + detents 纠错复核

作者：impl-logging · 2026-12-10 · 语料：`docs/research/x-corpus/`（173 帖全文 / 143 行汇总 / 373 行去重清单）

## 0. 先认错：上一轮那条 P0 是错的

**我写了**：「Bottom Sheet **无 detents 吸附**（`.presentationDetents` 全仓 0 处）」，并把它排成 Top 1。
**事实是**：

- `Views/PlayerView.swift:1015-1027` 有 `detents(for sheet:)`，**已经**按三类分别返回 `[.medium,.large]` / `[.height(220),.height(320),.medium]` / `[.large]`；
- `Views/PlayerView.swift:1037` 调用 `.presentationDetents(detents(for: sheet))`；
- 另外还有两处：`PlayerView.swift:593`（工具面板）与 `Views/TrackCommentsPanel.swift:38`。

**为什么会错（直说）**：上一轮我 grep 的 API 清单是 `.alert / .sheet / fullScreenCover / .popover / .contextMenu / .swipeActions / scrollTargetBehavior / pinnedViews / .scrollTransition / Stepper / Toggle / .refreshable / .searchable / .sensoryFeedback / DragGesture` —— **里面根本没有 `presentationDetents`**。我没有测量，就把「0 处」当成测量结果写进了报告。这不是「没打开 1037 行」，是**没跑那条 grep 却给出了数字**，性质更差。
规则改成：报告里每个「0 处」必须附可复现的 grep 命令，否则不写。

---

## 1. 复核 `detents(for:)` 到底合不合理

### 1.1 现状三类分档

| 分组 | 成员 | 档位 | 依据（代码注释） |
|---|---|---|---|
| 长列表 | chapters / effects / queue | `[.medium, .large]` | 「长列表：medium 起步，可上拉到大屏」 |
| 短面板 | sleep / speed / quality / volume / bookmark | `[.height(220), .height(320), .medium]` | 「短面板：自适应高度，不压住下方工具条」 |
| 大档 | sources / login / setup | `[.large]` | 「内容高度不定（WebView/长列表）」 |

### 1.2 逐面板实测控件数（`awk` 统计每个 sheet 体内的 Toggle/Slider/Picker/TextField/Button/ForEach）

| 面板 | 控件数 | 当前档位 | 判定 | 建议 |
|---|---|---|---|---|
| chapters | 长列表（200/页） | medium+large | ✅ 合理 | 不改 |
| queue | 长列表（可拖动排序） | medium+large | ✅ 合理 | 不改 |
| **effects** | **3** | medium+large | ❌ **分错组**：3 个控件却按长列表给半屏，打开就是 2/3 屏空白 | 移到短面板组：`[.height(260), .medium]` |
| **sleep** | **9**（2 Picker + 2 Stepper + Toggle…） | 220/320/medium | ❌ **默认档太小**：SwiftUI 默认落在最小档 = 220，9 个控件必然被裁，用户得自己往上拉 | 加 `selection:` 绑定，默认 `.height(320)` |
| speed | 6 | 220/320/medium | ✅ 合理 | 不改 |
| quality | 2 | 220/320/medium | ⚠️ 220 略空 | 可选 `.height(180)` |
| **volume** | **1** | 220/320/medium | ❌ **最小档太高**：1 个滑杆配 220pt 面板 | `[.height(150), .medium]` |
| **bookmark** | 3 + **`TextField(axis:.vertical, lineLimit(3...6))`** | 220/320/medium | ❌ **键盘会挡输入框**：自定义 `.height` 档不随键盘增高（只有 .medium/.large 参与避让），备注框会被顶掉 | `[.height(260), .medium, .large]` |
| sources | 37 个源长列表 | large | ✅ 合理 | 不改 |
| login | WebView | large | ✅ 合理 | 不改 |
| setup | 5 | large | ⚠️ 偏大但安全 | 可选 `[.medium, .large]` |

**结论**：三类分档的**思路是对的**（按内容长度分），但有 **3 个成员分错 + 1 个默认档缺省**。全部是 `detents(for:)` 里改 3 行 + 1 处 `selection:`，不需要新组件。

---

## 2. 173 帖全量分类

方法：加权关键词打分（液体玻璃/Glisse +5，动效词 +2，排版/设计系统 +3，AI 提示词/模型 +1，发布/开源 +2），取最高分；无关键词归 other；`@None` 为抓取失败的空帖。脚本可复跑。

| 主题 | 条数 | 占比 | 代表帖（@作者 + id） | 对我们有没有用 |
|---|---|---|---|---|
| **AI 工作流 / 提示词** | **73** | 42.2% | @karpathy `2015883857489522876`、@stephanlivera `2103315922098470926`、@viktoroddy `2064703131808584116` | **间接**：教"怎么跟模型说"，不教"界面怎么做"；只有命名价值 |
| **其他（链接/转推/纯图）** | 31 | 17.9% | @benjitaylor `2130123400337330598`、@Jakubantalik `2072707368157143398`、@ZacharyZhang `2127945353873768523` | **无用**：正文只有 t.co 链接或图 |
| **Liquid Glass / 材质** | 28 | 16.2% | @AndrewPrifer `2056923983581446529`、@kelvinzhg `2127449712064172086`、@lwssfxhj `2129778624073228309` | **有用**：我们已有 `dsGlass/liquidGlass` 两档，可对照「4 种玻璃风格 / 23 组件」这类结构清单检查覆盖 |
| **动效 / 手势** | 19 | 11.0% | @yupi996 `2107735426769551691`、@op7418 `2104085484347818226`、@guerriero_se `2074141065104576781` | **最有用**：给动效"名字"（scroll-snap / parallax / sticky / stagger），直接可写进规格 |
| **产品发布 / 新闻** | 10 | 5.8% | @shadcn `1999530406744293593`、@deedydas `2102787937482252537`、@stitchbygoogle `2123100817863663686` | 无用（除 Claude 移动端 tab bar 那条可做参考） |
| **排版 / 布局 / 设计系统** | 8 | 4.6% | @chris_bgp `2129467125962027048`、@heydarylll `2103424524297420829`、@wsl8297 `2058186451809157182` | **有用**：@chris_bgp 的 UI 词汇表（含 8pt）可直接并进我们的令牌文档 |
| 空帖（抓取失败） | 4 | 2.3% | `@None` | — |

> 一句话：**这是一个"提示词语料"，不是"参数语料"**——42% 在讲怎么说，只有 11% 在讲具体动作。

---

## 3. 核查：「被前几轮遗漏、但含可执行细节」的帖子

**全量核对结果：0 条。**

做法：对 169 条非空帖跑数值正则（`ms|毫秒|秒|s|fps|hz|pt|px|dp|%|度|deg|倍|response:|damping:|blur(...)|saturate(...)|N 个组件|N components|ease-*|cubic-bezier(...)|stagger|parallax|snap`），再拿 id 到两份汇总里做精确匹配。

| 指标 | 结果 |
|---|---|
| 含硬数值/结构词的帖子 | **17 / 169（10.1%）** |
| 其中已被汇总收录 | **17（100%）** |
| **被遗漏的** | **0** |

密度最高的 6 条（全部已收录，列出便于查证）：
| D | 帖 | 命中的细节 |
|---|---|---|
| 4 | @karpathy `2015883857489522876` | 80% / 20% 工作流切分 |
| 4 | @lxfater `2127770374964203838` | 23 个组件 / 120fps |
| 4 | @x_sanjin `2128483139244707883` | 23 个组件 / 4 种玻璃风格 / 120fps |
| 3 | @akokoi1 `2102583898865873225` | 3% / 1% token 占比、2 分 38 秒 |
| 3 | @akokoi1 `2102606609574941028` | 26 分钟 / 5 分钟成片 |
| 2 | @showheyohtaki `2109840044554891464` | 1dp / 1s（动效命名表） |

**结论**：不是"漏了"，是**语料本身细节密度只有 10%**。上一轮我给的建议（detents/吸附/扫描）本该从**代码**里找，而不是指望语料给参数。

---

## 4. 真正谈到「组件」的帖子只有 8 条

| 帖 | 组件 | 可执行内容 | 我们已用了吗 |
|---|---|---|---|
| @Kubai087 `2117314198430757283` | tooltip / popover / popconfirm / drawer / sheet / modal / dialog | **决策表方法**：先逐项判定用哪种弹层，再改代码 | 部分（我们按 "长列表/短面板/大档" 分了 sheet，没有 tooltip/popover 场景） |
| @showheyohtaki `2108769747953488004` | drawer / modal / tabs / carousel / bottom sheet | 抽屉 40% 宽 0.4s；modal 遮罩 40% + 0.3s；tab 下划线 0.25s；carousel 0.4s；sheet 40% 高 0.4s | 数值可对：我们的 `DS.Motion.smooth = 0.42s` 与 0.4s 同量级；tab 下划线 0.25s 我们没有（用 matchedGeometry） |
| @edo_lunardi `2085743043982897338` | drawer（滚动驱动） | 堆叠文件夹随滚动打开 | 对应我们的 hero 滚动联动（未做） |
| @RobertJBye `2123930535437504635` | tab bar | Claude 移动端新 tab bar（视觉参考） | 我们 5 格底栏已有 |
| @mattiapomelli `1999078723967156437` | carousel | 银行 App 卡轮播（纯 prompt） | 我们有横向滚动雏形 |
| @framer `2128533579332554953` | carousel | snapping / swiping / 自定义控件 | **未用**：`scrollTargetBehavior` 仍 0 处 |
| @lxfater `2127770374964203838` | 弹窗 / 侧边栏 | Glisse 1.0：23 组件 / 4 玻璃风格 / 120fps | 参考 |
| @0xjackkk `2129795644646928385` | tabs | Liquid Glass 组件库文档 | 参考 |

---

## 5. Top 5（修正版）

| # | 事项 | 位置 | 投入 | 产出 |
|---|---|---|---|---|
| **1** | `effects` 从长列表组移到短面板组 | `PlayerView.swift:1018` | 1 行 | 3 个控件不再占半屏 |
| **2** | `bookmark` 加 `.large`（键盘遮挡输入框） | `PlayerView.swift:1021` | 1 行 | 备注一定能看见 |
| **3** | `sleep` 用 `selection:` 默认 320 | `PlayerView.swift:1037` | 2 行 | 9 个控件不再一开就被裁 |
| **4** | `volume` 最小档 220→150 | `PlayerView.swift:1021` | 1 行 | 1 个滑杆不再配 220pt 空面板 |
| **5** | 把 @showheyohtaki/@yupi996 的**动效名词表**固化进 `docs/design-vocab.md` | 新文档 | 半天 | 以后提需求能"叫得出名字"（这是语料唯一的真价值） |

> 上一轮那个「给 11 个面板加 detents」的 P0 作废——它们本来就有，只是 4 个成员需要调。
