# 摸鱼听书 · 8 书源插件矩阵

> 来源：/tmp/res35_classes.dex（从 res_35.dat 解密出的 361 类 DEX）  
> 解密：ChaCha20-Poly1305，key myts2026jarkey32j7mqdichws7melrd，nonce[12]||ciphertext||tag[16]

## 源与平台

| 源 ID | 类名前缀 | 显示名 | 内容平台 | 主要域名 | 类数 |
|---|---|---|---|---|---:|
| XIAOLAN | com.crawler.listener.plugins.source.alan | AL听书 | 懒人听书 | shapi.mting.info、gzapi.mting.info、www.lanrentingshu.com、m.lrts.me、bookpic.lrts.me | 84 |
| XIAOFAN | com.crawler.listener.plugins.source.afan | AF听书 | 番茄小说/番茄畅听 | api5-sinfonlinea.novelfm.com、api5-sinfonlinec.novelfm.com、fanqienovel.com、appp.fdhtbz.cn | 43 |
| XIAOKU | com.crawler.listener.plugins.source.aku | AK听书 | 酷我 | search.kuwo.cn、mobi.kuwo.cn | 28 |
| XIAOXI | com.crawler.listener.plugins.source.axi | AX听书 | 喜马拉雅 | mobile.ximalaya.com、m.ximalaya.com | 36 |
| ABI | com.crawler.listener.plugins.source.abi | AB听书 | B站 | api.bilibili.com、www.bilibili.com、search.bilibili.com | 36 |
| SHUYIN | com.crawler.listener.plugins.source.shuyin | SY听书 | 书音FM | json.hgeuz.cn、file.hgeuz.cn、json.fmfm.pro | 19 |
| TINGYOU | com.crawler.listener.plugins.source.tingyou | TY听书 | 听友FM | json.tingyou8.vip、file.tingyou8.vip、www.tingyou.fm、shapi.mting.info、gzapi.mting.info | 25 |
| ASHU | com.crawler.listener.plugins.source.ashi | 阿书 | 阿书 | m.mekui.com | 26 |

## 统一 SourcePlugin 方法（8 源全实现）

search、getRootCategories、getSubCategories、getCategoryAlbums、getRankCategories、getRankList、getRankSubCategories、getDetail、getChapters、getLatestChapters、getAudioUrl、getAudioText、getChapterSnapshot、getPageByTrackId、clearAlbumCache、clearAllCache、invalidateDetailCache、invalidateChapterCache、getTagColorHex、getTagShortName、getSourceId、getSourceName、isPagingSupported、isDownloadSupported、isAudioTextSupported。

## 每个源的内部结构

- API 层：XxxApiLayer / XxxBaseApi / XxxSearchApi / XxxDetailApi / XxxChaptersApi / XxxAudioApi（部分有 AudioTextApi/CategoryApi/RankApi）。
- 模型层：XxxBook/Album/Chapter/Detail/SearchResponse/ChapterResponse。
- 缓存层：XxxCacheRepository（详情、章节、榜单、分类快照）。
- 部分源有独立加密：XiaoLanEncrypt（md5/calcSc）、AshuEncryptor/AshuDecryptor、AtingCryptoLayer（AES-GCM/XChaCha20-Poly1305）、AbiBiliWbi（B站 wbi 签名）。

## 关键发现

- 首页四个区块来自 XIAOLAN 源的四张榜：14685 总榜、14714 新书榜、14717 男生榜、14718 女生榜（每榜 100 条，首页取前 6）。
- 插件入口 SourceBundlePlugin 先 verifyHostSignature，签名不通过直接抛「安全熔断」；每个源受 sourceKillSwitchMap 控制。
- 插件契约 36 个类与宿主 plugins/contract 完全对应（SourcePlugin/CategoryApi/CacheApi/PluginEnv/PluginKVStore/PluginCacheStore/PiracyBlockedException 等）。
