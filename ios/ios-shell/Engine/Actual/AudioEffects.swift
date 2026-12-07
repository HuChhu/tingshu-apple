//
//  AudioEffects.swift
//  听书 · 音效链（MTAudioProcessingTap 真 DSP）
//
//  链路：preamp → 10 段 peaking EQ → 前馈压缩 / 软限幅 → 轻混响（comb + allpass）
//  挂载点：AVPlayerItem.audioMix，见 Player.beginPlayback / detachItem。
//
//  设计约束（实现按这些约束写，改之前先看）：
//  1. 默认「原声」= 完全不建链：不创建 tap、不设置 audioMix，音频路径与改造前一致。
//  2. 渲染回调 audioDSPTapProcess 里只做算术和裸指针读写：
//     不分配内存、不加锁、不调 CrashLog、不用 Swift 数组/字典/字符串、不碰 ARC 对象。
//     所有系数、状态、延时线在 prepare 之前就分配好，渲染时只覆盖写。
//  3. 采样率 / 声道数在 prepare 里变化：系数按新采样率重算；延时线按容量钳制（超出就缩短，
//     不重新 malloc，保证回调里永远没有分配）。
//  4. 换 item：Player.detachItem 先摘 audioMix，再挂新 item。
//
//  ── 预设参数表（dB，31.5 / 63 / 125 / 250 / 500 / 1k / 2k / 4k / 8k / 16k）──
//  原声  旁路（不建链）
//  低音  pre -2.5  EQ -1.0  5.5  5.0  3.5  1.0  0.0  0.0 -0.5 -1.0 -1.5   压缩 -20dB 2.5:1 补偿+1.5  混响 0
//  清澈  pre -1.5  EQ -2.0 -1.5 -1.0  0.0  0.5  1.5  2.5  3.0  2.5  1.5   压缩 -16dB 2.0:1 补偿 0.0  混响 0
//  人声  pre -1.0  EQ -3.0 -3.5 -2.5 -0.5  1.5  3.0  4.0  3.0  0.0 -1.5   压缩 -18dB 3.0:1 补偿+1.0  混响 0
//  影院  pre -2.0  EQ  3.5  3.0  1.5 -1.0  0.0  0.5  1.5  2.5  1.5  0.0   压缩 -20dB 2.5:1 补偿+1.0  混响 12%
//  夜间  pre -1.0  EQ -4.0 -4.5 -3.0 -1.0  0.0  1.5  3.0  2.0  0.0 -2.0   压缩 -32dB 4.0:1 补偿+9.0  混响 0
//
//  未做：人声分离 / 降噪 / 空间音频（需要 ML 模型或独立 AVAudioEngine 重采样，
//  与本链「零分配、纯算术」的前提冲突，留给独立任务）。
//

import Foundation
import AVFoundation
import AudioToolbox
import MediaToolbox

// MARK: - 预设

/// 音效预设。original 是默认值，并且是唯一不建链的一档。
enum AudioEffectPreset: String, CaseIterable, Identifiable {
    case original
    case bass
    case clear
    case vocal
    case cinema
    case night

    var id: String { rawValue }

    var title: String {
        switch self {
        case .original: return "原声"
        case .bass: return "低音"
        case .clear: return "清澈"
        case .vocal: return "人声"
        case .cinema: return "影院"
        case .night: return "夜间"
        }
    }

    var detail: String {
        switch self {
        case .original: return "关闭音效链，不占用任何处理开销"
        case .bass: return "抬 31.5–250Hz，削一点齿音"
        case .clear: return "削低频、提 2–8kHz，细节更透"
        case .vocal: return "压 125–250Hz，抬 2–4kHz，咬字更清"
        case .cinema: return "宽低频 + 12% 轻混响，有空间感"
        case .night: return "强压缩拉平音量，小音量也听得清"
        }
    }

    /// 旁路档：不创建 tap。写判断的地方一律用它，不要比 rawValue。
    var isBypass: Bool { self == .original }

    /// EQ 中心频率，与 AudioEffectSettings.bands 下标一一对应。
    static let bandFrequencies: [Float] = [31.5, 63, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]

    var settings: AudioEffectSettings {
        switch self {
        case .original:
            return .bypass
        case .bass:
            return AudioEffectSettings(
                preampDb: -2.5,
                bands: [-1.0, 5.5, 5.0, 3.5, 1.0, 0.0, 0.0, -0.5, -1.0, -1.5],
                compressor: .init(enabled: true, thresholdDb: -20, ratio: 2.5,
                                  attackMs: 20, releaseMs: 250, makeupDb: 1.5),
                reverbMix: 0)
        case .clear:
            return AudioEffectSettings(
                preampDb: -1.5,
                bands: [-2.0, -1.5, -1.0, 0.0, 0.5, 1.5, 2.5, 3.0, 2.5, 1.5],
                compressor: .init(enabled: true, thresholdDb: -16, ratio: 2.0,
                                  attackMs: 10, releaseMs: 150, makeupDb: 0),
                reverbMix: 0)
        case .vocal:
            return AudioEffectSettings(
                preampDb: -1.0,
                bands: [-3.0, -3.5, -2.5, -0.5, 1.5, 3.0, 4.0, 3.0, 0.0, -1.5],
                compressor: .init(enabled: true, thresholdDb: -18, ratio: 3.0,
                                  attackMs: 8, releaseMs: 120, makeupDb: 1.0),
                reverbMix: 0)
        case .cinema:
            return AudioEffectSettings(
                preampDb: -2.0,
                bands: [3.5, 3.0, 1.5, -1.0, 0.0, 0.5, 1.5, 2.5, 1.5, 0.0],
                compressor: .init(enabled: true, thresholdDb: -20, ratio: 2.5,
                                  attackMs: 25, releaseMs: 300, makeupDb: 1.0),
                reverbMix: 0.12)
        case .night:
            return AudioEffectSettings(
                preampDb: -1.0,
                bands: [-4.0, -4.5, -3.0, -1.0, 0.0, 1.5, 3.0, 2.0, 0.0, -2.0],
                compressor: .init(enabled: true, thresholdDb: -32, ratio: 4.0,
                                  attackMs: 5, releaseMs: 200, makeupDb: 9.0),
                reverbMix: 0)
        }
    }
}

/// 一条音效链的全部可调参数。只在建链 / prepare 时读，渲染路径不碰 Swift 集合。
struct AudioEffectSettings {
    struct Compressor {
        var enabled: Bool
        var thresholdDb: Float
        var ratio: Float
        var attackMs: Float
        var releaseMs: Float
        var makeupDb: Float
    }

    var preampDb: Float
    var bands: [Float]
    var compressor: Compressor
    /// 湿声比例，硬上限 15%（听书要清晰度，混响只是「影院」的一点空间感）
    var reverbMix: Float
    /// comb 反馈，越大尾巴越长；0.6 ... 0.85
    var reverbFeedback: Float
    /// 混响高频阻尼（0.05 亮 ... 0.6 暗）；喜马各音效的 high_damp_freq 映射到这里
    var reverbDamp: Float
    /// 软限幅起始点：0.98 = 只在爆音边缘削一下；0.7 左右 = 明显饱和（黑胶/磁带）
    var ceiling: Float
    /// 立体声宽度（M/S）：1 = 原样，1.3 左右 = 明显展宽（喜马「环绕立体声」）
    var stereoWidth: Float
    /// [精确 EQ] 官方逐段滤波器；非空时优先于上面的 10 段近似。
    /// 参数原样来自 effect.json（type/f0/gain/q），系数按实际采样率现算。
    var biquads: [BiquadSpec]?
    /// [IR 卷积] 该音效要加载的 IR 文件名（08/13/14），nil = 不用 IR
    var irId: String?

    /// 一段滤波器的原始参数（RBJ 设计用）
    struct BiquadSpec {
        let type: String     // peak_type1 / low_shelf_type2 / high_shelf_type2
        let f0: Float
        let gainDb: Float
        let q: Float
    }

    /// [S2] IR 卷积在实时线程用多少 taps：默认 2048（CPU 友好），
    /// 「音效质量=高」时提到 4096（ir_08/ir_14 原文件就是 4096，尾巴恢复完整，CPU 翻倍）。
    var irTapLimit: Int = 2048

