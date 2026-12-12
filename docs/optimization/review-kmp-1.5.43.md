# 1.5.43 KMP 字段/兼容复核

> **工作区补丁（2026-11-30 08:40）**：`SharedBridge.EpisodeRow`、`DetailCache.Episode`、`row(from:)` 已接 `pageNo/orderNo/bitrateOptions`；`bitrateOptions` 已改为 64k/32k 两档；`paymentType` 已补 free 三态。旧缓存用 decodeIfPresent 兼容。

> 目标：commit a293dab（feat: 1.5.43 三款App精华整合优化）
> 复核日期：2026-11-30 08:15–08:35（Asia/Shanghai）
> 范围：shared/src/commonMain 的 KMP Contract/Normalizer 与 ios/ios-shell/Shared/SharedBridge.swift、DetailCache、AlbumView
> 性质：只读复核；只写 docs/optimization，未改代码。

## 0. 结论

| 项 | 结论 |
|---|---|
| Book 扩展字段 | 4 个字段已在 KMP 定义、Normalizer 填充、Swift BookCard 解码/映射，旧缓存用 decodeIfPresent 兼容 |
| Episode 扩展字段 | 3 个字段已在 KMP 定义、TrackNormalizer 填充，但 Swift EpisodeRow / DetailCache.Episode / row(from:) 完全未接 |
| 旧缓存兼容 | BookCard 自定义 init 对新增字段全部使用 decodeIfPresent + 空串默认；旧缓存可解码 |
| 字段语义 | paymentType 只产出 vip 或空串，和注释的 vip/paid/free 不一致；bitrateOptions 只取一个 playUrl，不是多码率选项 |
| 本机测试 | shared ./gradlew jvmTest BUILD SUCCESSFUL；ios/check-whitelist.sh PASS |
| 风险 | P1：Episode 字段跨 KMP/Swift 断链；P2：paymentType/bitrateOptions 语义不完整；无旧缓存解码风险 |
| 建议 | 若不使用 Episode 新字段，应在 KMP 注释/版本说明中标记 reserved，避免误以为已接入；若要用于 UI/播放器，必须补 EpisodeRow 与 DetailCache 双端字段 |

## 1. 1.5.43 新增字段清单

### 1.1 KMP Book（Contract.kt 第 89 行起）

    val narrator: String = ""        // 主播/演播者，空串=源未提供
    val categories: String = ""      // 分类/标签，逗号分隔
    val latestChapter: String = ""   // 最新章节文案
    val paymentType: String = ""     // vip/paid/free/空

均为 data class 末尾带默认值的 String；源码级兼容，已有 Book(...) 调用不传这些参数不会编译失败。

### 1.2 KMP Episode（Contract.kt 第 111 行起）

    val pageNo: Int = 0              // 源内页码/序号（飞鸟 ZhuanJiVo pageNo/orderNo）
    val orderNo: Int = 0
    val bitrateOptions: String = ""  // 多码率选项（URL|码率逗号分隔）

均为 data class 末尾带默认值，源码级兼容。

### 1.3 Normalizer 填充

| 字段 | 填充位置 | 规则 |
|---|---|---|
| narrator | AlbumNormalizer.normalizeAlbum | announcerName / anchorName / nickname / albumUserNickName |
| categories | AlbumNormalizer | categoryName / category / tags |
| latestChapter | AlbumNormalizer | lastTrackTitle / latestChapter / newChapter |
| paymentType | AlbumNormalizer | isPaid 或 is_paid 为 true 时 "vip"，否则空串 |
| pageNo | TrackNormalizer | pageNo / page_no 转 Int |
| orderNo | TrackNormalizer | orderNo / order_no 转 Int |
| bitrateOptions | TrackNormalizer | 取 playUrl64 或 playUrl32 的一个字符串 |

## 2. KMP 到 Swift 字段映射

### 2.1 Book / BookCard

| KMP Book 字段 | Swift BookCard | 状态 |
|---|---|---|
| narrator | narrator: String = "" | 已接；AlbumView 显示演播 |
| categories | categories: String = "" | 已接；AlbumView 显示分类 |
| latestChapter | latestChapter: String = "" | 已接；AlbumView 显示最新 |
| paymentType | paymentType: String = "" | 已接字段，但 UI 未使用 |
| 其他既有字段 | 既有属性 | 无变化 |

BookCard 自定义 init(from:) 对 4 个新字段均使用 decodeIfPresent(String.self) 加空串默认值，旧缓存/旧 JSON 没有这些键也能解码；CodingKeys 由编译器合成，包含新增字段。此部分通过。

### 2.2 Episode / EpisodeRow / DetailCache

