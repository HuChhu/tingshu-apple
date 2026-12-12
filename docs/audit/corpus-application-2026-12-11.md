# 三份液态玻璃语料 → 本 App 的落地判定（2026-12-11）

来源：`docs/research/x-corpus/` 三份（与用户 12-10 给的原件 sha256 一致，见 HANDOFF 29.5）。
方法：只取「能落到 SwiftUI / DS 令牌 / 本 App 真实交互」的条目；Web/React/WebGL 参数不直接搬，
shader 物理参数按 HANDOFF 31.1 不再改。判定分四类：**已落地 / 本轮落地 / 排期 / 不采用**。

## A. 已落地（2.1 → 2.4.4）

| 语料条目 | 落地形态 | 位置 |
|---|---|---|
| 玻璃边缘折射最强、bevel 按最短边、色散方向 | Metal shader 参数（pow(edge,2.6)、band 15%、蓝>红） | `Shaders/LiquidGlass.metal` |
| 玻璃按压膨胀 1.06、不缩小 | 主播放键 press 样式 | `PlayerView` |
| 弹簧收敛、过冲 ≤3%、时长窗口 | DS.Motion 5 弹簧 + 3 曲线 | `DesignTokens.swift` |
| 手势轴向锁、可取消、松手吸附 | BottomDock / PanelSwipeRow | `BottomDock.swift` |
| 速度连续性（甩动继承手速） | `releaseSlot` 三档 + `velSpring(initialVelocity:)` | `BottomDock.swift`（2.4.3） |
| 列表滚动吸附 | 8 处 `scrollTargetBehavior(.viewAligned)` | 5 个文件（2.4.1） |
| 错误反馈：抖动 + 边框 + 3s 自恢复 | `dsError/dsShake` 接 4 处 | `DSErrorShake.swift`（2.4.2） |
| loading 要指明「哪个动作在加载」 | 换源行内 ProgressView + 全行禁用 | `PlayerView`（2.4.2） |
| 骨架延迟 300ms 防闪 | AlbumView 300ms | `AlbumView.swift`（2.4.2） |
| 滚动显现：16pt / 400–600ms / 错峰 / 减弱动态取消 | `dsReveal`（每 key 只入场一次） | `DesignTokens.swift` + `HomeView`（2.4.4） |
| 内容切换用短过渡而不是硬切 | 时间数字/倍速 numericText、切章标题淡入 | `PlayerView`（2.4.4） |
| 撤销代替确认、危险操作长按 | UndoBar + 长按 1.2s | `UndoBar.swift` |
| 玻璃不许套玻璃、不许加层找层次 | 审计 + 修 2 处（另有 2 处排期） | `docs/audit/liquid-glass-2026-12-11.md` |

## B. 本轮（2.4.5）落地

| 条目 | 形态 | 理由 |
|---|---|---|
| 骨架「活着」：加载占位要能看出在加载 | `dsSkeletonPulse`：0.55↔1、1.1s 呼吸，减弱动态静止 | 语料 §9 的 skeleton 语义；比静态灰块更像在加载，成本只有 opacity |
| 玻璃套玻璃（G-01 a/d） | 主播页分段 chip、迷你条播放键改「填充 + 顶部高光」 | 语料 §11 + DESIGN 305/388；见玻璃审计 |
| 搜索提交无反应 | `ShelfView.submitSearch` 切回结果页 | 搜索审计表 2-3，一行修复 |

## C. 已判定可借鉴、排期做（按优先级）

| 条目 | 为什么值得 | 风险/前置 |
|---|---|---|
| 分类页筛选条吸顶 | 语料 §7 sticky；滚到 142 格还能改筛选 | 要动 LazyVStack 结构，单独一版 |
| 播放页控制条 3s 自动隐藏 | 语料 §5 沉浸式控制 | 必须一次做全（VoiceOver/拖动/触摸即显），否则读屏会读丢按钮 |
| 行间 16 / 行内 12 / 分区 24 | 语料 §6「组间距 > 组内距」 | 全站节奏改动，按屏分批 |
| 固定高度改 minHeight（16 处装文字） | AX 下不裁字（DT 审计） | `ShelfView` 槽位 + clipped 是耦合，一起改 |
| 卡片按压反馈（0.97 + 高光） | 语料 §9 状态矩阵 | 列表滚动中按压误触需真机调 |
| 跨源结果「前 3 条置顶」 | 搜索审计表 2-7 | 会改结果排序语义，需产品确认 |

## D. 不采用（理由）

| 条目 | 理由 |
|---|---|
| React/TSX/shadcn 组件、CSS blur/backdrop-filter | 技术栈不通用；只借参数 |
| 全屏真折射、WebGL 27 种效果 | 破「每屏 ≤2 layerEffect」与帧预算；HANDOFF 31.1 已结论 |
| 再来一层玻璃/发光/彩色 chrome 渐变 | DESIGN.md 明令禁止；层次靠删装饰与令牌解决 |
| 音乐式 crossfade 切章 | 人声重叠不可懂 |
| scroll hijack / Lenis 平滑滚动 | 不该接管系统滚动惯性 |
| hover/鼠标坐标追踪 | 触屏无此前提 |
| 264 个动效名词全做 | 与听书相关的约 20–25 个，已挑完 |

**一句话**：语料里「物理与令牌」已经吃干；剩下能持续变现的是 §4–§9 的交互与状态。本表就是后续排期依据。
