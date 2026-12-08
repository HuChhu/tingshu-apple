# 唔语 1.3.14 数据模型（root 数据取证）

> 时间：2026-11-29
> 样本：`唔语1.3.14.apk`（59,062,504 B；SHA-256 `7a6fb9078b72b26e7817207eb504ccbf6643467f09e99ed2593ae08c6fa6e031`；package `app.shengshe.top`；versionName 1.3.14 / versionCode 2082；minSdk 24 / targetSdk 33）
> 数据目录：`/tmp/wuyu-data/app.shengshe.top`（原 uid `u0_a459`；342 files / 110 dirs / 26,438,773 B）
> 性质：只读解析。token、cookie、手机号、设备标识按“字段名 + 结构”记录，原值省略。

## 一、结论速览

1. **业务数据全部在 `shared_prefs/FlutterSharedPreferences.xml`**：17 个键，其中 `flutter.bookshelf`、`flutter.bookConfig`、`flutter.currentPlayingBookSnapshot`、`flutter.bindInfoSharedKey`、`flutter.token`、`flutter.ValidPlayCountList` 是业务核心。
2. **没有业务 SQLite / Hive / Isar 数据库**：`databases/` 下 7 个 .db 全是广告 SDK、Firebase 测量、快手 Weapon 插件的库；`app_flutter/` 为空；`files/offlinepackage/packageIndex.json` 为 0 B。
3. **书架共 13 本**：xm 8 本、qt 2 本、lr 2 本、fq 1 本；合计 14,706 集。
4. **播放进度共 10 条**（BookConfigInfo）：xm 6 条、qt 2 条、lr 1 条、fq 1 条；与书架的交集为 7 条，另有 3 条只在播放配置里、6 本只在书架里（说明 BookConfig 是最近打开/播放的缓存，不等于书架）。
5. **当前播放快照**指向 `xm / 118142691 / 我的饭馆通北宋`，与 `flutter.activeBookId`、`BookConfigInfo` 第 10 条、`ValidPlayCountList` 唯一一条一致。
6. **账号分两层**：`flutter.token` 是应用自建账号的 JWT（HS256，4 个 claim，无 exp）；`flutter.bindInfoSharedKey` 是绑定的喜马拉雅账号（cookie bundle + 手机号 + 会员状态）。
7. **Dart 类名已从 `libapp.so` 证实**：`AudioBookModel`、`BookConfigInfo`、`AudioSourceModel`、`AccountBindInfo`、`ValidCountInfo`，对应 `package:shengjian/views/audio/models/*.dart`。

## 二、存储与序列化

### 2.1 位置

| 存储 | 路径 | 内容 |
|---|---|---|
| SharedPreferences | `shared_prefs/FlutterSharedPreferences.xml` | 全部业务状态（书架、播放进度、快照、账号、校验） |
| audio_service | `shared_prefs/audio_service_preferences.xml` | 后台播放通知配置，不含业务数据 |
| 业务数据库 | 无 | `databases/*.db` 均为广告/测量/Weapon SDK |
| 文件缓存 | `cache/libCachedImageData/` | 封面图片缓存（UUID 命名） |
| Flutter 应用目录 | `app_flutter/` | 空目录 |
| 离线包 | `files/offlinepackage/packageIndex.json` | 0 B，未启用 |

### 2.2 Flutter List<String> 的 Java 序列化格式

`flutter.bookshelf`、`flutter.bookConfig`、`flutter.ValidPlayCountList` 都是 Flutter `shared_preferences_android` 旧版 List 编码：

```text
XML 中的值（可含 &#10; 换行）
  → base64 解码
  → 字节流以 30 字节 ASCII 前缀开头："This is the prefix for a list."
  → 之后是 Java ObjectOutputStream 序列化的 java.util.ArrayList
     AC ED 00 05 73 72 00 13 "java.util.ArrayList" ...
     77 04 <4 字节元素个数> 74 <2 字节长度> <UTF-8 JSON 字符串> ...
  → 每个元素都是 UTF-8 JSON 文本
```

解析要点：

