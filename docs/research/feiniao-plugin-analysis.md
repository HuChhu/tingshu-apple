# 飞鸟听书 2.2612 业务插件 33.19out.jar 全量逆向报告（task-41）

> 目标插件：/tmp/feiniao-full/cn.longniu.pages/files/33.19out.jar（265,272 bytes，SHA-256 fd87a84b22b14edffd5cdd61c335034668f287a37c6e90a6ba8d40f6b2ffff45）
> 插件内 classes.dex：/tmp/feiniao-plugin/classes.dex（580,152 bytes，SHA-256 5e7b99e8d7060a96fe6ee84f530a0f247bf993d578e02c355eb6a207ee6fa294，DEX 035）
> 分析时间：2026-11-29 21:15–21:45（Asia/Shanghai）
> 性质：只读本地逆向；只写 docs/research/，不公开仓库，不运行任何业务请求。
> 关联：同目录 feiniao-apk-deep-analysis.md（APK 外壳/加固/真机数据）与 feiniao-data-model.md（运行时数据模型）可供对照；本报告聚焦 33.19out.jar 的代码级结构、服务矩阵与加密实现。

## 0. 结论速览

| 项 | 结果 |
|---|---|
| 业务插件 | 33.19out.jar 内 classes.dex 580,152 B；110 个类 / 922 个方法 / 180 个字段 / 5,191 个字符串 |
| 代码包结构 | cn.ms.wai.ting 31 个类、cn.ms.wai.kan 30、cn.ms.wai.util 22、cn.ms.wai.common 11、cn.ms.wai.tts 5、cn.ms.android.util 4、cn.ms.common.waibu 3、cn.ms.wai.ying 2、cn.ms.wai.bizhi 1、cn.ms.wai.sys 1 |
| 主架构 | cn.ms.wai.common.api.TsApi 反射分发 cn.ms.wai.ting.*Service / cn.ms.wai.kan.*Service / cn.ms.wai.ying.*Service；TsService 负责公共搜索/内容/专辑/上报/签名头；各书源 Service 实现 souSuo、zhuanJi、neiRong、fenLeiLieBiao、erJiFenLei、ziMu 等接口 |
| 书源 | 酷我（XiaoKu）、喜马拉雅（XAService/XaSouSuo）、懒人（XiaoLan/XiaoLanEr/LanRenTing）、番茄（XiaoFan）、蜻蜓（XiaoQing）、听友（XiaoTi）、酷狗（XiaoGou）、书音（XiaoYin）、阅听吧（XiaoYue2）、听书网（XiaoShi/2/3）、博看（XiaoBo）、百度网盘（BdWangPan）、三毛（SanMaoTing）等 |
| 加密/签名 | AESUtils（AES/ECB/PKCS5Padding + 内置磁盘 key）、AesUtil3Des（DES/ECB + LVILIUAB）、TingyouDecrypt（自实现 XChaCha20-Poly1305 + 32B key）、ABogusUtil（SM3+RC4+自定义 Base64，生成 a_bogus/msToken）、FanQieFontUtil（番茄字体/同形字映射） |
| URL | DEX 字符串池共 167 条唯一 URL（含 20+ 站点与广告/网盘/搜索接口），完整见 feiniao-urls.txt |
| 字符串 | 5,191 条唯一字符串，其中中文 941 条；含多处硬编码 token/cookie/密钥候选（见第 7 节，建议按敏感数据处理） |

## 1. 插件基本档案

| 项 | 值 |
|---|---|
| 外层 App | 飞鸟听书，package cn.longniu.pages，versionName 2.2612 / versionCode 22612；APK 28,732,547 bytes，SHA-256 93138ed6d097411cd3ca028ef42c13576b399f060290b9e3cd49b659cddca70e（来自 feiniao-apk-deep-analysis.md） |
| 外壳 | 360 Jiagu（libjiagu.so / libjiagu_a64.so / libjgdtc.so）；主 classes.dex 12,801,752 B 仅 4 个 shell 类（StubApp/DtcLoader/Configuration/a） |
| 业务插件 | files/33.19out.jar；实际文件 /tmp/feiniao-full/cn.longniu.pages/files/33.19out.jar 265,272 B |
| 插件内 classes.dex | 580,152 B；DEX version 035；class_defs_size=110；string_ids_size=5191；method_ids_size=1592（其中插件定义方法 922） |
| 插件 Maven 元数据 | META-INF/maven/feiYunWaiBu/feiYunWaiBu/pom.properties；artifactId=feiYunWaiBu |
| 字段/方法统计 | 180 个定义字段、922 个定义方法（与任务书一致） |
| 源文件 | 110 个 Java 源文件，全部位于 cn/ms/...；无 Kotlin 类 |

