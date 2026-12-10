# 飞鸟听书（cn.longniu.pages）数据模型

> 数据目录：/tmp/feiniao-full/cn.longniu.pages（约 332MB；实测 1,464 个普通文件 / 347 个目录 / 342,157,981 B；任务口径 1,466 文件，差异按解包时点/目录项统计）
> 应用包名：cn.longniu.pages（H5 标题与缓存页均显示“飞鸟听书”）
> 版本线索：shared_prefs/tbs_download_config.xml 的 app_versionname=2.2609 / app_versioncode=22609；H5 更新接口返回 2.2612。
> 只读解析；token/cookie/手机号/OAID 等只记录字段与结构，原值省略。

## 一、结论速览

1. **业务数据库只有 DBHelper1.db 和 DBHelper2.db**，均为“表名 + id/value”的键值对模型：
   - DBHelper1.db：KeyVo 32 行（配置、当前播放、历史、搜索快照、地理、统计）。
   - DBHelper2.db：FileVo 12 行（10 个本地音频 + sysUserStr + 点击计数）、ZhuanJiVo 24 行（3 张专辑的 467 条章节缓存）、SouSuoVo 6 行（搜索缓存）、KanShuVo/ShouCangVo 各 0 行。
2. **三张专辑**：
   - 77615573 / XA（喜马拉雅）《在暴雪时分》：67 集，4 页；第 1 页 20 集有 playPathAacv164/224 签名 .m4a URL（共 20 条，可播放）。
   - 14593455 / xiaoKu（酷我）《雪中悍刀行》：缓存 200 集（10 页 ×20），专辑总集数 388。
   - 8641760 / xiaoKu（酷我）《修罗武神》：缓存 200 集（10 页 ×20），专辑总集数 3332。
3. **本地音频缓存共 10 个 huanting 文件，97.39MB**：8641760 的预告 + 第 1~9 集；文件名格式 huanting<albumId><core><trackId>；FileVo 保存 size/title/length。
4. **播放进度**：huanCun/currentTime<albumId><core>.da 保存 3 个专辑的当前毫秒位置：14593455=159175、77615573=8396、8641760=31745。
5. **KeyVo.albumVoStr** 是当前播放的单条 Track 记录（albumId 77615573、trackId 665497021、第1集、13:24）；liShiListStr 是 3 本历史专辑；searchVoStr 是最近一次专辑搜索选中项。
6. **FileVo.sysUserStr** 是 71,072 字符的十六进制大块（解码 35,536 字节，非明文，推断为加密用户信息）；FileVo 其余 10 条是本地音频元数据，1 条是点击计数。
7. **H5/WebView 只发现“更新/下载落地页”**：http://fnts.top/ 是“飞鸟听书”下载页，调用 /FileApi/getDowloadUrl 返回 2.2612 APK 两条下载地址；其余 WebView 缓存是 Pangle 广告 H5；未见书籍阅读 H5。
8. **业务线路**：KeyVo.LianLuStr 与 logUrl 均为 http://81.70.179.142；shared_prefs/lcdpr.xml 保存 6 组 CDN/DNS IPv4/IPv6 地址。

## 二、存储分层

| 层 | 路径 | 内容 |
|---|---|---|
| 核心配置/状态 DB | databases/DBHelper1.db | KeyVo（32 行） |
| 内容/下载/搜索 DB | databases/DBHelper2.db | FileVo（12）、ZhuanJiVo（24）、SouSuoVo（6）、KanShuVo/ShouCangVo（空） |
| 音频缓存 | files/huanting*（10 个） | 实际音频；格式 mp3/aac/vorbis |
| 播放进度 | huanCun/currentTime*.da（3 个） | 当前毫秒位置 |
| 缓存/下载 | cache/、files/ksadsdk、files/pangle_p、app_sodler 等 | 广告素材/插件为主 |
| WebView | app_webview/、cache/WebView/ | Cookies/LocalStorage/HTTP Cache |
| 下载更新页 | cache/WebView/.../Cache_Data | fnts.top 的 H5 download landing |
| 外部模块 | files/33.19out.jar | 飞云外部模块（classes.dex 580,152 B） |

## 三、DBHelper1.db / KeyVo（32 行）

表结构：CREATE TABLE KeyVo(id VARCHAR(60) NOT NULL, value VARCHAR(999999), PRIMARY KEY(id))。所有业务状态是字符串键值；JSON 值按字段解析。