| KMP Episode 字段 | Swift EpisodeRow | DetailCache.Episode | 状态 |
|---|---|---|---|
| pageNo | 不存在 | 不存在 | 断链 |
| orderNo | 不存在 | 不存在 | 断链 |
| bitrateOptions | 不存在 | 不存在 | 断链 |
| title/trackId/index/durationMs/coverUrl/url/playable/hint | 已有 | 已有 | 正常 |

具体证据：

- SharedBridge.EpisodeRow 只有 8 个旧字段（title/trackId/index/durationMs/coverUrl/url/playable/hint）。
- SharedBridge.row(from e: Episode) 只传旧字段，未读取 e.pageNo、e.orderNo、e.bitrateOptions。
- DetailCache.Episode 的 Codable 结构也只有 8 个旧字段；init(row:) 和 var row 不回填新字段。
- DetailCache.Entry 的 episodes 序列化因此会丢失这三个 KMP 字段。

这不是崩溃型兼容问题（默认值让 KMP 侧编译、旧缓存解码都正常），但属于字段接入不完整：KMP 已有数据，Swift/磁盘缓存拿不到。

## 3. 兼容性判断

旧缓存：BookCard 新增字段均用 decodeIfPresent 加空串默认值，旧缓存安全；DetailCache 结构未改，旧缓存仍可解码；LocalStore 新字段编码后多 4 个键，旧版本读取默认空串，向前向后兼容。

KMP/Native ABI：Book/Episode 新增默认参数，Kotlin 源码级兼容，但会改变 Kotlin/Native 导出的 Objective-C/Swift header；iOS framework 必须从当前 shared 源码重新 link，不能用 1.5.42 旧 framework 配 1.5.43 Swift 代码。

字段语义：paymentType 注释为 vip/paid/free/空，但 AlbumNormalizer 只写 vip 或空串；bitrateOptions 注释为多码率逗号分隔，实际只取 playUrl64 或 playUrl32 一个字符串；pageNo/orderNo 已填充但 iOS 不消费。

## 4. 本机验证

KMP JVM tests：cd shared 后 ./gradlew jvmTest --no-daemon --console=plain，BUILD SUCCESSFUL in 18s，4 tasks up-to-date。

iOS whitelist：cd ios 后 ./check-whitelist.sh，PASS：禁词 0 / import 合规 / Actual=5 / 后台音频在位。

iOS framework link：本机 Linux 无 Xcode/Apple linker，未运行；由 CI archive-ipa macOS runner 负责。

新增字段针对性测试：未发现 narrator/categories/latestChapter/paymentType/pageNo/orderNo/bitrateOptions 的断言；jvmTest 通过只说明现有单测不回归，不验证 Swift 字段映射。

## 5. 建议修复清单

| 优先级 | 建议 | 成本 | 说明 |
|---|---|---|---|
| P1 | SharedBridge.EpisodeRow 增加 pageNo/orderNo/bitrateOptions，并补 row(from:) 映射 | S | 若用于 UI/播放器必须做；否则在 Contract 标注 reserved |
| P1 | DetailCache.Episode 同步增加三字段 + Codable 兼容 decodeIfPresent | S | 否则缓存命中后新字段丢失 |
| P2 | paymentType 改为 free/vip/paid 三态，或把注释改成只支持 vip/空 | S | 当前实现与注释不一致 |
| P2 | bitrateOptions 聚合 playUrl64/playUrl32，或改字段名/注释 | S | 当前只存一个 URL |
| P2 | 增加 BookCard 旧 JSON 解码测试 + 新字段映射测试 | S | 防止再次断链 |
| P3 | 在 AlbumView 展示 paymentType | S | 目前字段完全未用 |

## 6. CI/归档

commit a293dab 存在，当前 git describe 为 build-163-171-ga293dab；本地无未提交代码改动。五个 workflow 均存在：jvm-tests、ios-klib、ios-whitelist、archive-ipa、ios-framework。本机无法访问 GitHub Actions API，未伪造远端 run 状态；本地 jvm-tests 与 ios-whitelist 已通过，ios-klib/archive-ipa 需 macOS/CI。

## 7. 最终判断

1. Book 字段部分：通过。KMP 定义、Normalizer 填充、Swift BookCard 映射、旧缓存 decodeIfPresent 均正常。
2. Episode 字段部分：不通过（P1）。pageNo/orderNo/bitrateOptions 未进入 EpisodeRow、DetailCache 或 row(from:)，实际 iOS 不可用。
3. 字段语义：paymentType、bitrateOptions 两处与注释不一致（P2）。
4. 兼容性：无旧缓存破坏，但必须重新 link iOS framework；1.5.42 旧 framework 不能直接混用。
5. 结论：1.5.43 KMP 字段 Book 侧 4/4 接入，Episode 侧 0/3 接入；若发布说明声称 Episode 元数据已接入，应修正或补齐。