### 1.1 包结构（110 类）

| 顶层包 | 类数 | 主要职责 |
|---|---:|---|
| cn.ms.wai.ting | 31 | 音频书源服务：酷我/喜马/懒人/番茄/蜻蜓/听友/酷狗/书音/阅听吧/听书网/博看/百度网盘/三毛/主播等 |
| cn.ms.wai.kan | 30 | 阅读书源与阅读器：顶点/蚂蚁/米读/茄子/三毛/小白看书/看书/Epub/Pdf/外部引擎 |
| cn.ms.wai.util | 22 | AES/3DES/Base64、HTTP、文件、字符串、Epub、MD5、业务工具、OkHttp DNS/TrustAll |
| cn.ms.wai.common | 11 | TsApi/TtsApi、TsService、LanZou、Wp123、XiaoFeiJi、VO |
| cn.ms.wai.tts | 5 | WebSocketService、WrService、WrTestUtil |
| cn.ms.android.util | 4 | AppUtil、TiShiUtil |
| cn.ms.common.waibu | 3 | CeShi、TsInterface、TtsInterface（外部接口契约） |
| cn.ms.wai.ying | 2 | ErSanSiWuService、XiaoGouService（影音） |
| cn.ms.wai.bizhi | 1 | BiZhiService（壁纸） |
| cn.ms.wai.sys | 1 | BusinessException |

## 2. 类/方法/字段清单

- 完整类清单：docs/research/feiniao-classes.txt（110 行；file / class / superclass / source）。
- 完整方法清单：docs/research/feiniao-methods.txt（922 条；file / class / 方法签名；包含构造器与内部类 closure）。
- 完整字段清单：docs/research/feiniao-fields.txt（180 个 .field；用作交叉核对）。
- 方法最多的文件：

| 方法数 | 文件 |
|---:|---|
| 33 | cn/ms/wai/util/StringUtilFun.smali |
| 28 | cn/ms/wai/common/api/TsApi.smali |
| 24 | cn/ms/wai/util/HttpUtilFun.smali |
| 23 | cn/ms/common/waibu/TsInterface.smali |
| 23 | cn/ms/wai/kan/SanMaoService.smali |
| 21 | cn/ms/wai/ting/XiaoGouService.smali |
| 20 | cn/ms/wai/ting/SanMaoTingService.smali |
| 20 | cn/ms/wai/ting/XiaoKuService.smali |
| 20 | cn/ms/wai/ting/XiaoLanService.smali |
| 19 | cn/ms/wai/ting/XiaoFanService.smali |

## 3. 书源服务矩阵（cn.ms.wai.ting 全量）

> 所有服务都通过 TsApi 反射调用同类接口：souSuo / zhuanJi / neiRong / fenLeiLieBiao / erJiFenLei / ziMu，测试方法为 souSuoTest / zhuanJiTest / neiRongTest 等。站点取自各类的 const-string。

