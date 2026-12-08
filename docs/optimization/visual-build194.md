# build194 视觉/交互复核：分类与发现

> 基准：1.5.43 build194，commit e3ad3f3（fix: 海报/分类/刷新/目录/重复入口）
> 复核：2026-11-30 10:42–11:10（Asia/Shanghai）
> 性质：只读静态复核 + 用户截图对照；只写 docs/optimization。
> 截图：/sdcard/Pictures/QQ/Image_1796005784221_347.png（分类旧版多源 chips）、Image_1796005854993_945.jpg（发现页卡片）、Image_1796005655215_937.png（书架旧收藏行）、Image_1796005594326_763.png（书架旧最近行）

## 0. 结论

build194 的分类筛选和发现页排版修复方向正确，静态层面 PASS；但用户截图是修复前版本，build194 之后没有对应真机截图，仍属有条件通过。

| 检查项 | 结论 |
|---|---|
| 分类源 chips 只保留有真实分类树的源 | PASS（SourceRegistry 模板站 category=false；分类页只显示 Ximalaya） |
| 单源时隐藏 chips | PASS（BrowseView enabledSources.count <=1 不渲染 sourceChips） |
| 分类图标可读 | PASS（静态）：新增有声图书/商业财经/个人成长/外语/热点/生活/新红色频道/汽车映射；未真机逐项验证 |
| 分类页空态 | WARN：只启用模板源时显示“源全关了”，实际是“无分类树源” |
| 卡片行高/间距均匀 | PASS（SectionPosterCard 标题 minHeight 34、作者 14；两张旧截图的行高跳动已覆盖） |
| 下拉刷新 seed 真换内容 | PASS（静态）：总榜按 seed 轮换榜单/书籍，猜你喜欢关键词+页，新书 sort+page，口味 page；有边界场景仍可能不变 |
| 用户截图对照 | 旧图显示 GuShiYa/IHongHai/Music189/PicFxApp chips、通用图标；与修复目标一致 |

## 1. 分类页

### 1.1 源 chips

- SourceRegistry.list()：模板站 category = false，只有 Ximalaya category = true。
- CategoryPage.enabledSources 过滤 $0.category；因此分类页只剩 Ximalaya。
- BrowseView 在 enabledSources.count <= 1 时隐藏 chips；只有 Ximalaya 时不显示一排无意义 chip。
- 旧截图 Image_1796005784221_347 显示 GuShiYa、IHongHai、Music189、PicFxApp 等模板源 chips；build194 后应消失。

### 1.2 图标

- CategoryTile.icon(for:name:) 新增：有声图书→headphones、商业财经→chart.bar.xaxis、个人成长→chart.line.uptrend.xyaxis、外语→character.bubble、热点→flame、生活→house、新红色频道→flag、汽车→car。
- 旧截图中这些分类显示通用方框；build194 后每个有明确 SF Symbol。
- WARN：没有真机截图，SF Symbol 在 iOS 17 的实际渲染未验证；precheck-swift 只能保证语法，不保证 symbol 存在。

### 1.3 空态

- 若用户只启用了 Kuwo/模板站，Ximalaya 被关闭，enabledSources 为空，页面提示“源全关了”，但实际只是没有分类树源。
- 建议文案：“没有具备分类树的源，请在源管理启用喜马拉雅”。

## 2. 发现页

### 2.1 seed 轮换

- loadRankSection(seed)：按 seed 轮换榜单起点；只有 1 个榜单且 books.count > 6 时轮换书籍起点。
- loadGuessSection(seed)：关键词起点按 seed 轮换，page=seed%3+1。
- loadNewBooks(seed)：page=seed%3+1，build195 再补 sort=seed%2==0 ? 1 : 2。
- loadTasteSections(seed)：page=1+seed%2。
- 旧截图 Image_1796005854993_945 显示总榜/新书卡片；静态上 seed 已真正参与多处数据选择。

### 2.2 边界

- 单榜单正好 6 本时 rank 不轮换，刷新可能无变化。
- 无历史/无收藏/无偏好时猜你喜欢 fallback 固定 categoryAlbums page 1，seed 不参与。
- 多个榜单前 6 本重合时视觉可能无变化。
- 建议 UI 在“刷新后内容未变”时给“已是最新”提示，或增加更多数据源。

### 2.3 行高

- SectionPosterCard 标题 minHeight 34、作者 minHeight 14，固定两行标题高度，解决不同书名导致的行高跳动。
- 旧截图中的卡片高度差在静态上已被修；Dynamic Type 下需真机复验。

## 3. 验证

| 检查 | 结果 |
|---|---|
| ios/precheck-swift.sh | PASS（WebViewSniffer parens 既有 WARN） |
| ios/check-whitelist.sh | PASS |
| git diff --check | PASS |
| build194 IPA | 本地 IPA 2,765,926 B，CFBundleVersion=194；未执行真机截图 |
| 用户截图 | 修复前版本，非 build194 后证据 |

## 4. 结论

分类源过滤、图标表、单源隐藏、发现页 seed 轮换和卡片行高均在代码层落地；建议有条件通过。打包后补三张截图：分类页（仅 Ximalaya chips）、发现页刷新前后、空分类源提示。若产品要求保留 Kuwo/蜻蜓的分类，需要另设 category 能力与真实分类树，不能只改 UI。