1. base64 必须对整段（包括前缀）解码，再在字节层去掉 `This is the prefix for a list.`；直接对前缀后的字符串做 base64 会因跨界 padding 失败。
2. ArrayList 的 `size` 两次出现：类描述后的 4 字节字段值和 `77 04` 块中的 4 字节值；取后者作为元素数。
3. 元素是 `TC_STRING (0x74)` + 2 字节长度 + UTF-8 数据。
4. 三个键的解析结果：bookshelf 13 条、bookConfig 10 条、ValidPlayCountList 1 条，JSON 全部可解析。

## 三、核心实体 1：AudioBookModel（书架条目）

Dart 模型：`package:shengjian/views/audio/models/audio_book_model.dart`。  
存储：`flutter.bookshelf`，JSON 数组，元素字段如下（13 本全部同构）。

| 字段 | JSON 类型 | 空值 | 说明 |
|---|---|---|---|
| `entityId` | string | 否 | 源内的书/专辑 ID；与 `source_api` 组成业务主键 |
| `source_api` | string | 否 | 书源：`xm` / `qt` / `lr` / `fq`（APK 另有 `ty` 模块但本数据无条目） |
| `paymentType` | int \| null | 是 | 观察到 `null` 5 本、`0` 1 本、`2` 7 本；推测 0=免费、2=付费/VIP，最终映射待接口确认 |
| `id` | string | 否 | 本样本 13 本均等于 `entityId`；保留字段名用于兼容 |
| `title` | string | 否 | 书名（常带“｜”拼接的卖点/演播信息） |
| `cover` | string | 否 | 封面 URL；xm 走 `imagev2.xmcdn.com`，lr 走 `bookpic.lrts.me`，qt 走 `pic.qtfm.cn` |
| `desc` | string | 否 | 简介全文，可含 `\r\n`，长度可达数千字 |
| `category` | string | 否 | 源返回的分类标签；部分源直接回填源代号（`qt` / `lr`） |
| `author` | string | 否 | 作者；未知时是 `--` |
| `performer` | string | 否 | 演播/制作方；不要把 `--` 当作者 |
| `score` | string | 否 | 评分，可能是 `--` 或 `0.0`/`9.7` 形式 |
| `view` | string | 否 | 播放量字符串，可能是 `--` |
| `lick` | string | 否 | 点赞数（字段名就是 `lick`，不是 `like`） |
| `total` | int | 否 | 总集数 |
| `sourceList` | array | 是 | 书架条目里恒为空数组；播放快照里才填 AudioSourceModel |

### 3.1 13 本实测清单

| # | source_api | entityId | title | paymentType | total | category | performer |
|---|---|---|---|---|---|---|---|
| 1 | qt | 455767 | 抗战之兵魂传说 | null | 508 | qt | -- |
| 2 | qt | 424545 | 大国制造 | null | 346 | qt | 鸿达以太 |
| 3 | lr | 57643958 | 这个穿越有点早｜爆笑六零年代｜精品多播｜起点四合院人气大作 | null | 1585 | lr | 主播CV米乐 |
| 4 | lr | 47952948 | 女领导的头牌红人 | null | 1452 | lr | 箜谷悠澜 |
| 5 | xm | 72412455 | 江寻千九月｜美食｜手工 | 0 | 76 | 生活 | 2024中考生丶星梦 |
| 6 | xm | 64773709 | 这游戏也太真实了｜紫襟剧社｜爆笑 废土 霸榜｜燃番啦 | 2 | 3061 | 有声书 | 紫襟剧社 |
| 7 | xm | 88040868 | 脑海里飘来一座废品收购站｜异能 爽文 系统 | 2 | 650 | 有声书 | 玖月阿狸_嫣然有声 |
| 8 | xm | 80230054 | 一人一驴一狗去修仙 ｜ 爆笑无厘头 ｜ 玄幻修仙 ｜ 有声的紫襟多人有声剧 | 2 | 2550 | 有声书 | 有声的紫襟 |
| 9 | xm | 118128838 | 1984：从破产川菜馆开始｜轻语江湖霸榜作品｜日常&馋的很&美食｜柏落团队出品 | 2 | 720 | 有声书 | 柏落_六合同风 |
| 10 | xm | 118053867 | 重生六零小山村：狩猎白山松水丨年代丨重生丨渔猎丨起点精品丨多人有声剧 | 2 | 962 | 有声书 | 八爪鱼__3点14 |
| 11 | fq | 7493377599729896510 | 大一实习，你跑去749收容怪物 | null | 732 | 都市高武,穿越,系统 | 番茄畅听 |
| 12 | xm | 118142691 | 我的饭馆通北宋丨北宋大佬都在我这排队干饭丨多人有声剧 | 2 | 310 | 有声书 | 配音沐心 |
| 13 | xm | 88306628 | 抗战：开局德械师，造反就变强｜爽文｜金手指｜热血抗日｜VIP｜多人有声剧 | 2 | 1754 | 有声书 | 墨尘_嫣然有声 |

