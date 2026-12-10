# build194 五类反馈回归：海报/分类/书架/刷新/播放器目录

> 基准：1.5.43 build194（commit e3ad3f3，项目版本 194）；本地 IPA /sdcard/Download/DSH-Go/我的听书/团队-1.5.42/我的听书-unsigned-v1.5.43.ipa（CFBundleVersion=194，2,765,926 B）
> 复核：2026-11-30 10:42–11:10（Asia/Shanghai）
> 性质：只读静态复核 + 用户截图对照 + IPA 元数据；只写 docs/optimization。
> 用户截图：详情空白封面 Image_1796005591822_920、收藏空白封面 Image_1796005652255_1、旧书架 recent Image_1796005594326_763、旧收藏 Image_1796005655215_937、旧分类 chips Image_1796005784221_347、旧发现页 Image_1796005854993_945、旧章节面板 Image_1796005924340_199/Image_1796005926106_522。

## 0. 总结

| 用户反馈 | build194 结论 | 说明 |
|---|---|---|
| 1. 海报/封面空白 | PASS（静态） | XimalayaOpenSource/XimalayaDiscover normalizeCover 修复 imagev2/fdfs 重复前缀；XimalayaOpenSource 增 cover/albumCoverPath/albumCover 回退 |
| 2. 收藏/最近重复入口与海报行 | PASS | MineView 删除重复收藏/历史入口；ShelfView recent/fav 改为 78x78 封面行 |
| 3. 分类页源筛选/图标 | PASS（有边界） | 模板站 category=false，分类页只剩 Ximalaya；单源隐藏 chips；新增分类图标映射 |
| 4. 发现页下拉刷新与排版 | PASS（有边界） | 总榜/猜你喜欢/新书/口味都用 seed；SectionPosterCard 固定行高；部分边界仍可能无变化 |
| 5. 播放器章节下拉刷新 | PARTIAL / build195 修复 | build194 已有 reloadEpisodesForCurrentBook + refreshable，但 ChapterSheet 只收快照，objectWillChange 不保证已呈现 sheet 重建；build195 改为 @ObservedObject Player 后修复 |

**总判定：build194 对反馈 1–4 可签收；反馈 5 需要 build195 才能完整签收。**

## 1. 反馈 1：海报封面

### 代码证据

- XimalayaDiscover.normalizeCover：trim、//→https、http 原样、imagev2/fdfs 前缀识别、其他补 imagev2 host。
- XimalayaOpenSource.normalizeCover：同口径；并修正旧 trimStart(47.toChar()) 错误。
- XimalayaOpenSource.albumBook：cover 字段回退 cover_path → coverPath → cover → albumCoverPath → albumCover。
- Layout.coverURL：修复旧数据 imagev2.xmcdn.com/imagev2.xmcdn.com 重复。

### 结论

静态 PASS；用户截图的空白封面根因（重复 host/相对路径）已被覆盖。残余：SearchRoutes.coverUrl 的 IMAGE_CDN 仍是 https://<cdn>/ 占位，模板站相对封面仍可能无效；没有 build194 后真机截图。

## 2. 反馈 2：收藏/最近重复入口与海报行

- MineView 的“内容与服务”已删除“我的收藏/播放历史”，避免与 ShelfView 收藏/最近重复。
- ShelfView.recentRow：78x78 CoverImage + 播放入口 + 书名/集名/来源 + chevron。
- ShelfView.favRow：78x78 CoverImage + 书名/作者 + chevron。
- 旧截图 Image_1796005594326 的无封面纯文本行已被覆盖。
- 残余：FavoritesPage/HistoryPage 代码仍存在但无入口；可作为死代码清理。

## 3. 反馈 3：分类页源筛选/图标

- SourceRegistry：模板站 category=false；分类页只显示 Ximalaya（category=true）。
- BrowseView：enabledSources.count <=1 时隐藏 sourceChips；旧截图的多源 chips 不再显示。
- CategoryTiles：新增有声图书/商业财经/个人成长/外语/热点/生活/新红色频道/汽车映射；旧截图的通用方框分类有对应图标。
- 边界：只启用模板源时分类页显示“源全关了”，文案不准确；建议改为“没有具备分类树的源”。

## 4. 反馈 4：发现页下拉刷新与排版

- HomeSectionsModel.reload seed 自增；
- loadRankSection(seed) 轮换榜单/单榜单书籍起点；
- loadGuessSection(seed) 关键词起点 + page；
- loadNewBooks(seed) page（build195 再补 sort 轮换）；
- loadTasteSections(seed) page；
- SectionPosterCard 标题 minHeight 34、作者 minHeight 14，固定卡片行高。
- 边界：单榜单正好 6 本、无历史/无偏好 fallback 固定 page 1、多个榜单前 6 本重合时，刷新可能无可见变化。

## 5. 反馈 5：播放器章节下拉刷新

- build194 新增 Player.reloadEpisodesForCurrentBook + ChapterSheet.refreshable/加载全部章节按钮。
- 但 build194 的 ChapterSheet 接收的是 chapters 快照和 onRefresh 闭包；Player 的 objectWillChange 不保证已经呈现的 sheet 内容重建，用户可能看到“转圈结束但目录还是 20 章”。
- build195 修复：ChapterSheet 改为 @ObservedObject Player，直接读 player.chapterSnapshots；增加刷新中/刷新结果文案；Player.reloadEpisodesForCurrentBook 增加 sourceId+bookUrl 双校验和 cancel 链。
- 结论：反馈 5 **build194 不能签收，build195 静态可签收**；需要 build195 真机确认。

## 6. 验证记录

| 检查 | 结果 |
|---|---|
| ios/precheck-swift.sh | PASS（WebViewSniffer parens 既有 WARN） |
| ios/check-whitelist.sh | PASS |
| git diff --check | PASS |
| IPA | 本地 build194：CFBundleVersion=194、1.5.43、2,765,926 B |
| build195 IPA | 尚无 |
| 真机 | 用户截图是修复前旧 build；未执行 build194 后截图 |

## 7. 最终判断

build194 的海报、重复入口、分类筛选、发现页 seed/行高四项修复方向正确，静态可签收；章节面板刷新仍有 UI 观察链缺口，必须等 build195。建议发布说明写成“1.5.43 build194 修复 4/5，章节面板刷新在 build195 完成”，不要宣称五项全部完成。
