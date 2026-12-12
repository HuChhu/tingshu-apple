# 三个补漏站点的抓取与结构分析

作者：impl-logging · 2026-12-10 · 代理 `http://127.0.0.1:7890` 全程开启 · 所有数字均为本次实测

## 0. 抓取过程与失败记录（每个失败都写方法与报错）

| 站点 | 方法 | 结果 |
|---|---|---|
| theinternetdesigns.com | `curl --proxy` GET | ✅ 200，111,044 B，2.20 s |
| | `curl /robots.txt` | ✅ 200，2,676 B（含 Content-Signal，见 §1.4） |
| | `curl /sitemap.xml` | ❌ **404**（返回 14,996 B 的 HTML 错误页，无 loc） |
| | `moli_fetch` markdown / networkidle | ✅ 12,019 字符，分类与卡片可见 |
| | `moli_fetch` html / domcontentloaded | ⚠️ 200 但 **href 为空**（App Router RSC 流式渲染，导航链接不在静态 href） |
| | `web_fetch` | ⚠️ 200 但正文仅 **161 B** → 不可用 |
| cta.gallery | `curl --proxy` 根域 | ⚠️ **308**（重定向到 www）；`-L` 后 200，**701,694 B** |
| | `curl /robots.txt` `/sitemap.xml` | ✅ 200 / 68 B；✅ 200 / 34,648 B（**569 个 loc**） |
| | `curl /categories/*`（8 个） | ✅ 各约 **900 KB**（Framer 把整页内联，体积大但可解析） |
| | `moli_fetch` markdown | ✅ 渲染出 9 个分类导航 |
| | `web_fetch` | ⚠️ 200 但 **210 B** → 不可用 |
| shotreel.app | `curl --proxy` GET | ✅ 200，131,769 B |
| | `curl /robots.txt` `/sitemap.xml` | ✅ 200 / 82 B（`Disallow: /api/`）；✅ 200 / 82,201 B（**133 个 loc**） |
| | `moli_fetch` markdown（首页 + /templates） | ✅ 模板分类与价格全文可见 |
| | `web_fetch` | ⚠️ 200 但仅 **4,263 B**（只够看到导航，正文缺失） |

**结论**：三个站点都抓到了；但 `web_fetch` 对三者都**不够用**（SPA/RSC 页面只回壳），必须用 `moli_fetch`（JS 渲染）+ `curl`（原始 HTML/sitemap）组合。

---

## 1. theinternetdesigns.com

### 1.1 内容结构

| 项 | 实测 |
|---|---|
| 技术栈 | Next.js App Router + React 19 + Tailwind + Base UI/shadcn + Postgres(Drizzle) + Cloudflare R2 + Motion（来源：GitHub `iurvish/theinternetdesigns` README，3,067 B） |
| 分类 | **11 个**：All Interfaces / Landing page / Mobile apps / Dashboards / Interactions / Product / Typography / 3D / Brand design / Logo design / Illustration |
| 来源 | **X 原帖 + Pinterest 图钉**（首页 24 条 = **13 条 X + 11 条 Pinterest**） |
| 组织 | 砌体瀑布流 + **无限滚动**；每条 = 封面图/视频 + 原帖外链 + 作者头像 |
| 站点地图 | **无**（/sitemap.xml 404） |
| 检索 | 关键词 + **按色板搜索**（首页有 "Search by colour"） |
| 媒体 | 全部转存到 `cdn.theinternetdesigns.com/{x,pinterest}/posts/<id>/0/poster.avif` + `video.mp4` |

### 1.2 精选标准（能从公开信息核实到的部分）

- 只收**有原帖出处**的作品（每条都带 `x.com/<user>/status/<id>` 或 pinterest pin 外链）；
- 只收**动图/视频**（每条同时有 poster.avif + video.mp4，静态图另走 Pinterest 通道）；
- 按"设计类型"而非"行业"分类（11 类里没有 industry 维度）。

### 1.3 与 godly / inspora 的结构差异（均本次实测抓取）

| 站 | HTTP | 首页体积 | 可见分类 | 组织方式 |
|---|---|---|---|---|
| theinternetdesigns | 200 | 111,044 B | 11 类（含 3D / Logo / Illustration） | 瀑布流＋**按色搜索**、**回链原帖** |
| godly.website | 200 | 346,931 B | 可见 All / Branding / Web（46 个 `<a>`） | 单页流，偏 Web/品牌 |
| inspora.design | 200 | 173,713 B | Design / Website / Logo（55 个 `<a>`，无 `/site/` 链接） | 偏站点与 Logo 收录 |

**差异一句话**：tid 是「**社区作品 + 原帖回链**」的策展，godly/inspora 是「**站点成品**」的目录；tid 独占"按颜色检索"。

### 1.4 ⚠️ 使用限制（必须遵守）

`robots.txt` 明确写了 Cloudflare 的 Content-Signal：

```
User-agent: *
Content-Signal: search=yes,ai-train=no,use=reference
Allow: /
```
并逐条 `Disallow: /` 了 Amazonbot / Applebot-Extended 等训练爬虫。
**含义**：允许检索与「引用式使用」，**禁止用于训练模型**。我们只能把作品当视觉参考，不能批量下载后喂进任何模型、也不能再发布。

---

## 2. cta.gallery（重点：CTA 的具体做法）

### 2.1 内容结构

