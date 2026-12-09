# 发版前静态体检报告（2026-12-09 07:35 CST）

扫描人：research-db（只读扫描，**未改任何 .swift**）
范围：`ios/` 全量 **80 个 .swift**（含 PlaybackTests 测试副本 9 个；App 本体 71 个）
方法：自写 Python 扫描器（去注释/去字符串 → 括号配平取块 → 正则匹配），加人工核对每一个命中。

复现（扫描器不进仓，命令即法）：

```bash
python3 <扫描器>   # 六类：selfref / force / index / loop / types + state-init + withAnimation
bash ios/precheck-swift.sh && bash ios/check-whitelist.sh && python3 tools/check-token-drift.py
```

## 0. 结论摘要

| 档 | 条数 | 说明 |
|---|---|---|
| **会崩** | **0** | 六类里 a（自引用）与 e（重复声明）全仓 0 命中；b/c/f 全部有界，见 §4 |
| **会错** | 5 | 4 处 `withAnimation` 包异步入口（动画失效）+ 1 处多余动画 |
| **会卡** | 2 | 2 处主线程整份 JSON decode（41 万本 ≈ 217 MB） |
| 低风险加固建议 | 6 类共 6 行 | 不改也安全，见 §3 |

> 本次事故的 `heroSecondary` 已确认修好：`Views/AlbumView.swift:1251` 返回 `DS.Palette.onHeroSoft / onSurfaceVariant`，全仓再无「计算属性返回自己」。

---

## 1. 会崩（crash）

**未发现**。以下为逐类核对证据。

### 1.1 计算属性自引用（重点）

| 文件:行号 | 问题 | 是否已修 | 修法 |
|---|---|---|---|
| `Views/AlbumView.swift:1251` | `var heroSecondary: Color { heroSecondary }` —— 2.0.4 的无限递归闪退点 | **已修（当前树正确）** | 现为 `heroIsDark ? DS.Palette.onHeroSoft : DS.Palette.onSurfaceVariant`；本次扫描 0 命中 |
| 全仓 71+9 文件 | 裸自引用 `var x { x }` | 未发现 | 扫描器同时覆盖 `self.x` 变体（同样无限递归），0 命中 |

4 个"疑似"命中经人工确认全是注释里的词，非代码：

| 文件:行号 | 命中词 | 判定 |
|---|---|---|
| `Engine/Actual/XmlyEffects.swift:71` | `ambience` | 注释「mixer：ambience 与 voice 的 dB 差」 |
| `Views/AlbumView.swift:327` | `body` | 注释「挂在 body 最外层」 |
| `Views/DownloadView.swift:1013` | `header` | 注释「完成时 header 不会矮一截」 |
| `Views/RecommendPrefsView.swift:99` | `saveBar` | 注释「saveBar 是贴底结构底」 |

### 1.2 顶格重复类型名（同模块编译失败）

**未发现**。221 个顶格 `struct/class/enum/protocol/actor` 声明，名字全唯一（`RankCrossfade`/`panelSwap`/`DSCrossfade` 各自唯一且有引用）。

### 1.3 死循环 / 无限递归

**未发现**。34 个 `while` 全部有条件或 `break/return`；同名自调用 18 处，逐条核完：

| 文件:行号 | 形态 | 判定 |
|---|---|---|
| `Engine/Actual/Player.swift:3158` | `advanceAfterEnding(from:skipped:+1:)` 真递归 | 安全：`guard skipped < 2 else { … return }` 在递归前，最多 3 层 |
| `Views/CategoryBrowse.swift:621` | `loadAlbums(reset:false, silent:true)` 自调 | 安全：`emptyStreak` 先 +1，`if emptyStreak < 2` 才重试，单次 |
| `Shared/SharedBridge.swift:1771` | `categoryAlbums(categoryId:page:sort:)` | 不同重载（`sourceId:` 版本委托），非自递归 |
| `Storage/SourceSettings.swift:89`、`Storage/RecommendPrefs.swift:158`、`Storage/LocalStore.swift:1073`、`Storage/CrashLog.swift:144`、`Storage/DesignTokens.swift:318/513`、`Views/LiquidGlassNative.swift:55`、`Views/PlayerView.swift:1341` | 同名不同参数标签 | 全是重载委托，安全 |
| `Engine/Actual/Player.swift:2806`、`Views/BottomDock.swift:334` | 命中在注释里 | 误报 |

---

## 2. 会错（logic）