| 类 | 方法数 | 主要站点/域名 |
|---|---:|---|
| cn.ms.wai.ting.XiaoKuService | 20 | search.kuwo.cn、tingshu.kuwo.cn、mobi.kuwo.cn、kuwo.cn |
| cn.ms.wai.ting.XiaoLanService | 20 | m.lrts.me、www.lanrentingshu.com、lrts.me |
| cn.ms.wai.ting.XiaoLanErService | 8 | m.lanrentingshu.com、m.lrts.me |
| cn.ms.wai.ting.xiaoLan.LanRenTingService | 8 | shapi.mting.info、yytingting.com |
| cn.ms.wai.ting.XiaoFanService | 19 | fanqienovel.com、api5-normal-sinfonlinea.fqnovel.com、api-sinfonlinea.fanqiesdk.com |
| cn.ms.wai.ting.XiaoTiService | 8 | azybk.tingyou8.vip、json.fmfm.pro |
| cn.ms.wai.ting.XiaoQingService | 11 | webapi.qtfm.cn、i.qtfm.cn |
| cn.ms.wai.ting.XiaoGouService | 21 | gateway.kugou.com、mobilecdn.kugou.com、lyrics.kugou.com |
| cn.ms.wai.ting.XiaoBoService | 13 | api.bookan.com.cn、es.bookan.com.cn |
| cn.ms.wai.ting.XiaoYinService | 9 | m.mekui.com、m.shuyinfm.com |
| cn.ms.wai.ting.XiaoYue2Service | 11 | www.yuetingba.cn |
| cn.ms.wai.ting.XiaoShiService | 11 | www.ting13.cc、m.ting13.cc |
| cn.ms.wai.ting.XiaoShi2Service | 10 | www.ysts.cc、m.ysts.cc |
| cn.ms.wai.ting.XiaoShi3Service | 10 | www.itingshu.net、m.itingshu.net |
| cn.ms.wai.ting.XAService | 18 | m.ximalaya.com、mobile.ximalaya.com、imagev2.xmcdn.com |
| cn.ms.wai.ting.XaSouSuo | 6 | m.ximalaya.com |
| cn.ms.wai.ting.XiaoBaiService | 5 | imagev2.xmcdn.com（图片资源） |
| cn.ms.wai.ting.ShouYinJiService | 12 | live.ximalaya.com、mobile.ximalaya.com |
| cn.ms.wai.ting.ZhuBoService | 7 | m.ximalaya.com |
| cn.ms.wai.ting.ZhuBoLanService | 6 | m.lrts.me |
| cn.ms.wai.ting.BdWangPanService | 9 | pan.baidu.com（xpan API）、www.91mayi.tv |
| cn.ms.wai.ting.SanMaoTingService | 20 | api-bc.wtzw.com、api-ks.wtzw.com |
| cn.ms.wai.ting.XiaoErService | 1 | 空壳/预留（无站点字符串） |

> 另有 cn.ms.wai.kan.* 阅读源 30 类、cn.ms.wai.ying.* 影音 2 类；完整类清单见 feiniao-classes.txt。阅读源细节可作为 task-42/45 的后续输入。

## 4. 公共 API 层（TsApi / TsService / TtsApi）

### 4.1 TsApi 反射分发

TsApi 是插件与宿主之间的总入口。invoke(String core, String method, Map) 会先拼 cn.ms.wai.ting.<Core>Service，再拼 cn.ms.wai.kan.<Core>Service，最后 cn.ms.wai.ying.<Core>Service；然后 Class.forName -> getMethod(method, Map.class) -> newInstance -> invoke。souSuo/zhuanJi/neiRong/fenLeiLieBiao/erJiFenLei/ziMu 都是转发到具体 Service 的统一接口。getHeader/getAbcHeader 生成播放/下载请求头，getAbcHeader 委托 TsService.getHeaderBoFang；getLingPai 读取 userId、当前时间、qianMing、sign 等；getJarVersionNeiBu2 返回 31.9；dengLu 委托 Wp123FenXiangService.dengLu；getFjZhiLianJieXi 委托 XiaoFeiJiServie.getXiaZaiUrl。

关键常量：www.fnts.top、31.9、cn.ms.wai.ting.、cn.ms.wai.kan.、cn.ms.wai.ying.、Service、core、jintian68k、feiyun、userId、sign2、/jinBiApi/saveTongJi。

### 4.2 TsService 公共逻辑

TsService.souSuo/zhuanJi/neiRong 是通用实现（部分服务回退到它）；getHeaderBoFang 生成播放头；getMd5abc 生成 md5qwe 加密字段（JSON 包含 sss=GlobalData.jiLiTime、time、isSdkReady、qianMing=AppUtil.getQianMing()、sign=AppUtil.getSign()、trackId、packageName，再用宿主 cn.ms.util.AesUtil.enCrypt 加密，password 由 passwordCeShi 前 16 位 + asdfghjkl@ 拼接）；setSign/yanZheng 是签名/校验入口；getTime 返回 Labs 时间；xiaZaiJar 用 Lcn/ms/util/JarUtil 下载插件；souSuoTiShiBd/souSuoTiShiBq/souSuoTsXm 分别实现百度/笔趣阁/喜马搜索提示；shangBao/souSuoSb/zhuanJiSb 负责上报。

