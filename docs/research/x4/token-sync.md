# 令牌一致性报告（token-sync）

日期：2026-12-10  
源：ios/ios-shell/Storage/DesignTokens.swift（sha256 d58c644c003060f2c810ec407e78a3786f39252efdc285ed6f9e003301e2c43b）  
脚本：tools/design-token-sync.py  
产物：DESIGN.md（402 行；YAML + 生成表）、docs/motion-vocabulary.md

## 1. 方法与命令

- 抽取：解析 DS 下的 static let / static var（Font、Space、Radius、Palette、Haptic、Motion、Glass.Row、hitTarget），并正则解析 Glass 里函数局部常量（fill 的 top/mid、shadow 的 opacity/radius/y）。
- 渲染：python3 tools/design-token-sync.py --render DESIGN.md（用 docs/research/x4/DESIGN.template.md，替换 YAML 与 6 张表）。
- 校验：python3 tools/design-token-sync.py --check DESIGN.md（解析 front matter YAML，与抽取结果逐项比较；有差异退出 1）。
- 旧稿对比：旧稿 docs/research/x3/DESIGN.md 没有 YAML；按它的 Markdown 表值构造等价 YAML（/tmp/DESIGN-old.md），再跑 --check，得到 48 项差异。这样能证明「手写值确实会漂」。

## 2. 旧稿 vs 代码：42 项差异

命令：python3 tools/design-token-sync.py --check /tmp/DESIGN-old.md → DIFFS 48。

差异构成：
- 32 项：旧稿没有颜色 YAML，32 个 Palette 角色全部缺失（primary、surface、onSurfaceVariant、error/success/warning、hero/dock 组件色等）。
- 2 项字号：hero 36→34；caption 12→13（旧稿把 caption 写成 12，代码已与 footnote 同号 13，靠字重区分）。
- 3 项弹簧 response：snappy 0.28→0.29；smooth 0.42→0.41；depthIn 0.52→0.42（代码注释说明：为了落进 200–300ms 窗口，depthIn 改为靠 delay 表达层次）。
- 5 行动效缺失：旧稿没有 capsuleLead（response/damping 两行）、reduced、curveShort、curveBase 的 YAML（实际 4 条都在代码里）。
- 6 项新增 token 缺失：5 个 Haptic（select/light/medium/warning/success）+ hitTarget 44。
- spacing / rounded：0 项差异（旧稿的 2/4/8/12/16/24/32/48 与 4/6/8/12/14/16/28/9999 正确）。
- 旧稿还有两处文字结论与代码不一致，未计入 42 项，但已修正：
  - 旧稿写「不做 Metal/shader/layerEffect」；代码已有 LiquidGlass.swift（Metal layerEffect）+ iOS 26 原生路径，只是默认关闭。
  - 旧稿写「中央键当前 0.6×size ≈34 待修」；代码 Layout.dockPlayKey = 58，早已不是 34。

## 3. 渲染后校验：PASS 0 差异

命令：python3 tools/design-token-sync.py --check DESIGN.md → PASS: DESIGN.md YAML matches DesignTokens.swift。

说明：
- YAML 的 32 个 colors 是 SwiftUI 语义角色（例如 system.systemRed、Theme.accent @ 14%），不是 hex；这是有意为之，防止 AI 把语义色拍平成固定色。
- typography 的 fontSize 是 Apple 语义字体在 Large 档的基准值；真正的值是 fontFeature（SwiftUI .largeTitle 等），会跟随 Dynamic Type。
- motion 的 duration 用 response×1000 近似；精确值看 x-response / x-damping / x-overshoot；弹簧不是固定时长。
- x-glass 是本仓库扩展：Google spec 没有 glass 组，放在自定义 key 下，避免被误读为标准 token。

## 4. 已知代码级不一致（不是文档 diff）

1. **玻璃 tint 两条路径**：DS.Glass.fill(material:) 是浅色 0.16 / 深色 0.10；但 dsGlass 实际调用的 fill(material:scheme:contrast:) 仍是浅色 0.22 / 深色 0.10。DESIGN.md 的 x-glass.fill-scheme-top 记录实际 0.22，fill-direct-top 记录 0.16；目标值 0.16，但未改代码。这是本轮最重要的待修项。
2. **contact shadow**：当前 0.06 / r2 / y1；research-glass 建议 0.08；不影响主投影 0.12 / r15 / y10。
3. **contentShadow**：当前是 Color.black.opacity(0.12) 的颜色令牌，具体 radius/y 由调用点决定（AlbumView/PlayerView），不在 Palette 里；旧稿写过 0.30，已随代码更新。
4. **Palette.discVeil(dimmed:)** 是函数不是 static let，脚本不纳入 YAML；DESIGN 的颜色表只列 32 个变量，discVeil 在组件/玻璃说明里按需使用。

## 5. 脚本边界

- 只解析 DesignTokens.swift 的 static let/var；函数返回值（mono、curve、velSpring、discVeil、blur、fill、edge、specular、shadow、radius）不做完整求值。
- Glass 的函数局部常量用正则抽取；如果函数重排/改写法，脚本会报缺项，需要更新正则。
- 语义色不是 CSS 颜色；Google Labs 的 lint 可能对 x-* 或非 hex 颜色给 warning，本仓库以 --check 为准。
- YAML 与 6 张表是生成物；手改会在 check 时报 diff。改令牌后必须重新 --render。
- 脚本不检查 Swift 编译；仍以三绿 + swiftc -parse 为代码门禁。

## 6. 结论

- DESIGN.md 的 YAML 与当前 DesignTokens.swift 一致（0 diff）；旧手写稿有 42 项漂移，已全部替换。
- 唯一需要产品决策的代码不一致是玻璃 tint 的 scheme 路径（0.22 vs 0.16），已在 DESIGN 与 x2 报告中标注，等 Lead 决定是否修。
- 以后新增/修改令牌：改 DesignTokens.swift → --render → --check → 三绿；禁止直接改 DESIGN.md 数值。