统计（磁盘快照 15:49）：source_api = xm 8、qt 2、lr 2、fq 1；category 最多为“有声书”7 本；描述字段 0 个空值；title 平均长度 22.5 个字符。内存运行态（18:34）另有 3 本 `ty` 源条目，见 `wuyu-memory-analysis.md`。

### 3.2 书源枚举

| source_api | 识别 | 证据 |
|---|---|---|
| `xm` | 喜马拉雅 | 封面域名 `imagev2.xmcdn.com`；`xm_search_cookie` 的 `impl` 段指向 `passport.ximalaya.com` 系客户端；`api/bp/xm.dart`、`xm_search.dart` |
| `qt` | 蜻蜓 FM | `libapp.so` 内有 `QingTing-iOS/9.9.2.12 com.Qting.QTTour` UA；`api/bp/qt.dart` |
| `lr` | 懒人听书 | 封面域名 `bookpic.lrts.me`；`api/bp/lr.dart`、`lr_cookie_api.dart` |
| `fq` | 番茄畅听 | 演播方“番茄畅听”；19 位长 ID `7493377599729896510`；`api/bp/fq.dart` |
| `ty` | 天翼/本地文件源 | `libapp.so` 含 `api/bp/ty.dart` 模块；静态格式串 `type=ty&entityId=`；本机磁盘快照无条目，内存运行态有 3 本（见 `wuyu-memory-analysis.md` 第 7.4 节） |

> fq 的 `entityId` 是 19 位整数形态，必须按字符串保存；按 Dart `int`/JSON number 解析会丢精度。

## 四、核心实体 2：BookConfigInfo（播放进度）

Dart 模型：`package:shengjian/views/audio/models/book_config_info_model.dart`。  
存储：`flutter.bookConfig`，JSON 数组，按最近打开/播放维护，**不是书架子集**。

| 字段 | JSON 类型 | 空值 | 说明 |
|---|---|---|---|
| `bookName` | string | 否 | 书名快照，可能带推广后缀；fq 条目出现过 `-` 占位 |
| `gradeName` | string | 否 | 当前章节标题（不是书名） |
| `cover` | string | 否 | 封面 URL |
| `sourceApi` | string | 否 | 与 AudioBookModel 的 `source_api` 同枚举 |
| `bookId` | string | 否 | 书 ID；与 AudioBookModel.entityId 对应 |
| `offset` | int \| null | 是 | 本样本全为 null（预留字段） |
| `index` | int \| null | 是 | 本样本全为 null（预留字段） |
| `groupIndex` | int | 否 | 章节分组下标（0 起；对应 groupList 的组） |
| `sourceIndex` | int | 否 | 组内章节下标（0 起；样本中 14 对应第 15 集） |
| `progress` | int | 否 | 当前章节内的播放位置，单位毫秒 |
| `skipHead` | int \| null | 是 | 片头跳过秒数；本样本全为 null |
| `skipEnd` | int \| null | 是 | 片尾跳过秒数；本样本全为 null |
| `doubleSpeed` | float | 否 | 倍速；本样本全为 1.0 |
| `orderType` | string | 否 | 播放顺序；本样本全为 `UP`（正序） |

### 4.1 10 条实测清单