    init(preampDb: Float, bands: [Float], compressor: Compressor,
         reverbMix: Float, reverbFeedback: Float = 0.78,
         reverbDamp: Float = 0.25, ceiling: Float = 0.98,
         stereoWidth: Float = 1, biquads: [BiquadSpec]? = nil, irId: String? = nil) {
        self.preampDb = preampDb
        self.bands = bands
        self.compressor = compressor
        self.reverbMix = reverbMix
        self.reverbFeedback = reverbFeedback
        self.reverbDamp = reverbDamp
        self.ceiling = ceiling
        self.stereoWidth = stereoWidth
        self.biquads = biquads
        self.irId = irId
    }

    static let bypass = AudioEffectSettings(
        preampDb: 0,
        bands: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
        compressor: .init(enabled: false, thresholdDb: -18, ratio: 2,
                          attackMs: 10, releaseMs: 200, makeupDb: 0),
        reverbMix: 0)
}

// MARK: - 渲染态（纯 POD，回调里只碰它的裸指针）

/// 渲染回调看到的全部状态。字段全是 Float / Int32 / 裸指针：没有 ARC、没有集合。
/// 只在 prepare / 建链时写；process 里只读标量 + 读写它指向的缓冲区。
struct AudioDSPState {
    var sampleRate: Float = 44100
    var channels: Int32 = 2
    var channelStride: Int32 = 2
    var interleaved: Int32 = 0
    /// 0 = Float32，1 = Int16
    var sampleKind: Int32 = 0
    /// 1 = 只透传（格式不支持 / 声道超限 / 尚未 prepare）
    var bypass: Int32 = 1
    /// finalize 置 1：之后即使还被调用也不处理
    var retired: Int32 = 0

    var preamp: Float = 1
    var makeup: Float = 1
    var ceiling: Float = 0.98
    var dryGain: Float = 1
    var wetGain: Float = 0
    /// 立体声宽度（M/S）：1 = 原样；>1 展宽（喜马「环绕立体声」）
    var width: Float = 1
    var widthOn: Int32 = 0

    var bandCount: Int32 = 0
    var activeBandCount: Int32 = 0
    var coeffs: UnsafeMutablePointer<Float>? = nil
    var eqState: UnsafeMutablePointer<Float>? = nil
    var bandIndex: UnsafeMutablePointer<Int32>? = nil

    var compressorOn: Int32 = 0
    var compThreshold: Float = 0.125
    var compAttack: Float = 0.001
    var compRelease: Float = 0.0001
    var env: UnsafeMutablePointer<Float>? = nil
    var grTable: UnsafeMutablePointer<Float>? = nil
    var grTableSize: Int32 = 0
    var grTableMax: Float = 16

    // [IR 卷积] 非空时用真实脉冲响应做时域 FIR（官方 IR 已归一化），代替 Freeverb
    var irTaps: Int32 = 0
    var irCoefs: UnsafeMutablePointer<Float>? = nil
    var irHistory: UnsafeMutablePointer<Float>? = nil   // 每声道环形缓冲
    var irPos: UnsafeMutablePointer<Int32>? = nil

    var reverbOn: Int32 = 0
    var combCount: Int32 = 4
    var apCount: Int32 = 2
    var combCapacity: Int32 = 0
    var apCapacity: Int32 = 0
    var combBuf: UnsafeMutablePointer<Float>? = nil
    var combLen: UnsafeMutablePointer<Int32>? = nil
    var combIdx: UnsafeMutablePointer<Int32>? = nil
    var combStore: UnsafeMutablePointer<Float>? = nil
    var apBuf: UnsafeMutablePointer<Float>? = nil
    var apLen: UnsafeMutablePointer<Int32>? = nil
    var apIdx: UnsafeMutablePointer<Int32>? = nil
    var reverbFeedback: Float = 0.78
    var reverbDamp: Float = 0.25
    var combGain: Float = 0.25
    var apFeedback: Float = 0.5
    /// 上一批音频的结束时间（毫秒）：tap 没有 discontinuity 标志，
    /// 用「本批起点 vs 上批终点」的跳变判断 seek/切集。
    var expectedEndMs: Float = -1
    /// 已处理的采样数与批次数（单写者 = 音频线程，主线程只读，用于自证 DSP 真的在跑）
    var processedSamples: Int64 = 0
    var processedBuffers: Int64 = 0
    /// 输入侧峰值（|x| 的最大值，0…1+），给诊断用
    var peakAbs: Float = 0
}

// MARK: - 单声道原语（全部 inline，回调里没有额外跳转）

@inline(__always)
private func dspEQ(_ s: UnsafeMutablePointer<AudioDSPState>, _ ch: Int32, _ input: Float) -> Float {
    let count = Int(s.pointee.activeBandCount)
    if count == 0 { return input }
    let stride = Int(s.pointee.channelStride)
    guard let coeffs = s.pointee.coeffs, let states = s.pointee.eqState,
          let index = s.pointee.bandIndex else { return input }
    var y = input
    var i = 0
    while i < count {
        let level = Int(index[i]) * stride + Int(ch)
        let c = level * 5
        let z = level * 2
        let out = coeffs[c] * y + states[z]
        states[z] = coeffs[c + 1] * y - coeffs[c + 3] * out + states[z + 1]
        states[z + 1] = coeffs[c + 2] * y - coeffs[c + 4] * out
        y = out
        i += 1
    }
    return y
}

@inline(__always)
private func dspCompress(_ s: UnsafeMutablePointer<AudioDSPState>, _ ch: Int32, _ input: Float) -> Float {
    guard let env = s.pointee.env, let table = s.pointee.grTable else { return input }
    let sl = Int(ch)
    let a = input < 0 ? -input : input
    var e = env[sl]
    let k = a > e ? s.pointee.compAttack : s.pointee.compRelease
    e += (a - e) * k
    if e < 0 { e = 0 }
    env[sl] = e

    let th = s.pointee.compThreshold
    var gain: Float = 1
    if th > 0 && e > th {
        let maxOver = s.pointee.grTableMax
        var over = e / th
        if over > maxOver { over = maxOver }
        let size = s.pointee.grTableSize
        if size > 1 {
            let pos = (over - 1) * (Float(size - 1) / (maxOver - 1))
            let i0 = Int(pos)
            let frac = pos - Float(i0)
            let i1 = i0 + 1 < Int(size) ? i0 + 1 : i0
            gain = table[i0] + (table[i1] - table[i0]) * frac
        }
    }
    return input * gain * s.pointee.makeup
}

/// 软限幅：低于 ceiling 完全不动，超过后按有理式渐近到 1.0，永不硬截断（不产生方波谐波）。
@inline(__always)
private func dspLimit(_ ceiling: Float, _ x: Float) -> Float {
    let a = x < 0 ? -x : x
    if a <= ceiling { return x }
    let span = 1 - ceiling
    if span <= 0.0001 { return x < 0 ? -1 : 1 }
    let t = (a - ceiling) / span
    let y = ceiling + span * (t / (1 + t))
    return x < 0 ? -y : y
}

@inline(__always)
private func dspReverb(_ s: UnsafeMutablePointer<AudioDSPState>, _ ch: Int32, _ input: Float) -> Float {
    // [IR 卷积] 有官方 IR 时用它：y[n] = Σ h[k]·x[n-k]，环形缓冲存历史
    if let coefs = s.pointee.irCoefs, let hist = s.pointee.irHistory, let pos = s.pointee.irPos,
       s.pointee.irTaps > 0 {
        let N = Int(s.pointee.irTaps)
        let stride = Int(s.pointee.channelStride)
        let base = Int(ch) * N
        var p = Int(pos[Int(ch)])
        hist[base + p] = input
        var acc: Float = 0
        var k = 0
        while k < N {
            let j = p - k
            acc += coefs[k] * (j >= 0 ? hist[base + j] : hist[base + N + j])
            k += 1
        }
        p = (p + 1) % N
        pos[Int(ch)] = Int32(p)
        return acc
    }
    guard let combBuf = s.pointee.combBuf, let combLen = s.pointee.combLen,
          let combIdx = s.pointee.combIdx, let combStore = s.pointee.combStore else { return 0 }
    let stride = Int(s.pointee.channelStride)
    let combCap = Int(s.pointee.combCapacity)
    let fb = s.pointee.reverbFeedback
    let damp = s.pointee.reverbDamp
    var acc: Float = 0
    var c = 0
    while c < Int(s.pointee.combCount) {
        let slot = c * stride + Int(ch)
        let len = Int(combLen[slot])
        if len > 0 {
            let base = slot * combCap
            var idx = Int(combIdx[slot])
            if idx >= len { idx = 0 }
            let out = combBuf[base + idx]
            var store = combStore[slot]
            store = out * (1 - damp) + store * damp
            if store > -1e-18 && store < 1e-18 { store = 0 }
            combStore[slot] = store
            combBuf[base + idx] = input + store * fb
            idx += 1
            combIdx[slot] = Int32(idx >= len ? 0 : idx)
            acc += out
        }
        c += 1
    }
    acc *= s.pointee.combGain

    guard let apBuf = s.pointee.apBuf, let apLen = s.pointee.apLen,
          let apIdx = s.pointee.apIdx else { return acc }
    let apCap = Int(s.pointee.apCapacity)
    let apFb = s.pointee.apFeedback
    var a = 0
    while a < Int(s.pointee.apCount) {
        let slot = a * stride + Int(ch)
        let len = Int(apLen[slot])
        if len > 0 {
            let base = slot * apCap
            var idx = Int(apIdx[slot])
            if idx >= len { idx = 0 }
            let out = apBuf[base + idx]
            apBuf[base + idx] = acc + out * apFb
            idx += 1
            apIdx[slot] = Int32(idx >= len ? 0 : idx)
            acc = out - acc
        }
        a += 1
    }
    return acc
}

