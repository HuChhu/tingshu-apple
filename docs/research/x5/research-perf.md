# 72 个仓库全量评估（动效类深挖）

> research-perf ｜ 2026-12-10 ｜ 语料：docs/research/x-corpus/ 三份文件
> 方法：从三份语料抽出全部 GitHub 链接 → 去重得 **72 个** → 带 token 调 GitHub API 逐个取 stargazers_count / license / pushed_at / language。

**结果：67 个解析成功，5 个 API 与 raw 双 404**（带 token 的 404 = 已删库/改名/私有，不是限流）：Ero-Cat/Bento-Homepage、iHow1/49b8fd9d96b56d3535dabda1e9ce2f60、ilyasalmd/controlcentre_id、ogtirth/liquidglass-oss、zanwei/glass-icon-re（注意 zanwei/glass-icon-reveal 存在 → 是改名）。

---

## 1. 八个动效仓库逐个

| 仓库 | ★ | License | pushed | 语言 | 判定 | 理由 + 能给我们的东西 |
|---|---|---|---|---|---|---|
| **motiondivision/motion** | 36,243 | MIT | 2026-12-08 | TS | **参数可抄** | Framer Motion 底层。spring 默认写死在源码（见 `2）：stiffness **100** / damping **10** / mass **1**；duration 型 **800ms + bounce 0.3**。**bounce↔阻尼比映射可 1:1 用到 SwiftUI**（源码注释自称 as SwiftUI does） |
| **greensock/gsap** | 32,073 | **无 LICENSE 文件** | 2026-11-04 | JS | **不可用** | API 返回 license=null；我另探 LICENSE / LICENSE.md / LICENSE.txt 三路径**全 404**。GSAP 是 GreenSock 自有许可（非 OSI），闭源分发需商业授权 |
| **greensock/gsap-skills** | 19,737 | MIT | 2026-07-29 | — | **结构可抄** | skill 文档集（无运行时代码）。可抄 easing 命名法（power/expo/back）→ 映射成 .timingCurve |
| **Jakubantalik/transitions.dev** | 6,800 | 自定义（可商用） | 2026-12-09 | HTML | **参数可抄** | 47 个 transition，每个带 skills/transitions-dev/*.md 变量表（px/ms/cubic-bezier 全给默认值）。许可：可无限商用、可改、可随产品分发，**仅禁转售库本身** |
| **oil-oil/oil-motion** | 3,302 | MIT | 2026-12-05 | Python | **结构可抄** | 滚动拆解 + 鼠标跟随的整站生成器，无运行时可直接用 |
| **matinmonshizadeh/animation-handbook** | 207 | MIT | 2026-12-04 | HTML | **结构可抄** | **176 个动画 / 7 类 / 643 文件**，每个动画一目录 + README（见 `3） |
| **guanmo-ai/ui-moments** | 613 | MIT | 2026-12-08 | JS | **参数可抄** | 1065 个可调参示例，能导出带当前参数的 prompt |
| **nateherkai/scroll-craft** | 6,075 | MIT | 2026-09-30 | JS | **不适用** | 滚动叙事整站模板，依赖 scroll hijack / Lenis；SwiftUI 无接管滚动的公开 API |

---

## 2. 必答 1：能直接填进 DS.Motion 的参数

### 2.1 Framer Motion 源码常量（实测）

文件 packages/motion-dom/src/animation/generators/spring.ts（22–38 行）：

```js
const defaultStiffness = 100
const defaultDamping = 10
const defaultMass = 1.0
const defaultDuration = 800      // ms
const defaultBounce = 0.3
const restSpeedDefault = 2
const restDeltaDefault = 0.5
```

换算成我们的语言（mass=1）：

| 他们的默认 | 公式 | 我们的等价令牌 | 过冲 |
|---|---|---|---|
| stiffness 100 / damping 10 | ω₀=√k=**10 rad/s** → response=2π/ω₀=**0.628s**；ζ=c/(2√k)=**0.50** | .spring(response: 0.628, dampingFraction: 0.50) | **16.3%** |
| duration 800ms / bounce 0.3 | ζ = 1 − bounce = **0.70** | .spring(duration: 0.8, bounce: 0.3) | **4.6%** |

**两个默认值都不能直接抄**：16.3% 与 4.6% 分别是我们「≤3%」上限的 5.4× 与 1.5×。

**但映射函数可抄**（源码 43–50 行，注释明写 Maps bounce to a damping ratio as SwiftUI does）：