| # | sourceApi | bookId | bookName（截断） | gradeName（当前章节） | progress(ms) | groupIndex | sourceIndex |
|---|---|---|---|---|---|---|---|
| 1 | xm | 118128838 | 1984：从破产川菜馆开始｜轻语江湖霸榜作品｜日常&馋的很&美食 | 1984：从破产川菜馆开始 001集 重生1984【男频霸榜日常川渝 | 1137 | 0 | 0 |
| 2 | lr | 18109726 | 斗破苍穹｜动漫原著｜第1024集激活族纹 | 第001集 陨落的天才 (大主宰多人剧已上线) | 389534 | 0 | 0 |
| 3 | xm | 80230054 | 一人一驴一狗去修仙 ｜ 爆笑无厘头 ｜ 玄幻修仙 ｜ 有声的紫襟 | 一人一驴一狗去修仙-第001集 吾本善良（爆笑修仙） | 9210 | 0 | 0 |
| 4 | xm | 77615573 | 【高甜剧场】在暴雪时分｜墨宝非宝｜吴磊&赵今麦主演影视剧原著｜边 | 《在暴雪时分》预告（《很想很想你》热播中，欢迎追听） | 54622 | 0 | 0 |
| 5 | qt | 455767 | 抗战之兵魂传说 | 第0集 片花.mp3 | 133161 | 0 | 0 |
| 6 | xm | 72412455 | 江寻千九月｜美食｜手工 | 非遗绒花 | 12413 | 0 | 0 |
| 7 | xm | 3161070 | 大主宰｜天蚕土豆东方玄幻经典代表作,热播动漫原著｜头陀渊 | 《大主宰》第15集 抢劫-点击订阅，不迷路 | 18603 | 0 | 14 |
| 8 | fq | 7493377599729896510 | - | 001 等了二十年的金手指，终于有能用的希望了 | 26785 | 0 | 0 |
| 9 | qt | 424545 | 大国制造 | 大国制造-第0001集-穿越81年 | 450815 | 0 | 0 |
| 10 | xm | 118142691 | 我的饭馆通北宋丨北宋大佬都在我这排队干饭丨多人有声剧 | 0002集 实地考察 | 221842 | 0 | 1 |

统计：10 条；progress 最小 1,137 ms、最大 450,815 ms、合计 1,318,122 ms；doubleSpeed 全 1.0；orderType 全 UP；6 条 bookId 在书架中，3 条不在书架（`18109726`、`77615573`、`3161070`），6 本书架书没有配置记录。

### 4.2 章节定位规则

`groupIndex` + `sourceIndex` 是章节定位坐标：

- 当前播放快照 `groupList` 按每 20 集分组：`1~20`、`21~40`……`301~320`。
- `groupIndex=0, sourceIndex=1` 对应当前快照 `sourceList[1]` 的“0002集 实地考察”，与第 10 条 BookConfig 的 `gradeName` 一致。
- `groupIndex=0, sourceIndex=14` 对应第 15 集，与第 7 条 BookConfig 的 `gradeName` 一致。
- `progress` 是该章节内的毫秒位置；恢复播放时按 `groupIndex → sourceIndex → progress` 还原。

## 五、核心实体 3：CurrentPlayingBookSnapshot（当前播放快照）

存储：`flutter.currentPlayingBookSnapshot`，单个 JSON 对象。  
作用：不依赖网络即可恢复“正在播放的书 + 已加载章节目录 + 当前章节”。

```json
{
  "audioBookModel": { "entityId": "118142691", "source_api": "xm", "paymentType": 2, "id": "118142691", "title": "…", "cover": "…", "desc": "…", "category": "有声书", "author": "--", "performer": "配音沐心", "score": "--", "view": "1656092", "lick": "3916", "total": 310, "sourceList": [] },
  "groupIndex": 0,
  "groupList": ["1~20", "21~40", "…", "301~320"],
  "sourceList": [
    { "url": "type=xm&trackId=971138137&title=0001%E9%9B%86…&entityId=118142691", "title": "0001集 千年来客", "entityId": "118142691", "index": 971138137, "payTag": 1 }
  ]
}
```