@inline(__always)
private func dspProcessSample(_ s: UnsafeMutablePointer<AudioDSPState>, _ ch: Int32, _ input: Float) -> Float {
    var x = input * s.pointee.preamp
    x = dspEQ(s, ch, x)
    if s.pointee.compressorOn != 0 { x = dspCompress(s, ch, x) }
    x = dspLimit(s.pointee.ceiling, x)
    if s.pointee.reverbOn != 0 && s.pointee.wetGain > 0 {
        let wet = dspReverb(s, ch, x)
        x = x * s.pointee.dryGain + wet * s.pointee.wetGain
        // 湿声叠加后可能 >1.0，再限一次，别把削顶丢给硬件（review task-11）
        x = dspLimit(s.pointee.ceiling, x)
    }
    return x.isFinite ? x : 0
}

// MARK: - 引擎（持有内存 + 建链）

/// 一条音效链的处理器。只在主线程建 / 拆；渲染回调只经 AudioDSPState 裸指针访问。
final class AudioDSPEngine {
    static let bandCount = 10
    /// biquad 容量：官方音效最多 18 段
    static let maxBiquads = 32
    /// IR 卷积最大 taps（官方最长 4096）
    static let maxIR = 4096
    /// 实时线程的 IR taps 上限：4096 taps 立体声 44.1k ≈ 361M MAC/s，
    /// 占 A15 单核 7-12%，在音频回调里偏重。默认只跑前 2048 taps
    /// （0.046s 尾巴，混响的"空间感"主要在前 50ms），满长度留给用户主动选高音质时。
    static let realtimeIRTaps = 2048
    /// 只处理单声道 / 立体声。多声道（5.1）走旁路，避免半吊子处理。
    static let maxChannels = 2
    static let grTableSize = 2048
    static let combCount = 4
    static let apCount = 2
    /// Freeverb 原始延时（44.1kHz 下的采样数）
    static let combBase = [1116, 1188, 1277, 1356]
    static let apBase = [556, 441]
    /// 延时线按 96kHz 预留容量：采样率变化时只缩短长度，绝不重新分配。
    static let combCapacity = Int(1356.0 * 96000.0 / 44100.0) + 96
    static let allpassCapacity = Int(556.0 * 96000.0 / 44100.0) + 96

    private let state: UnsafeMutablePointer<AudioDSPState>

    /// tap 回调里必须拿这个指针；clientInfo 存的是 AudioDSPEngine 对象本身，
    /// 不能 assumingMemoryBound 成 AudioDSPState（review-quality-b B1：会越界踩内存）。
    var rawState: UnsafeMutablePointer<AudioDSPState> { state }
    private let settings: AudioEffectSettings
    private var blocks: [UnsafeMutableRawPointer] = []

    /// finalize 之后为 true：可以安全回收。
    var isRetired: Bool { state.pointee.retired != 0 }

    /// 自证指标（主线程读，音频线程写；Int64 单字读写在 arm64 上不会撕裂）
    var processedSamples: Int64 { state.pointee.processedSamples }
    /// 格式不支持 / 声道>2 时引擎会旁路：此时 samples 为 0 是正常的，不是 tap 没生效
    var isBypassed: Bool { state.pointee.bypass != 0 }
    var processedBuffers: Int64 { state.pointee.processedBuffers }
    var peakAbs: Float { state.pointee.peakAbs }

    /// MTAudioProcessingTapCreate 的返回码（0 = 成功）。失败时给 UI/日志看具体错误。
    private(set) var tapStatus: Int32 = 0
    func recordTapStatus(_ status: Int32) { tapStatus = status }

    init(settings: AudioEffectSettings) {
        self.settings = settings
        self.state = UnsafeMutablePointer<AudioDSPState>.allocate(capacity: 1)
        self.state.initialize(to: AudioDSPState())
        build()
    }

    deinit {
        for b in blocks { b.deallocate() }
        blocks.removeAll()
        state.deinitialize(count: 1)
        state.deallocate()
    }

    // MARK: 分配（只在建链时跑一次，主线程）

    private func allocFloat(_ count: Int) -> UnsafeMutablePointer<Float> {
        let p = UnsafeMutablePointer<Float>.allocate(capacity: count)
        p.initialize(repeating: 0, count: count)
        blocks.append(UnsafeMutableRawPointer(p))
        return p
    }

    private func allocInt(_ count: Int) -> UnsafeMutablePointer<Int32> {
        let p = UnsafeMutablePointer<Int32>.allocate(capacity: count)
        p.initialize(repeating: 0, count: count)
        blocks.append(UnsafeMutableRawPointer(p))
        return p
    }

    private func build() {
        let ch = AudioDSPEngine.maxChannels
        // [精确 EQ] 官方音效最多 18 段 biquad，容量按 32 段分配（内置预设仍只用前 10 段）
        let bands = AudioDSPEngine.maxBiquads
        let combs = AudioDSPEngine.combCount
        let aps = AudioDSPEngine.apCount

        state.pointee.coeffs = allocFloat(bands * ch * 5)
        state.pointee.eqState = allocFloat(bands * ch * 2)
        state.pointee.bandIndex = allocInt(bands)
        state.pointee.env = allocFloat(ch)
        state.pointee.grTable = allocFloat(AudioDSPEngine.grTableSize)
        state.pointee.combBuf = allocFloat(combs * ch * AudioDSPEngine.combCapacity)
        state.pointee.combLen = allocInt(combs * ch)
        state.pointee.combIdx = allocInt(combs * ch)
        state.pointee.combStore = allocFloat(combs * ch)
        state.pointee.apBuf = allocFloat(aps * ch * AudioDSPEngine.allpassCapacity)
        state.pointee.apLen = allocInt(aps * ch)
        // [IR 卷积] 环形缓冲按最大 taps 预留（官方 IR 最长 4096）
        state.pointee.irHistory = allocFloat(AudioDSPEngine.maxIR * ch)
        state.pointee.irPos = allocInt(ch)
        state.pointee.apIdx = allocInt(aps * ch)

        state.pointee.bandCount = Int32(bands)
        state.pointee.combCount = Int32(combs)
        state.pointee.apCount = Int32(aps)
        state.pointee.channelStride = Int32(ch)
        state.pointee.combCapacity = Int32(AudioDSPEngine.combCapacity)
        state.pointee.apCapacity = Int32(AudioDSPEngine.allpassCapacity)
        state.pointee.grTableSize = Int32(AudioDSPEngine.grTableSize)
        state.pointee.grTableMax = 16
        state.pointee.combGain = 0.25
        state.pointee.apFeedback = 0.5
        state.pointee.reverbDamp = 0.25      // 被 applySettings 覆盖
        state.pointee.ceiling = 0.98         // 同上
        state.pointee.bypass = 1        // prepare 之前一律透传
        // 采样率/格式还没经过 prepare 校验，必须保持 bypass；prepare 成功后才放开（B2）
        configure(sampleRate: 44100, channels: 2, interleaved: false, int16: false, usable: false)
    }

    // MARK: prepare（tap 回调，非渲染线程；只写内存，不分配）

