# 动效词汇表（Motion Vocabulary）

来源：Motion Prompt（MIT，https://github.com/showheyohtaki/motion-prompt）264 条中的 22 条，只保留与听书 App 真的会用的。每条编号是 Motion Prompt catalog id；语料出处见 X-合集-液态玻璃AI-UI.md:16。
用法：先选词，再映射到 DS.Motion；不要直接复制 prompt，也不要引入 Motion Prompt 运行时。

| 中文名 | 英文名 | 一句话 | 我们的实现（file:line 或未做） |
|---|---|---|---|
| 骨架屏 | Skeleton screen (#069) | 结构已知时先画同形灰块 + 扫光，内容回来再淡入，不用 spinner。 | HomeSections.swift:37 DSCrossfade.skeleton；HomeSections.swift:47–51 0.24s/0.18s；BrowseView 分类骨架；PlayerView.swift:2168 |
| 转圈 | Spinner (#070) | 只有「时长不可预估」的短任务才用；超过 300ms 必须换成 skeleton/progress。 | PlayerView.swift:482 缓冲 ProgressView；DownloadView 进度条是 progress，不是 spinner |
| 空状态 | Empty state (#072) | 说明「为什么空」+ 一个明确动作，不是只写「暂无数据」。 | SettingsView.swift:378 SurfaceEmptyState；BrowseView.swift:1339 ContentUnavailableView |
| 轻提示 | Toast notification (#056) | 非阻塞结果，2s 自动消失；不抢焦点、不挡操作。 | AlbumView.swift:1578 showToast，2.0s；PlayerView 完成胶囊 1.1s |
| 角标 | Badge (#071) | 只给「未读/待处理」计数，点开即清零；不拿来做装饰。 | 未做（下载/通知没有统一 badge；BottomDock 没有红点） |
| 底部弹层 | Bottom sheet (#051) | 从底部升起，拖手柄向下关闭；背景锁定，键盘焦点不丢。 | PlayQueueSheet.swift:73 PanelSwipeRow；PlayerView.swift:294 .sheet(item:) |
| 模态对话框 | Modal dialog (#049) | 只用于不可逆/需要明确选择；背景压暗 0.4，0.3s 淡入。 | SourcesView.swift:119 登出确认；MineView.swift:356 清缓存确认 |
| 标签页 | Tabs (#057) | 同层切换，指示条/胶囊连续移动，不整页重建。 | BottomDock.swift:59 自绘五格；选中胶囊用 matchedGeometryEffect（BrowseView.swift:873） |
| 分段控件 | Segmented control (#060) | 2–4 个互斥选项，选中块滑动，内容交叉淡入。 | BrowseView.swift:844 modeSegmented（L2 玻璃托底 + L1 透镜） |
| 筛选 chip | Filter chips (#061) | 多选/单选筛选，选中要有非颜色标记（对勾/描边）。 | BrowseView.swift:820 chipLabel；当前选中只换底色，缺 checkmark |
| 开关 | Toggle switch (#059) | 二元设置，立即生效；需要确认的不要用开关。 | SettingsView.swift:88 实验玻璃开关；SettingsView.swift:124 自动播放 |
| 范围滑块 | Range slider (#062) | 连续值（进度/音量），拖动时跟手，松手继承速度。 | PlayerView.swift:427 进度 Slider；PlayerView.swift:1672 音量 Slider |
| 手风琴 | Accordion (#052) | 就地展开/收起长文，箭头旋转，内容高度动画。 | AlbumView.swift:69 introExpanded；AlbumView.swift:1389 展开/收起 |
| 轮播 | Carousel (#058) | 横向一组卡片，滑动吸附；当前页有位置指示；用户操作后暂停自动播放。 | ShelfView.swift:231 横向 rail；只有横滑，无箭头/圆点/自动播放（部分） |
| 缓动 | Easing (#009) | 同一距离/时间下，缓动比匀速更「有终点感」；全站只用一条曲线。 | DesignTokens.swift:302 curveShort 0.30；DesignTokens.swift:305 curveBase 0.30，cubic-bezier(0.22,1,0.36,1) |
| 过冲 | Overshoot (#010) | 位移越过目标再回弹，表达「咬住」；只允许 ≤3%。 | DesignTokens.swift:270 capsuleLead 0.30/0.751，过冲 2.81%；其他弹簧 ≤0.5% |
| 形变 | Shape morph (#012) | 同一元素在两种形态间连续变形，不是 crossfade 两张图。 | PlayerView.swift:503 contentTransition(.symbolEffect(.replace)) 只做符号替换，不是真形变（半成品） |
| 翻转 | Flip (#021) | 卡片绕轴翻面，背面提前布局；不是 3D 噱头。 | PlayerView.swift:171 flipAnimation(DS.Motion.depthIn)；播放页封面/信息翻转 |
| 数字滚动 | Count-up (#007) | 统计数字从旧值滚到新值，末尾锁定；不要每次进入都滚。 | 未做（MineView.swift:51 只显示静态等宽数字） |
| 跟随 | Follow-through (#122) | 主体停下后，附属物（尾巴/标签）继续一点再回位。 | PlayQueueSheet.swift:198 velSpring 已有速度跟随；dock 还未接（部分） |
| 液体运动 | Liquid motion (#013) | 形状拉伸、分裂、再合并；只适合 L2 玻璃/播放键，不适合列表。 | 未做（LiquidGlass.swift:31 是折射 shader，不是液滴形变） |
| 交错 | Stagger (#002) | 一组元素按 0.04–0.08s 依次入场，不要整组同时出现。 | 未做（首页分区是整体 DSCrossfade，没有逐项 stagger） |

## 使用规则

1. 先选「状态变化」再选词：加载→骨架/进度；成功→轻提示/角标；层级→弹层/翻转；连续手势→跟随/过冲。
2. 每个词必须落到 DS.Motion：状态切换 snappy 0.29/0.90；面板 smooth 0.41/0.86；前缘 capsuleLead 0.30/0.751；景深 depthIn 0.42/0.88；减弱动态 reduced 0.15。
3. 不引入 Motion Prompt 的 264 条全部；与听书无关的运镜、3D、页面卷曲、故障/碎裂不上。
4. 新动效必须能回答「它表达什么状态变化」；不能回答就不加。
5. 过冲 ≤3%；标准时长 200–300ms；同一屏最多 2 处 blur/mask；列表不做视差。