字段说明：

| 路径 | 类型 | 说明 |
|---|---|---|
| `audioBookModel` | object | 完整 AudioBookModel（同书架条目结构） |
| `groupIndex` | int | 当前章节所在分组下标，本样本为 0 |
| `groupList` | string[] | 每 20 集一组的分组标签，本样本 16 组覆盖 1~320（书总集数 310，末组留余量） |
| `sourceList` | object[] | 当前已加载的章节页，本样本 20 条（第 1 组） |
| `sourceList[].url` | string | 伪 URL 查询串，`type=xm&trackId=…&title=…&entityId=…`，不是 HTTP 地址 |
| `sourceList[].title` | string | 章节名 |
| `sourceList[].entityId` | string | 书 ID |
| `sourceList[].index` | int | 源侧章节/音轨 ID（xm 为 trackId） |
| `sourceList[].payTag` | int | 观察值 1（前 10 集）与 4（第 11~20 集）；推测 1=免费试听、4=付费/VIP，具体含义待接口确认 |

与其它键的关系：`flutter.activeBookType` = `xm`，`flutter.activeBookId` = `118142691`，三处指向同一本书；BookConfig 第 10 条的 `gradeName` 是快照第 2 集，说明快照记录的是“已加载目录 + 当前进度”的组合。

## 六、账号与登录态

### 6.1 应用账号 JWT（flutter.token）

- 形态：标准 JWT，三段式；header `{"alg":"HS256","typ":"JWT"}`。
- payload 4 个 claim：

| claim | 类型 | 说明 | 值处理 |
|---|---|---|---|
| `username` | string | 应用账号用户名 | 掩码：`hu7482****` |
| `deviceId` | string | 设备 ID | 掩码：`b160a2****` |
| `loginTime` | int | 登录时间，13 位毫秒时间戳（2026-09-14 00:02:04 UTC） | 仅保留时间 |
| `iat` | int | 签发时间，10 位秒时间戳 | 仅保留时间 |

没有 `exp`、`nbf`、`iss`、`aud` claim；签名段长度 43 字符。token 是应用自有账号体系的凭证，和喜马拉雅绑定态分开存放。

### 6.2 第三方账号绑定（flutter.bindInfoSharedKey）

存储的是 `AccountBindInfo` JSON（Dart 模型：`account_bind_info_model.dart`），字段：

| 字段 | 类型 | 样本 | 说明 |
|---|---|---|---|
| `type` | string | `xm` | 绑定平台，当前只观察到喜马拉雅 |
| `ck` | string | 611 字符 | 喜马拉雅 Web cookie bundle；由 11 个字段组成，字段名见下 |
| `phone` | string | 11 位 | 绑定手机号；掩码为 `153****4481` |
| `isVip` | bool | `false` | 喜马拉雅会员状态 |
| `vipExpireTime` | null/string | `null` | 会员到期时间 |

`ck` 的 11 个字段名（值全部省略）：

`channel`、`1&_device`、`trackType`、`x_xmly_traffic`、`impl`、`1&remember_me`、`1_l_flag`、`login_type`、`_xmLog`、`xm-page-viewid`、`1&_token`

其中 `1_l_flag`、`1&_token` 是登录凭证字段，文档只记录其存在与位置。

### 6.3 喜马拉雅搜索伪装参数

| 键 | 值/结构 | 用途 |
|---|---|---|
| `flutter.xm_search_cookie` | 97 字符，3 个段：`channel` / `1&_device` / `impl`（原值省略） | 搜索接口使用的 iOS 版 cookie |
| `flutter.xm_search_version` | `9.1.51` | 伪装的客户端版本 |
| `flutter.xm_search_phone_version` | `iPhone13,4` | 伪装的机型 |
| `flutter.xm_search_ios_version` | `17.0` | 伪装的 iOS 版本 |
| `flutter.xmCkKeepAliveDateKey` | `2026-11-29` | cookie 保活日期 |
| `flutter.hadShowSplashPopupTip1` | `true` | 启动弹窗已展示标记 |

## 七、播放校验：ValidCountInfo