    /// 只清状态、不分配不加锁（渲染线程在 discontinuity 时调）
    func resetRenderState() {
        clearState()
        state.pointee.expectedEndMs = -1
    }

    func prepare(maxFrames: Int, format: AudioStreamBasicDescription) {
        let rawRate = format.mSampleRate
        let sr: Float = (rawRate.isFinite && rawRate >= 8000 && rawRate <= 192000) ? Float(rawRate) : 44100
        let ch = Int(format.mChannelsPerFrame)
        let flags = format.mFormatFlags
        let isFloat = (flags & kAudioFormatFlagIsFloat) != 0 && format.mBitsPerChannel == 32
        let isInt16 = (flags & kAudioFormatFlagIsFloat) == 0 && format.mBitsPerChannel == 16
        let interleaved = (flags & kAudioFormatFlagIsNonInterleaved) == 0
        var usable = isFloat || isInt16
        if ch < 1 || ch > AudioDSPEngine.maxChannels { usable = false }
        configure(sampleRate: sr, channels: ch < 1 ? 1 : ch,
                  interleaved: interleaved, int16: isInt16, usable: usable)
    }

    func unprepare() {
        clearState()
        state.pointee.bypass = 1
    }

    /// 采样率 / 声道 / 布局变了都走这里：重算系数，重设延时长度，清状态。
    /// 全程只写预先分配好的内存；usable == false 时整条链退化成透传。
    private func configure(sampleRate sr: Float, channels ch: Int, interleaved: Bool,
                           int16: Bool, usable: Bool) {
        var s = state.pointee
        s.sampleRate = sr
        s.channels = Int32(ch)
        s.interleaved = interleaved ? 1 : 0
        s.sampleKind = int16 ? 1 : 0
        s.bypass = usable ? 0 : 1
        state.pointee = s

        applySettings(sampleRate: sr, channels: ch)
        clearState()
        state.pointee.bypass = usable ? 0 : 1
    }

    private func applySettings(sampleRate sr: Float, channels ch: Int) {
        var s = state.pointee
        s.channelStride = Int32(AudioDSPEngine.maxChannels)
        s.preamp = powf(10, settings.preampDb / 20)
        s.makeup = powf(10, settings.compressor.makeupDb / 20)
        s.dryGain = 1
        let wet = settings.reverbMix.isFinite ? min(0.15, max(0, settings.reverbMix)) : 0
        s.wetGain = wet
        s.reverbOn = wet > 0.0005 ? 1 : 0
        s.compressorOn = settings.compressor.enabled ? 1 : 0
        // 喜马音效要用到：阻尼决定「亮/暗」，ceiling 决定「干/饱和」（黑胶、磁带）
        let damp = settings.reverbDamp.isFinite ? min(0.6, max(0.03, settings.reverbDamp)) : 0.25
        s.reverbDamp = damp
        let ceil = settings.ceiling.isFinite ? min(0.99, max(0.5, settings.ceiling)) : 0.98
        s.ceiling = ceil
        let width = settings.stereoWidth.isFinite ? min(1.6, max(0.5, settings.stereoWidth)) : 1
        s.width = width
        s.widthOn = abs(width - 1) > 0.01 ? 1 : 0
        state.pointee = s

        // EQ 系数 + 只保留非 0dB 的段（预设里一半是 0，跳过就是省 CPU）
        guard let coeffs = s.coeffs, let index = s.bandIndex else { return }
        let stride = AudioDSPEngine.maxChannels
        var active = 0
        if let exact = settings.biquads, !exact.isEmpty {
            // [IR 卷积] 有官方 IR 的音效：加载系数，环形缓冲清零
        s.irTaps = 0
        s.irCoefs = nil
        if let id = settings.irId, let ir = IRStore.load(id: id) {
            s.irCoefs = ir.coefs
            // 【S2 取舍，别假装无损还原】ir_08 / ir_14 原文件是 4096 taps，ir_13 是 2048。
            // 默认在实时线程截到 2048（≈180M MAC/s），尾巴比喜马原版短一截；
            // 设置里「音效质量=高」时用满 4096（≈361M MAC/s），音色更接近原版、老机型可能吃力。
            // IR 已按 RMS 归一化，截断只影响尾巴长度，不改变整体响度。
            let cap = min(AudioDSPEngine.maxIR, max(512, settings.irTapLimit))
            s.irTaps = Int32(min(ir.taps, cap))
        }

        // [精确 EQ] 官方 effect.json 的逐段滤波器：按当前采样率现算 RBJ 系数，
            // 段数、频点、Q 全部照抄，不再压成 10 段固定 Q=1.41。
            var i = 0
            while i < min(exact.count, AudioDSPEngine.maxBiquads) {
                let spec = exact[i]
                var c = 0
                while c < ch {
                    let level = i * stride + c
                    let out = coeffs + level * 5
                    AudioDSPEngine.design(spec, sampleRate: sr, out: out)
                    c += 1
                }
                index[active] = Int32(i)
                active += 1
                i += 1
            }
            state.pointee.activeBandCount = Int32(active)
        } else {
        var b = 0
        while b < AudioDSPEngine.bandCount {
            let gain = b < settings.bands.count ? settings.bands[b] : 0
            var c = 0
            while c < ch {
                let level = b * stride + c
                let out = coeffs + level * 5
                if abs(gain) < 0.05 {
                    out[0] = 1; out[1] = 0; out[2] = 0; out[3] = 0; out[4] = 0
                } else {
                    let freq = b < AudioEffectPreset.bandFrequencies.count
                        ? AudioEffectPreset.bandFrequencies[b] : 1000
                    AudioDSPEngine.peaking(freq, q: 1.41, gainDb: gain, sampleRate: sr, out: out)
                }
                c += 1
            }
            if abs(gain) >= 0.05 {
                index[active] = Int32(b)
                active += 1
            }
            b += 1
        }
        state.pointee.activeBandCount = Int32(active)
        }

        // 压缩器
        let comp = settings.compressor
        let thDb = comp.thresholdDb.isFinite ? max(-60, min(0, comp.thresholdDb)) : -18
        state.pointee.compThreshold = powf(10, thDb / 20)
        let ratio = comp.ratio.isFinite ? max(1.05, min(20, comp.ratio)) : 2
        let atk = max(0.2, comp.attackMs) / 1000
        let rel = max(10, comp.releaseMs) / 1000
        state.pointee.compAttack = AudioDSPEngine.coefficient(seconds: atk, sampleRate: sr)
        state.pointee.compRelease = AudioDSPEngine.coefficient(seconds: rel, sampleRate: sr)
        if let table = s.grTable {
            let size = AudioDSPEngine.grTableSize
            let maxOver: Float = 16
            let k = 1 - 1 / ratio
            var i = 0
            while i < size {
                let over = 1 + (maxOver - 1) * Float(i) / Float(size - 1)
                table[i] = powf(over, -k)
                i += 1
            }
        }

        // 混响延时长度：按新采样率缩放，钳制到容量（96kHz 以内都不会被截）
        let scale = sr / 44100
        let combCap = AudioDSPEngine.combCapacity
        if let lens = s.combLen, let idxs = s.combIdx {
            var c = 0
            while c < AudioDSPEngine.combCount {
                var channel = 0
                while channel < ch {
                    let slot = c * AudioDSPEngine.maxChannels + channel
                    var len = Int(Float(AudioDSPEngine.combBase[c]) * scale) + channel * 23
                    if len < 8 { len = 8 }
                    if len > combCap { len = combCap }
                    lens[slot] = Int32(len)
                    idxs[slot] = 0
                    channel += 1
                }
                c += 1
            }
        }
        let apCap = AudioDSPEngine.allpassCapacity
        if let lens = s.apLen, let idxs = s.apIdx {
            var a = 0
            while a < AudioDSPEngine.apCount {
                var channel = 0
                while channel < ch {
                    let slot = a * AudioDSPEngine.maxChannels + channel
                    var len = Int(Float(AudioDSPEngine.apBase[a]) * scale) + channel * 11
                    if len < 8 { len = 8 }
                    if len > apCap { len = apCap }
                    lens[slot] = Int32(len)
                    idxs[slot] = 0
                    channel += 1
                }
                a += 1
            }
        }
        state.pointee.reverbFeedback = max(0.5, min(0.9, settings.reverbFeedback))
    }