### 4.3 TtsApi

getGuoLv 清洗 HTML 标签、实体、方括号数字，供 TTS 文本使用；isYouZiFu2 用正则 [0-9一-龥] 判断是否只含中文/数字；getSign 委托 WrService.getSign；getZhuBoList 委托 WrService.getZhuBoList；neiRongFenGe 按换行/长度/中英文规则切分文本，epub/mobi 单独处理并输出段落列表。

## 5. 加密与签名实现

### 5.1 cn.ms.wai.util.AESUtils（AES/ECB/PKCS5Padding）

常量字段如下：

| 字段 | 值/说明 |
|---|---|
| CIPHER_AES | AES/ECB/PKCS5Padding |
| CIPHER_AES2 | YbQHZqK/PdQql2+7ATcPQHREAxt0Hn0Ob9v317QirZM= |
| CIPHER_AES2_IZ | 1uQFS3sNeHd/bCrmrQpflXREAxt0Hn0Ob9v317QirZM= |
| MG_KEY | 4ea5c508a6566e76240543f8feb06fd457777be39549c4016436afda65d2330e |
| MG_PKEY2 | 长 Base64 密文（运行时解出 MG_PKEY） |
| KEY_LENGTH / KEY_SIZE_* | 0x10 / 0x80 / 0xc0 / 0x100 |

已实际解密验证（Python AES/ECB/PKCS5）：CIPHER_AES2 用 key=AES/ECB/PKCS5Padding 的前 16 字节解密得到 dingHao-disk-app，即 CIPHER_AES0；CIPHER_AES2_IZ 同样得到 lanZouY-disk-app，即 CIPHER_AES0_IZ；MG_PKEY2 用 YbQHZqK/PdQql2+7 解密得到 MIGfMA0GCSqGSIb3DQEBAQUAA4GNADCBiQKBgQC8asrfSaoOb4je+DSmKdriQJKW 开头的 1024-bit RSA 公钥。AESUtils.encrypt2Hex 用 CIPHER_AES0（dingHao-disk-app）做 AES/ECB/PKCS5Padding，UTF-8 明文，输出小写 hex；由 XiaoFeiJiServie 的 4 处调用使用。generateKey 只取 keyString.substring(0,16) 作为 AES key 字节。

### 5.2 AesUtil3Des / AesUtilBase3 / AesUtilBase64

AesUtil3Des：DES/ECB/PKCS5Padding，key = LVILIUAB（8 字节），decode(String) 先 Base64 解码再 DES 解密；当前插件内除自身外无调用点。AesUtilBase3：DESede/CBC/PKCS5Padding，iv = 01234567，key 由外部 AesUtil.deCrypt("12e3ffdb05dec733f40a307e871e4e7772656607ec1808f0f8b19400f691a870", passwordCeShi) 生成；AesUtilBase64：AES/CBC/NoPadding，key/iv 由调用方传 password，并保留 key、sanMaoKey 两个静态字段。

### 5.3 cn.ms.wai.ting.xiaoti.TingyouDecrypt（听友源）

自实现 XChaCha20-Poly1305（不是 Java 标准库）。类内有 ChaCha20Poly1305、Poly1305、XChaCha20Poly1305 三个内部类。decryptResponse(String encryptedHex, String keyHex)：keyHex 必须 32 字节；数据第 0 字节为版本，1..25 为 24 字节 nonce，25 之后为 ciphertext+tag；version==2 时先把 ciphertext 整体反转，再 XChaCha20Poly1305.open；MAC 失败抛“认证失败 (MAC 校验未通过)”。XiaoTiService 构造器固定 key = ea9d9d4f9a983fe6f6382f29c7b46b8d6dc47abc6da36662e6ddff8c78902f65；服务端搜索入口 https://azybk.tingyou8.vip/apk/search，章节 JSON 的 payload 字段解密。

### 5.4 cn.ms.wai.ting.xiaoFan.ABogusUtil（番茄 a_bogus / msToken）

