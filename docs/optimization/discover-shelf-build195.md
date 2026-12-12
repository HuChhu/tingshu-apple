# 发现页刷新 / 书架海报复核（build 195）

> 目标：iOS 1.5.43 working tree，CURRENT_PROJECT_VERSION 194→195；基线 commit e3ad3f3
> 复核时间：2026-11-30 11:18–11:40（Asia/Shanghai）
> 范围：HomeView/HomeSections 刷新、CategoryPage/CategoryTiles 分类视觉、ShelfView/CoverImage/Layout 书架海报
> 性质：只读代码复核；本机无 build195 IPA/真机截图，不伪造截图。

## 0. 结论

| 项 | 结论 |
|---|---|
| 发现页刷新 | 代码路径完整：HomeView.refreshable → HomeSectionsModel.reload → seed 递增 → 总榜轮换/新书 sort 轮换/猜你喜欢关键词轮换/口味分页；但 displaySections 跨区去重会把整块过滤掉，可能刷新后少一块 |
| 发现页卡布局 | 3 列 flexible、容器 maxWidth 328、padding 16、spacing 16、封面 aspect 0.72；与 88dp 卡/328 容器目标一致 |
| 分类页布局 | 一级 3 列图标网格 104×84、图标 56、横 8、纵 16、328 已对齐；二级书单仍是 3 列 88 小卡，不是摸鱼大横卡 |
| 书架海报 | CoverImage 统一组件 + Layout.coverURL 重复 imagev2 前缀修复 + XimalayaOpenSource cover 字段兜底；收藏/最近列表 78×78 显示路径正常 |
| 书架空白海报 | FavCoverFix 只回填收藏；最近播放没有等价回填；旧记录封面为空时最近列表会长期显示占位书 |
| 本机验证 | 无 build195 IPA/截图；build194 IPA 在 /tmp/ipa-fix，CFBundleVersion=194；build195 仅工作区代码差异 |

## 1. build195 实际改动范围

git 工作区相对 e3ad3f3 共 6 个文件：

    ios/Tingshu.xcodeproj/project.pbxproj       CURRENT_PROJECT_VERSION 194 -> 195
    ios/ios-shell/Engine/Actual/Player.swift  章节刷新 sourceId + cancel 修复
    ios/ios-shell/Storage/Layout.swift        imagev2 重复前缀修复
    ios/ios-shell/Views/HomeSections.swift    新书精选 sort 随 seed 交替
    ios/ios-shell/Views/PlayerView.swift      ChapterSheet 改 @ObservedObject
    shared/src/.../XimalayaOpenSource.kt      cover 字段兜底

注意：ShelfView.swift 本身没有改动；书架海报修复实际落在 Layout.coverURL、CoverImage 既有实现与 XimalayaOpenSource 的 cover 字段上。因此书架海报只能按数据链路判断，不能按 ShelfView diff 判断。

## 2. 发现页刷新复核

### 2.1 调用链

    HomeView .refreshable
      -> HomeSectionsModel.reload()
      -> generation += 1
      -> seed = max(now, seed + 1)
      -> loadXimalayaProgressively 起 4 个 Task（ranks/newBooks/guess/taste）
      -> apply 按 gen 采纳，旧代际丢弃

### 2.2 各区块刷新行为

| 区块 | 刷新依据 | 现状 |
|---|---|---|
| 总榜 | seed 轮换 rank 起点；单榜时轮换书籍起点 | 有变化 |
| 新书精选 | page = seed%3+1；build195 新增 sort = seed%2==0 ? 1 : 2 | 有变化；修复 page 不生效时每批相同 |
| 猜你喜欢 | 最近/收藏关键词排序起点 + page 随 seed | 有变化；无历史/收藏时走偏好或分类兜底 |
| 口味 | 偏好前 3 标签；无偏好默认男女频；page=1+seed%2 | 有变化；标签为空时可能只有兜底 |

### 2.3 发现的问题

D1（P1）跨区块去重会吞掉整块：HomeView.displaySections 按总榜→新书→猜你喜欢→口味顺序只保留第一次出现的书。如果新书精选与总榜重合较多，新书块可能被过滤为空并从界面消失，视觉上就是刷新后少了一块。建议去重只在单块内部做，跨块保留标题和空态提示，或至少不因去重删掉区块。

D2（P2）reload 没有 loading 防抖：连续下拉两次会同时启动两代 4 个 Task；旧代际结果虽然会被 gen 丢弃，但网络请求仍占用模板站/喜马限速队列，可能让下一批刷新更慢。建议 reload 入口加 if loading return，或先 cancel 上一代。

D3（P2）新书 sort 交替不等于所有用户可见变化：sort=1/2 是热门/最新语义，但服务端可能返回相同集合；验收时必须在真机截图对比首屏卡片，不能只凭代码断言有变化。

## 3. 分类页视觉复核