    private func clearState() {
        let s = state.pointee
        // IR 卷积的环形缓冲与位置必须清零：换集/seek 后不能把上一段的尾巴带过来
        if let h = s.irHistory, let p = s.irPos, s.irTaps > 0 {
            let n = Int(s.irTaps) * AudioDSPEngine.maxChannels
            var i = 0
            while i < n { h[i] = 0; i += 1 }
            i = 0
            while i < AudioDSPEngine.maxChannels { p[i] = 0; i += 1 }
        }
        if let eq = s.eqState {
            let n = AudioDSPEngine.maxBiquads * AudioDSPEngine.maxChannels * 2
            var i = 0
            while i < n { eq[i] = 0; i += 1 }
        }
        if let env = s.env {
            var i = 0
            while i < AudioDSPEngine.maxChannels { env[i] = 0; i += 1 }
        }
        if let store = s.combStore {
            let n = AudioDSPEngine.combCount * AudioDSPEngine.maxChannels
            var i = 0
            while i < n { store[i] = 0; i += 1 }
        }
        if let idxs = s.combIdx {
            let n = AudioDSPEngine.combCount * AudioDSPEngine.maxChannels
            var i = 0
            while i < n { idxs[i] = 0; i += 1 }
        }
        if let idxs = s.apIdx {
            let n = AudioDSPEngine.apCount * AudioDSPEngine.maxChannels
            var i = 0
            while i < n { idxs[i] = 0; i += 1 }
        }
        if let buf = s.combBuf {
            let n = AudioDSPEngine.combCount * AudioDSPEngine.maxChannels * AudioDSPEngine.combCapacity
            var i = 0
            while i < n { buf[i] = 0; i += 1 }
        }
        if let buf = s.apBuf {
            let n = AudioDSPEngine.apCount * AudioDSPEngine.maxChannels * AudioDSPEngine.allpassCapacity
            var i = 0
            while i < n { buf[i] = 0; i += 1 }
        }
    }

    // MARK: 工具

    private static func coefficient(seconds: Float, sampleRate: Float) -> Float {
        let tau = max(0.0001, seconds)
        let k = 1 - expf(-1 / (tau * sampleRate))
        return k.isFinite ? min(1, max(0, k)) : 0.01
    }

    /// RBJ peaking EQ，a0 已归一化。out = [b0, b1, b2, a1, a2]
    /// 按官方参数设计一段 biquad（RBJ）。type 认 peak / low_shelf / high_shelf 前缀。
    static func design(_ spec: AudioEffectSettings.BiquadSpec, sampleRate: Float,
                       out: UnsafeMutablePointer<Float>) {
        let t = spec.type.lowercased()
        if t.hasPrefix("low_shelf") {
            lowShelf(spec.f0, q: spec.q, gainDb: spec.gainDb, sampleRate: sampleRate, out: out)
        } else if t.hasPrefix("high_shelf") {
            highShelf(spec.f0, q: spec.q, gainDb: spec.gainDb, sampleRate: sampleRate, out: out)
        } else {
            peaking(spec.f0, q: spec.q, gainDb: spec.gainDb, sampleRate: sampleRate, out: out)
        }
    }

    private static func lowShelf(_ f0: Float, q: Float, gainDb: Float, sampleRate: Float,
                                 out: UnsafeMutablePointer<Float>) {
        let freq = min(max(f0, 10), sampleRate * 0.45)
        let a = powf(10, gainDb / 40)
        let w0 = 2 * Float.pi * freq / sampleRate
        let cw = cosf(w0), sw = sinf(w0)
        let qq = q > 0.05 ? q : 0.7071
        let alpha = sw / 2 * sqrtf((a + 1 / a) * (1 / qq - 1) + 2)
        let sq = 2 * sqrtf(a) * alpha
        let a0 = (a + 1) + (a - 1) * cw + sq
        out[0] = a * ((a + 1) - (a - 1) * cw + sq) / a0
        out[1] = 2 * a * ((a - 1) - (a + 1) * cw) / a0
        out[2] = a * ((a + 1) - (a - 1) * cw - sq) / a0
        out[3] = -2 * ((a - 1) + (a + 1) * cw) / a0
        out[4] = ((a + 1) + (a - 1) * cw - sq) / a0
    }

    private static func highShelf(_ f0: Float, q: Float, gainDb: Float, sampleRate: Float,
                                  out: UnsafeMutablePointer<Float>) {
        let freq = min(max(f0, 10), sampleRate * 0.45)
        let a = powf(10, gainDb / 40)
        let w0 = 2 * Float.pi * freq / sampleRate
        let cw = cosf(w0), sw = sinf(w0)
        let qq = q > 0.05 ? q : 0.7071
        let alpha = sw / 2 * sqrtf((a + 1 / a) * (1 / qq - 1) + 2)
        let sq = 2 * sqrtf(a) * alpha
        let a0 = (a + 1) - (a - 1) * cw + sq
        out[0] = a * ((a + 1) + (a - 1) * cw + sq) / a0
        out[1] = -2 * a * ((a - 1) + (a + 1) * cw) / a0
        out[2] = a * ((a + 1) + (a - 1) * cw - sq) / a0
        out[3] = 2 * ((a - 1) - (a + 1) * cw) / a0
        out[4] = ((a + 1) - (a - 1) * cw - sq) / a0
    }

    private static func peaking(_ f0: Float, q: Float, gainDb: Float, sampleRate: Float,
                                out: UnsafeMutablePointer<Float>) {
        let freq = min(max(f0, 10), sampleRate * 0.45)
        let a = powf(10, gainDb / 40)
        let w0 = 2 * Float.pi * freq / sampleRate
        let cw = cosf(w0)
        let sw = sinf(w0)
        let alpha = sw / (2 * q)
        let a0 = 1 + alpha / a
        out[0] = (1 + alpha * a) / a0
        out[1] = (-2 * cw) / a0
        out[2] = (1 - alpha * a) / a0
        out[3] = (-2 * cw) / a0
        out[4] = (1 - alpha / a) / a0
    }

    // MARK: 建链

    /// 创建 tap。返回的 engine 由调用方强引用；tap 自己也持有 +1，finalize 时还掉。
    static func makeTap(settings: AudioEffectSettings) -> (tap: MTAudioProcessingTap, engine: AudioDSPEngine)? {
        let engine = AudioDSPEngine(settings: settings)
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: Unmanaged.passRetained(engine).toOpaque(),
            init: audioDSPTapInit,
            finalize: audioDSPTapFinalize,
            prepare: audioDSPTapPrepare,
            unprepare: audioDSPTapUnprepare,
            process: audioDSPTapProcess)
        var tap: MTAudioProcessingTap?
        let status = MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks,
                                                kMTAudioProcessingTapCreationFlag_PostEffects, &tap)
        engine.recordTapStatus(Int32(status))
        guard status == noErr, let made = tap else {
            if let info = callbacks.clientInfo {
                Unmanaged<AudioDSPEngine>.fromOpaque(info).release()
            }
            CrashLog.write("DSP", "tap create FAILED status=\(status)")
            return nil
        }
        return (made, engine)
    }
}

/// 环境音播放器：把官方音效包里的场景 mp3 循环播，叠在人声下面。
/// 喜马原版就是这么做的（effect.json 里 FileSource + Clipper(loop) + AudioMixer），
/// 单靠 EQ 永远做不出「林语/海边/壁炉」的空间感——必须有原始素材。
final class AmbiencePlayer {
    static let shared = AmbiencePlayer()
    private var player: AVPlayer?
    private var currentFile: String?
    private var endObserver: NSObjectProtocol?

    private init() {}

    /// 切到某个环境音；file=nil 表示停止。gain 是相对人声的线性增益。
    func apply(file: String?, gain: Float) {
        if file == currentFile {
            player?.volume = gain
            return
        }
        stop()
        guard let file else { return }
        guard let url = Bundle.main.url(forResource: file, withExtension: "mp3", subdirectory: "Ambience")
                ?? Bundle.main.url(forResource: file, withExtension: "mp3") else {
            CrashLog.write("DSP", "ambience missing " + file)
            return
        }
        let item = AVPlayerItem(url: url)
        let p = AVPlayer(playerItem: item)
        p.actionAtItemEnd = .none
        p.volume = gain
        p.isMuted = false
        // 循环：播完回到 0
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
        ) { [weak p] _ in
            p?.seek(to: .zero)
            p?.play()
        }
        player = p
        currentFile = file
        p.play()
        CrashLog.write("DSP", "ambience start " + file)
    }

    func setGain(_ gain: Float) { player?.volume = gain }

    func pause() { player?.pause() }
    func resume() { player?.play() }

    func stop() {
        if let o = endObserver { NotificationCenter.default.removeObserver(o) }
        endObserver = nil
        player?.pause()
        player = nil
        currentFile = nil
    }
}