```swift
// bounce → ζ：0 = 临界阻尼，越接近 1 越欠阻尼
func dampingRatio(bounce: Double) -> Double { max(1 - bounce, 0.05) }
```

反解 3% 上限：ζ ≥ 0.745 → **bounce ≤ 0.255**。这条比记 response/ζ 更好用，因为它就是 Apple 的参数化。

### 2.2 transitions.dev 变量表（实测）

文件 skills/transitions-dev/12-error-state-shake.md：

| 变量 | 默认 | 我们怎么用 |
|---|---|---|
| --shake-distance | **6px** | 错误抖动幅度 6pt |
| --shake-overshoot | **4px** | 回弹多走 4pt |
| --shake-dur-a / --shake-dur-b | **80ms / 60ms** | 两段抖动 |
| --shake-ease | **cubic-bezier(0.22, 1, 0.36, 1)** | 与我们的 curveShort/curveBase **同一条曲线** |
| --revert-hold / --revert-dur | **3000ms / 280ms** | 错误态保持 3s、回退 280ms |
| 边框过渡 | **150ms ease-out** | 错误色切换 |

这 7 个数可原样进 DS.Motion：我们的错误提示现在是系统 .alert，这类「抖一下 + 边框变色 + 3s 自恢复」轻得多。

---

## 3. 必答 2：176 个动画里多少与音频 App 相关

按目录实测（animations/＜category＞/＜name＞/README.md）：

| 类别 | 数量 | 相关 | 直接能做的例子 | 不能做的原因 |
|---|---|---|---|---|
| 04-micro-interactions | **44** | **≈20** | button-press-scale / button-loading-states / checkmark-draw / error-shake / focus-ring / accordion / drawer-slide / dynamic-island / expanding-search / badge-pulse | cursor-follower（无鼠标）、add-to-cart-fly（电商） |
| 02-entrance-and-exit | **15** | **≈10** | fade-in-out / slide-in / scale-in / flip-in / letter-by-letter-stagger / slide-up-reveal | shatter（粒子）、clip-path-reveal（mask） |
| 03-page-transitions | **17** | **≈8** | crossfade / slide-transition / zoom-transition / shared-element-transition / morph-transition / elastic-transition | page-curl / pixelate / circle-reveal（mask）/ cube（3D）/ view-transitions-api |
| 05-text-typography | **19** | ≈5 | 逐字/逐词 stagger（中文标题短，收益有限） | 字体 morph 依赖可变字体轴 |
| 01-scroll-based | **27** | ≈4 | 仅 parallax / reveal 可映射 scrollTransition | 其余需 scroll hijack |
| 06-3d-advanced | **28** | **0** | — | WebGL/Canvas/shader，撞我们每屏 ≤2 layerEffect |
| 07-ambient-background | **26** | ≈2 | grain-overlay（噪点） | aurora/fireworks 等需 shader |
| **合计** | **176** | **≈49（28%）** | 不改结构就能用约 **25 个** | 127 个不适用 |

---

## 4. 必答 3：transitions.dev 能不能翻译成 SwiftUI

**能，而且是最容易翻的一类**——定义就是「CSS 变量 + 每段自带 easing 的 keyframes」，而 SwiftUI 的 .animation(_:value:) 正好是状态驱动。

| transitions.dev | SwiftUI 等价 | 备注 |
|---|---|---|
| px | pt（1:1） | 6px → 6pt |
| ms | 秒（÷1000） | 80ms → 0.08 |
| cubic-bezier(a,b,c,d) | .timingCurve(a, b, c, d, duration:) | 完全同参 |
| 每段不同 timing-function | 每状态各自 .animation(curve, value:) | 我们已在用（两事务） |
| --revert-hold: 3000ms | Task.sleep + 状态复位 | 注意取消 |
| prefers-reduced-motion | DS.Motion.adaptive / adaptiveNonNil | 已具备 |

一个完整例子（错误抖动）可直接落：

```swift
struct ShakeEffect: GeometryEffect {
    var travel: CGFloat = 6                 // --shake-distance
    var animatableData: CGFloat
    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: travel * sin(animatableData * .pi * 2), y: 0))
    }
}
@State private var shakes: CGFloat = 0
withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.08)) { shakes += 1 }
```

覆盖率：47 个 transition 里**约 20 个可翻**（表单/开关/手风琴/抽屉/拖放/错误态/加载态）；其余是 page-curl、confetti、3D tilt、web view-transition 这类 Web 专有。

---

## 5. 全量 72 个仓库（按 star 降序）