| 项 | 代码 | 结论 |
|---|---|---|
| 一级网格 | CategoryTiles.contentWidth=328；tile 104×84、icon 56、spacing 8/16 | 与摸鱼一致 |
| 单源时源选择 | BrowseView sourceChips 仅在 enabledSources.count>1 时显示 | 单源页面更干净，合理 |
| 分类图标 | build195 补了 有声图书/商业财经/个人成长/外语/热点/生活/新红色频道/汽车 | 覆盖更完整；无 SF Symbol 时仍有通用 grid 兜底 |
| 二级书单 | BrowseView.bookGrid 使用 GridPosterCard 3 列固定 88 | 仍不是摸鱼大横卡；视觉偏差保留 |
| 底部留白 | 90 = 56 miniBar + 6 gap + 16 dock + 12 | 已对齐，未见遮挡 |

## 4. 书架海报复核

### 4.1 数据链路

- ShelfView.favRow / recentRow 都使用 CoverImage，frame 78×78，圆角 Layout.radiusThumb。
- CoverImage 使用 Color.clear 作为尺寸底座 + overlay 绘制，避免 ZStack 被图片固有尺寸撑大；Shelf 行有显式 frame，不受该问题影响。
- Layout.coverURL 新增重复前缀修复：imagev2.xmcdn.com/imagev2.xmcdn.com/ 归一为单前缀；并保留协议相对 // 补 https、xmcdn 缩略参数处理、非 xmcdn 签名 URL 原样返回。
- XimalayaOpenSource.normalizeCover 新增 cover / albumCoverPath / albumCover 兜底，减少详情/首页 BookCard 拿不到封面的概率。

### 4.2 发现的问题

D4（P1）最近播放封面没有回填：FavCoverFix 只扫 LocalStore.favorites 的空白 coverUrl；ShelfView.recentRow 直接用 r.coverUrl，若旧版本保存的 recent 没封面，最近列表会一直显示 book.closed 占位。建议把 FavCoverFix 扩展到 recent，或播放时写入时补 cover。

D5（P2）CoverImage 失败后无自动重试：CoverLoader 有 10 秒 failedAt 缓存，但 CoverImage 的 .task(id: raw) 只在 raw 变化时重跑；失败后页面不重建就不会再请求，用户体验是永久占位。建议加 .task sleep 10s 后重试一次，或失败态点击重试。

D6（P2）封面 URL 修复覆盖面有限：当前只处理 imagev2.xmcdn.com/imagev2.xmcdn.com 这一个重复模式；其它源旧的坏 URL（协议缺失、重复 host、带签名）仍依赖 CoverLoader 失败。建议在 Layout.coverURL 统一做协议相对 + 重复 host + 空串的前置检查，并记录拒绝原因。

## 5. 视觉验收清单（真机）

需要在 build195 真机/IPA 上逐项截图确认：

1. 发现页下拉：首屏总榜、新书精选、猜你喜欢、口味至少 4 块有变化；连续刷新 2 次不闪白、不转圈卡死。
2. 发现页缩到最底：最后一行不被 miniBar/dock 遮挡。
3. 分类页：单源时无源 chips；三列 tile 104×84 对齐；点分类后书单 3 列 88 卡不重叠。
4. 书架收藏：空白封面书进入收藏页后 1 轮内出现海报（FavCoverFix）。
5. 书架最近：旧记录空白封面是否仍占位（当前代码预计会，D4）。
6. 弱网/断网：CoverImage 失败后重新进入页面是否重试；当前预计只有重建才重试（D5）。

## 6. 结论与建议

- 代码级通过项：发现页刷新主链完整；新书 sort 轮换有效；分类一级网格/单源 chips 逻辑正确；书架收藏海报修复链路可用。
- 必须修（P1）：D1 跨区块去重吞块；D4 最近播放封面不回填。
- 建议修（P2）：D2 reload 防抖、D5 CoverImage 重试、D6 URL 修复扩展。
- 验收限制：本机无 build195 IPA/截图，不能给出像素级通过结论；build194 IPA 在 /tmp/ipa-fix，CFBundleVersion=194；build195 无 IPA。
- 建议 build195 发布前至少补 D1/D4，再用真机截取发现刷新前后、书架收藏/最近两组对照图。

## 7. 证据

- build195 工作区 diff：ios/Tingshu.xcodeproj/project.pbxproj、ios/ios-shell/Storage/Layout.swift、ios/ios-shell/Views/HomeSections.swift、ios/ios-shell/Views/PlayerView.swift、ios/ios-shell/Engine/Actual/Player.swift、shared/src/commonMain/kotlin/com/local/audiobook/core/engine/XimalayaOpenSource.kt
- 发现：ios/ios-shell/Views/HomeView.swift、HomeSections.swift
- 分类：ios/ios-shell/Views/BrowseView.swift、CategoryTiles.swift
- 书架：ios/ios-shell/Views/ShelfView.swift、CoverImage.swift、Storage/Layout.swift、Storage/FavCoverFix.swift
- build194 IPA：/tmp/ipa-fix/Payload/Tingshu.app（CFBundleVersion=194）；build195 无 IPA
