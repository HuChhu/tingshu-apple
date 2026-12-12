import Foundation

/// 官方脉冲响应（08 深沉抒情 / 13 环绕立体声 / 14 山谷混响）。
/// 文件是 32-bit 小端浮点、44.1kHz、已按 RMS 归一化。
/// 引擎拿裸指针用；这里保留 Data 强引用，保证渲染期间内存不被回收。
enum IRStore {
    struct Loaded {
        let coefs: UnsafeMutablePointer<Float>
        let taps: Int
    }

    /// 已加载的 IR 常驻内存（每份 ≤16KB），切换音效时复用，不重复读盘。
    private static var cache: [String: Loaded] = [:]
    private static var keepAlive: [String: Data] = [:]

    static func load(id: String) -> Loaded? {
        if let hit = cache[id] { return hit }
        guard let url = Bundle.main.url(forResource: "ir_" + id, withExtension: "f32") else { return nil }
        guard let data = try? Data(contentsOf: url) else { return nil }
        let taps = data.count / 4
        guard taps > 0, taps <= 4096 else { return nil }
        let ptr = UnsafeMutablePointer<Float>.allocate(capacity: taps)
        _ = data.withUnsafeBytes { raw in
            ptr.initialize(from: raw.bindMemory(to: Float.self).baseAddress!, count: taps)
        }
        let loaded = Loaded(coefs: ptr, taps: taps)
        cache[id] = loaded
        keepAlive[id] = data
        return loaded
    }
}
