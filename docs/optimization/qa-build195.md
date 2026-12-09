# build195 复核：封面归一 / 搜索封面 / 分类源筛选

> 复核基准：工作区 build195 改动（project CURRENT_PROJECT_VERSION=195；基于 e3ad3f3 build194 的后续修改）
> 复核时间：2026-11-30 11:18–11:40（Asia/Shanghai）
> 性质：只读静态复核；不改 Swift/KMP/工程文件；只写 docs/optimization。
> 截图证据：/sdcard/Pictures/QQ/Image_1796005591822_920.png（详情空白封面）、Image_1796005652255_1.png（收藏空白封面）、Image_1796005784221_347.png（分类旧 chips：GuShiYa/IHongHai/Music189/PicFxApp）、Image_1796005594326_763.png（旧书架 recent 无封面）
> 构建证据：本地 /sdcard/Download/DSH-Go/我的听书/团队-1.5.42/我的听书-unsigned-v1.5.43.ipa：CFBundleVersion=194、CFBundleShortVersionString=1.5.43、2,765,926 B；build195 尚无 IPA，需以源码 + 静态检查复核。

## 0. 结论

**封面归一与分类筛选方向正确，build195 可作为 1.5.43 的后续修复候选；但仍有 3 个覆盖缺口，需要在发布说明或下一版补齐。**

| 项 | 结论 |
|---|---|
| XimalayaOpenSource.normalizeCover | PASS：修复 imagev2/fdfs 重复前缀；补充 cover/albumCoverPath/albumCover 回退 |
| XimalayaDiscover.normalizeCover | PASS：build194 已修 imagev2/fdfs 前缀；与 OpenSource 同口径 |
| 搜索封面字段兜底 | PASS（静态）：cover_path/coverPath/cover/albumCoverPath/albumCover 逐级回退 |
| Layout.coverURL 旧数据修复 | PASS（有限）：修复 imagev2.xmcdn.com/imagev2.xmcdn.com 重复；不处理其他重复 host，不处理占位 CDN |
| 分类源筛选 | PASS（设计口径）：模板站 category=false，分类页只保留 Ximalaya 真实分类树 |
| 分类图标 | PASS（静态）：新增有声图书/商业财经/个人成长/外语/热点/生活/新红色频道/汽车等映射；未做真机逐项视觉验收 |
| 单源隐藏 chips | PASS：enabledSources.count <= 1 不渲染 chips |
| 旧数据/搜索封面 | WARN：没有实际的 build195 IPA/真机截图，无法证明旧缓存修复后的最终视觉；SearchRoutes.coverUrl 的 IMAGE_CDN 占位符仍未处理 |
| 分类空态 | WARN：只启用非 Ximalaya 源时，分类页会显示“源全关了”，但实际只是没有分类树源 |
| 测试 | WARN：无针对 normalizeCover/Layout.coverURL/分类筛选的新增单测 |

## 1. 代码变更核对

### 1.1 XimalayaOpenSource.normalizeCover

- 旧逻辑：非 http 的 cover_path 直接拼 https://imagev2.xmcdn.com/，且曾有 trimStart(47.toChar()) 错误。
- 新逻辑：
  - trim；
  - // 开头补 https:；
  - http 开头原样；
  - path = trimStart('/')；
  - imagev2.xmcdn.com/ 开头 -> https:// + path；
  - fdfs.xmcdn.com/ 开头 -> https:// + path；
  - 其他 -> https://imagev2.xmcdn.com/ + path。
- 结论：能覆盖用户截图里的空白封面根因（重复图床前缀 / 相对路径）。
- 残余：cover 字段回退只覆盖 cover_path/coverPath/cover/albumCoverPath/albumCover；没有 coverLarge/coverMiddle；若某接口只给后者，仍可能空封面。

### 1.2 XimalayaDiscover.normalizeCover

- build194 已做同样的 imagev2/fdfs 前缀判断；build195 未再改。
- 结论：两条 Ximalaya 入口（OpenSource 与 Discover）口径一致，不会出现一个页面修好、另一个页面仍空。

### 1.3 Layout.coverURL

- 新增重复前缀修复：imagev2.xmcdn.com/imagev2.xmcdn.com/ -> imagev2.xmcdn.com/。
- 这是给旧缓存/旧收藏的兜底，方向正确。
- 残余：
  - 只修 imagev2；旧数据若含“fdfs.xmcdn.com/fdfs.xmcdn.com/”不修；
  - 不处理 https://<cdn>/ 占位（SearchRoutes.coverUrl 的 IMAGE_CDN 仍是 https://<cdn>/），模板站相对封面仍可能变成不可用 URL；
  - 只有 build195 重新打包后才能验证旧缓存数据修复效果。