| id | 类型/长度 | 含义（实测值摘要） |
|---|---|---|
| 14593455orderNo | text,1 | 专辑 14593455 排序号 3 |
| 77615573orderNo | text,1 | 专辑 77615573 排序号 2 |
| 8641760orderNo | text,1 | 专辑 8641760 排序号 2 |
| LianLuStr | text,20 | 业务线路 http://81.70.179.142 |
| albumVoStr | JSON object,680 | 当前播放 Track：albumId=77615573、trackId=665497021、orderNo=2、pageNo=1、title=在暴雪时分 第1集…、durationStr=13:24、playPathAacv164/224（签名 m4a URL） |
| bo2TongZhiTime | text,13 | 播放通知时间 1795956973091 |
| chaPingTime | text,13 | 插屏/检查时间 1795956956536 |
| current2Time8641760xiaoKu205695884 | text,1 | 0（当前第 205695884 集的位置） |
| diZhiStr | text,13 | 中国-浙江-null-电信 |
| getDiZhiTime | text,13 | 地址获取时间 1795953511978 |
| getLianLuTime | text,13 | 线路获取时间 1795956956954 |
| jarLengthTemp | text,6 | 353763（外部模块 jar 长度） |
| jarVersionTemp | text,5 | 33.19（外部模块版本） |
| jieKouDate14593455xiaoKu | text,10 | 接口缓存日期 2026-09-15 |
| jieKouDate77615573XA | text,10 | 接口缓存日期 2026-11-29 |
| jieKouDate8641760xiaoKu | text,10 | 接口缓存日期 2026-09-15 |
| liShiListStr | JSON array,1114 | 3 条历史专辑（77615573/14593455/8641760，字段见第七节） |
| logUrl | text,20 | http://81.70.179.142 |
| oaid | text,64 | OAID（掩码 188B9F10…296b） |
| pz168 | text,34 | “屏幕关闭或者后台听书总是暂停的…”提示 |
| pz168tingShu | text,11 | “小凡资源已修复…”提示 |
| searchVoStr | JSON object,412 | 最近搜索选中专辑：albumId 77615573、title 在暴雪时分…、tracks=67 |
| stscTimeJinRi | text,14 | 509_2026-11-29（今日收听秒数_日期） |
| stscTimeZong | text,6 | 180848（累计收听秒数，约 50.2 小时） |
| tuiJianBiaoShi | text,14 | tingShu-xiaoKu |
| userInfoTime | text,13 | 用户信息时间 1795956955607 |
| weiZhiZuoBiao | JSON object,145 | {country:中国, zone_id:4374528, country_code:86, province:浙江, isp:电信, latitude:29.19083, addr:36.21.202.133, longitude:120.083656} |
| xiaZaiFileName | text,0 | 空 |
| xiaZaiGongJuFilePath | text,0 | 空 |
| xxlTime | text,10 | 2026-11-29（下载/更新日期） |
| yinSiXieYi | text,1 | 1（隐私协议已同意） |
| zhuiGengDate | text,10 | 2026-11-29（追更日期） |

KeyVo 的 JSON 结构可归为三类：
- albumVoStr：Track 记录（字段同 ZhuanJiVo 单集，见第五节）。
- liShiListStr：专辑摘要数组（字段同搜索/历史 album 对象，见第七节）。
- searchVoStr / weiZhiZuoBiao：单对象。

## 四、DBHelper2.db / FileVo（12 行）

表结构：CREATE TABLE FileVo(id VARCHAR(60) NOT NULL, value VARCHAR(999999), orderNo INT, inserTime INT, PRIMARY KEY(id))。

