# 播放页打不开 · Player 侧确认（2026-12-09 23:50 CST）

范围：`Engine/Actual/Player.swift`（本轮**未改动任何代码**，纯确认 + 报告）
验证：`swiftc -parse Player.swift` **exit=0**；三绿（precheck / whitelist / token-drift 全 PASS）

---

## 1. showFullScreen 在 Player 内部会不会被重置

**答案：不会。Player.swift 里只有声明，没有任何写入。**

| 位置 | 内容 |
|---|---|
| `Player.swift:540` | `@Published var showFullScreen: Bool = false` —— **全仓唯一声明，无 willSet/didSet** |
| Player.swift 其余位置 | 全文 grep `showFullScreen` 只有这 1 行（`:540` 的注释里出现过 1 次） |

全仓 8 处写入点，**全部在 Views**（供 Lead 逐个核对入口）：

| 写入点 | 场景 | 语义 |
|---|---|---|
| `ShelfView.swift:541` | 书架「继续听」 | 播放后打开 |
| `HomeView.swift:337` | 首页「继续收听」 | 播放后打开 |
| `AlbumView.swift:523` | 专辑页点集播放 | 播放后打开 |
| `MiniPlayerBar.swift:184 / 231` | 迷你条点击 | 打开 |
| `BottomDock.swift:675 / 855` | 底栏圆钮 / 另一入口 | 打开 |
| `PlayerView.swift:369` | 播放页「收起」按钮 | **唯一的写 false** |

结论：**不存在「Player 内部把 true 改回 false」的路径**，也不存在「state 变化时自动关 cover」的观察者。玩家侧无门禁。

## 2. 为什么「所有入口都不弹」——Player 侧判断

Player 侧能提供的事实：

1. `showFullScreen` 是标准 `@Published`，写入即触发 `objectWillChange`；
2. 根视图确实订阅了它：`ios_shellApp.swift:71` `@ObservedObject private var player = Player.shared`，且 `:119-128` 在**根层**（`Group` 之后、TabView 之外）挂 `.fullScreenCover(isPresented: Binding(get:set:))`；
3. 全仓只有 **1 个** `.fullScreenCover`，不存在两个 cover 互相顶掉；
4. `Player` 不持有任何 `UIViewController`/`UIWindow`，不参与呈现。

⇒ **「设了 true 却不弹」的原因不可能在 Player 内部**，只能是呈现宿主。当前树里宿主已是正确形态（root 上的 cover + `@ObservedObject`），所以此前那版 bug 属于宿主问题（例如：cover 挂在 TabView 里面/挂在某个 Tab 内容上、或根视图没订阅 Player），本次修复方向与 Player 侧事实一致。

Player 侧仍**无法排除**的三类宿主原因（留给 Lead 对照修复清单）：

| 宿主原因 | 可查证据 | 与 Player 的关系 |
|---|---|---|
| 同一 presenter 已经有 sheet 在用 | `HomeView:130`、`AlbumView:359/371`、`MineView:522` 都挂了 `.sheet` | 若「播放后立即开 cover」发生在 sheet 内部，UIKit 会拒绝；Player 无从感知 |
| cover 挂在会被重建的子树里 | `RootTabView.body` 的 `Group { if useCustomDock … else … }`，横竖屏切换会换分支 | Player 无关 |
| 根视图没有订阅 Player | `ios_shellApp.swift:70-71` 的注释就是这条 | Player 无关（但 Player 是 `static let shared` 单例，只要根用 `@ObservedObject` 就拿得到） |

## 3. playEpisode 之后立刻 showFullScreen —— 会不会冲突

**playEpisode 是同步函数，不是 async。**

```
func playEpisode(_:book:sourceId:episodes:)     // 同步返回
  └─ beginRequest(...)                          // 同步：saveProgress / 换代际 / apply(.loading)
  └─ Task { @MainActor in 取地址 → startItem }   // 异步部分在 Task 里
```

所以 `playEpisode(...); showFullScreen = true` 两句在**同一个 runloop turn、同一个 MainActor** 上执行，顺序确定：

1. `beginRequest` 先 `apply(.loading)`（内部若 state == .error 会先退 .stopped 再进 loading）；
2. 再 `showFullScreen = true`；
3. cover 用当前状态渲染，PlayerView 显示 loading 态。

**不冲突**：`.fullScreenCover` 只读 `showFullScreen`，与 `state` 无关；PlayerView 对 `.loading`/`.stopped`/`.error` 都有对应 UI。唯一会同时发生的是「cover 弹出时正好显示加载中/错误页」，属于预期。

一个附带的**真实边界**（不是 bug，供 Lead 判断文案）：若 `ep.playable == false`，`beginRequest` 之后的 `failAddress()` 是**同步**执行的 → cover 打开时直接显示错误页。用户看到的是「打开了但报错」，不是「打不开」。

## 4. 六类 + g/h/i/j

| 类 | 结果 |
|---|---|
| a) 自引用计算属性 | **未发现** |
| b) 强制解包 | 3 处（`:2270/2299 sourceId!`），三元条件已判非 nil，无新增 |
| c) 数组下标 | **全部有界**；本轮复核 `episodes[target]`（`chapter(offset:)`）前置 `target >= 0 && target < count` |
| d) API 误用 | **未发现**（`swiftc -parse` exit=0） |
| e) 顶格重复类型 | **未发现** |
| f) 死循环/递归 | **未发现** |
| g) 线程安全 | `Player` 是 `@MainActor`；`showFullScreen` 只在主 actor 读写，无后台写 |
| h) 资源泄漏 | 无新增 |
| i) 状态机 | 五态允许表闭合；`togglePlayPause()` 契约入口在位（`:3974`） |
| j) 数据一致性 | 播放完成态（buffered/所有子视图）内所有 `@Published` 写入都在主 actor |

---

## 本轮结论（一句话）

Player 侧对「播放页打不开」**没有任何门禁**：`showFullScreen` 只声明、不重置，`playEpisode` 是同步函数且与 cover 呈现无冲突。此前的 bug 只能在呈现宿主（root 的 fullScreenCover 挂载位置 / 根视图订阅）。
