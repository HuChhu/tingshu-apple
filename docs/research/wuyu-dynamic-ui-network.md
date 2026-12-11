# 唔语动态 UI / 网络抓包报告

> 任务：task-36（唔语动态：全页面 UI/功能地图 + 网络抓包）
> 样本：唔语 V1.3.14，包名 `app.shengshe.top`，versionCode 2082，minSdk 24 / targetSdk 33
> 设备：真机 PJZ110，Android 16，KernelSU root；应用 UID 10459（u0_a459）
> APK：/root/.dsh/attachments/v1/files/7a/7a6fb9078b72b26e7817207eb504ccbf6643467f09e99ed2593ae08c6fa6e031/唔语1.3.14.apk
> 截图与 UI dump：/sdcard/Download/DSH-Go/我的听书/团队-1.5.42/wuyu-screens/
> 抓包：/tmp/wuyu.flows（11 条 API/资源 flow）

## 0. 结论

- 唔语是 Flutter 应用（libapp.so 9.1MB，Dart/3.12 UA 的图片请求可证）；uiautomator 对 Flutter 语义树经常读到旧页面/空节点，实际页面以 screencap + 截图坐标为准。
- **Flutter 忽略 Android 全局 HTTP 代理**：设置 `http_proxy=127.0.0.1:8081` 后，mitmproxy 只收到系统/广告 App 的流量，唔语本身没有进入代理。
- 最终使用 **root + iptables UID 10459 REDIRECT 到 8081 + mitmproxy 透明模式 + 系统 CA bind mount**，成功解密并抓到 11 条唔语流量，覆盖 5 个 API/搜索端点及 6 个图片 CDN 请求。
- 未抓到：唔语自有账号接口（`ap1.wuyti.top`、`app.sojan.top` 等）、登录/用户信息接口、音频播放地址；本次只完成了书架/详情/搜索路径的匿名 API。广告域名（sigmob、kuaishou 等）有 TLS 失败噪声，不属于业务 API。

## 1. UI 功能地图

### 1.1 首页 / 我的书架

- 顶部搜索条：content-desc `点击搜索，支持搜书、分类、演播者等`，bounds [72,172]-[1368,324]。
- 标题区：`我的书架`（[64,380]-[409,484]），按钮 `编辑` [409,336]-[726,528]、`提示` [726,344]-[902,520]、`清空书架` [902,336]-[1280,528]。
- 书籍网格：3 列，卡片约 [40,528]-[1400,2968]，封面比例约 3:4；显示书名、演播者、连载状态。
- 底部 tab：`书架` [0,2968]-[720,3168]、`我的` [720,2968]-[1440,3168]。
- 悬浮迷你播放条：左下角，含封面、播放/暂停；点击会进入播放器而不是底部 tab。

截图：`01_home.png`。

### 1.2 书架编辑模式

点 `编辑` 后每本书左上角出现红色 `×`，顶部变为 `完成`、`提示`、`清空书架`；支持单本删除和清空书架。截图：`10b_shelf_edit.png`（`10_shelf_edit.png` 为切换过程中的旧状态）。

### 1.3 搜索页 / 搜索结果

- 搜索页：输入框 [72,172]-[1368,324]，`取消` [1147,160]-[1440,368]；空态为白屏 + 键盘。
- 输入 `斗破` 后返回 7 条结果；输入 `a` 后同时返回多个来源结果（喜马拉雅、蜻蜓、懒人）。
- 结果卡片：左侧封面、右侧标题/简介/演播/作者；首条 bounds 约 [0,408]-[1440,848]，列表项高约 440px；点击进入详情。
- 搜索结果来源说明：唔语是**聚合搜索**，一次搜索并行请求 `m.ximalaya.com`、`search.ximalaya.com`、`search.qtfm.cn`、`m.lrts.me`。

截图：`02_search.png`、`03_search_results.png`、`03_search_results2.png`。

### 1.4 书籍详情

- 顶部 `详情`、返回、右上角 `添加至书架`。
- 信息卡：封面、书名、演播/作者/分类、连载集数；统计行 `评分/播放/收藏`。
- 简介长文本；底部 `开始播放` 与 `选集`。
- 点击 `选集` 打开章节列表（001..010 等），顶部 `开始播放` 和 `选集`。