| 仓库 | ★ | License | pushed | 语言 | 判定 | 理由 |
|---|---|---|---|---|---|---|
| deepseek-ai/deepseek-harness | 292710 | MIT | 2026-12-05 | TypeScript | **不适用** | MIT，本会话运行时 |
| anthropics/skills | 206352 | 无 | 2026-12-04 | Python | **不可用** | **无 LICENSE** |
| msitarzewski/agency-agents | 173876 | MIT | 2026-12-03 | Shell | **不适用** | MIT，agent 集合 |
| nextlevelbuilder/ui-ux-pro-max-skill | 161679 | MIT | 2026-12-09 | Python | **结构可抄** | MIT，UI/UX skill |
| VoltAgent/awesome-design-md | 138094 | MIT | 2026-12-06 | — | **结构可抄** | MIT，DESIGN.md 集合 |
| shadcn-ui/ui | 130362 | MIT | 2026-12-08 | TypeScript | **不适用** | MIT，React |
| pbakaus/impeccable | 124554 | Apache-2.0 | 2026-12-09 | Rust | **不适用** | Apache-2.0，Rust 工具 |
| Nutlope/hallmark | 68926 | MIT | 2026-11-11 | CSS | **不适用** | MIT，CSS 站点 |
| emilkowalski/skills | 64102 | MIT | 2026-12-09 | Markdown | **参数可抄** | MIT，improve-animations 规则（≤300ms/按钮100-160ms/stagger 30-80ms） |
| wshobson/agents | 43385 | MIT | 2026-12-08 | Python | **不适用** | MIT，agent 集合 |
| motiondivision/motion | 36243 | MIT | 2026-12-08 | TypeScript | **参数可抄** | Framer Motion 底层；spring 默认 stiffness100/damping10/mass1 → response 0.628s、ζ0.5、过冲16.3%；bounce↔ζ 映射可直接用 |
| vercel-labs/agent-skills | 35730 | 无 | 2026-11-20 | JavaScript | **不可用** | **无 LICENSE** |
| greensock/gsap | 32073 | 无 | 2026-11-04 | JavaScript | **不可用** | **仓库无 LICENSE 文件**（API 与 raw 三处探测均 404）；GSAP 为 GreenSock 自有许可，非 OSI，闭源分发需付费 |
| google-labs-code/design.md | 29841 | Apache-2.0 | 2026-12-09 | TypeScript | **结构可抄** | Apache-2.0，设计系统文档结构 |
| magicuidesign/magicui | 24134 | MIT | 2026-12-07 | MDX | **不适用** | MIT，React/Tailwind |
| thesysdev/openui | 22041 | MIT | 2026-12-09 | TypeScript | **结构可抄** | MIT，生成式 UI 的组件注册结构可参考 |
| greensock/gsap-skills | 19737 | MIT | 2026-07-29 | — | **结构可抄** | MIT，但内容是 skills 文档（无运行时代码）；可抄「easing 命名法」映射到 timingCurve |
| google-labs-code/stitch-skills | 17559 | Apache-2.0 | 2026-12-07 | TypeScript | **结构可抄** | Apache-2.0 |
| ibelick/ui-skills | 12008 | MIT | 2026-12-07 | TypeScript | **结构可抄** | MIT，skills 文档 |
| gorhom/react-native-bottom-sheet | 9113 | MIT | 2026-05-09 | TypeScript | **结构可抄** | MIT，Bottom Sheet 手势/吸附策略可借（我们要 keyboard handling） |
| wcandillon/react-native-skia | 8808 | MIT | 2026-12-09 | TypeScript | **不适用** | MIT，Skia 渲染，iOS 上需自建，收益低 |
| founded-labs/react-native-reusables | 8754 | MIT | 2026-11-17 | TypeScript | **不适用** | MIT，RN 组件库 |
| kushagrasinghx/BitChord | 8282 | GPL-3.0 | 2026-12-09 | Kotlin | **不可用** | GPL-3.0（Kotlin） |
| dickwu/apple-design-skill | 7383 | MIT | 2026-12-09 | JavaScript | **参数可抄** | MIT，Apple 设计规范 skill |
| rdev/liquid-glass-react | 6915 | MIT | 2025-06-13 | TypeScript | **不适用** | MIT，React |
| Jakubantalik/transitions.dev | 6800 | NOASSERTION | 2026-12-09 | HTML | **参数可抄** | 自定义许可（可商用/可改/可随产品分发，仅禁转售库本身）；47 个 transition + 变量表，px/ms/cubic-bezier 可 1:1 翻译 |
| nateherkai/scroll-craft | 6075 | MIT | 2026-09-30 | JavaScript | **不适用** | MIT，滚动叙事整站模板；依赖 scroll hijack/Lenis，SwiftUI 无对应能力 |
| Appllama/appllama-skills | 5881 | MIT | 2026-11-21 | — | **结构可抄** | MIT，skills 文档 |
| expo/skills | 4368 | MIT | 2026-12-08 | Python | **结构可抄** | MIT，skills 文档 |
| Vincentwei1021/anything2explainer | 3999 | NOASSERTION | 2026-12-09 | TypeScript | **不适用** | NOASSERTION，视频生成 |
| dohooo/react-native-reanimated-carousel | 3436 | MIT | 2026-11-15 | TypeScript | **结构可抄** | MIT，轮播吸附/速度判据可借 |
| oil-oil/oil-motion | 3302 | MIT | 2026-12-05 | Python | **结构可抄** | MIT，Python 驱动 + 滚动拆解 prompt；无运行时可直接用 |
| bilalgursen/liquid-glass | 3263 | MIT | 2026-12-09 | TypeScript | **不适用** | MIT，WebGL2 React 组件 |
| EchoMusicApp/Echo-Music | 3140 | GPL-3.0 | 2026-12-08 | Kotlin | **不可用** | **GPL-3.0**（Kotlin 音乐 App）—— 闭源分发不兼容，只能读不可抄 |
| showheyohtaki/motion-prompt | 2865 | MIT | 2026-11-25 | JavaScript | **参数可抄** | MIT，264 条动效词条 + 提问模板 |
| AndrewPrifer/liquid-dom | 2622 | MIT | 2026-09-06 | TypeScript | **不适用** | MIT，WebGL 液态 DOM |
| 0kzh/glisse | 2433 | MIT | 2026-12-01 | TypeScript | **不适用** | Web/其他技术栈 |
| paper-design/liquid-logo | 1576 | NOASSERTION | 2026-04-20 | TypeScript | **不适用** | NOASSERTION，WebGL logo |
| skydoves/cloudy | 1300 | Apache-2.0 | 2026-09-13 | Kotlin | **参数可抄** | Apache-2.0，Kotlin 玻璃模糊组件，模糊/磨砂参数可借 |
| shuding/liquid-glass | 1249 | MIT | 2026-03-26 | JavaScript | **不适用** | MIT，Web |
| naughtyduk/liquidGL | 1144 | NOASSERTION | 2026-10-01 | JavaScript | **不可用** | NOASSERTION 且 WebGL |
| scrolltide/ai-studio-skill | 972 | NOASSERTION | 2026-12-03 | JavaScript | **不适用** | NOASSERTION + 滚动叙事 |
| mustafakendiguzel/claude-code-ui-agents | 787 | MIT | 2025-08-08 | — | **结构可抄** | MIT，agent 提示词集 |
| guanmo-ai/ui-moments | 613 | MIT | 2026-12-08 | JavaScript | **参数可抄** | MIT，1065 个可调参示例，能导出带参数的 prompt |
| Glass-HQ/liquid-glass | 569 | MIT | 2026-12-03 | TypeScript | **不适用** | MIT，Web 组件 |
| XIaodou0416/Beans-Music | 490 | MIT | 2026-10-21 | Swift | **结构可抄** | MIT，Swift 音乐 App，可读其播放器/列表结构 |
| VII-Cae/hyalite--liquid-glass | 286 | MIT | 2026-09-11 | JavaScript | **不适用** | MIT，Web |
| matinmonshizadeh/animation-handbook | 207 | MIT | 2026-12-04 | HTML | **结构可抄** | MIT，176 个动画分 7 类，每个一目录 + README；约 28% 与音频 App 相关 |
| hongyanmo/agy-beautify | 183 | MIT | 2026-12-06 | JavaScript | **不适用** | MIT，Web |
| kubai087/glasswork | 134 | MIT | 2026-11-05 | JavaScript | **参数可抄** | MIT，玻璃 CSS 配方（blur2px/sat180%/bright3 参数源） |
| rit3zh/expo-curved-bottom-tabs | 89 | MIT | 2026-06-10 | TypeScript | **不适用** | Web/其他技术栈 |
| linyi-ui/ui-motion-skill | 60 | MIT | 2026-12-09 | — | **结构可抄** | MIT，动效 skill |
| pavanjoshi914/Reframe | 42 | 无 | 2026-11-11 | TypeScript | **不可用** | **无 LICENSE** |
| zanwei/glass-icon-reveal | 33 | MIT | 2026-10-23 | HTML | **不适用** | MIT，HTML |
| kagantemizkan/expo-android-glass-view | 24 | Apache-2.0 | 2026-12-07 | Kotlin | **不适用** | Apache-2.0，Android/Expo 玻璃视图，iOS 不可用 |
| codejunkie99/cove | 9 | 无 | 2026-05-28 | TypeScript | **不可用** | **无 LICENSE** |
| luo1989/lucian-uxui-zh | 8 | MIT | 2026-11-02 | HTML | **结构可抄** | MIT，中文 UX 词表 |
| likeyun/liKeYun-Liquid-Glass-UI | 7 | MIT | 2026-12-02 | Vue | **不适用** | MIT，Vue |
| IntelliHelper/IntelliHelper-UI | 3 | MIT | 2026-11-05 | TypeScript | **不适用** | MIT，Web |
| Kelsiito/clipboard | 3 | MIT | 2026-08-10 | Swift | **不适用** | MIT，Swift 剪贴板 App，与动效无关 |
| yhy0/FinderX | 3 | MIT | 2026-12-08 | Swift | **不适用** | MIT，Swift Finder 扩展 |
| Ramakm/Solaris-Kombai | 1 | MIT | 2026-05-24 | TypeScript | **不适用** | MIT，站点 |
| ashishkakkad8/AKLiquidGlassText | 1 | MIT | 2026-12-09 | Swift | **参数可抄** | MIT，Swift |
| qgpuerr/WindowMask | 1 | 无 | 2026-10-12 | Swift | **不可用** | **无 LICENSE** |
| Ero-Cat/Bento-Homepage | — | 无 | — | — | **不存在** | API 与 raw 均 404（删库/改名/私有） |
| iHow1/49b8fd9d96b56d3535dabda1e9ce2f60 | — | 无 | — | — | **不存在** | 404 |
| ilyasalmd/controlcentre_id | — | 无 | — | — | **不存在** | 404 |
| ogtirth/liquidglass-oss | — | 无 | — | — | **不存在** | 404（可能已改名） |
| sougata-github/earned-ui-skills | 0 | NOASSERTION | 2026-11-28 | TypeScript | **不可用** | NOASSERTION（0★） |
| varadaraj772/css-liquid-glass | 0 | 无 | 2026-12-07 | HTML | **不可用** | **无 LICENSE** |
| ykhan-5/Falah | 0 | MIT | 2026-10-09 | Swift | **不适用** | MIT，Swift 祷告 App |
| zanwei/glass-icon-re | — | 无 | — | — | **不存在** | 404（同名 -reveal 存在） |

