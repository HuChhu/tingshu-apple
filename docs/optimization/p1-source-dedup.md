# P1 源能力契约 / 跨源去重落地报告

> 任务：看板 task-80（lead 消息中称 task-81；当前 team_task_list 无 task-81，task-80 为同名 P1 源能力/跨源去重任务）。
> 范围：shared/src/commonMain + ios/ios-shell；只改源描述、分组纯逻辑和 UI 能力过滤，不修改音频、账号、缓存格式。
> 结论：已落地 SourceInfo 七项能力字段、SourceItem 桥接、跨源保守分组（只按精确作者合并、保留全部版本）、对应单测。

## 1. 改动清单

| 文件 | 改动 |
|---|---|
| shared/src/commonMain/kotlin/com/local/audiobook/core/SourceRegistry.kt | SourceInfo 增加 search/detail/audio/category/rank/download/login 七个能力字段；为 5 个原生源和全部模板站填明确值 |
| shared/src/commonMain/kotlin/com/local/audiobook/core/engine/CrossSourceDedup.kt | 新增 BookGroup + CrossSourceDedup：normalizeTitle/normalizeAuthor/workKey/editionKey/groupByWork |
| shared/src/commonMain/kotlin/com/local/audiobook/core/engine/AggregateSearch.kt | Aggregated 增加 workGroups；search() 用 CrossSourceDedup.groupByWork 生成；平铺 books 保持原样 |
| ios/ios-shell/Shared/SharedBridge.swift | SourceItem 增加七个能力字段；allSources() 从 KMP SourceInfo 映射；增加 capabilityText |
| ios/ios-shell/Views/SourcesView.swift | 源管理行展示能力标签 |
| ios/ios-shell/Views/MultiSourceSearch.swift | 聚合搜索只启动 search=true 的源 |
| ios/ios-shell/Views/PlayerView.swift | 换源列表只列 detail=true 且 audio=true 的源 |
| ios/ios-shell/Views/BrowseView.swift | 分类浏览只列 category=true 的源 |
| shared/src/jvmTest/kotlin/com/local/audiobook/core/CrossSourceDedupTest.kt | 新增 8 个单测：跨源精确作者分组、空作者/不同作者不合并、推广后缀归一、聚合 workGroups、SourceInfo 能力矩阵、workKey 空值 |

## 2. SourceInfo 能力契约

新增字段为 data class 尾部默认值，旧构造调用不破坏：

    data class SourceInfo(
        val id: String,
        val name: String,
        val desc: String,
        val kind: String,
        val search: Boolean = true,
        val detail: Boolean = true,
        val audio: Boolean = true,
        val category: Boolean = false,
        val rank: Boolean = false,
        val download: Boolean = false,
        val login: Boolean = false,
    )

当前源矩阵：

| 源 | search | detail | audio | category | rank | download | login |
|---|---|---|---|---|---|---|---|
| ximalaya | true | true | true | true | true | true | true |
| kuwo | true | true | true | false | false | true | false |
| bilibili | true | true | true | false | false | false | false |
| qingting | true | true | true | false | false | false | false |
| netease | true | true | true | false | false | false | false |
| template（每个 cfg） | true | true | true | cats 非空 | false | true | false |

设计原则：
- 能力由 SourceInfo 明确声明，不让 UI 用 kind（native/template/login）猜功能。
- 默认值保持旧行为（search/detail/audio = true），只有明确缺能力才设为 false。
- search=false 的源不会进入聚合搜索；detail/audio=false 不出现在换源列表；category=false 不出现在分类浏览。
- login 是提示字段，不等于 needsLogin 硬门槛；ximalaya 仍按登录态自动选通道。

## 3. 跨源去重规则

### 3.1 身份键

- normalizeTitle：trim、lowercase、去书名号/括号/空白/常见分隔符，取竖线前的标题主体（去掉“全站最热”这类推广后缀）。
- normalizeAuthor：trim、lowercase、去空白；空、--、—、未知、佚名 统一为空。
- workKey = normalizedTitle + 竖线 + normalizedAuthor；只有 title 和 author 都非空才生成。
- editionKey = 同源 + albumId；没有 albumId 时用同源 + bookUrl。
- 只做作者精确相等合并；作者为空不合并，同名不同作者不合并，短标题不做模糊匹配。

### 3.2 输出与 UI 约束

- BookGroup(workKey, primary, editions)：editions 保留全部来源和版本，不删除任何 Book。
- primary 只用于展示，按信息完整度、集数、输入顺序选取；UI 可显示“其他版本/换源”，但不得隐藏 editions。
- AggregateSearch.Aggregated.books 仍是原来的平铺列表，行为不变；新增 workGroups 给未来 UI/详情使用，避免一次性改变现有搜索结果列表。
- 同源同 albumId 仍由原 AggregateSearch.mergeDedup 去重；跨源只分组，不把不同源播放地址硬合并。

### 3.3 关键测试

文件：shared/src/jvmTest/kotlin/com/local/audiobook/core/CrossSourceDedupTest.kt

用例：
1. exactTitleAndAuthorGroupAcrossSources：同标题同作者跨源 -> 1 group / 2 editions。
2. blankAuthorNeverGroups：作者 -- / 空白 -> 2 groups。
3. differentAuthorNeverGroups：同标题不同作者 -> 2 groups。
4. titlePromotionSuffixIsNormalized：修罗武神|全站最热 与 修罗武神 -> 同 group。
5. aggregateExposesWorkGroupsWithoutHidingBooks：平铺 books 保留 2 条，group editions 2 条。
6. sourceInfoCapabilitiesAreExplicit：ximalaya 七项 true、kuwo download true/login false、模板 search/detail/audio true。
7. workKeyRequiresBothTitleAndAuthor：空 title/author 返回 null。
8. aggregateSearchPopulatesWorkGroups：AggregateSearch.search 产出 workGroups 1 组 2 editions。

## 4. 验证

- 首次 full jvmTest：BUILD SUCCESSFUL（1m28s），见 shared/build/test-results/jvmTest。
- 定向测试：./gradlew jvmTest --tests com.local.audiobook.core.CrossSourceDedupTest：BUILD SUCCESSFUL（20s）。
- 新增测试 XML：shared/build/test-results/jvmTest/TEST-com.local.audiobook.core.CrossSourceDedupTest.xml，tests=8, failures=0, errors=0。
- git diff --check：通过（无空白错误）。
- 另一次全量 jvmTest 与并发 Gradle 任务同时写 build/test-results，出现 XML 写入冲突（Could not write XML test results for DiscoverTest/QaFullPagesTest 等），不是测试断言失败；并发构建结束后单独复跑即可。

## 5. 兼容性与回滚

- SourceInfo 新字段均有默认值；旧 Kotlin 构造调用（4 参数）仍可编译。
- Swift SourceItem 新字段由 allSources() 统一映射；其他 SourceItem 构造点已核对，仅此一处。
- Aggregated.workGroups 是新增属性，默认空列表；旧调用方不读它不受影响。
- 回滚：删除 CrossSourceDedup.kt、还原 AggregateSearch.kt 的 workGroups 行、还原 SourceRegistry/Swift 能力字段；无数据迁移、无持久化格式变化。

## 6. 后续建议

1. 下一步把 BookGroup.workGroups 接到搜索页“同作品其他版本”折叠条；当前先保证 flat 行为不变、不隐藏版本。
2. SourceInfo 的 category/rank 值来自各源实际能力；模板站 rank 暂为 false，等模板榜单接口验证后再打开。
3. 登录能力只作 UI 提示；是否可请求仍由 needsLogin/Cookie 状态决定，不用一个布尔硬切。