| 文件:行号 | 问题 | 是否已修 | 修法 |
|---|---|---|---|
| `Views/BrowseView.swift:772` | `withAnimation { model.setBrowseMode(…) }`：包住的是 async 重载入口，新数据在 `await` 之后才写 `@Published`，动画落在空 tick 上 → 视觉上没动画（不崩） | 未修（本轮只读，不动业务代码） | 删掉外层 `withAnimation`；动画交给结果集到达时触发（书单网格已用 `.animation(…, value: booksSignature)` 兜住，删掉不会退化） |
| `Views/BrowseView.swift:837` | 同上，`model.clearFiltersAndReload()` | 未修 | 同上 |
| `Views/BrowseView.swift:922` | 同上，`model.toggleFacet(group:value:)`（筛选 → 异步重载） | 未修 | 同上 |
| `Views/BrowseView.swift:1070` | 同上，空态里的 `model.clearFiltersAndReload()` | 未修 | 同上 |
| `Views/HomeSections.swift`（`booksSignature` 驱动） | 分页**追加**也会触发 0.22s 淡入：语义上不是"替换"，属于多余动画 | 未修 | 若在意：把 `.animation(value:)` 的值换成"只在 count 变小或首/尾 id 同时变化"时变的签名 |
| `Views/HomeSections.swift:212/235/254/423` | `withAnimation { sections = … / loading = … }` 包 `@Published` | **不是 bug，别改** | 这里是**同步**赋值，同一 runloop turn 内完成，动画有效。若有人把它改成 detached，淡入淡出会消失 |

---

## 3. 会卡（jank）

| 文件:行号 | 问题 | 是否已修 | 修法 |
|---|---|---|---|
| `Views/BrowseView.swift:557` | `@MainActor loadHotLibraryFromJSON()` 里 `HotLibraryStore.load()`：41 万本 ≈ **217 MB** 一次性 `Data(contentsOf:)` + 全量 decode，主线程冻结 5 s+（只在 DB 路径失败/开关关闭时走到） | 未修 | 包 `Task.detached(priority: .utility)`，或该回滚路径直接下线（DB 已接管，JSON 只在首启迁移时读一次） |
| `Views/SettingsView.swift:47` | 建库完成回调里 `HotLibraryStore.load()?.builtAt`：为读一个时间戳 decode 整份 | 未修 | 改读 `LibraryDB.meta(key:"snapshot.at")` 或 HotLibrary 的 manifest（几 KB） |
| `Views/SettingsView.swift:204` | 每次进设置页 `.task` 再 decode 一遍整份 | 未修 | 同上 |

小文件同步 IO（**可接受**，列出备查）：`Views/TagStore.swift:35`、`Views/HqBooksView.swift:49`、`Views/BackupView.swift:107`（用户手动导入）、`Views/DiscoverFeed.swift:370`、`Views/VipStatusProbe.swift:245` —— 都是 KB 级本地文件。

---

## 4. b/c 两类：全部命中逐条判定（不改也安全）

### 4.1 强制解包 23 处（App 本体）/ 25 处（含测试）

| 文件:行号 | 写法 | 为什么安全 |
|---|---|---|
| `Engine/Actual/WebViewContainer.swift:115/147/151`、`Engine/Actual/WebViewSniffer.swift:157/160`、`Engine/Bridge/WebSearchBridge.swift:276/281/285`、`Views/VipStatusProbe.swift:220/227/231` | `WKNavigation!` | 协议要求的隐式解包签名，系统传值不为 nil |
| `Storage/LoginEndpoints.swift:19/20/21/27/28/34/35`、`Views/VipStatusProbe.swift:66` | `URL(string:"https://…")!` | 8 个字面量全为纯 ASCII 合法 URL，`URL(string:)` 必成功 |
| `Storage/EmojiMap.swift:147` | `try! NSRegularExpression(pattern: "\\[([^\\[\\]\\r\\n]{1,16})\\]")` | 字面量正则，语法合法（方括号配对、字符类闭合）→ 不会 throw |
| `Storage/IRStore.swift:24` | `raw.bindMemory(to: Float.self).baseAddress!` | 上方已 `guard taps > 0`（`taps = data.count/4`），非空 Data 的 baseAddress 非 nil |
| `Engine/Actual/Player.swift:2270`、`2299` | `sourceId! / b!.sourceId` | 三元条件 `sourceId?.isEmpty == false` 已保证分支内非 nil |
| `PlaybackTests/Tests/…/PlaybackSafetyTests.swift:39/75` | `"…".data(using: .utf8)!` | 测试固件字面量，UTF-8 必成功；不上架二进制 |

### 4.2 数组下标 202 处（App 本体）/ 236 处（含测试）

其中 `[0]` / `[i+1]` / `[i-1]` 形态 34 处，逐条核对完毕：

