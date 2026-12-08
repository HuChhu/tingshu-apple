import SwiftUI

/// 开源许可与致谢（2026-12-08）：接入 Kingfisher 之后**必须有**这一页。
///
/// MIT / Apache-2.0 都要求「在分发物中包含版权声明与许可声明」，
/// 往 App 里塞一个第三方库却不给声明，是不合规的。这里把实际用到的都列清楚。
struct LicensesView: View {
    private struct Entry: Identifiable {
        let id = UUID()
        let name: String
        let license: String
        let holder: String
        let url: String
        let role: String
    }

    private let entries: [Entry] = [
        Entry(name: "Kingfisher",
              license: "MIT",
              holder: "Copyright © 2019 Wei Wang",
              url: "https://github.com/onevcat/Kingfisher",
              role: "封面图片下载与缓存（内存 + 磁盘双层、在途去重、离屏降优先级）"),
        Entry(name: "Kotlin / Kotlin Multiplatform",
              license: "Apache-2.0",
              holder: "Copyright © JetBrains s.r.o.",
              url: "https://github.com/JetBrains/kotlin",
              role: "引擎跨平台运行时（shared.framework）"),
        Entry(name: "kotlinx.coroutines",
              license: "Apache-2.0",
              holder: "Copyright © JetBrains s.r.o.",
              url: "https://github.com/Kotlin/kotlinx.coroutines",
              role: "引擎并发与互斥"),
        Entry(name: "kotlinx.serialization",
              license: "Apache-2.0",
              holder: "Copyright © JetBrains s.r.o.",
              url: "https://github.com/Kotlin/kotlinx.serialization",
              role: "接口 JSON 解析"),
        Entry(name: "atomicfu",
              license: "Apache-2.0",
              holder: "Copyright © JetBrains s.r.o.",
              url: "https://github.com/Kotlin/kotlinx.atomicfu",
              role: "引擎原子计数"),
        Entry(name: "Ktor Client",
              license: "Apache-2.0",
              holder: "Copyright © JetBrains s.r.o.",
              url: "https://github.com/ktorio/ktor",
              role: "引擎 HTTP 客户端（Darwin 引擎走系统网络栈）")
    ]

    var body: some View {
        List {
            Section {
                ForEach(entries) { e in
                    VStack(alignment: .leading, spacing: DS.Space.s) {
                        HStack(spacing: DS.Space.s) {
                            Text(e.name)
                                .font(DS.Font.body)
                                .foregroundStyle(DS.Palette.onSurface)
                            Text(e.license)
                                .font(DS.Font.caption)
                                .foregroundStyle(DS.Palette.primaryContainer)
                        }
                        Text(e.role)
                            .font(DS.Font.caption)
                            .foregroundStyle(DS.Palette.onSurfaceVariant)
                        Text(e.holder)
                            .font(DS.Font.caption)
                            .foregroundStyle(DS.Palette.onSurfaceVariant)
                        if let u = URL(string: e.url) {
                            Link(e.url, destination: u)
                                .font(DS.Font.caption)
                                .foregroundStyle(DS.Palette.primary)
                        }
                    }
                    .padding(.vertical, DS.Space.xs)
                }
            } header: {
                Text("第三方组件").font(DS.Font.caption)
            } footer: {
                Text("以上组件均按其各自许可协议分发；完整协议原文见各组件的代码仓库。")
                    .font(DS.Font.caption)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
            }

            Section {
                Text("本 App 的界面、引擎编排、播放管线与数据模型为自有实现；仅在上表列出的范围内使用第三方组件。")
                    .font(DS.Font.caption)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
            } header: {
                Text("说明").font(DS.Font.caption)
            }
        }
        .listStyle(.insetGrouped)
        .modifier(MiniBarSpacerModifier())
        .navigationTitle("开源许可")
        .navigationBarTitleDisplayMode(.inline)
    }
}