Dart 模型：`package:shengjian/models/valid_count_info_model.dart`。  
存储：`flutter.ValidPlayCountList`，JSON 数组，当前只有 1 条。

| 字段 | 类型 | 样本 |
|---|---|---|
| `entityId` | string | `118142691` |
| `sourceApi` | string | `xm` |
| `count` | int | `1` |

`flutter.validPlayCountUpdateTimeKey` = `1795938581073`（2026-11-29 07:49:41 UTC）。控制器 `valid_play_count_controller.dart` 负责累计和写入；与当前播放书一致。

## 八、UI / 环境偏好

| 键 | 值 | 推断 |
|---|---|---|
| `flutter.linePreferenceKey4` | `2` | 书架布局/行偏好（long） |
| `flutter.columnCount` | `3` | 书架网格列数 3 |
| `flutter.activeBookType` | `xm` | 当前播放源 |
| `flutter.activeBookId` | `118142691` | 当前播放书 ID |
| `flutter.hadShowSplashPopupTip1` | `true` | 启动提示已读 |

## 九、实体关系与数据流

```text
             ┌─────────────────────────────┐
             │ flutter.bookshelf            │
             │ AudioBookModel[] (13)        │
             └──────────────┬──────────────┘
                            │ 用户点击
                            ▼
             ┌─────────────────────────────┐
             │ flutter.bookConfig          │
             │ BookConfigInfo[] (10)       │
             │ bookId + progress + 章节坐标 │
             └──────────────┬──────────────┘
                            │ 播放
                            ▼
             ┌─────────────────────────────┐
             │ currentPlayingBookSnapshot   │
             │ AudioBookModel + groupList   │
             │ + sourceList(20 集)          │
             └──────────────┬──────────────┘
                            │ 记一次有效播放
                            ▼
             ┌─────────────────────────────┐
             │ ValidPlayCountList           │
             │ {entityId, sourceApi, count} │
             └─────────────────────────────┘
```

- **加入书架**：向 `flutter.bookshelf` 数组追加 AudioBookModel；无独立“加入时间”字段，顺序即列表顺序。
- **打开/播放**：新增或更新 `flutter.bookConfig` 条目；切章时更新 `gradeName`、`groupIndex`、`sourceIndex`、`progress`。
- **开始播放**：写 `flutter.currentPlayingBookSnapshot`，并把 `activeBookType` / `activeBookId` 指向该书。
- **有效播放计数**：更新 `ValidPlayCountList` 的 `count` 与 `validPlayCountUpdateTimeKey`。
- **绑定第三方账号**：写 `flutter.bindInfoSharedKey`（type=xm）；解绑时清空/删除该键。
- **远端同步**：`libapp.so` 内可见 `/app-book/getBookshelf`、`/app-book/syncBookshelf`、`/app-book/config`、`/app-book/sync`、`/playHistory`；本地键是远端接口的离线镜像（具体请求/响应结构见 API 调研文档）。

## 十、建模注意事项

1. **主键**：`(source_api, entityId)` 是书架与快照的联合主键；`BookConfigInfo` 用 `(sourceApi, bookId)`。字段名在不同模型里分别是 `source_api` 与 `sourceApi`，解析时需明确区分。
2. **三处重复存书**：书架、BookConfig、快照各存一份 AudioBookModel 风格的快照；更新时需同时维护 `title`/`cover` 可能出现版本漂移。
3. **BookConfig 不是书架子集**：3 条配置无书架记录、6 本书架无配置记录；UI 的“最近播放”与“书架”应分别读取。
4. **进度单位**：`progress` 是毫秒；不要当秒或百分比。
5. **fq ID 精度**：19 位 ID 必须按字符串处理。
6. **lick 拼写**：模型字段就是 `lick`，映射时不要自行改成 `like`。
7. **敏感字段**：token、cookie、手机号、设备 ID 均属于登录态；实现同步/备份时按凭据处理，不进入日志或普通数据导出。
8. **无业务数据库**：如果后续实现需要迁移数据，只处理 SharedPreferences 这 17 个键即可；不要误读广告 SDK 的 `databases/*.db`。