/// Int16 落盘前的钳位。写成显式阈值，避免 Int / Float 字面量混用。
@inline(__always)
private func audioDSPClampInt16(_ x: Float) -> Float {
    if x > 32767 { return 32767 }
    if x < -32768 { return -32768 }
    return x
}

// MARK: - tap 回调（全局函数，不带捕获；渲染路径零分配零锁）

private func audioDSPTapInit(tap: MTAudioProcessingTap,
                             clientInfo: UnsafeMutableRawPointer?,
                             tapStorageOut: UnsafeMutablePointer<UnsafeMutableRawPointer?>) {
    tapStorageOut.pointee = clientInfo
}

private func audioDSPTapFinalize(tap: MTAudioProcessingTap) {
    // 显式标非可选：不同 SDK 把 GetStorage 返回的 void * 导成可选或非可选，这样两种都能编译。
    let storage: UnsafeMutableRawPointer = MTAudioProcessingTapGetStorage(tap)
    let engine = Unmanaged<AudioDSPEngine>.fromOpaque(storage).takeUnretainedValue()
    // 先立旗再放手：万一还有一次迟到的 process，它看到 retired 就直接透传。
    engine.rawState.pointee.retired = 1
    // 不在渲染线程 release（会在音频线程 free ~120KB 延时线，可能爆音/优先级反转）：
    // 这里只标 retired，由主线程 prune 统一释放 passRetained 的 +1（review task-11）。
}

private func audioDSPTapPrepare(tap: MTAudioProcessingTap,
                                maxFrames: CMItemCount,
                                format: UnsafePointer<AudioStreamBasicDescription>) {
    let storage: UnsafeMutableRawPointer = MTAudioProcessingTapGetStorage(tap)
    let engine = Unmanaged<AudioDSPEngine>.fromOpaque(storage).takeUnretainedValue()
    engine.prepare(maxFrames: Int(maxFrames), format: format.pointee)
}

private func audioDSPTapUnprepare(tap: MTAudioProcessingTap) {
    let storage: UnsafeMutableRawPointer = MTAudioProcessingTapGetStorage(tap)
    let engine = Unmanaged<AudioDSPEngine>.fromOpaque(storage).takeUnretainedValue()
    engine.unprepare()
}

private func audioDSPTapProcess(tap: MTAudioProcessingTap,
                                numberFrames: CMItemCount,
                                flags: MTAudioProcessingTapFlags,
                                bufferList: UnsafeMutablePointer<AudioBufferList>,
                                numberFramesOut: UnsafeMutablePointer<CMItemCount>,
                                flagsOut: UnsafeMutablePointer<MTAudioProcessingTapFlags>) {
    var sourceFlags = MTAudioProcessingTapFlags()
    var sourceFrames: CMItemCount = 0
    var timeRange = CMTimeRange.zero
    let status = MTAudioProcessingTapGetSourceAudio(tap, numberFrames, bufferList,
                                                   &sourceFlags, &timeRange, &sourceFrames)
    numberFramesOut.pointee = status == noErr ? sourceFrames : 0
    flagsOut.pointee = sourceFlags
    if status != noErr || sourceFrames <= 0 { return }

    let storage: UnsafeMutableRawPointer = MTAudioProcessingTapGetStorage(tap)
    let engine = Unmanaged<AudioDSPEngine>.fromOpaque(storage).takeUnretainedValue()
    let s = engine.rawState
    if s.pointee.bypass != 0 || s.pointee.retired != 0 { return }
    // seek/切集：EQ 无状态，但压缩包络与混响延时线是状态，必须清零，否则旧位置的尾巴串过来
    // tap 没有 discontinuity 标志（MediaToolbox 只有 Start/EndOfStream）：
    // 用批次时间戳判断 seek/切集，跳变超过 8ms 就清状态（review N1）。
    // [审查1 R4] timeRange 若为 invalid，seconds 是 NaN，会把 expectedEndMs 写成 NaN，
    // 此后每一批的跳变判定都为 false → seek 检测永久失效（混响尾巴/压缩包络会串位置）。
    // [验收 R-A] 这里**不能 return**：timeRange 无效时只是没法判断 seek，
    // 但音频还得照常处理。上一版写成 return，等于「时间戳异常 → 整批音频不处理 →
    // 音效完全没效果」，正好会造成「选了音效听不出区别」。现在只跳过 seek 检测。
    if timeRange.start.isNumeric, timeRange.end.isNumeric,
       timeRange.start.seconds.isFinite, timeRange.end.seconds.isFinite {
        let startMs = Float(timeRange.start.seconds * 1000)
        if s.pointee.expectedEndMs >= 0, abs(startMs - s.pointee.expectedEndMs) > 8 {
            engine.resetRenderState()
        }
        s.pointee.expectedEndMs = Float(timeRange.end.seconds * 1000)
    }

    let frames = Int(sourceFrames)
    let list = UnsafeMutableAudioBufferListPointer(bufferList)
    let buffers = list.count
    if buffers <= 0 { return }
    // 自证计数器：每处理一个 buffer 累加一次；主线程只读，不加锁
    s.pointee.processedSamples &+= Int64(frames)
    s.pointee.processedBuffers &+= 1

    let firstChannels = Int(list[0].mNumberChannels)
    let interleaved = buffers == 1 && firstChannels > 1
    let channelCount = Int(s.pointee.channels)
    let int16 = s.pointee.sampleKind == 1

    if interleaved {
        guard let data = list[0].mData else { return }
        let chn = firstChannels < channelCount ? firstChannels : channelCount
        if chn <= 0 { return }
        if int16 {
            let p = data.assumingMemoryBound(to: Int16.self)
            var f = 0
            while f < frames {
                var c = 0
                while c < chn {
                    let i = f * firstChannels + c
                    let v = Float(p[i]) * (1.0 / 32768.0)
                    let y = dspProcessSample(s, Int32(c), v)
                    p[i] = Int16(audioDSPClampInt16(y * 32767))
                    c += 1
                }
                f += 1
            }
        } else {
            let p = data.assumingMemoryBound(to: Float.self)
            var pk: Float = 0
            var f = 0
            while f < frames {
                var c = 0
                while c < chn {
                    let i = f * firstChannels + c
                    let v = p[i]
                    let a = v < 0 ? -v : v
                    if a > pk { pk = a }
                    p[i] = dspProcessSample(s, Int32(c), v)
                    c += 1
                }
                f += 1
            }
            if pk > s.pointee.peakAbs { s.pointee.peakAbs = pk }
            // 立体声宽度（M/S）：喜马「环绕立体声」靠它，不是靠 EQ
            if s.pointee.widthOn != 0, chn >= 2 {
                let w = s.pointee.width
                let ceil = s.pointee.ceiling
                var f = 0
                while f < frames {
                    let i = f * firstChannels
                    let l = p[i]
                    let r = p[i + 1]
                    let mid = (l + r) * 0.5
                    let side = (l - r) * 0.5 * w
                    // [审查1 R1] M/S 必须再过一次限幅：width=1.35 时反相内容可达 ±1.35，
                    // 而这一步原本在 dspLimit 之后，等于把 >1 的样本直接写回硬件 → 必然削顶爆音。
                    p[i] = dspLimit(ceil, mid + side)
                    p[i + 1] = dspLimit(ceil, mid - side)
                    f += 1
                }
            }
        }
        return
    }

    // 平面（每 buffer 一个声道）：最常见的布局，整段连续处理，没有跨声道步进
    var b = 0
    while b < buffers {
        guard let data = list[b].mData else { b += 1; continue }
        let ch = b < channelCount ? Int32(b) : Int32(channelCount - 1)
        if int16 {
            let p = data.assumingMemoryBound(to: Int16.self)
            var f = 0
            while f < frames {
                let v = Float(p[f]) * (1.0 / 32768.0)
                let y = dspProcessSample(s, ch, v)
                p[f] = Int16(audioDSPClampInt16(y * 32767))
                f += 1
            }
        } else {
            let p = data.assumingMemoryBound(to: Float.self)
            var pk: Float = 0
            var f = 0
            while f < frames {
                let v = p[f]
                let a = v < 0 ? -v : v
                if a > pk { pk = a }
                p[f] = dspProcessSample(s, ch, v)
                f += 1
            }
            if pk > s.pointee.peakAbs { s.pointee.peakAbs = pk }
        }
        b += 1
    }

    // 立体声宽度（M/S）：平面布局下两条轨道都拿到才做，且只做 float（int16 路径保留原样）
    if s.pointee.widthOn != 0, !int16, buffers >= 2,
       let d0 = list[0].mData, let d1 = list[1].mData {
        let l = d0.assumingMemoryBound(to: Float.self)
        let r = d1.assumingMemoryBound(to: Float.self)
        let w = s.pointee.width
        let ceil = s.pointee.ceiling
        var f = 0
        while f < frames {
            let mid = (l[f] + r[f]) * 0.5
            let side = (l[f] - r[f]) * 0.5 * w
            // [审查1 R1] 同上：M/S 在限幅之后，必须补限幅。
            l[f] = dspLimit(ceil, mid + side)
            r[f] = dspLimit(ceil, mid - side)
            f += 1
        }
    }
}