### 1.4 搜索封面字段兜底

- XimalayaOpenSource.albumBook 的 coverUrl 从 cover_path/coverPath 扩展到 cover/albumCoverPath/albumCover。
- 结论：搜索接口不同字段名的书更可能拿到封面。
- 缺少：没有按 cover_path/coverLarge/coverMiddle 统一测试；没有覆盖“返回空字符串”“返回 // 开头”“返回 fdfs”三种 fixture。

### 1.5 分类源筛选

- SourceRegistry 模板站 category = false；分类页 enabledSources 过滤 category，模板站不再出现在分类源 chips。
- BrowseView 在 enabledSources.count <= 1 时隐藏 chips。
- 截图对比：旧 build 截图显示 GuShiYa/IHongHai/Music189/PicFxApp 等噪声 chips；build194/195 设计上只剩 Ximalaya。
- 残余：
  - enabledSources 为空但用户仍启用了模板源时，页面文案“源全关了”不准确；应改为“没有具备分类树的源”。
  - 是否保留 Kuwo/蜻蜓等原生源的分类（它们当前 category=false）需产品确认；从“真实分类树”口径看当前唯一 Ximalaya 是合理的。

### 1.6 分类图标

- 新增映射：有声图书、商业财经、个人成长、外语、热点、生活、新红色频道、汽车。
- 结论：截图里显示通用方格的这些分类，当前代码已有对应 SF Symbol；静态可读性正常。
- 残余：没有真机逐图标验收；若某个 SF Symbol 在 iOS 17 不可用，编译/运行才会暴露。需要在 macOS CI 或真机截图确认。

## 2. 用户截图对照

| 用户截图 | 旧现象 | build194/195 代码对应 | 结论 |
|---|---|---|---|
| Image_1796005591822_920 | 详情页封面空白，仅占位 | XimalayaOpenSource normalizeCover + 字段回退 | 静态 PASS；需 build195 截图复验 |
| Image_1796005652255_1 | 收藏列表空白封面 | Layout.coverURL 修旧重复前缀 + 原有 FavCoverFix | 静态 PASS；旧缓存需重装/清缓存后验证 |
| Image_1796005784221_347 | 分类顶部有 GuShiYa/IHongHai/Music189/PicFxApp 等模板源 chips | SourceRegistry category=false + BrowseView 单源隐藏 | 设计 PASS；截图旧版，build195 应只剩 Ximalaya |
| Image_1796005594326_763 | 搜索/推荐列表封面空白 | Ximalaya 搜索 cover 字段回退 | 静态 PASS；需看 build195 |
| Image_1796005854993_945 | 发现页总榜/新书卡片行高不一致 | build194 SectionPosterCard 固定 minHeight | 已修，见 discover-shelf-build195.md |
| Image_1796005924340_199 | 播放器章节面板 20 章 | build195 PlayerView @ObservedObject + refresh | 已修，见 player-build195.md |

## 3. 验证记录

| 检查 | 结果 |
|---|---|
| ios/precheck-swift.sh | PASS（仅 WebViewSniffer parens 既有 WARN） |
| ios/check-whitelist.sh | PASS（禁词 0 / import 合规 / Actual=5 / 后台音频在位） |
| git diff --check（Swift/KMP） | PASS |
| build195 IPA | 尚无；本地 IPA 为 build194（2,765,926 B，CFBundleVersion=194） |
| 真机视觉 | 未执行；用户截图是旧 build 证据，不是 build195 后截图 |

## 4. 建议

1. P1：给 normalizeCover 增加 fixture 单测：imagev2 相对路径、fdfs 相对路径、// 开头、http 开头、空串、重复前缀六种；Layout.coverURL 增加旧缓存字符串测试。
2. P1：build195 打包后做一次真机截图回归：详情/收藏/搜索各一张，确认封面不再空白。
3. P2：把 SearchRoutes.coverUrl 的 IMAGE_CDN = https://<cdn>/ 占位改成真实 CDN 或删除该函数；否则模板站相对封面仍可能生成无效 URL。
4. P2：分类空态文案改为“没有具备分类树的源，请在源管理启用喜马拉雅”，避免用户误以为全部源被关闭。
5. P2：补 CategoryTiles 每个新增 symbol 的真机截图；静态检查无法验证 SF Symbol 可用性。

## 5. 最终判断

build195 在封面归一、搜索封面字段兜底、分类源过滤和图标表上方向正确，静态检查通过；但缺少 build195 IPA/真机截图，且存在 SearchRoutes 占位、分类空态、测试不足三个缺口。建议以 **有条件通过** 进入打包，打包后必须补详情/收藏/搜索三张真机截图再签收。