| # | id | orderNo | inserTime | value 结构 |
|---:|---|---:|---:|---|
| 1 | sysUserStr | 0 | 1795956955317 | 71,072 个十六进制字符（35,536 字节；非明文，推断为加密用户数据） |
| 2 | tingXxlClickCiShu | 0 | 1795956973063 | 0（听书点击次数） |
| 3 | huanting8641760xiaoKu205695884 | 1 | 1789347672236 | {size:688.2KB,length:704766,title:破亿点击No.1|热血爽文 —极速听《修罗武神》} |
| 4 | huanting8641760xiaoKu199659018 | 2 | 1789347673822 | {size:21.3MB,length:22381557,title:修罗武神-第0001集} |
| 5 | huanting8641760xiaoKu199564610 | 3 | 1789347674671 | {size:5.6MB,length:5918453,title:修罗武神-第0002集} |
| 6 | huanting8641760xiaoKu199590341 | 4 | 1789347675583 | {size:5.6MB,length:5916423,title:修罗武神-第0003集} |
| 7 | huanting8641760xiaoKu199564424 | 5 | 1789347676609 | {size:14.7MB,length:15451741,title:修罗武神-第0004集} |
| 8 | huanting8641760xiaoKu199605437 | 6 | 1789347677677 | {size:14.8MB,length:15612237,title:修罗武神-第0005集} |
| 9 | huanting8641760xiaoKu199582338 | 7 | 1789347678517 | {size:5.6MB,length:5904140,title:修罗武神-第0006集} |
| 10 | huanting8641760xiaoKu199582221 | 8 | 1789347679463 | {size:8.4MB,length:8880576,title:修罗武神-第0007集} |
| 11 | huanting8641760xiaoKu199605491 | 9 | 1789347680326 | {size:5.5MB,length:5854411,title:修罗武神-第0008集} |
| 12 | huanting8641760xiaoKu199564585 | 10 | 1789347681386 | {size:14.7MB,length:15494372,title:修罗武神-第0009集} |

- FileVo 的 id 与文件系统 files/huanting* 完全一一对应；length = 文件字节数。
- sysUserStr 单独存放，长度 71,072（hex）；不是音频。

## 五、DBHelper2.db / ZhuanJiVo（24 行，467 条章节）

表结构：CREATE TABLE ZhuanJiVo(id VARCHAR(60) NOT NULL, value VARCHAR(999999), PRIMARY KEY(id))。  
键名模式：<albumId>Album<core><page>，每行 value 是一个 20 条章节对象的 JSON 数组（末页可少于 20）。

| 专辑 | core | 缓存行数/页 | 条数 | orderNo 范围 |
|---|---|---|---:|---|
| 14593455 雪中悍刀行 | xiaoKu | 10 行（1~10） | 200 | 1~200 |
| 77615573 在暴雪时分 | XA | 4 行（1~4） | 67 | 1~67 |
| 8641760 修罗武神 | xiaoKu | 10 行（1~10） | 200 | 1~200 |

单条章节 JSON 字段（按出现频率）：

| 字段 | 类型 | 说明 |
|---|---|---|
| albumId | string | 专辑 ID |
| core | string | 源：XA / xiaoKu |
| title | string | 章节标题 |
| trackId | string | 源侧音轨 ID（数字） |
| orderNo | int | 专辑内集序号（1 起） |
| pageNo | int | 章节页号（1 起） |
| durationStr | string | 时长 mm:ss |
| riQiSc | string | 更新/上传日期（部分为空） |
| playPathAacv164 / playPathAacv224 | string | 喜马拉雅 XA 的签名 m4a URL（仅 77615573 第1页 20 条非空；其余为空） |
| beiYong1 | string | XA 条目有，值为 true/false；本样本第1页 true、后续页 false |

实际数据：24 行共 467 条（200+67+200）；有 playPath 的非空条目 20 条，全部为 77615573 第 1 页（orderNo 1~20）。

## 六、DBHelper2.db / SouSuoVo（6 行）

表结构：CREATE TABLE SouSuoVo(id VARCHAR(60) NOT NULL, searchVoStr VARCHAR(999999), value VARCHAR(999999), updateTime INT, biaoZhi VARCHAR(60), PRIMARY KEY(id))。

| id | biaoZhi | core | data 条数 | 首条结果/说明 |
|---|---|---|---:|---|
| tingShuXA在暴雪时分 | neiBu | XA | 12 | 《在暴雪时分》｜墨宝非宝作品 |
| tingShuxiaoFan在暴雪时分 | neiBu | xiaoFanSouSuo | 10 | 在暴雪时分同人文（含 webViewNrFlag=1） |
| tingShuxiaoKu2441 | tuiJianSea | xiaoKu | 20 | 剑来｜多播剧… |
| tingShuxiaoKu2481 | tuiJianSea | xiaoKu | 20 | 六至道尊｜单播… |
| tingShuxiaoLan在暴雪时分 | neiBu | xiaoLan | 2 | 在 暴 雪 时分 || 影视剧原著 |
| tingShuxiaoTi在暴雪时分 | neiBu | xiaoTi | 5 | 在暴雪时分|马正阳&伤洛… |