| 项 | 实测 |
|---|---|
| 生成器 | Framer（`<meta name="generator" content="Framer 1683339">`），整页内联，单分类页约 **900 KB** |
| sitemap | **569 个 loc**：`/cta/*` **524** + `/industry/*` 25 + 分类页 10 + `/mode/*` 3 + 其余 7 |
| 分类（9 类 + All） | All Types / **Button** / Call-to-Buy / **Download** / Form / Modal-Pop-up / Navigation / Newsletter / Pricing |
| 分类条目数（去重 href 实测） | Button **276**、Newsletter **81**、Form **40**、Navigation **40**、**Download 39**、Pricing **38**、Call-to-Buy 29、Modal/Pop-up **28** |
| 行业维度 | **25 个**（agency / ai / architecture / cafe / design / ecommerce / education / event / finance / health / hotel / insurance / landing / logistic / marketing / medical / mobile-app / nonprofit / portfolio / real-estate / saas / services / tech / travel） |
| 明暗维度 | `/mode/light`、`/mode/dark` |
| 单条页面 | 品牌名 + 一句业务描述 + **桌面版/移动版截图** + Category / Industry / Mode + Related CTAs |

### 2.2 关键结论：**没有结构化 CTA 参数**

每个 `/cta/<slug>` 页面（实测 3 个：bannerbear / tryclucky / plnty，各约 **209 KB**）里，CTA 的**文案、颜色、尺寸、位置、动效全在截图里**，DOM 中没有对应字段（只有品牌名、一句话描述、分类标签）。
→ 「按数据库查 CTA 参数」这条路**无公开数据**；只能**看图量**。

### 2.3 实测一个 Download 类 CTA（bannerbear，`/cta/bannerbear-new`）

截图 `1024×471`，像素测量结果：

| 项 | 实测值 |
|---|---|
| 按钮包围盒 | **198 × 45 px**（宽高比 **4.4 : 1**） |
| 主色 | **rgb(104,200,144) ≈ #68C890**（绿，白字） |
| 圆角 | 约 **10 px**（目测，未从像素反解） |
| 水平位置 | 居中（411–608，中心 509.5 ≈ 512） |
| 垂直位置 | 位于截图 **83%** 高度处（393/471） |
| 文案结构 | 主标题「Start a Free Trial」+ 副句「Start a free trial with **30 API credits**, **no credit card required**」+ 按钮「Get Started for Free」 |

**可直接搬到我们三个按钮上的三条**：

1. **文案 = 动作 + 可量化收益**：不是「下载」，而是「下载 · 整本 320 集离线听」；不是「继续收听」，而是「继续收听 · 第 12 集还剩 8 分钟」（我们 `HomeView.swift:225-240` 的继续收听卡现在只有书名+集名）。
2. **文字型 CTA 的宽高比要够宽**：样本 4.4:1、高 45 px；我们主按钮 `DS.hitTarget = 44`（方形图标按钮）与 `transportButton` 52×52，**文字型**按钮应做到 ≥3:1、高 44–48。
3. **副句承担"消除顾虑"**（免费额度 / 无需信用卡）→ 我们的对应物是「无需登录 · 不占流量（已下载）」这类一句。

---

## 3. shotreel.app（工具，不是设计参考）

| 项 | 实测 |
|---|---|
| 是什么 | 浏览器内把图片/短clip 做成**无缝循环**的展示视频（MP4/WebM，16:9→9:16，30/60fps） |
| 模板 | **163 个**（102 个有独立页 + 61 个预设）；分类计数：3D **23**、Carousel&Flow **15**、Stack **12**、Grid **11**、Orbit **10**、Spotlight **10**、Reveal **9**、Multiscene **8**、Isometric **4** |
| 循环时长 | 10s / 12s / 16s（页面标注，如 "Rubik Rows 12s loop"） |
| 免费档 | **20 个模板 + 720p**，无水印、无需账号 |
| Pro | **$15/月** 或 **$149 终身**（163 模板、1080p/2K/4K、50 项目、商用授权） |
| 隐私 | **纯浏览器渲染，不上传** |

**判断：对我们价值低 —— 敢说没有。**

理由：它产出的是"给网站/商店页做展示视频"，而我们做的是 iOS 有声书 App，没有任何环节需要合成循环视频。唯一可能的用途是**以后做 App Store 预览视频/宣传片段**，那时免费 720p 已经够用（或一次性 $149）。
它**不能**当设计参考：里面全是模板动效（3D 转盘、棱镜翻转），与 App 内的交互没有对应关系。

---

## 4. 结论与 Top 5

| # | 结论 | 可执行动作 |
|---|---|---|
| 1 | **cta.gallery 是三者里唯一对我们有直接价值的**（可抄文案结构，不可抄参数——没有结构化数据） | 给「继续收听」「下载」「播放」各加一句"收益副句"，用 4.4:1 的文字型按钮（高 44–48） |
| 2 | theinternetdesigns 是"社区作品策展"，独占按颜色搜索；但 **robots 禁止 AI 训练** | 只做人工参考；想学"按颜色检索"可以自研（我们不抓图） |
| 3 | shotreel 是工具，价值≈0（除 App Store 宣传片） | 现在不做 |
| 4 | 三个站 `web_fetch` 都只回壳（161/210/4,263 B） | 以后抓同类 SPA 直接上 `moli_fetch`（JS 渲染）+ `curl`（sitemap/robots），别在 `web_fetch` 上浪费时间 |
| 5 | cta.gallery 的 9 类 × 25 行业是很好的"CTA 类型学" | 我们只需 3 类（Download / Pricing / Button），从 **Download 39 例**里挑 3 个布局抄 |