截图：`04_detail.png`、`05b_selection.png`。

### 1.5 播放器

- 顶栏：返回、书名、`详情`。
- 当前章节标题；副文案 `本专辑今日已听N集/畅听`、`点击每日抽奖即可获得最少1天畅听`。
- 中间大封面；底部操作：`每日抽奖、定时、列表、倍速、片头片尾`。
- 进度条；左侧已播/右侧剩余；底部 15 秒后退、上一集、播放/暂停、下一集、15 秒前进。

截图：`06_player.png`。

### 1.6 我的

- 顶部 `抽奖(已连抽 0 天)`、`设置`。
- 账号 `hu74820309`、`累计听书 187 小时`、右侧 `可领取`。
- 数据卡：`畅听 0`、`免广告 无限制`、`小红花 7`、`超级用户`。
- 列表：`播放记录`、`用户中心`、`官方发布`、`检查更新 1.3.14`。
- 底部灰色提示条：`随时可能停止运行，近可作为临时备用。幸运权限还在处理中`。
- 底部 tab：`书架` / `我的`。

截图：`07_my.png`、`07d_my.png`。

### 1.7 设置

- 开关：`打断提醒`（关）、`提醒更新`（开）、`展示热榜`（关）。
- `后台优化策略`：`未设置`（说明：如无法下一集，可开启并选择《无限制》）。
- `广告启用设置`：`开屏广告`、`暂停弹窗广告`、`播放页封面广告`，均有关闭开关和 `开启后会提升中奖概率` 说明。

截图：`08_settings.png`。

### 1.8 个人中心

- `身份信息`（`超级用户`）、`奖励记录`、`修改密码`、`绑定三方账号`（开）、`同步账号信息`（开）、`上传进度记录`、`下载进度记录`、`退出登录`。
- `下载进度记录` 点击后只出现 toast `下载成功`，没有独立下载管理页；应用内未发现独立“下载管理/已下载”入口。

截图：`09b_usercenter.png`。

### 1.9 播放记录

- 标题 `播放记录`，右上 `管理`；列表按书籍显示封面、书名、`详情: 当前章节`、`进度: mm:ss`。
- 截图：`11_history.png`。

### 1.10 未发现独立页面

- 没有独立的“分类/榜单”页面；首页只有书架和我的两个 tab，搜索页也未发现分类/榜单 tab。
- 没有独立“下载管理”页面，只有个人中心的“下载进度记录”同步动作。

## 2. 抓包方法与结果

### 2.1 方法（Flutter 不信系统代理）

1. 基线：`settings get global http_proxy` = `:0`；`adb forward/reverse` 为空；SELinux `Enforcing`；原有 iptables NAT 仅有一条 `127.0.0.1:80 -> 127.0.0.1:12121`。
2. 先试系统代理：`settings put global http_proxy 127.0.0.1:8081` + `mitmdump -p 8081`；只抓到系统 App/广告流量，唔语没有进入代理——确认 Flutter/Dart 忽略系统代理。
3. 改用 UID 透明重定向：
   - `iptables -t nat -A OUTPUT -m owner --uid-owner 10459 -p tcp --dport 80 -j REDIRECT --to-ports 8081`
   - `iptables -t nat -A OUTPUT -m owner --uid-owner 10459 -p tcp --dport 443 -j REDIRECT --to-ports 8081`
   - `mitmdump --mode transparent -p 8081 -w /tmp/wuyu.flows`
4. CA：将 mitmproxy CA 加入系统证书目录的 bind mount：`/system/etc/security/cacerts` -> `/data/local/tmp/wuyu-cacerts`（root；完成后已卸载）。
5. 触发页面：启动、搜索 `斗破`/`a`、点开详情/选集；抓包结束恢复。

### 2.2 抓到的 API / 资源（11 条）