关键字段：SALT=dhzx；B64_S3=ckdp1h4ZKsUB80/Mfvw36XIgR25+WQAlEi7NLboqYTOPuzmFjJnryx9HVGDaStCe；B64_S4=Dkdpgh2ZmsQB80/MfvV36XI1R45-WUAlEixNLwoqYTOPuzKFjJnry79HbGcaStCe；ENV_STRING=1080|1239|1080|1832|1080|1920|1080|1920|MacIntel；MTOKEN_ALPHABET=ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-。方法包括 genABogus(query,userAgent)、randomMsToken()、sm3、sm3Compress、rc4、base64Like、m716/m718/m729/m732/m733/m735、ff/gg/tj。调用点：XiaoFanService 搜索与详情（拼 &a_bogus=）和 QieZiService（阅读源）；msToken 由 randomMsToken() 生成后随请求发送。

### 5.5 FanQieFontUtil / FanQieFontUtil2（番茄字体混淆）

FanQieFontUtil 的 TABLE 是包含私用区字符到汉字/字母/数字的 3,000+ 条映射，HOMOGLYPH 把希腊/西里尔同形字映射回拉丁，LATIN_MAP/MAP 静态初始化，decode(String) 按 MAP 逐字符替换；不是加密，是字体反爬/同形字混淆。FanQieFontUtil2 是同类的第二套映射。调用点：XiaoFanService 的搜索/内容解析对标题、作者、简介调用 decode。

### 5.6 其他安全设施

DnsCustom：自定义 DNS，支持阿里 DoH、360 DoH、223.6.6.6、114 DNS 与 HTTP DNS；TrustAllManager/TrustAllHostnameVerifier：无条件信任所有 TLS 证书；Md5UtilFun：MD5 工具（个别接口签名/摘要使用）。

## 6. URL / 接口清单概况

完整列表见 docs/research/feiniao-urls.txt（167 条唯一 URL，附 string 索引）。按站点分类：

