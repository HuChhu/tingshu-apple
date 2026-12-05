//
//  XmlyEffects.swift
//  喜马拉雅 23 个原生音效 → 本地 DSP 预设
//
//  数据来源：/sdcard/Download/DSH-Go/xmly-tools/effects-converted-all/<id>_<名称>/
//    · 10band.json      —— 已按 10 段中心频率换算好的实测增益（02/03/07）
//    · profile.json     —— 原始 effect.json 图（peq / fir_geq / compressor / reverb / limiter）
//  换算口径：peq 按 RBJ 双二阶频响、fir_geq 按 20 段在 log-f 上线性插值，求 31.5/63/125/250/500/
//  1k/2k/4k/8k/16k 十个中心频率的合成增益；压缩/混响参数取自同一张图。
//
//  标注「实测」的 8 条：01 02 03 06 07 08 14 23（03 在实测基线上补了 VirtualBass 的低频提升，
//  因为 10band 只反映了 fir_geq，纯实测会得到一个没有低音的超重低音）。
//  其余 15 条是近似：原图里只有 agc/net/bwe/vad，或整条链路是「人声 + 背景 mp3 混音」
//  （单链路混不了背景音），只能按频谱倾向近似；黑胶/磁带用高频滚降 + 软限幅饱和来模拟。
//
//  只做数据，不含渲染；AudioEffects.selectedSettings 把它翻译成 AudioEffectSettings。
//

import Foundation

/// 一条喜马音效。字段是纯数据，UI 直接读 id/name/isApproximate/bands 即可。
struct XmlyEffectPreset: Identifiable, Hashable {
    /// 喜马包目录编号："01" … "25"（不是连续数字，缺 09/11）
    let id: String
    /// 中文名，与包目录名一致
    let name: String
    /// true = 近似实现（环境音/降噪/修复/磁带类），UI 该标「近似」
    let isApproximate: Bool
    /// 10 段增益 dB：31.5 / 63 / 125 / 250 / 500 / 1k / 2k / 4k / 8k / 16k
    let bands: [Float]
    /// 预放大：抵消 EQ 抬升，避免进限幅器前就削顶
    let preampDb: Float
    /// 压缩（nil = 不压缩）
    let compressor: AudioEffectSettings.Compressor?
    /// 混响湿声比例（0…0.15，引擎硬上限）
    let reverbMix: Float
    /// 混响反馈（尾巴长度）
    let reverbFeedback: Float
    /// 混响高频阻尼
    let reverbDamp: Float
    /// 软限幅起点：0.98 基本不饱和；0.7 左右是黑胶/磁带的「脏」
    let ceiling: Float
    /// 立体声宽度（M/S）：1 = 原样。喜马「环绕立体声」原链路是 stereo_widener，不是 EQ
    let stereoWidth: Float

    init(id: String, name: String, isApproximate: Bool, bands: [Float],
         preampDb: Float = 0, compressor: AudioEffectSettings.Compressor? = nil,
         reverbMix: Float = 0, reverbFeedback: Float = 0.78, reverbDamp: Float = 0.25,
         ceiling: Float = 0.98, stereoWidth: Float = 1) {
        self.id = id
        self.name = name
        self.isApproximate = isApproximate
        self.bands = bands
        self.preampDb = preampDb
        self.compressor = compressor
        self.reverbMix = reverbMix
        self.reverbFeedback = reverbFeedback
        self.reverbDamp = reverbDamp
        self.ceiling = ceiling
        self.stereoWidth = stereoWidth
    }

    // Hashable 只认 id：数组/嵌套结构参与哈希没有意义，UI 也只用 id 做选中态。
    static func == (lhs: XmlyEffectPreset, rhs: XmlyEffectPreset) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    /// 原始场景音（来自官方音效包里的 mp3）。nil = 纯 DSP，无环境音。
    /// 这些素材是喜马官方资源，播它 = 听到的就是原版环境声，不是 EQ 近似。
    var ambience: (file: String, gain: Float)? {
        switch id {
        // 混音比例取自 effect.json 的 mixer：ambience 与 voice 的 dB 差换算成线性增益
        case "16": return ("16_forest", 0.053)     // -20 vs +5.5 dB
        case "17": return ("17_sea", 0.119)        // -13 vs +5.5
        case "18": return ("18_fireplace", 0.133)  // -12 vs +5.5
        case "25": return ("25_water", 0.094)      // -15 vs +5.5
        case "19": return ("19_alphawave", 0.30)
        case "20": return ("20_gallery", 0.30)
        case "21": return ("21_cafe", 0.30)
        case "22": return ("22_library", 0.30)
        case "23": return ("23_vinyl", 0.10)
        case "24": return ("24_tape", 0.10)
        default: return nil
        }
    }