| # | 方法 | Host | 路径/参数 | 状态 | 说明 |
|---|---|---|---|---|---|
| 1 | GET | `m.ximalaya.com` | `/m-revision/page/album/v2/queryAlbumPage/72412455?albumCounts=track&v=1795943365702` | 200 JSON | 专辑详情；UA 伪装 iPhone Safari；顶层 `ret/data/albumDetailInfo` |
| 2 | GET | `pc.ximalaya.com` | `/simple-revision-for-pc/album/v1/getTracksList?albumId=72412455&pageNum=1&pageSize=20&sort=0` | 200 JSON | 章节列表；UA 伪装 Windows Chrome/Electron；字段 `trackId/title/duration/url/playCount` |
| 3 | GET | `search.qtfm.cn` | `/v3/search?include=channel_ondemand&k=a&page=1&pagesize=10` | 200 JSON | 蜻蜓搜索；UA `QingTing-iOS/9.9.2.12`；返回 `errcode/errmsg/data.data.numFound/docs` |
| 4 | POST | `search.ximalaya.com` | `/hub/front/v1` | 200 JSON | 喜马拉雅搜索；请求体 316B，JSON 字段见下 |
| 5 | GET | `m.lrts.me` | `/ajax/searchBook?keyWord=a&pageSize=30&pageNum=1` | 200 JSON | 懒人搜索；UA Android Chrome；返回 `apiStatus/count/hasNext/list` |
| 6-11 | GET | `imagev2.xmcdn.com` / `bookpic.lrts.me` | 封面图片 | 200 | UA `Dart/3.12 (dart:io)`，证明 Flutter 网络栈 |

### 2.3 关键请求细节

**POST search.ximalaya.com/hub/front/v1** 请求体（原样 316B）：

```json
{"search_version":"6.1","needSemantic":"true","condition":"relation","spellchecker":"true","voiceAsinput":"false","newDevice":"false","live":"true","sourceId":"history","rows":"20","searchId":"e232d51c-f193-44a5-840c-4d04a8e8f951","paidFilter":"false","page":"1","plan":"d","kw":"a","recall":"normal","core":"album"}
```

响应顶层：`response.totalPage/start/rows/searchMeta/q/core/docs`；docs 内是专辑对象（`id/title/intro/cover_path/play/score` 等）。

### 2.4 没抓到什么

- 未抓到 `ap1.wuyti.top` / `ap1.mobai12.top` / `app.sojan.top` 等唔语自有账号/会员接口；本次窗口内未触发登录、抽奖、会员页。
- 未抓到音频播放地址接口（播放器打开时只读取了 Ximalaya 专辑/章节列表，实际音频 URL 未在本次流量中出现）。
- 广告 SDK（sigmob、kuaishou、tanx 等）有大量 TLS 握手失败/噪声，与业务 API 无关，未纳入报告。

## 3. 收尾与恢复（已完成并复核）

- `settings put global http_proxy :0` → 复核输出 `:0`。
- `adb forward --list` / `adb reverse --list` → 均为空。
- 删除本任务新增两条 UID 10459 REDIRECT 规则；复核 `iptables -t nat -S OUTPUT` 只剩原有 `127.0.0.1:80 -> 127.0.0.1:12121`。
- 停止 mitmdump（复核 `ps aux | grep mitmdump` = 无；设备 8081 无监听）。
- 卸载 `/system/etc/security/cacerts` 的 bind mount，删除 `/data/local/tmp/wuyu-cacerts` 与 CA 文件；复核证书 hash `c8750f0d` 不在系统目录。
- SELinux 仍为 `Enforcing`。

## 4. 产物

| 产物 | 路径 |
|---|---|
| 截图（20 张） | `/sdcard/Download/DSH-Go/我的听书/团队-1.5.42/wuyu-screens/` |
| UI dump XML | 同目录 `wuyu_ui_*.xml`；原始在 `/tmp/wuyu_ui_*.xml` |
| mitmproxy flows | `/tmp/wuyu.flows`（11 条） |
| 抓包日志 | `/tmp/wuyu-mitm.log` |
| 本报告 | `docs/research/wuyu-dynamic-ui-network.md` |

---

*只读分析，未修改项目代码；账号、cookie、token 未写入报告。*