| 类别 | 代表 URL |
|---|---|
| 酷我 | http://search.kuwo.cn/r.s?client=kt&all=；http://tingshu.kuwo.cn/tingshu/api/search/Search?...；https://mobi.kuwo.cn/mobi.s?...type=convert_url_with_sign&rid= |
| 懒人 | https://m.lrts.me/ajax/search?；https://m.lrts.me/ajax/searchBook?；https://m.lrts.me/ajax/getResourceList?dsize=；https://m.lrts.me/ajax/getPlayPath?entityId= |
| 喜马 | https://m.ximalaya.com/m-revision/page/search?kw=；https://m.ximalaya.com/m-revision/page/category/queryCategoryPage?；https://mobile.ximalaya.com/mobile/others/ca/album/track/；https://live.ximalaya.com/live-web/v1/radio?radioId= |
| 番茄 | https://fanqienovel.com/api/author/search/search_book/v1?；https://fanqienovel.com/api/reader/directory/detail?bookId=；https://api-sinfonlinea.fanqiesdk.com/api/novel/audio/speech/text/v1/；https://api5-normal-sinfonlinea.fqnovel.com/reading/user/share/info/v/ |
| 蜻蜓 | https://webapi.qtfm.cn/api/mobile/search/keyword/；https://i.qtfm.cn/capi/channel-filter/channels?category= |
| 听友 | https://azybk.tingyou8.vip/apk/search；https://json.fmfm.pro/azybk/json_v1/album_chapters/ |
| 酷狗 | https://gateway.kugou.com；http://mobilecdn.kugou.com/api/v3/search/album?format=json&keyword=；https://lyrics.kugou.com/search?ver=1... |
| 博看 | https://api.bookan.com.cn/voice/album/units?album_id=；https://es.bookan.com.cn/api/v3/voice/book?instanceId=25304&keyword= |
| 书音/阅听吧/听书网 | m.mekui.com、www.yuetingba.cn、m.ting13.cc、m.itingshu.net、m.ysts.cc |
| 网盘 | pan.baidu.com/rest/2.0/xpan/*、user.123pan.cn/api/user/sign_in、api.123278.com/b/api/file/*、api.feijipan.com/ws/*、lz.qaiu.top/* |
| 百度/搜索 | m.baidu.com/s?word=、suggestion.baidu.com/su?wd=、www.baidu.com、cn.bing.com/search?q= |
| 自有/上报 | www.fnts.top、/TsApi/*、/KsApi/*、/jinBiApi/saveTongJi、/XaApi/*、/XiaoTiApi/qieHuan |

## 7. 字符串与敏感常量

DEX 字符串池 5,191 条唯一字符串，其中中文 941 条，完整 dump 见 docs/research/feiniao-strings.txt（index<TAB>string）。中文文案包含大量分类枚举 JSON（历史/国学/戏曲/财经等）、错误提示、TTS 清洗规则、播放/下载提示，可直接还原业务字典。硬编码敏感候选（只记录来源，不据此发请求）：XiaoLanService.headerMapTemp 的 token/token.sig；XiaoShiService 的 PTCMS cookie（含 PTCMS_token、PTCMS_username、PHPSESSID）；AESUtils 的 CIPHER_AES2/2_IZ、MG_KEY、MG_PKEY2；XiaoTiService.key；ABogusUtil 的 SALT/B64_S3/B64_S4。Lcn/ms/util/AesUtil、GlobalData、AppUtil 是宿主壳的基础类，插件只调用，其 passwordCeShi 等不在此 DEX。

## 8. 复现与证据

输入：插件 jar /tmp/feiniao-full/cn.longniu.pages/files/33.19out.jar；解包 /tmp/feiniao-plugin/classes.dex + smali（110 文件）。DEX 解析脚本 /tmp/feiniao_parse.py；smali 解析脚本 /tmp/feiniao_smali.py、/tmp/feiniao_conststrings.py。关键命令：unzip -l 33.19out.jar；python3 /tmp/feiniao_parse.py；python3 /tmp/feiniao_smali.py；python3 /tmp/feiniao_strings.py；grep -n "const-string" /tmp/feiniao-plugin/smali/cn/ms/wai/ting/XiaoKuService.smali。

附录：feiniao-classes.txt（110 类：file/class/superclass/source）、feiniao-methods.txt（922 方法：file/class/方法签名）、feiniao-urls.txt（167 条唯一 URL + string 索引）、feiniao-strings.txt（5,191 条 DEX 字符串全量 dump）、feiniao-fields.txt（180 个字段，附加）。

## 9. 限制与结论

1. 静态分析：未执行任何业务请求；URL/密钥/算法均来自 smali 与 DEX 常量，不能证明线上接口当前可用。
2. 宿主依赖：cn.ms.util.AesUtil、GlobalData、AppUtil、JarUtil、Base64Util 等来自壳/基础 DEX，不在插件 classes.dex；TsService.getMd5abc 的 passwordCeShi 等运行时值需要从外层 APK/基础 DEX 取。
3. 签名/解密：AESUtils 的 CIPHER_AES2/2_IZ 已实际解出 dingHao-disk-app / lanZouY-disk-app；TingyouDecrypt 的固定 key 已确认；ABogusUtil 的 SM3/RC4/自定义 Base64 已从字节码确认，但输入串拼接顺序/最终 a_bogus 需要按调用点用运行时验证。
4. 服务矩阵：cn.ms.wai.ting 下所有 service 的站点/方法已列；阅读源 cn.ms.wai.kan 的 30 类保留在类清单，未展开逐个站点。
5. 敏感数据：报告不引用运行时 token/cookie 的具体请求；仅标注代码里硬编码的字符串位置，建议按凭据处理。

## 10. 最终结论

33.19out.jar 是纯 Java 业务插件，110 类/922 方法，通过 TsApi 反射把宿主 UI 的搜索/详情/播放请求分发到 20+ 书源 Service。书源以酷我、喜马拉雅、懒人、番茄、蜻蜓、听友、酷狗、博看、书音、阅听吧、听书网等为主。番茄的 a_bogus/msToken 由 ABogusUtil 自实现（SM3+RC4+自定义 Base64）；听友 payload 由自实现 XChaCha20-Poly1305 解密，固定 key 在 XiaoTiService。AESUtils/AesUtil3Des/AesUtilBase3/AesUtilBase64 覆盖 AES/DES/3DES 多种老接口，AESUtils 的磁盘 key 已解出，可直接复现 encrypt2Hex。所有 URL/字符串/类/方法已落盘到 5 个附录，报告不访问网络、不公开仓库。