- 成功响应结构：{core, data: [...], message: "成功", status: 200}。
- searchVoStr 6 行均为空（旧字段），实际结果在 value。
- data[] 的专辑字段与 KeyVo.liShiListStr 相同（见第七节）。
- biaoZhi：neiBu=站内搜索，tuiJianSea=推荐位/榜单页缓存。

## 七、专辑/历史对象（liShiListStr、searchVoStr、SouSuoVo.data[]）

| 字段 | 说明 |
|---|---|
| albumId / id | 专辑 ID（字符串） |
| core | 源：XA / xiaoKu / xiaoFan / xiaoLan / xiaoTi |
| title | 专辑标题 |
| zhuBo | 主播/制作方 |
| cover_path | 封面 URL（xmcdn / kuwo / fqnovelpic 等） |
| biaoJi | 会员/免费标记 |
| anNiuBiaoZhi | 按钮标记（tingShu） |
| fangFa | 翻页方式（fenYe / quan） |
| isSerial | 是否连载（0/1） |
| tracks | 总集数 |
| maxPageId / pageNo / paiXu | 最大页、当前页、排序（正序） |
| shortIntro | 简介（可为空） |
| xinZhangJie | 最新章节/更新提示 |
| xuHao | 排序序号 |
| beiYong6 | 备用业务字段（部分 XA 条目有） |
| webViewNrFlag | 仅 xiaoFan 条目出现，1 表示需 WebView/原生阅读器 |

KeyVo.liShiListStr 实值是 3 本：
1. 77615573《【高甜剧场】在暴雪时分…》XA，67 集，会员，封面 imagev2.xmcdn.com；
2. 14593455《雪中悍刀行…》xiaoKu，388 集，封面 img4.kuwo.cn；
3. 8641760《修罗武神…》xiaoKu，3332 集，封面 img4.kuwo.cn。

## 八、播放与音频模型

### 8.1 本地音频

- files/huanting<albumId><core><trackId>：10 个文件，97.39MB，对应 8641760/xiaoKu 的预告 + 第1~9集。
- FileVo 保存每个文件的 size（显示值）、length（实际字节）、title；文件本身是 mp3/aac/vorbis（详见 feiniao-audio-index.txt）。
- 文件命名中的 trackId 与 FileVo id 一致，可直接用 FileVo 的 orderNo 排序。

### 8.2 播放进度

huanCun/currentTime<albumId><core>.da 是纯文本毫秒数：

| 文件 | 值(ms) | 对应专辑 |
|---|---:|---|
| currentTime14593455xiaoKu.da | 159175 | 14593455 雪中悍刀行 |
| currentTime77615573XA.da | 8396 | 77615573 在暴雪时分 |
| currentTime8641760xiaoKu.da | 31745 | 8641760 修罗武神 |

### 8.3 在线播放地址与 Track 字段

- KeyVo.albumVoStr 的单条 Track 示例：albumId=77615573、trackId=665497021、orderNo=2、pageNo=1、durationStr=13:24，带 playPathAacv164/224 两个签名 m4a URL（vod.xmcdn.com，query 含 buy_key/sign/timestamp/token/duration）。
- ZhuanJiVo 77615573AlbumXA1 的 20 条有同样字段；其余 XA 页 playPath 为空（仅目录缓存，播放时再取）。
- playPathAacv164/224 是同一集的两档 AAC 码率（文件名带 aacv2-48K vs 无后缀）；duration query 为秒，页面 durationStr 为 mm:ss。
- 14593455/8641760 的 xiaoKu 章节没有 playPath 字段，播放由 App 的酷我接口/本地缓存链路生成，不在此 DB。

### 8.4 账号用户 blob

FileVo.sysUserStr 是 71,072 hex 字符 = 35,536 字节；首字节 aa872195…、可打印比例 37%，无 JSON/UTF-8 结构；推断为 AES/异或加密的用户对象，需外部密钥才能还原；文档不展开字段。

## 九、核心源（core）与语义

