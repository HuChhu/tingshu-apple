import Foundation

/// 官方音效的精确 DSP 参数（从 23 个 effect.json 导出，打进包里）。
/// 有它就用逐段 biquad（频点/增益/Q 与官方一致），没有才回落到手写的 10 段近似。
enum XmlyDSP {
    private struct Band: Decodable {
        let type: String?
        let f0: Float?
        let gain: Float?
        let q: Float?
    }
    private struct Effect: Decodable {
        let bands: [Band]?
    }
    private struct Payload: Decodable {
        let effects: [String: Effect]?
    }

    private static let payload: Payload? = {
        guard let url = Bundle.main.url(forResource: "XmlyDSP", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Payload.self, from: data)
    }()

    /// 某音效的官方逐段滤波器；nil = 没导出过（回落 10 段近似）。
    static func biquads(for id: String) -> [AudioEffectSettings.BiquadSpec]? {
        guard let bands = payload?.effects?[id]?.bands, !bands.isEmpty else { return nil }
        let out: [AudioEffectSettings.BiquadSpec] = bands.compactMap { b in
            guard let f0 = b.f0, let g = b.gain else { return nil }
            return AudioEffectSettings.BiquadSpec(
                type: b.type ?? "peak_type1",
                f0: f0,
                gainDb: g,
                q: b.q ?? 1.0)
        }
        return out.isEmpty ? nil : out
    }

    /// 某个音效有没有官方参数（UI 可据此把「近似」改成「官方参数」）。
    static func hasExact(_ id: String) -> Bool { biquads(for: id) != nil }
}