// MARK: - 挂载 / 生命周期

/// 音频效果的唯一入口。主线程使用；Player 在挂 / 摘 item 时调 attach / detach。
final class AudioEffects {
    static let shared = AudioEffects()

    private struct Installed {
        weak var item: AVPlayerItem?
        let engine: AudioDSPEngine
        let selection: Selection
    }

    /// 当前选择：内置 6 档，或喜马 23 档（互斥）。
    /// 用枚举而不是「preset + 可选 id」是为了让 attach 的去重/比较只有一个真值来源。
    enum Selection: Equatable {
        case builtIn(AudioEffectPreset)
        case xmly(String)

        var isBypass: Bool {
            if case .builtIn(.original) = self { return true }
            return false
        }

        var label: String {
            switch self {
            case .builtIn(let p): return p.rawValue
            case .xmly(let id): return "xmly:" + id
            }
        }
    }

    private static let prefKey = "ting.audio.effect.preset.v1"
    /// 喜马音效 id（01…25）。非空即表示当前用的是喜马音效，优先于上面的内置档位。
    private static let xmlyKey = "ting.audio.effect.xmly.v1"
    private static let intensityKey = "ting.audio.effect.intensity.v1"
    private var handles: [Installed] = []
    /// attach 代际：异步「显式音轨重挂」只在代际未变时生效，避免旧 preset 覆盖新 preset。
    private var attachGeneration = 0

    private(set) var selection: Selection = .builtIn(.original)

    /// 兼容旧 API：内置档位。选了喜马音效时返回 .original。
    var preset: AudioEffectPreset {
        if case .builtIn(let p) = selection { return p }
        return .original
    }

    /// 当前生效的喜马音效 id；原声 / 内置预设时为 nil。
    var currentXmlyId: String? {
        if case .xmly(let id) = selection { return id }
        return nil
    }

    /// [S2] 音效质量：标准 = 官方 IR 截到 2048 taps（CPU 友好，默认）；高 = 4096 taps（尾巴更接近原版）。
    /// 只影响带官方 IR 的 08/13/14；UI 侧调用 `setIRQuality`，没有设置项时保持标准。
    enum IRQuality: String {
        case standard
        case high
    }

    private static let irQualityKey = "ting.audio.effect.irQuality.v1"
    private(set) var irQuality: IRQuality = .standard

    /// 切换音效质量：持久化并立即重挂当前 item（对下一集也生效）。
    func setIRQuality(_ q: IRQuality) {
        irQuality = q
        UserDefaults.standard.set(q.rawValue, forKey: AudioEffects.irQualityKey)
        reapply()
    }

    private init() {
        let saved = UserDefaults.standard.double(forKey: AudioEffects.intensityKey)
        if saved > 0 { intensity = Float(min(1.5, max(0, saved))) }
        if let raw = UserDefaults.standard.string(forKey: AudioEffects.irQualityKey),
           let q = IRQuality(rawValue: raw) { irQuality = q }
        if let id = UserDefaults.standard.string(forKey: AudioEffects.xmlyKey),
           XmlyEffects.preset(id: id) != nil {
            selection = .xmly(id)
        } else {
            let raw = UserDefaults.standard.string(forKey: AudioEffects.prefKey) ?? ""
            selection = .builtIn(AudioEffectPreset(rawValue: raw) ?? .original)
        }
    }

    /// 音效强度 0…1.5（1 = 原始参数）。真实缩放 EQ 段增益与混响湿声，不是只改 UI。
    private(set) var intensity: Float = 1.0

    /// 根据当前 selection 起停环境音（只对带 ambience 的喜马预设生效）。
    private func syncAmbience() {
        if case .xmly(let id) = selection, let p = XmlyEffects.preset(id: id), let a = p.ambience {
            AmbiencePlayer.shared.apply(file: a.file, gain: a.gain * min(1.5, max(0, intensity)))
        } else {
            AmbiencePlayer.shared.stop()
        }
    }

    func setIntensity(_ v: Float) {
        intensity = min(1.5, max(0, v))
        syncAmbience()
        UserDefaults.standard.set(Double(intensity), forKey: AudioEffects.intensityKey)
        reapply()
        NotificationCenter.default.post(name: .audioEffectChanged, object: nil)
    }

    func setPreset(_ next: AudioEffectPreset) {
        selection = .builtIn(next)
        AmbiencePlayer.shared.stop()
        UserDefaults.standard.removeObject(forKey: AudioEffects.xmlyKey)
        UserDefaults.standard.set(next.rawValue, forKey: AudioEffects.prefKey)
    }

    /// 应用喜马音效；nil 或未知 id = 原声（旁路、零开销）。立即持久化，下次启动自动恢复。
    /// 两个分支都会**重挂当前 item**：点选即时生效，不用等下一集（task-73）。
    @discardableResult
    func applyXmly(id: String?) -> Bool {
        let applied: Bool
        if let id = id, XmlyEffects.preset(id: id) != nil {
            selection = .xmly(id)
            UserDefaults.standard.set(id, forKey: AudioEffects.xmlyKey)
            applied = true
        } else {
            setPreset(.original)
            applied = false
        }
        reapply()
        syncAmbience()
        // [最终] 播放中改 audioMix 不保证立刻重建音频链：广播一次，让 Player 做零距离 seek
        // 强制管线刷新（否则用户点了要等下一集才听到变化）。
        NotificationCenter.default.post(name: .audioEffectChanged, object: nil)
        return applied
    }

    /// 把当前 selection 重新挂到「当前活着的那个 item」上。
    /// attach 内部按 (item, selection) 去重，重复调用安全；没有 item（未起播）时是 no-op。
    /// 面板点选 / 换预设后调它即可立即生效。
    func reapply() {
        if !Thread.isMainThread {
            DispatchQueue.main.async { [weak self] in self?.reapply() }
            return
        }
        guard let live = handles.last(where: { $0.item != nil })?.item else { return }
        attach(to: live)
    }

    /// 当前选择对应的渲染参数（内置档位 / 喜马音效统一入口）。
    var currentSettings: AudioEffectSettings {
        let base: AudioEffectSettings
        switch selection {
        case .builtIn(let p): base = p.settings
        case .xmly(let id): base = XmlyEffects.preset(id: id)?.settings ?? .bypass
        }
        var out = base
        // [S2] 音效质量：标准 2048 taps / 高 4096 taps（只影响带官方 IR 的 08/13/14）
        out.irTapLimit = irQuality == .high ? AudioDSPEngine.maxIR : AudioDSPEngine.realtimeIRTaps
        // 强度在这里缩放（引擎层没有这个状态）：EQ 段增益线性乘、混响湿声按比例并夹到引擎上限。
        let k = min(1.5, max(0, intensity))
        guard abs(k - 1) > 0.001 else { return out }
        out.bands = base.bands.map { $0 * k }
        out.reverbMix = min(0.15, base.reverbMix * k)
        return out
    }