| core | 线上证据 | 说明 |
|---|---|---|
| XA | 77615573 的 playPath 为 vod.xmcdn.com；封面 imagev2.xmcdn.com；搜索接口 m.ximalaya.com | 喜马拉雅 |
| xiaoKu | 封面 img4.kuwo.cn；搜索接口 tingshu.kuwo.cn；FileVo/章节多为 xiaoKu | 酷我/酷我听书 |
| xiaoFan | 封面 p3-reading-sign.fqnovelpic.com；api-sinfonlinea.fanqiesdk.com / fanqienovel.com 域名 | 番茄小说/番茄系（“小凡”源） |
| xiaoLan | 搜索结果仅有标题，未捕获接口 | 待确认（可能为懒人/其他源） |
| xiaoTi | 搜索结果仅有标题，未捕获接口 | 待确认（听书类源） |

## 十、H5/WebView 模型

- app_webview/Default/Cookies：2 条 .snssdk.com cookie（install_id 长度 16、ttreq 长度 42），均为 Pangle/字节广告 SDK，不含业务登录。
- Local Storage：唯一键 G_https://sf3-fe-tos.pglstatp-toutiao.com → SLARDARunion_style_dynamic_h5，值为 Base64 JSON：{userId, deviceId, expires}（Pangle 监控）。
- Session Storage：000003.log 仅 version，无业务。
- IndexedDB：目录不存在。
- HTTP Cache fnts.top H5：
  - http://fnts.top/：<title>飞鸟听书</title> 下载引导页，按钮“线路一/线路二：高速下载”，JS 调 /FileApi/getDowloadUrl 并设置请求头 biaoShi: feiyun。
  - http://fnts.top/AppApi/a?key=feiniaoApp&time=…：{data:null,message:"成功",path:"",status:200,timestamp:"2026-11-29 19:59:06"}。
  - http://fnts.top/FileApi/getDowloadUrl?1=null&sysId=null&time=…：data.aList 两条 2.2612 APK 下载地址（h1064.lanosso.com 与 dl-e.feejii.com）。
  - 这组 H5 只是更新/下载落地页，不含书籍阅读内容；其余 WebView 缓存为 Pangle 广告 H5（sf3-fe-tos.pglstatp-toutiao.com、mon.zijieapi.com、lf3-short.ibytedapm.com）。

## 十一、字段关系

    KeyVo: orderNo / 当前状态
      ├── albumVoStr (当前 Track, 77615573/665497021)
      ├── liShiListStr[3] (历史专辑)
      ├── searchVoStr (最近搜索选中专辑)
      └── LianLuStr/logUrl = http://81.70.179.142

    FileVo: huanting<albumId><core><trackId> ←→ files/huanting* (10 个)
      └── sysUserStr (加密用户 blob)

    ZhuanJiVo: <albumId>Album<core><page> → 20 条章节 JSON[]
      └── 77615573AlbumXA1 第 1 页 20 条有 playPathAacv164/224

    SouSuoVo: (core, keyword) → {core,data[],message,status}
      └── data[] 的专辑对象字段 = liShiListStr 元素字段

    huanCun: currentTime<albumId><core>.da → 毫秒进度

## 十二、建模注意事项

1. **主键**：专辑用 (core, albumId)；章节用 (albumId, core, trackId)；FileVo id 同时编码 albumId/core/trackId。
2. **分页缓存**：ZhuanJiVo 以 20 条/页缓存，pageNo 即页号；页面缺失不等于专辑结束（14593455 只缓存 200/388，8641760 只缓存 200/3332）。
3. **不是所有章节都带播放地址**：XA 首 20 条是签名 URL，其余页只存目录；xiaoKu 章节不存 playPath。
4. **FileVo 与 FS 强绑定**：id 去掉 huanting 前缀即文件名；不要用 FileVo 的 size 字段判断字节数，真实长度在 length。
5. **进度与历史分开**：liShiListStr 是专辑列表/历史，huanCun/currentTime*.da 才是每个专辑的精确毫秒进度。
6. **sysUserStr**：16 进制大块，不是文本；若要做账号迁移，需先还原加密方案。
7. **H5 不是书籍内容**：fnts.top 是更新下载页；书籍内容由原生/源接口提供，不在 WebView 缓存中。
8. **广告噪声**：shared_prefs 192 个文件中 174 个属于 pangle/ksadsdk/kssdk/gdt/bugly；业务只看 18 个 app/other + DBHelper1/2。