---

## 6. Top 5（按 ROI）

| # | 动作 | 参数/来源 | 落点 |
|---|---|---|---|
| 1 | 立 **bounce 上限**规则 | bounce = 1 − ζ ⇒ 要 ≤3% 则 **bounce ≤ 0.25** | DesignTokens 注释 + review 规则（防有人写 spring(duration:bounce:) 时破线） |
| 2 | 错误提示从 alert 改「抖 + 边框 + 3s 自恢复」 | 6pt / 4pt / 80+60ms / 回退 280ms / hold 3000ms | AlbumView 的 episodeNotice、搜索空态 |
| 3 | 抄 animation-handbook 的 **focus-ring + button-loading-states** | 04 类里最贴合我们的两个 | dsGlass 控件（缺 focus/loading 态） |
| 4 | 用 transitions.dev 变量表做**参数词典** | 47 个 transition 的 px/ms 默认值 | docs/design-vocab.md（需新建） |
| 5 | 明确拉黑 GSAP | 无 LICENSE 文件（三路径 404） | 任何 future 引用先否决 |

**不可用清单（硬性）**：无 LICENSE → greensock/gsap、anthropics/skills、vercel-labs/agent-skills、codejunkie99/cove、qgpuerr/WindowMask、pavanjoshi914/Reframe、varadaraj772/css-liquid-glass；NOASSERTION（条款不可确认）→ sougata-github/earned-ui-skills、naughtyduk/liquidGL、paper-design/liquid-logo、scrolltide/ai-studio-skill、Vincentwei1021/anything2explainer；GPL-3.0（闭源分发不兼容）→ EchoMusicApp/Echo-Music、kushagrasinghx/BitChord。