    /// 把当前预设挂到 item 上。原声 → 只清 audioMix，不建 tap（零开销）。
    /// 返回是否真的挂了处理链。
    @discardableResult
    func attach(to item: AVPlayerItem?) -> Bool {
        if !Thread.isMainThread {
            DispatchQueue.main.async { [weak self] in _ = self?.attach(to: item) }
            return false
        }
        prune()
        guard let item = item, !selection.isBypass else {
            if let item = item, item.audioMix != nil { item.audioMix = nil }
            // 原声 = 本来就没有处理链：把上次的体检结论清掉，别让面板停在上一次的橙色告警上
            dspHealth = .pending
            lastCheckSamples = 0
            return false
        }
        // 同一个 item 已经挂过同一预设：不重挂（每集都会进 attach，重挂会白丢一次链路）
        // 只认最后一条同 item 记录：bass→night→bass 时，旧 bass 记录是陈旧链，
        // 用它判断“已挂”会让面板显示 bass、实际播 night（review-quality-b M1）。
        if let last = handles.last(where: { $0.item === item }),
           last.selection == selection, item.audioMix != nil {
            return true
        }
        if item.audioMix != nil { item.audioMix = nil }
        attachGeneration &+= 1
        guard let made = AudioDSPEngine.makeTap(settings: currentSettings) else { return false }
        // track 传 nil = 作用于 item 的全部音轨（AVFoundation 的 kCMPersistentTrackID_Invalid 语义），
        // 不用去等 asset.tracks 同步加载，也不会漏挂。
        let params = AVMutableAudioMixInputParameters(track: nil)
        params.audioTapProcessor = made.tap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [params]
        item.audioMix = mix
        handles.append(Installed(item: item, engine: made.engine, selection: selection))
        // [最终] track: nil 在部分流式资产上不会真正挂上 tap（audioMix 有值但回调从不触发）。
        // 资产轨道是异步加载的，这里等它加载完再用**显式 track** 重设一次 —— 这是
        // 「面板显示已启用、实际没效果」最常见的成因。只在 audioMix 还在时做，不打扰用户切走。
        let tapRef = made.tap
        // [真机·音效串味] 上一版这里没有代际校验：连续切几个音效时，先发起的那次异步重挂
        // 可能后完成，把**旧 preset 的 tap** 又盖回 item —— 表现就是「切了还是上一个音效」。
        // 现在带上 attach 代际，只有仍是最新一次 attach 才允许落盘。
        let gen = attachGeneration
        Task { @MainActor [weak item] in
            guard let item else { return }
            guard let tracks = try? await item.asset.loadTracks(withMediaType: .audio),
                  let track = tracks.first else { return }
            guard self.attachGeneration == gen else { return }
            guard item.audioMix != nil else { return }
            let p2 = AVMutableAudioMixInputParameters(track: track)
            p2.audioTapProcessor = tapRef
            let mix2 = AVMutableAudioMix()
            mix2.inputParameters = [p2]
            item.audioMix = mix2
            CrashLog.write("DSP", "reattach explicit track=" + String(track.trackID))
        }
        CrashLog.write("DSP", "attach preset=" + selection.label + " tap=\(made.engine.tapStatus)")
        scheduleDSPSelfCheck(engine: made.engine)
        return true
    }

    // MARK: - DSP 自证（task-82）

    /// 3 秒体检结论。pending = 刚挂上还没到点；notRunning = 3 秒内一个字节都没处理。
    enum DSPHealth: String {
        case pending = "待确认"
        case running = "运行中"
        case notRunning = "未收到音频"
    }

    private(set) var dspHealth: DSPHealth = .pending
    private(set) var lastCheckSamples: Int64 = 0
    private var checkGeneration = 0
    /// 每个 item 只自动重挂一次（用 ObjectIdentifier 记），避免 3 秒一轮无限重挂。
    private var retriedItems: Set<ObjectIdentifier> = []

    /// 当前活着的链路（最后一条 item 非 nil）；全都死了才回落到最后一条。
    private var liveEngine: AudioDSPEngine? {
        if let e = handles.last(where: { $0.item != nil })?.engine { return e }
        return handles.last?.engine
    }

    /// 已处理采样数：>0 就证明 tap 的 process 回调真的被调到了。
    var processedSamples: Int64 { liveEngine?.processedSamples ?? 0 }
    var processedBuffers: Int64 { liveEngine?.processedBuffers ?? 0 }
    /// 输入峰值（0…1+），用来判断「在跑但全是静音」。
    var peak: Float { liveEngine?.peakAbs ?? 0 }
    var didReceiveFirstBuffer: Bool { processedSamples > 0 }

    /// 当前是否真的启用了处理链（原声 = false）。UI 用它决定要不要显示/告警 DSP 自检。
    var isEffectEnabled: Bool { !selection.isBypass }

    /// 调试面板一眼看结论：当前选择 / tap 创建状态 / 已处理采样 / 峰值 / 体检结论。
    var debugStatusText: String {
        let sel = selection.label
        guard let e = liveEngine else { return "sel=" + sel + " tap=none samples=0 peak=0.00 health=" + dspHealth.rawValue }
        let tap = e.tapStatus == 0 ? "ok" : "err(\(e.tapStatus))"
        return "sel=" + sel + " tap=" + tap
            + " samples=" + String(e.processedSamples)
            + " peak=" + String(format: "%.2f", e.peakAbs)
            + (e.isBypassed ? " bypass=1" : "")
            + " health=" + dspHealth.rawValue
    }

    /// attach 后 3 秒看一眼计数器：0 → 说明 audioMix 没生效（tap 没被调用），打 DSP NOT-RUNNING。
    private func scheduleDSPSelfCheck(engine: AudioDSPEngine) {
        checkGeneration &+= 1
        let gen = checkGeneration
        dspHealth = .pending
        lastCheckSamples = 0
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self, weak engine] in
            guard let self, let engine, self.checkGeneration == gen else { return }
            let samples = engine.processedSamples
            self.lastCheckSamples = samples
            if samples > 0 {
                self.dspHealth = .running
                CrashLog.write("DSP", "running samples=\(samples) buffers=\(engine.processedBuffers)"
                    + " peak=\(String(format: "%.3f", engine.peakAbs)) sel=\(self.selection.label)")
            } else {
                self.dspHealth = .notRunning
                let hasItem = self.handles.last?.item != nil
                CrashLog.write("DSP", "NOT-RUNNING after 3s sel=\(self.selection.label)"
                    + " tap=\(engine.tapStatus) bypass=\(engine.isBypassed)"
                    + " item=\(hasItem) mix=\(self.handles.last?.item?.audioMix != nil)")
                // [最终检查] 常见成因是 audioMix 在 item 已 ready 后才设上，AVFoundation 不接管。
                // 自动重挂一次：摘掉再设，并重开一轮自检；仍失败就保持橙色，交给日志定位。
                if let item = self.handles.last?.item,
                   !self.retriedItems.contains(ObjectIdentifier(item)) {
                    self.retriedItems.insert(ObjectIdentifier(item))
                    item.audioMix = nil
                    self.handles.removeAll { $0.item === item }
                    CrashLog.write("DSP", "retry attach after NOT-RUNNING")
                    _ = self.attach(to: item)
                }
            }
        }
    }

    /// 摘链。item 传 nil 时只做回收。
    func detach(from item: AVPlayerItem?) {
        if !Thread.isMainThread {
            DispatchQueue.main.async { [weak self] in self?.detach(from: item) }
            return
        }
        if let item = item, item.audioMix != nil {
            item.audioMix = nil
        }
        prune()
    }

    /// 回收已经 finalize 的引擎。只删 dead entry：item 已释放或 tap 已 finalize，
    /// 活着的链路永远不删（否则渲染线程会踩到释放后的内存）。
    private func prune() {
        if handles.isEmpty { return }
        // finalize 只标 retired；这里在主线程释放 passRetained 的 +1，再丢掉强引用
        for h in handles where h.engine.isRetired {
            AudioEffects.releaseRetained(h.engine)
        }
        handles.removeAll { $0.engine.isRetired }
    }

    /// finalize 在渲染线程调用，只投递到主线程；prune 实际执行释放。
    fileprivate static func releaseRetained(_ engine: AudioDSPEngine) {
        if Thread.isMainThread {
            Unmanaged.passUnretained(engine).release()
        } else {
            DispatchQueue.main.async { Unmanaged.passUnretained(engine).release() }
        }
    }
}


extension Notification.Name {
    /// 音效切换（内置预设或喜马预设）——Player 监听后做一次零距离 seek，强制重建音频链。
    static let audioEffectChanged = Notification.Name("dsp.effectChanged")
}