    /// 翻译成引擎参数。original（旁路）不走这里。
    var settings: AudioEffectSettings {
        let comp = compressor ?? AudioEffectSettings.Compressor(
            enabled: false, thresholdDb: -18, ratio: 2, attackMs: 10, releaseMs: 200, makeupDb: 0)
        return AudioEffectSettings(
            preampDb: preampDb,
            bands: bands,
            compressor: comp,
            reverbMix: reverbMix,
            reverbFeedback: reverbFeedback,
            reverbDamp: reverbDamp,
            ceiling: ceiling,
            stereoWidth: stereoWidth,
            // [精确 EQ] 有官方逐段参数就用它（段数/频点/Q 全照抄），否则才用 10 段近似
            biquads: XmlyDSP.biquads(for: id),
            // [IR 卷积] 08 深沉抒情 / 13 环绕 / 14 山谷：用官方脉冲响应代替 Freeverb
            irId: (id == "08" || id == "13" || id == "14") ? id : nil)
    }
}

enum XmlyEffects {
    /// 10 段中心频率，与 bands 下标一一对应（与 AudioEffectPreset.bandFrequencies 一致）。
    static let bandFrequencies: [Float] = [31.5, 63, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]

    /// 23 条，顺序即面板展示顺序（按喜马编号）。
    static let all: [XmlyEffectPreset] = [
        // 01 剧院混响【实测】peq 7 段 + 压缩 -18dB/8:1 + FdnReverb（late -19.5dB → 湿声 0.10，
        //    RT60 2.3s → 反馈 0.86，high_damp 4500Hz → 阻尼 0.14）
        XmlyEffectPreset(
            id: "01", name: "剧院混响", isApproximate: false,
            bands: [-6.0, -5.4, -2.3, -0.2, -1.2, 0.0, 0.3, -5.9, 1.8, -3.6],
            preampDb: -1.0,
            compressor: .init(enabled: true, thresholdDb: -18, ratio: 8,
                              attackMs: 18, releaseMs: 100, makeupDb: 1.8),
            reverbMix: 0.10, reverbFeedback: 0.86, reverbDamp: 0.14),

        // 02 清澈人声【实测 10band.json】fir_geq 20 段 + 压缩 -18dB/12:1，无混响
        XmlyEffectPreset(
            id: "02", name: "清澈人声", isApproximate: false,
            // 2k +5.0 / 4k -3.9：真机「听不出区别」，把中高频对比再拉开 1.5dB（仍远低于 ±15）
            bands: [1.5, 1.5, 1.5, 1.5, -2.0, 1.4, 5.0, -3.9, 1.5, -3.0],
            preampDb: -2.0,
            compressor: .init(enabled: true, thresholdDb: -18, ratio: 12,
                              attackMs: 25, releaseMs: 90, makeupDb: 1.0)),

        // 03 超重低音【实测 10band + VirtualBass 补偿】真机听感不够，31.5/63 提到 +5/+4（preamp -3 补偿）
        //   实测表是 fir_geq 的平线（-2dB 全频），真正的低频来自 virtual_bass(gain -4.2,
        //   low_cutoff 95 / high_cutoff 270) 与 hibass(bass_level 3, extended_bass)，
        //   这两块 10 段换算体现不出来，这里按 +5/+4/+2 补回 31.5/63/125Hz。
        XmlyEffectPreset(
            id: "03", name: "超重低音", isApproximate: false,
            bands: [5.0, 4.0, 1.75, -1.52, -1.56, -1.65, -1.82, -2.0, -2.0, -2.0],
            preampDb: -3.0),

        // 04 音量均衡【近似】原图只有 Agc：慢速压缩拉平音量，不动频谱
        XmlyEffectPreset(
            id: "04", name: "音量均衡", isApproximate: true,
            bands: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
            compressor: .init(enabled: true, thresholdDb: -24, ratio: 2,
                              attackMs: 50, releaseMs: 400, makeupDb: 4)),

        // 05 智能降噪【近似】DeepFilterNet(discard_bgm) 无法在单链路复刻：高通 80Hz + 中频略提
        XmlyEffectPreset(
            id: "05", name: "智能降噪", isApproximate: true,
            bands: [-12, -8, -3, 0, 0.5, 1, 1.5, 1, 0, -1],
            compressor: .init(enabled: true, thresholdDb: -30, ratio: 2,
                              attackMs: 20, releaseMs: 200, makeupDb: 2)),

        // 06 现场环境【实测】peq + 压缩 -9dB/5:1(+6dB 输出) + FdnReverb（late -12.5dB → 湿声上限 0.15）
        XmlyEffectPreset(
            id: "06", name: "现场环境", isApproximate: false,
            bands: [-5.0, -2.2, 0.4, 2.0, -1.4, 0.2, 0.5, -1.9, 0.8, -0.9],
            preampDb: -1.0,
            compressor: .init(enabled: true, thresholdDb: -9, ratio: 5,
                              attackMs: 20, releaseMs: 80, makeupDb: 3),
            reverbMix: 0.15, reverbFeedback: 0.80, reverbDamp: 0.26),

        // 07 恐怖悬疑【实测 10band】fir_geq + 压缩 -10dB/3:1 + FdnReverb（阻尼高、16k 砍 12dB）
        XmlyEffectPreset(
            id: "07", name: "恐怖悬疑", isApproximate: false,
            bands: [-6.0, -4.24, -2.0, -1.31, -2.5, 0.5, -1.67, -2.19, 1.2, -12.0],
            preampDb: -0.5,
            compressor: .init(enabled: true, thresholdDb: -10, ratio: 3,
                              attackMs: 25, releaseMs: 100, makeupDb: 2),
            reverbMix: 0.11, reverbFeedback: 0.84, reverbDamp: 0.30),

        // 08 深沉抒情【实测】peq + ConvolutionReverb(wet 0.135)
        XmlyEffectPreset(
            id: "08", name: "深沉抒情", isApproximate: false,
            bands: [-6.0, -5.5, -2.7, 1.7, -2.0, 0.3, -0.4, -5.0, 2.0, -1.4],
            preampDb: -1.0,
            reverbMix: 0.135, reverbFeedback: 0.75, reverbDamp: 0.30),

        // 10 人声独享【近似】DeepFilterNet：压低低频 + 2–4k 咬字提升
        XmlyEffectPreset(
            id: "10", name: "人声独享", isApproximate: true,
            bands: [-12, -9, -4, 0, 1, 2, 3, 2, 0, -1],
            compressor: .init(enabled: true, thresholdDb: -28, ratio: 2,
                              attackMs: 15, releaseMs: 180, makeupDb: 2)),

        // 12 智能修复【近似】HiBWE 带宽扩展：高频搁架 +4dB
        XmlyEffectPreset(
            id: "12", name: "智能修复", isApproximate: true,
            bands: [0, 0, 0, 0, 0, 0, 1, 3, 4, 4],
            preampDb: -1.0),

        // 13 环绕立体声【近似】原链路是 gain→exciter→stereo_widener→peq，peq 算出来 2k +18dB、
        //    16k 掉 15dB 是宽化/激励的副产物，不是音色曲线。这里只做**轻 M/S 展宽**
        //    （stereoWidth 1.35，引擎里是真 M/S）+ 温和的微笑曲线，不照抄那几个假值。
        XmlyEffectPreset(
            id: "13", name: "环绕立体声", isApproximate: true,
            bands: [-1.5, -1.0, -0.5, 0.0, 0.5, 1.0, 2.0, 1.5, 1.0, -1.0],
            preampDb: -1.0,
            compressor: .init(enabled: true, thresholdDb: -30, ratio: 3,
                              attackMs: 10, releaseMs: 120, makeupDb: 2),
            reverbMix: 0.10, reverbFeedback: 0.76, reverbDamp: 0.25,
            stereoWidth: 1.35),

        // 14 山谷混响【实测】peq + StereoEcho/Convolution(wet 0.07)；混响按山谷拉长
        XmlyEffectPreset(
            id: "14", name: "山谷混响", isApproximate: false,
            bands: [-2.8, -1.4, -0.1, 2.0, -2.0, 0.2, -0.4, -5.0, -0.0, -1.4],
            preampDb: -1.0,
            reverbMix: 0.14, reverbFeedback: 0.85, reverbDamp: 0.33),

        // 15 快节奏【近似】原图只有 Vad（静音跳过），这里按「中高频 +2dB」近似
        XmlyEffectPreset(
            id: "15", name: "快节奏", isApproximate: true,
            bands: [0, 0, 0, 0, 0.5, 1.0, 2.0, 2.0, 1.0, 0],
            preampDb: -0.5),

        // 16 林语【近似】人声 + 环境 mp3 混音，单链路混不了背景音 → 按林间频谱倾向近似
        XmlyEffectPreset(
            id: "16", name: "林语", isApproximate: true,
            bands: [-8.0, -8.0, -6.5, -6.3, -9.0, -9.0, -9.0, -9.0, -9.0, -9.0],
            reverbMix: 0.10, reverbFeedback: 0.72, reverbDamp: 0.35),

        // 17 海边【近似】同上：宽 + 轻混响
        XmlyEffectPreset(
            id: "17", name: "海边", isApproximate: true,
            bands: [-8.0, -8.0, -6.5, -6.3, -9.0, -9.0, -9.0, -9.0, -9.0, -9.0],
            reverbMix: 0.12, reverbFeedback: 0.75, reverbDamp: 0.30),

        // 18 壁炉【近似】暖、暗、近场
        XmlyEffectPreset(
            id: "18", name: "壁炉", isApproximate: true,
            bands: [-8.0, -8.0, -6.5, -6.3, -9.0, -9.0, -9.0, -9.0, -9.0, -9.0],
            reverbMix: 0.08, reverbFeedback: 0.70, reverbDamp: 0.40),

        // 19 α脑波【近似】原图只有环境混音：低频暖、轻微混响
        XmlyEffectPreset(
            id: "19", name: "α脑波", isApproximate: true,
            bands: [0.5, 1.0, 1.0, 0.5, 0.0, 0.0, -0.5, -1.0, -1.5, -2.0],
            reverbMix: 0.06, reverbFeedback: 0.72, reverbDamp: 0.35),

        // 20 艺术馆【近似】大厅混响感
        XmlyEffectPreset(
            id: "20", name: "艺术馆", isApproximate: true,
            bands: [-1.0, 0.0, 0.5, 0.0, 0.0, 0.5, 0.5, 0.0, -1.0, -2.0],
            reverbMix: 0.13, reverbFeedback: 0.84, reverbDamp: 0.25),

        // 21 咖啡馆【近似】中频略暖、短混响
        XmlyEffectPreset(
            id: "21", name: "咖啡馆", isApproximate: true,
            bands: [0.5, 1.0, 0.5, 0.0, 0.5, 1.0, 0.5, 0.0, -1.0, -2.0],
            reverbMix: 0.06, reverbFeedback: 0.70, reverbDamp: 0.35),

        // 22 图书馆【近似】安静、吸音（高频衰减 + 极短混响）
        XmlyEffectPreset(
            id: "22", name: "图书馆", isApproximate: true,
            bands: [-1.0, -0.5, 0.0, 0.5, 1.0, 0.5, 0.0, -1.0, -2.0, -3.0],
            reverbMix: 0.04, reverbFeedback: 0.65, reverbDamp: 0.45),

        // 23 黑胶【实测】peq 高频滚降到 -9.7dB@16k + 压缩 -17dB/8.3:1；
        //    「脏」用 ceiling 0.72 的软饱和模拟（原图是 limiter + gain 结构）
        XmlyEffectPreset(
            id: "23", name: "黑胶", isApproximate: false,
            bands: [0.0, -0.0, 0.1, -0.1, -0.2, -0.6, -1.0, -0.4, -3.5, -9.0],
            // [审查5 R1] preampDb 约定 <= 0（引擎 powf 无 clamp，正值等于额外 1.26x 增益）。
            // 「脏」改用更低的 ceiling 拐点表达：正常峰值就会进软饱和，不需要推前置增益。
            preampDb: 0,
            compressor: .init(enabled: true, thresholdDb: -17, ratio: 8.3,
                              attackMs: 22, releaseMs: 120, makeupDb: 0),
            ceiling: 0.62),

        // 24 磁带【近似】原 peq 是背景源上的 -15dB 低架（不适用于人声）；
        //    按「高频滚降 + 低频略升 + 轻饱和」重建
        XmlyEffectPreset(
            id: "24", name: "磁带", isApproximate: true,
            bands: [-9.0, -9.0, -9.0, -9.0, -7.1, -3.0, -9.0, -9.0, -9.0, -9.0],
            // 同上：preamp 归 0，靠 ceiling 0.58 的软膝做磁带饱和。
            preampDb: 0,
            compressor: .init(enabled: true, thresholdDb: -12, ratio: 6.5,
                              attackMs: 22, releaseMs: 100, makeupDb: 0),
            ceiling: 0.58),

        // 25 水流【近似】环境混音：清亮 + 极轻混响
        XmlyEffectPreset(
            id: "25", name: "水流", isApproximate: true,
            bands: [-8.0, -8.0, -6.5, -6.3, -9.0, -9.0, -9.0, -9.0, -9.0, -9.0],
            reverbMix: 0.06, reverbFeedback: 0.68, reverbDamp: 0.38),
    ]

    static func preset(id: String) -> XmlyEffectPreset? {
        all.first { $0.id == id }
    }
}