| 文件:行号 | 写法 | 边界依据 |
|---|---|---|
| `Engine/Actual/AudioEffects.swift:272/273` | `coeffs[c+4]` / `states[z+1]` | `coeffs` 分配 `maxBiquads(32)×maxChannels(2)×5`、`states` 同尺寸 ×2；`level = index[i]*stride+ch` 且 `index` 由 `i < min(count, maxBiquads)` 写入 → 恒在容量内 |
| `Engine/Actual/AudioEffects.swift:634/789/806/822` | `out[0..4]` | `out = coeffs + level*5`，每段 5 个系数固定 |
| `Engine/Actual/AudioEffects.swift:997/1003/1091` | `list[0]` / `list[1]` | 上方 `if buffers <= 0 { return }`；`list[1]` 另有 `buffers >= 2` |
| `Engine/Actual/AudioEffects.swift:1045/1051` | `p[i+1]` | 外层 `if widthOn != 0, chn >= 2` 且 `i = f*firstChannels`（interleaved 双声道才进） |
| `Engine/Actual/Player.swift:473/476` | `head[0..2]` | `guard data.count >= 4` |
| `Storage/AudioCache.swift:117/119/123/124/125` | `b[0..3]` | `guard let d = try? fh.read(upToCount: 12), d.count >= 4` |
| `Storage/AudioCache.swift:121` | `b[4..7]` | 同行前置 `b.count >= 8` |
| `Views/CoverImage.swift:95` | `pixel[0..2]` | `var pixel = [UInt8](repeating: 0, count: 4)` |
| `Views/HomeSections.swift:459/460/462/463` | `ordered[0]` | 同句 `if ordered.count == 1`；且 `ordered` 由 `guard !ranks.isEmpty` 之后的数组切片拼成 |
| `Engine/Actual/Player.swift:1791/1809/2053/2084` | `parts[0]`/`parts[1]` | 每处都有 `guard parts.count == 2` |

### 4.3 需要留意但不算崩溃的 5 处

| 文件:行号 | 写法 | 结论 |
|---|---|---|
| `Storage/AudioCache.swift:55` | `urls(for: .cachesDirectory, in: .userDomainMask)[0]` | iOS 上该 domain 恒返 1 个元素 → 安全。加固写法：`…first` + `as? URL` 兜底 |
| `Storage/CrashLog.swift:61`、`333` | 同上（documentDirectory） | 同上 |
| `Storage/DiskCache.swift:21` | 同上（cachesDirectory） | 同上 |
| `Views/DownloadView.swift:630` | 同上（documentDirectory） | 同上 |

---

## 5. 第 7/8 类（本次新增）

| 类别 | 命中 | 结论 |
|---|---|---|
| 7) `@State` 在 `init` 里被重新赋值 | **0** | 全部 `init` 块比对过 `@State` 名单，无 `_x = State(…)` 也无 `x = …` |
| 8) `withAnimation` 包 `@Published` 写入 | **9 处**（4 错 + 5 对） | 4 处见 §2（异步入口，动画失效）；5 处见 §2 末行（同步写入，有效） |

---

## 6. 版本敏感 API（第 d 类）抽查表

| 文件:行号 | API | 最低系统 | 守卫 | 判定 |
|---|---|---|---|---|
| `Views/AlbumView.swift:2023` | `.navigationTransition(.zoom(sourceID:in:))` | iOS 18 | `if #available(iOS 18.0, *), let t = transition` | ✅ |
| `Views/LiquidGlassNative.swift:70` | `UIGlassEffect(style:)` | iOS 26 | `#if compiler(>=6.2)` + `@available(iOS 26.0, *)` | ✅ |
| `Views/PlayerView.swift:501` | `.contentTransition(.symbolEffect(.replace))` | iOS 17 | 部署目标即 17 | ✅ |
| 全仓 | `.blurReplace`（`ContentTransition` 专有，误当 `AnyTransition` 用会编译失败） | — | — | **0 命中** ✅ |
| `Views/LiquidGlass.swift:146` | `.visualEffect { view, proxy in }` | iOS 17 | 部署目标 17 | ✅ |
| `Views/BrowseView.swift` 4 处 / `Views/HomeView.swift` 6 处 | `.transition(DSCrossfade.*)`、`DSCrossfade.driver` | iOS 13+ | 定义在 `Views/HomeSections.swift:37` | ✅ 引用一致 |

---

## 7. 给 Lead 的动作建议（按风险排序）

1. **删 4 处无效 `withAnimation`**（`BrowseView.swift:772/837/922/1070`）—— 0 风险、纯清理；动画已由结果集签名兜住。
2. **把 2 处主线程大 JSON decode 挪走**（`BrowseView.swift:557`、`SettingsView.swift:47/204`）—— 发版前若不确定用户会不会走到回滚路径，这是唯一会让用户感知"卡死"的点。
3. **不要动** `HomeSections.swift` 里 4 处同步 `withAnimation`（有效，改了会丢淡入淡出）。
4. 低风险加固（可延后）：5 处 `urls(for:in:)[0]` 改 `first` 兜底。
5. 扫描器建议入仓为 `tools/audit-swift.py`（本次是本机一次性脚本，未落盘到仓库）：precheck 只做括号配平，a/e/f 三类它永远查不出来 —— 本次事故正是 a 类。

---

附：本轮未修改任何 `.swift`；本节报告的 `文件:行号` 以 2026-12-09 07:35 的工作树为准（多人并发编辑，行号可能漂移，定位优先按符号名）。
