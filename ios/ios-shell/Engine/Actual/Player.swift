import Foundation
import AVFoundation
import MediaPlayer
import UIKit
// 续播回退规则在引擎里（纯函数 + 单测），这里只调用，避免 Swift/Kotlin 两套口径

/// AVFoundation 的通知名在不同部署目标下是两套符号：
/// 新名（AVPlayerItemFailedToPlayToEndTimeNotification）在 iOS 11.2+ 才存在，
/// 老名（错误 key 字符串本身）在更老的系统上才是实际发出的那一个。
/// 用同一个 Notification.Name 同时挂两路，保证任何系统版本都有人接。
private enum AVCompatNames {
    /// 与新名同值；单独命名是为了在 grep 里能审计「老系统路径」是否在位
    static let failedToPlayToEnd = Notification.Name("AVPlayerItemFailedToPlayToEndTimeNotification")
    /// AVPlayerItem.newErrorLogEntryNotification（解码/网络错误日志新增）
    static let newErrorLogEntry = Notification.Name("AVPlayerItemNewErrorLogEntryNotification")
    static let failedToPlayToEndErrorKey = "AVPlayerItemFailedToPlayToEndTimeErrorKey"
}


/// AVURLAsset 走自定义 scheme 时，由这个 delegate 真正发请求并回填数据。
///
/// 为什么必须换成 `dshmedia://` 这种自定义 scheme：
/// AVFoundation 只在「系统网络栈认不出这个 scheme」时才调 resourceLoader。
/// 原样传 https:// 的话 delegate 永远不会被调用，挂与不挂没区别。
///
/// 为什么必须自己发请求：
/// ① `AVURLAssetHTTPHeaderFieldsKey` 是非公开 key，iOS 16+ 起不再稳定生效；
/// ② 就算生效，302 跳转到真实 CDN 后 AVFoundation **不再带 header**，
///    于是第二跳 403 → 永远不 readyToPlay → 起播超时（本次故障的直接成因）。
/// 自己发请求时我们要手动跟随 302 并重新带上 header（`viaRedirect: true`）。
///
/// 线程：`setDelegate(_, queue: .main)` 让 resourceLoader 的请求同步跑在主队列；
/// URLSession 也用 `delegateQueue: .main`，两边的回调因此落在同一个执行域。
/// Apple 文档明确：resourceLoader 的请求「在你的队列上同步处理」，URLSession 的
/// completion「在你的 operation queue 上调度」—— 都传主队列入即同域。
/// AVAssetResourceLoadingRequest 不是线程安全的，跨线程回填会随机崩在
/// `-[AVAssetResourceLoadingDataRequest respondWithData:]`。
private final class ResourceLoaderDelegate: NSObject, AVAssetResourceLoaderDelegate, URLSessionDataDelegate {
    /// 自定义 scheme。`dshmedia` 对应 http，`dshmedias` 对应 https。
    static let scheme = "dshmedia"
    /// URL 里的双斜杠（转义写法，避开注释剥离器）
    static let sep: String = "//"

    private let headers: [String: String]
    /// var 而不是 let：init 里要先建一个占位 session，super.init() 之后才能用 self 当 delegate。
    /// 回填没有独立队列：resourceLoader 与 URLSession 都落在主队列，见 init 注释。
    private var session: URLSession

    /// 已知容器类型（由 newItemWithLoader 按 URL 判定，和 AVURLAssetOutOfBandMIMETypeKey 同源）。
    /// B站 CDN 一律回 application/octet-stream，而 AVPlayer 只看响应头里的 Content-Type：
    /// 真机日志 loader resp mime=application/octet-stream + 只请求 bytes 0-1 就再无下文，
    /// 就是被这个通用类型挡住。首包来不及嗅探（只有 2 字节），必须提前告诉它。
    private let mimeHint: String?

    init(headers: [String: String], mimeHint: String? = nil) {
        self.headers = headers
        self.mimeHint = mimeHint
        // delegateQueue 必须给 .main：completionHandler 默认跑在 session 自己的后台队列，
        // 那里拿到 AVAssetResourceLoadingRequest 再 respond 就是跨线程 —— 真机随机崩。
        // 而 setDelegate(_, queue: .main) 也已指定主队列，两边同域后才安全。
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 15
        cfg.timeoutIntervalForResource = 60
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        // 单 host 连接压到 2：模板站普遍限并发，开太多会被风控
        cfg.httpMaximumConnectionsPerHost = 2
        // URLSession 必须挂 self 做 delegate：流式回填靠 didReceive response / didReceive data。
        // delegateQueue 用 .main，和 setDelegate(_, queue: .main) 同域 ——
        // AVAssetResourceLoadingRequest 不是线程安全的，跨线程回填会随机崩。
        // 先建一个空 session 占位，super.init() 之后换成本类做 delegate
        // （Swift 要求 super.init() 前不能用 self）。
        self.session = URLSession(configuration: cfg, delegate: nil, delegateQueue: .main)
        super.init()
        self.session.invalidateAndCancel()
        self.session = URLSession(configuration: cfg, delegate: self, delegateQueue: .main)
    }

    func tearDown() {
        session.invalidateAndCancel()
    }

    // MARK: scheme 互转

    static func isWrapped(_ u: URL) -> Bool {
        let sch = u.scheme ?? ""
        return sch.hasPrefix(scheme)
    }

    /// http(s)://host/path → dshmedia://host/path（https 走 dshmedias://）。
    /// 系统网络栈不认识 dshmedia(s)，才会把请求交给 resourceLoader。
    static func wrap(_ u: URL) -> URL? {
        let s = (u.scheme ?? "").lowercased()
        guard s == "http" || s == "https" else { return nil }
        guard let marker = u.absoluteString.range(of: Self.sep) else { return nil }
        let tail = String(u.absoluteString[marker.lowerBound...])
        let prefix = (s == "https") ? "dshmedias" : "dshmedia"
        return URL(string: prefix + ":" + tail)
    }

    /// dshmedia(s)://host/path → http(s)://host/path
    static func unwrap(_ u: URL) -> URL? {
        let s = (u.scheme ?? "").lowercased()
        guard s == "dshmedia" || s == "dshmedias" else { return nil }
        guard let marker = u.absoluteString.range(of: Self.sep) else { return nil }
        let tail = String(u.absoluteString[marker.lowerBound...])
        let prefix = (s == "dshmedias") ? "https" : "http"
        return URL(string: prefix + ":" + tail)
    }

    // MARK: AVAssetResourceLoaderDelegate

    /// Range 上界；nil = open-ended（不写结束位置）。
    /// AVFoundation 对 open-ended 请求可能给 requestedLength == Int.max，
    /// 直接 `offset + Int64(len) - 1` 会整数溢出 trap。
    private static func rangeUpperBound(offset: Int64, length: Int, requestsAll: Bool) -> Int64? {
        guard offset >= 0, length > 0, !requestsAll, length != Int.max else { return nil }
        let len = Int64(length)
        guard len <= Int64.max - offset else { return nil }
        return offset + len - 1
    }

    /// 登记表：loadingRequest → 它的底层 dataTask。
    /// 用途只有一个：didCancel 时真正把网络请求掐掉。没有它，用户快速切集会留下
    /// 一堆还在下载的 task，把源站并发占满（模板站限 1~2 并发），下一集就永远拿不到数据。
    private var tasks: [ObjectIdentifier: URLSessionDataTask] = [:]

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
                        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest) -> Bool {
        guard let wrapped = loadingRequest.request.url, let orig = Self.unwrap(wrapped) else {
            loadingRequest.finishLoading(with: NSError(domain: "dshmedia", code: -1,
                                                       userInfo: [NSLocalizedDescriptionKey: "scheme 还原失败"]))
            return false
        }
        var req = URLRequest(url: orig)
        req.httpMethod = "GET"
        req.timeoutInterval = 15
        // identity：不接受 gzip，否则 AVFoundation 拿到的 length 和实际字节对不上
        req.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }

        let dataRequest = loadingRequest.dataRequest
        let offset = dataRequest?.requestedOffset ?? 0
        let len = dataRequest?.requestedLength ?? 0
        let requestsAll = dataRequest?.requestsAllDataToEndOfResource ?? false
        if dataRequest == nil {
            // AVFoundation 的第一条请求是纯 content-info（dataRequest == nil）：
            // 它只想拿到「总长度 + 类型」，不想要任何音频字节。
            // 这里如果不设 Range，就会变成整集 GET —— 60MB 的集在弱网下必然把
            // 15 秒请求超时和 60 秒资源超时撞满，用户看到的就是「12 秒起播超时」。
            // 用 bytes=0-1 探两个字节：长度信息就在 Content-Range 的 /TOTAL 里。
            req.setValue("bytes=0-1", forHTTPHeaderField: "Range")
        } else if offset > 0, len > 0 {
            // 只要需要的那一段，不强求整集；open-ended 时不带结束位置，禁止 Int.max 参与加法
            if let upper = Self.rangeUpperBound(offset: offset, length: len, requestsAll: requestsAll) {
                req.setValue("bytes=\(offset)-\(upper)", forHTTPHeaderField: "Range")
            } else {
                req.setValue("bytes=\(offset)-", forHTTPHeaderField: "Range")
            }
        } else if offset > 0 {
            req.setValue("bytes=\(offset)-", forHTTPHeaderField: "Range")
        } else if len > 0 {
            // 从头读、且只要 len 个字节：首次起播就是这条，必须带上结束位置，
            // 否则又退化成整集下载（流式能起播，但流量和内存都不该这么花）
            if let upper = Self.rangeUpperBound(offset: 0, length: len, requestsAll: requestsAll) {
                req.setValue("bytes=0-\(upper)", forHTTPHeaderField: "Range")
            } else {
                req.setValue("bytes=0-", forHTTPHeaderField: "Range")
            }
        }

        // 流式：dataTask 一收到 response / data 就回填，不等整集下完。
        // 这是「12 秒不 ready」在新方案下仍会复现的根本原因：
        // 60MB 的集用 dataTask 全缓冲，弱网下 60 秒才 finishLoading，AVPlayer 永远等不到首字节。
        let task = session.dataTask(with: req)
        tasks[ObjectIdentifier(loadingRequest)] = task
        if let r = req.value(forHTTPHeaderField: "Range") {
            originalRange[ObjectIdentifier(task)] = r
        }
        pendingRequests[task.taskIdentifier] = Pending(lr: loadingRequest, base: 0, written: 0, fulfilled: false)
        task.resume()
        return true
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
                        didCancel loadingRequest: AVAssetResourceLoadingRequest) {
        let key = ObjectIdentifier(loadingRequest)
        guard let t = tasks.removeValue(forKey: key) else { return }
        pendingRequests.removeValue(forKey: t.taskIdentifier)
        t.cancel()                       // 必须真取消：否则切集后旧集还在后台吃带宽
        CrashLog.write("PLAY", "loader cancel task=\(t.taskIdentifier)")
    }

    /// 每个任务的状态。acc 是「字节流里已经处理到哪」，不需要缓存整段 Data。
    private struct Pending {
        let lr: AVAssetResourceLoadingRequest
        let base: Int64        // 本次响应 0 字节对应文件里的偏移（206 从 Content-Range 取，200 为 0）
        var written: Int64     // 已经向 dataRequest 写过去的字节数
        /// 已经写够 AVFoundation 要的区间，是**我们自己**主动 cancel 的。
        /// 那种情况 didCompleteWithError 会带一个 -999 进来 —— 那是取消不是失败，
        /// 必须按成功收尾，否则 item 被判 failed，界面报「请求被系统中断」，又播不了。
        var fulfilled: Bool
    }
    private var pendingRequests: [Int: Pending] = [:]

    // MARK: URLSessionDataDelegate

    /// 收到响应头：立刻回填 contentInformationRequest 并放行。
    /// 同时在这里就把 200/206 的基准偏移算好，后面切片全靠它。
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask,
                    didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard var st = pendingRequests[dataTask.taskIdentifier] else {
            completionHandler(.cancel)
            return
        }
        // 首包实况必须在任何提前 return 之前记：4xx/5xx 走的是下面的 finishLoading 分支，
        // 不先记的话起播超时会被误报成「没有任何响应」而不是「CDN 拒绝」。
        let httpInfo = response as? HTTPURLResponse
        let totalLength = Self.contentRangeTotal(response) ?? (httpInfo?.expectedContentLength ?? 0)
        let acceptRanges = (httpInfo?.value(forHTTPHeaderField: "Accept-Ranges") ?? "").lowercased()
        let rangeOK = (httpInfo?.statusCode == 206) || acceptRanges.contains("bytes")
        Self.recordProbe(status: httpInfo?.statusCode ?? 0, totalLength: totalLength,
                         rangeOK: rangeOK, mime: response.mimeType ?? "-")
        if let http = response as? HTTPURLResponse, http.statusCode >= 400 {
            st.lr.finishLoading(with: NSError(domain: NSURLErrorDomain, code: http.statusCode,
                                              userInfo: [NSLocalizedDescriptionKey: "HTTP \(http.statusCode)"]))
            pendingRequests.removeValue(forKey: dataTask.taskIdentifier)
            tasks.removeValue(forKey: ObjectIdentifier(st.lr))
            completionHandler(.cancel)
            return
        }
        let base = Self.contentRangeStart(response)      // 200 → 0；206 → Content-Range 起点
        let codeText = httpInfo.map { String($0.statusCode) } ?? "-"
        let mimeText = response.mimeType ?? "-"
        let crText = httpInfo?.value(forHTTPHeaderField: "Content-Range") ?? "-"
        let acrText = httpInfo?.value(forHTTPHeaderField: "Accept-Ranges") ?? "-"
        CrashLog.write("PLAY", "loader resp code=" + codeText + " mime=" + mimeText
                        + " len=" + String(totalLength) + " range=" + (rangeOK ? "1" : "0")
                        + " cr=" + crText + " acr=" + acrText)
        // 【引擎之外的网络实况】引擎把地址解析出来以后，CDN 这边到底回了什么。
        // 与引擎侧的 NET 行同一个 tag：排障时 grep NET 就能把「解析出地址」和「真去取流」串成一条线，
        // 分得清「源解析不出地址」和「地址拿到了但 CDN 回 403/超时」。
        CrashLog.write("NET", "loader resp host=" + (response.url?.host ?? "-") + " status=" + codeText
                        + " bytes=" + String(totalLength) + " range=" + (rangeOK ? "1" : "0"),
                       level: CrashLog.Level.info)
        st = Pending(lr: st.lr, base: base, written: 0, fulfilled: false)
        pendingRequests[dataTask.taskIdentifier] = st

        // 关键：contentLength 必须是整个文件长度（Content-Range 的 /total），
        // contentType 必须是 UTI 而不是 MIME。填错 AVPlayer 会拒播或以为整集只有几十 KB。
        if let info = st.lr.contentInformationRequest, let http = response as? HTTPURLResponse {
            // contentLength 必须是资源真实总长；Int64.max 是「未知」哨兵，不能直接当长度写回。
            if totalLength > 0, totalLength != Int64.max {
                info.contentLength = totalLength
            }
            // B 站 CDN 一律回 application/octet-stream：光看响应头 AVPlayer 认不出容器，
            // 直接 -12847。同一个 URL 之前嗅到过就用缓存，没嗅到先沿用服务器的 MIME，
            // 等第一块数据到了再按魔数纠正（见 didReceive data）。
            let urlKey = st.lr.request.url?.absoluteString ?? ""
            let cached = Self.sniffedMime[urlKey]
            let serverMime = http.mimeType
            // 顺序：嗅探缓存 > URL 已知容器(hint) > 服务器 MIME。
            // 服务器给 application/octet-stream 时后两者必须有，否则 AVPlayer 直接放弃。
            let useMime = Self.isGenericMime(serverMime)
                ? (cached ?? mimeHint ?? serverMime)
                : serverMime
            info.contentType = Self.uti(forMime: useMime)
            let mimeText = serverMime ?? "-"
            let useText = useMime ?? "-"
            let utiText = info.contentType ?? "-"
            let cacheText = cached == nil ? "" : " sniff=cached"
            let logLine = "loader mime→uti mime=" + mimeText + " use=" + useText + " uti=" + utiText + cacheText
            CrashLog.write("PLAY", logLine)
            // 只有服务器真接受 Range（206 或声明了 Accept-Ranges）才敢说支持，
            // 否则 AVPlayer 会发起中段请求，而服务器只回 200 全量，等于白拉整集
            // 【v1.4.9】只有 206，或 Accept-Ranges 明确含 "bytes" 时才算支持。
            // 旧写法是「!= none」，nil（没这个头）也会被当成支持 —— 服务器根本没实现 Range，
            // AVPlayer 却会一直发中段请求，拿到 200 全量后卡住。
            info.isByteRangeAccessSupported = rangeOK
        }
        // 服务器忽略 Range 回了 200，但 AVFoundation 要的是中段：立刻判死，
        // 别让用户对着"正在连接"等到 20 秒。
        if base == 0, let dr = st.lr.dataRequest, dr.requestedOffset > 0,
           let http = response as? HTTPURLResponse, http.statusCode == 200,
           http.expectedContentLength > 0,
           Int64(http.expectedContentLength) <= dr.requestedOffset {
            st.lr.finishLoading(with: NSError(domain: "dshmedia", code: -2, userInfo: [
                NSLocalizedDescriptionKey: "服务器忽略 Range 且长度不足（need \(dr.requestedOffset)）"]))
            pendingRequests.removeValue(forKey: dataTask.taskIdentifier)
            tasks.removeValue(forKey: ObjectIdentifier(st.lr))
            completionHandler(.cancel)
            return
        }
        completionHandler(.allow)
    }

    /// 收到数据块：按「当前需要的区间」切片立即 respond。
    /// 连续流的偏移 = base + written；只有落在 [requestedOffset, +requestedLength) 里的部分才写。
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard var st = pendingRequests[dataTask.taskIdentifier] else { return }
        // 第一块、且确实从文件 0 开始：按前 64 字节的容器魔数纠正 MIME。
        // 只改 contentType（见 applySniffedMime），Range / 206 / 切片逻辑一律不碰。
        if st.written == 0, st.base == 0, let reqURL = st.lr.request.url,
           let sniffed = Self.sniffMIME(data) {
            // ftyp 有两种：DASH 音频分片（.m4s/.m4a）和 durl 那种带视频轨的 .mp4。
            // 后者标成 audio/mp4 会让 AVPlayer 按纯音频容器解析、一直不就绪，按 URL 分一下。
            let mime = sniffed == "audio/mp4"
                ? Self.mp4MIMEType(for: Self.unwrap(reqURL) ?? reqURL) : sniffed
            let urlKey = reqURL.absoluteString
            Self.rememberSniffedMime(mime, for: urlKey)
            Self.applySniffedMime(mime, to: st.lr)
            let hex = data.prefix(8).map { String(format: "%02X", Int($0)) }.joined(separator: " ")
            CrashLog.write("PLAY", "loader sniff mime=" + mime
                            + " uti=" + Self.uti(forMime: mime) + " head=" + hex)
        }
        Self.addProbeBytes(data.count)
        guard let dr = st.lr.dataRequest else { st.written += Int64(data.count); pendingRequests[dataTask.taskIdentifier] = st; return }
        let chunkStart = st.base + st.written
        st.written += Int64(data.count)
        pendingRequests[dataTask.taskIdentifier] = st

        let wantLo = dr.requestedOffset
        // requestedLength 是 Int，offsets 是 Int64 —— 必须显式转，不然编译期就报
        // binary operator '+' cannot be applied to operands of type 'Int64' and 'Int'。
        // 【G4】open-ended 请求的 requestedLength 可能是 Int.max：先判开区间，禁止 Int64 加法溢出。
        let requestedLength = dr.requestedLength
        let length64 = requestedLength > 0 ? Int64(requestedLength) : 0
        let openEnded = requestedLength == Int.max
            || requestedLength <= 0
            || dr.requestsAllDataToEndOfResource
            || length64 > Int64.max - wantLo
        let wantHi = openEnded ? Int64.max : wantLo + length64
        let chunkHi = chunkStart + Int64(data.count)
        // 200 响应 + 要求中段：数据从 0 开始，要丢掉前面的 (wantLo - 0) 字节
        let lo = max(wantLo, chunkStart)
        let hi = min(wantHi, chunkHi)
        if hi > lo {
            let off = Int(lo - chunkStart)
            let end = Int(hi - chunkStart)
            if end <= data.count, off < end {
                dr.respond(with: data.subdata(in: off..<end))
            }
        }
        // 已经写够了就不用再等剩下的字节（只有明确的区间请求才提前掐断）。
        // 掐之前先打 fulfilled：cancel 会让 didCompleteWithError 带一个 -999 回来，
        // 不标记的话会被当成真失败，界面直接跳「请求被系统中断」。
        if !openEnded, requestedLength > 0, wantHi != Int64.max,
           st.written >= wantHi - st.base {
            var done = pendingRequests[dataTask.taskIdentifier] ?? st
            done.fulfilled = true
            pendingRequests[dataTask.taskIdentifier] = done
            dataTask.cancel()
        }
    }

    /// 302 手动跟随：**不走 URLSession 自动跳转**，每跳重建 request 重新注入 headers 与 Range。
    /// 系统的 AVURLAsset 在跳转后会丢 header，xmcdn 第二跳因此 403 —— 这是我们自己跟随的全部理由。
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        guard let st = pendingRequests[task.taskIdentifier] else { completionHandler(nil); return }
        let hop = (redirectHops[ObjectIdentifier(task)] ?? 0) + 1
        redirectHops[ObjectIdentifier(task)] = hop
        guard hop <= 5 else {
            st.lr.finishLoading(with: NSError(domain: NSURLErrorDomain, code: NSURLErrorHTTPTooManyRedirects,
                                              userInfo: [NSLocalizedDescriptionKey: "跳转超过 5 次"]))
            pendingRequests.removeValue(forKey: task.taskIdentifier)
            tasks.removeValue(forKey: ObjectIdentifier(st.lr))
            completionHandler(nil)
            return
        }
        var r2 = request
        r2.httpMethod = "GET"
        r2.timeoutInterval = 15
        r2.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        for (k, v) in headers { r2.setValue(v, forHTTPHeaderField: k) }
        if let range = originalRange[ObjectIdentifier(task)] {
            r2.setValue(range, forHTTPHeaderField: "Range")
        }
        CrashLog.write("PLAY", "redirect hop=\(hop) -> \(request.url?.host ?? "?")")
        completionHandler(r2)
    }

    /// 完成：成功就 finishLoading，失败就 finishLoading(with:)
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        defer {
            redirectHops.removeValue(forKey: ObjectIdentifier(task))
            originalRange.removeValue(forKey: ObjectIdentifier(task))
        }
        guard let st = pendingRequests.removeValue(forKey: task.taskIdentifier) else { return }
        // didCancel 已经把它从表里摘掉，这里就不再回调（避免 finishLoading 两次）
        tasks.removeValue(forKey: ObjectIdentifier(st.lr))
        // 【NET 收尾】成功/失败/被我们自己掐断都留一条：
        // 起播失败时只看得到「没播起来」，看不出是 CDN 断流还是我们按了取消。
        let netErrCode = (error as NSError?)?.code ?? 0
        CrashLog.write("NET", "loader done host=" + (task.originalRequest?.url?.host ?? "-")
                        + " err=" + String(netErrCode) + " fulfilled=" + (st.fulfilled ? "1" : "0"),
                       level: error == nil ? CrashLog.Level.info : CrashLog.Level.warn)
        if let e = error as NSError?, e.code == NSURLErrorCancelled {
            if st.lr.isFinished { return }
            if st.fulfilled {
                // 我们自己写够了才掐的，-999 只是取消通知，按成功收尾
                st.lr.finishLoading()
                return
            }
        }
        if let error = error, !st.fulfilled {
            st.lr.finishLoading(with: error)
            return
        }
        // 走到这里说明数据已按片回填完，收尾
        if !st.lr.isFinished { st.lr.finishLoading() }
    }

    private var redirectHops: [ObjectIdentifier: Int] = [:]
    private var originalRange: [ObjectIdentifier: String] = [:]
    /// Content-Range 的 /total 段（整集字节数）。取不到返回 nil。
    private static func contentRangeTotal(_ resp: URLResponse?) -> Int64? {
        guard let http = resp as? HTTPURLResponse, http.statusCode == 206,
              let cr = http.value(forHTTPHeaderField: "Content-Range"),
              let slash = cr.lastIndex(of: "/") else { return nil }
        let s = cr[cr.index(after: slash)...].trimmingCharacters(in: .whitespaces)
        guard let v = Int64(s), v > 0 else { return nil }
        return v
    }

    /// MIME → UTI。给错的 UTI 会让 AVPlayer 拒播，识别不了就交 public.audio 让它自己嗅探。
    private static func uti(forMime mime: String?) -> String {
        let m = (mime ?? "").lowercased()
        if m.contains("mpeg") { return "public.mp3" }
        if m.contains("mp4") || m.contains("m4a") || m.contains("aac") { return "public.mpeg-4-audio" }
        if m.contains("wav") { return "com.microsoft.waveform-audio" }
        return "public.audio"
    }

    /// 同一套 mp4 判定（OutOfBand MIME 与 sniff 共用）：
    /// DASH 音频分片 / 纯音频容器 → audio/mp4；B 站 durl（bilivideo 上的普通 .mp4，带视频轨）→ video/mp4。
    /// 其它站点的 ftyp 仍按 audio/mp4：它们绝大多数是纯音频 mp4，不能因为没写扩展名就改标成视频。
    static func mp4MIMEType(for url: URL) -> String {
        let s = url.absoluteString.lowercased()
        if s.contains(".m4s") || s.contains(".m4a") || s.contains(".aac") { return "audio/mp4" }
        if (url.host ?? "").lowercased().contains("bilivideo") { return "video/mp4" }
        return "audio/mp4"
    }

    // MARK: 首包实况（起播超时归因）

    /// 最近一次响应实况。只用于错误文案归因，不参与播放决策。
    /// 主队列读写（delegateQueue 与 resourceLoader 都是 .main）。
    struct ResponseProbe {
        var status: Int = 0
        var totalLength: Int64 = 0
        var rangeOK = false
        var mime = "-"
        var receivedBytes: Int64 = 0
        var at = Date.distantPast
    }

    private static var probe = ResponseProbe()

    static func lastProbe() -> ResponseProbe { probe }
    static func resetProbe() { probe = ResponseProbe() }

    private static func recordProbe(status: Int, totalLength: Int64, rangeOK: Bool, mime: String) {
        probe = ResponseProbe(status: status, totalLength: totalLength, rangeOK: rangeOK,
                              mime: mime, receivedBytes: 0, at: Date())
    }

    private static func addProbeBytes(_ n: Int) {
        probe.receivedBytes += Int64(n)
    }

    // MARK: 容器嗅探（B 站 CDN 只回 application/octet-stream）

    /// 同一个 URL 嗅到的真实 MIME。AVFoundation 会对同一集发多次 Range 请求，
    /// 只有从偏移 0 开始的那次能看到文件头，后续请求靠这份缓存从一开始就是对的 UTI。
    /// 只在主队列读写：resourceLoader 队列和 URLSession delegateQueue 都是 .main（见 init）。
    private static var sniffedMime: [String: String] = [:]

    private static func rememberSniffedMime(_ mime: String, for url: String) {
        if sniffedMime.count > 64 { sniffedMime.removeAll() }   // 长播几小时也不会无限涨
        sniffedMime[url] = mime
    }

    /// 前 64 字节认容器；认不出返回 nil，调用方保持服务器原 MIME。
    /// - ftyp / styp：ISO BMFF（m4a / m4s / DASH 分片）→ audio/mp4
    /// - ID3v2 头、MPEG 帧同步（0xFFFB 等）→ audio/mpeg
    /// ADTS AAC 的同步字是 0xFFF1 / 0xFFF9，layer 位为 0，不能当 MP3 认。
    private static func sniffMIME(_ data: Data) -> String? {
        guard data.count >= 4 else { return nil }
        let head = [UInt8](data.prefix(64))
        if head.count >= 8,
           head[4] == 0x66, head[5] == 0x74, head[6] == 0x79, head[7] == 0x70 {
            return "audio/mp4"          // f t y p
        }
        if head.count >= 8,
           head[4] == 0x73, head[5] == 0x74, head[6] == 0x79, head[7] == 0x70 {
            return "audio/mp4"          // s t y p（DASH 媒体分片）
        }
        if head[0] == 0x49, head[1] == 0x44, head[2] == 0x33 {
            return "audio/mpeg"         // ID3
        }
        if head[0] == 0xFF, (head[1] & 0xE0) == 0xE0, (head[1] >> 1) & 0x03 != 0 {
            return "audio/mpeg"         // MPEG audio frame sync（0xFFFB…）
        }
        return nil
    }

    /// application/octet-stream 这类「什么都可能」的 MIME 才值得用嗅探结果替换。
    private static func isGenericMime(_ mime: String?) -> Bool {
        let m = (mime ?? "").lowercased().trimmingCharacters(in: .whitespaces)
        return m.isEmpty
            || m == "application/octet-stream"
            || m == "binary/octet-stream"
            || m == "application/binary"
            || m == "application/unknown"
    }

    /// 把嗅到的 MIME 写回 loadingRequest：只覆盖 contentType，不动 contentLength /
    /// isByteRangeAccessSupported（那两项由响应头决定）。
    private static func applySniffedMime(_ mime: String, to lr: AVAssetResourceLoadingRequest) {
        guard !lr.isFinished, let info = lr.contentInformationRequest else { return }
        let uti = Self.uti(forMime: mime)
        if info.contentType != uti { info.contentType = uti }
    }

    /// 206 响应的 Content-Range: bytes 0-1048575/5242880 → 0；200 响应 → 0
    private static func contentRangeStart(_ resp: URLResponse?) -> Int64 {
        guard let http = resp as? HTTPURLResponse, http.statusCode == 206,
              let cr = http.value(forHTTPHeaderField: "Content-Range"),
              let sp = cr.firstIndex(of: " "), let dash = cr.firstIndex(of: "-") else { return 0 }
        let s = cr[cr.index(after: sp)..<dash].trimmingCharacters(in: .whitespaces)
        return Int64(s) ?? 0
    }
}

/// 播放器。契约四态 → PlayerState。
/// 纪律：
///   - AVQueuePlayer 预插下一章，防章节间隙被系统挂起
///   - headers 由共享核心按 host 精确匹配过滤后原样注入（AVURLAssetHTTPHeaderFieldsKey），不加工
///   - 播放进度每 5 秒落一次 LocalStore，退出/切后台也能续上
/// 加固（播放链路异常位）：
///   - item.status / AVPlayerItemFailedToPlayToEndTime / AVPlayerItemPlaybackStalled 三路监听，
///     404、HTML 错误页、断网都落到 .error 并给真实原因，不再永久 loading
///   - 每次换章先 detach 旧 item 的观察（KVO + 通知）、清 item 级 timeObserver，防重复注册
///   - state 只走 apply() 单一入口，允许集合显式列出，卡死态可在 error 里点播放重试
///   - 播放地址请求带代际号，快速连点两集时晚到的旧响应直接丢弃
///   - 切章 / 暂停 / 停止 / 后台 / 前后台切换 / 即将退出，全部强制落一次进度
@MainActor
final class Player: NSObject, ObservableObject {
    var currentSourceId: String = "ximalaya-open"

    static let shared = Player()

    enum PlayerState: String {
        case playing = "播放中", paused = "已暂停", loading = "解析地址…",
             error = "播放失败", stopped = "已停止"
    }

    @Published private(set) var state: PlayerState = .stopped
    @Published private(set) var nowPlaying: String = ""

    /// 自动连播停下的位置要同步到标题，否则用户看到「第2集」却被告知第4集不可播
    func setNowPlayingTitle(_ t: String) { nowPlaying = t }
    /// 是否展示全屏播放页（迷你条点击 → true；全屏页下拉关闭 → false）
    /// 放在 Player 上而不是根视图，是因为「播完自动进全屏」「错误页跳播放」都要能触发它。
    @Published var showFullScreen: Bool = false
    @Published private(set) var errorText: String?
    @Published private(set) var position: Double = 0        // 0...1
    @Published private(set) var elapsedText: String = "0:00"
    @Published private(set) var durationText: String = "0:00"
    /// 失败后可点的补救动作（有值 = 播放页显示「重试」按钮）
    @Published private(set) var canRetry: Bool = false
    /// 起播进度的口语化提示（「正在取地址…」「正在连接…」「正在解码…」），
    /// 与 state 分开：state 只有 4 态，用户需要知道「卡在哪一步」。
    @Published private(set) var stageHint: StartStage = .idle

    /// 起播四阶段。失败文案必须带上它，否则用户只会看到「播放失败」四个字。
    enum StartStage: String {
        case idle, resolving, connecting, decoding, playing
        var label: String {
            switch self {
            case .idle, .resolving: return "正在取地址…"
            case .connecting: return "正在连接源站…"
            case .decoding: return "正在解码…"
            case .playing: return "播放中"
            }
        }
    }

    private let queue: AVQueuePlayer = {
        let p = AVQueuePlayer()
        // 【2026-12-02 真机证据】B站单集 9 小时 / 370MB 的 dash 音频，地址实测 206 正常，
        // 但 AVPlayer 默认 automaticallyWaitsToMinimizeStalling=true：它要攒够缓冲才 ready，
        // 大文件在移动网络下 20 秒都攒不到 → 我们自己的看门狗判死，用户看到「加载失败」。
        // 关掉它，首包到手就能起播；弱网卡顿由系统自适应 + 我们的 errorText 兜。
        p.automaticallyWaitsToMinimizeStalling = false
        return p
    }()
    /// 改变播放位置命令 / 进度条的分母（P2-6）：
    /// currentDuration 在空队列或刚起播时是 0，直接 max(d, 1) 只能挡住 0，挡不住 NaN，
    /// 结果 0/1 或 NaN 传给 seek，进度条不收敛。这里先判 isFinite && > 0。
    private var safeDuration: Double {
        let d = currentDuration
        guard d.isFinite, d > 0 else { return 1 }
        return d
    }
    /// AVQueuePlayer 没有 .duration；统一从 currentItem 取（换章时随 item 更新）
    private var currentDuration: Double {
        guard let d = queue.currentItem?.duration.seconds, d.isFinite, d > 0 else { return 0 }
        return d
    }
    private var current: SharedBridge.EpisodeRow?
    private var currentBook: SharedBridge.BookCard?

    // ---------- 状态机 ----------
    // 原实现里 state 有 14 处直接赋值，.error 之后只有重新点一集才能动，
    // 播放页的播放键在 .error 时被 disabled —— 用户就卡死在死界面上。
    // 现在只走 apply()：单一入口 + 显式允许集合，越界动作被拒绝而不是静默写脏。

    private func apply(_ next: PlayerState) {
        guard next != state else { return }
        let allowed: [PlayerState: Set<PlayerState>] = [
            // 【2026-12-09 修】.stopped → .paused 是「冷启动恢复上次播放」唯一入口
            // （restoreLastPlaybackIfNeeded）。之前漏了它 → 恢复时状态被静默拒绝、
            // 停在 .stopped，连带 PlayerView 播放键 disabled、MiniPlayerBar/BottomDock
            // 判定 shouldShow=false 整条消失 —— 用户看到的就是「清后台重开进度丢了」。
            .stopped: [.loading, .paused, .stopped],
            .loading: [.playing, .paused, .error, .stopped],
            .playing: [.paused, .loading, .error, .stopped],
            .paused:  [.playing, .loading, .error, .stopped],
            // 失败态只能被「重新播」「显式重试」「停止」带走，杜绝 loading 卡死
            .error:   [.loading, .stopped, .error]
        ]
        guard (allowed[state] ?? []).contains(next) else {
            #if DEBUG
            debugPrint("[Player] 拒绝非法状态迁移 " + state.rawValue + " -> " + next.rawValue)
            #endif
            return
        }
        state = next
        if next != .error { canRetry = false }
        // 注意：这里不直接刷锁屏信息。apply 在 init 的观察回调里也会触发，
        // 那时 self 还没完全构造好；统一由各动作在改完状态后显式刷新。
    }

    /// 取播放地址失败 → 有集在手就允许重试
    private func failAddress(_ msg: String) {
        cancelStartWatchdog(reachedReady: nil)
        // [复核2 R3] 同集重试失败时 trackId/sourceId 没变，证据不会自动失效，
        // banner 会继续显示上一轮成功起播的档位 —— 那是旧事实，必须清掉。
        actualQualityTrackId = 0
        CrashLog.playbackFailed(
            book: currentBook?.title ?? "?",
            episode: current?.title ?? "?",
            trackId: current?.trackId ?? 0,
            source: currentSourceId, reason: "ADDR: " + msg)
        stageHint = .idle
        errorText = "取地址失败：" + msg      // 阶段前缀：用户能分清是引擎侧还是播放器侧
        canRetry = (current != nil)
        resetPipeline()          // 连地址都没拿到，旧 item 必须清掉，否则界面还会插一句旧集
        apply(.error)
        updateNowPlayingInfo()
        startAutoSourceFallback(baseMessage: errorText ?? "取地址失败")
    }

    // MARK: - 自动换源：实现（阶段 C1）

    /// 【P0-1】这个地址是不是「明显不是网页」（音频直链或中转地址）。
    /// 判据与 `SharedBridge.looksLikeWebPage` 的前半段一致（扩展名 + 中转标记），只是取反：
    /// 那边的语义是「只认 6 种页面路径」，拿来当嗅探闸会把模板站的页面地址一起挡掉。
    private static func looksLikeMediaURL(_ url: String) -> Bool {
        let l = url.lowercased()
        let relayMarks = ["/redirect", "/play/", "/stream/", "/get-source/", "/meting/",
                          "/audiostream/", "/program/get-source/"]
        if relayMarks.contains(where: { l.contains($0) }) { return true }
        let media = [".mp3", ".m4a", ".m4s", ".m4b", ".aac", ".flac", ".wav", ".ogg", ".opus"]
        return media.contains { l.contains($0) }
    }

    /// 【A1 2026-12-11】本源取地址的**总预算**（秒）：从解析起点算起，主通道 / 原地址重试 /
    /// ① extract / ② ximalaya-open / ③ 嗅探 / ④ 会员网页兜底，每一步开始前都要问一次还剩多少，
    /// 每一步自己的上限再取 min(原上限, 剩余)。旧的 resolveWebBudget=20 只拦 ③④，
    /// 前面几步不看闸 —— 最坏仍是 12+12+15+∞+8+8 ≈ 40~50 秒。
    private static let resolveTotalBudget: TimeInterval = 10
    /// 每一步至少要剩这么多秒才值得发（不足就一步都不再跑，直接进统一失败收尾）。
    private static let resolveStepFloor: TimeInterval = 1.5
    /// ② 免登录源那条通道的自身上限（秒）：原来完全没有上限（引擎 HttpClient 最坏 45 秒）。
    private static let resolveSecondSourceCap: TimeInterval = 8

    /// 距离截止时刻还剩多少秒（负数 = 已经超了）。
    private static func remaining(until deadline: Date) -> TimeInterval {
        deadline.timeIntervalSinceNow
    }

    /// 预算闸：这一步还跑不跑。剩余不足 resolveStepFloor 就打一行日志并返回 false ——
    /// 调用方照常往下走，后面每一步同样被拦下，最终落进**统一的失败收尾**
    /// （failAddress / 后台挂起等回前台 / 会员墙温和路径三选一，语义一行不改）。
    private static func stepAllowed(_ step: String, until deadline: Date,
                                    track: Int64, started: Date) -> Bool {
        let left = remaining(until: deadline)
        guard left >= resolveStepFloor else {
            CrashLog.write("PLAY", "resolve budget exhausted step=\(step) track=\(track) since_ms=\(msSince(started))")
            return false
        }
        return true
    }

    private struct FallbackHit {
        let episode: SharedBridge.EpisodeRow
        let book: SharedBridge.BookCard
        let sourceId: String
        let episodes: [SharedBridge.EpisodeRow]
    }

    /// 取地址失败 → 在前台、同一本书、**每集最多 1 轮**（每轮最多 2 个源）的前提下，
    /// 自动去别的源找同一集。找不到就把「已试过几个源」写回错误文案；找到就直接起播
    /// （用户不用离开播放页）。连续 2 集都没命中才对这本书停手（见 autoFallbackMissStreak）。
    private func startAutoSourceFallback(baseMessage: String) {
        // 后台失败有 pendingAutoResume 那条路，这里不抢网络请求
        guard UIApplication.shared.applicationState == .active else { return }
        guard let ep = current, let book = currentBook, !book.title.isEmpty else { return }
        let bookKey = Self.displayKey(for: book)
        guard !bookKey.isEmpty else { return }

        // 熔断是「对这本书」的：换书重新数。
        if autoFallbackBookUrl != bookKey {
            autoFallbackBookUrl = bookKey
            autoFallbackMissStreak = 0
        }
        // 【A2 2026-12-11】次数按**集**记：以前复位键只有书，一本书只救 1 次，
        // 后面每一集撞墙都不再换源。同一集仍然最多 1 次（用户手动重试同一集不会反复换）。
        // 【2.7.1】试过的源跟次数用同一个复位点（原来按书累积）：一期白名单总共 3 个源，
        // 某集试一次就把剩下 2 个源全标成「试过」，后面每一集 candidates 全空 ——
        // 整本书实质上依然只救 1 次。
        let episodeKey = bookKey + "#" + String(ep.trackId)
        if autoFallbackEpisodeKey != episodeKey {
            autoFallbackEpisodeKey = episodeKey
            autoFallbackAttempts = 0
            autoFallbackTriedSources = []
        }
        guard autoFallbackAttempts < 1 else { return }
        // 【2.7.1】熔断：连续 2 集换源都没命中，这本书不再自动换源。
        // 清零点只有两个：换源命中后起播、用户手动点播（见 playEpisode 入口）。
        guard autoFallbackMissStreak < 2 else { return }

        let candidates = SharedBridge.allSources()
            .filter { src in
                src.id != currentSourceId
                    && src.detail && src.audio
                    && SourceSettings.isPhaseOne(src.id)
                    && !autoFallbackTriedSources.contains(src.id)
            }
            .prefix(2)
            .map(\.id)
        guard !candidates.isEmpty else { return }

        autoFallbackAttempts += 1
        for id in candidates { autoFallbackTriedSources.insert(id) }
        let gen = requestGeneration
        let bookTitle = book.title
        let episodeTitle = ep.title
        let epIndex = ep.index
        let epTrack = ep.trackId
        errorText = baseMessage + "（正在自动试其它源…）"
        autoFallbackTask?.cancel()
        autoFallbackTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let hit = await Self.probeSources(candidates, title: bookTitle,
                                              episodeTitle: episodeTitle, index: epIndex,
                                              budget: 8)
            // 这 8 秒里用户切了集 / 暂停 / 手动换源：结果作废，绝不抢播
            guard gen == self.requestGeneration else { return }
            guard let hit else {
                // 【2.7.1】这一集换源没命中：连续未命中 +1（满 2 之后这本书不再自动换源）。
                self.autoFallbackMissStreak += 1
                self.errorText = baseMessage + "（已自动试过 \(candidates.count) 个源）"
                CrashLog.write("PLAY", "auto-switch miss track=\(epTrack) tried=\(candidates.count) streak=\(self.autoFallbackMissStreak)")
                // 【A2】换源没找到：温和路径停在 .loading 等的就是这一刻，落回 .paused，
                // 用户点播放键走 resume() 重新解析这一集。.error 态（手动点播失败进来的）
                // 会被 apply 的允许集合拒绝，保持错误态不变。
                self.apply(.paused)
                return
            }
            CrashLog.write("PLAY", "auto-switch hit track=\(epTrack) -> \(hit.sourceId) ep=\(hit.episode.trackId)")
            self.playEpisode(hit.episode, book: hit.book, sourceId: hit.sourceId,
                             episodes: hit.episodes)
        }
    }

    /// 【A2 2026-12-11】连播撞上会员墙 / 不可播集：这是产品边界，不是故障。
    /// 温和呈现（不进 .error）+ 交给自动换源去别的源找同一集。
    /// 换源期间**不调 self.pause()**：pause() 会 BackgroundSession.noteUserPaused() 并落 .paused，
    /// 用户这时点播放键会走 resume() 把换源打断 —— 这里只停队列、保持 .loading。
    /// 两个调用点：`playEpisode` 的 `guard ep.playable`（列表阶段就不可播）与取地址失败的会员墙分支。
    private func gentleAutoAdvanceStop(ep: SharedBridge.EpisodeRow, reason: String) {
        autoAdvancing = false
        queue.pause()
        pendingAutoResume = nil
        apply(.loading)
        setNowPlayingTitle("第\(ep.index)集：\(ep.title)")
        stageHint = .idle
        errorText = "连播到此为止：" + reason
        updateNowPlayingInfo()
        // 找到就接着播（playEpisode 自己会重新挂 .loading），找不到才把文案补成「已自动试过 N 个源」并落 .paused。
        startAutoSourceFallback(baseMessage: errorText ?? "连播到此为止")
        // 换源没真的启动（不在前台 / 没有可试的源 / 这一集已经救过一次）：不能把用户留在 .loading
        // （播放键在 .loading 下点了没反应），直接落回 .paused，点播放键走 resume() 重新解析这一集。
        if autoFallbackTask == nil { apply(.paused) }
    }

    /// 一本书的稳定身份：进度键就是 sourceId+albumId+bookUrl，这里只要 bookUrl 足够。
    private static func displayKey(for book: SharedBridge.BookCard) -> String {
        let url = book.bookUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        if !url.isEmpty { return url }
        return book.title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 并发探两个源，谁先拿到「同一集」谁赢；总预算 8 秒。
    /// 并发而不是串行：坏源单次搜索就能吃到 9 秒上限、详情默认 32 秒，串行必然超预算。
    /// **只 cancel 任务没用** —— 桥接层的 await 不观察 Task.isCancelled，
    /// 必须把 CancelFlag 交给引擎，它才会真的中止请求并回调。
    private static func probeSources(_ sourceIds: [String], title: String,
                                     episodeTitle: String, index: Int32,
                                     budget: Double) async -> FallbackHit? {
        let flags = sourceIds.map { _ in SharedBridge.CancelFlag() }
        return await withTaskGroup(of: (hit: FallbackHit?, timedOut: Bool).self) { group in
            for (i, id) in sourceIds.enumerated() {
                let flag = flags[i]
                group.addTask {
                    let hit = await probeSource(id, title: title, episodeTitle: episodeTitle,
                                                index: index, cancel: flag)
                    return (hit, false)
                }
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(max(1, budget) * 1_000_000_000))
                if Task.isCancelled { return (nil, false) }
                for flag in flags { flag.cancel() }
                return (nil, true)
            }
            var misses = 0
            for await r in group {
                if let hit = r.hit {
                    group.cancelAll()
                    return hit
                }
                if r.timedOut {
                    group.cancelAll()
                    return nil
                }
                misses += 1
                if misses == sourceIds.count {
                    group.cancelAll()
                    return nil
                }
            }
            return nil
        }
    }

    /// 在单个源里找同一集：搜书名 → 同名优先 → 取详情 → 同名集优先、其次同名集序号。
    /// 跨源 trackId 会撞号，所以**不按 trackId 找**；都对不上就放弃 ——
    /// 自动换源播错一集比失败更糟（用户不会盯着第一集标题看）。
    private static func probeSource(_ sourceId: String, title: String,
                                    episodeTitle: String, index: Int32,
                                    cancel: SharedBridge.CancelFlag) async -> FallbackHit? {
        guard !Task.isCancelled, !cancel.isCancelled else { return nil }
        guard let result = await SharedBridge.search(sourceId: sourceId, keywords: title,
                                                    page: 1, cancel: cancel) else { return nil }
        guard !Task.isCancelled, !cancel.isCancelled else { return nil }
        let cards = SharedBridge.cards(from: result)
        guard let card = cards.first(where: { $0.title == title }) ?? cards.first else { return nil }
        guard let detail = await SharedBridge.bookDetail(sourceId: sourceId, bookUrl: card.bookUrl,
                                                         cancel: cancel) else { return nil }
        guard !Task.isCancelled, !cancel.isCancelled else { return nil }
        let episodes = SharedBridge.rows(from: detail)
        guard !episodes.isEmpty else { return nil }
        let wanted = episodeTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let byTitle = wanted.isEmpty ? nil : episodes.first {
            $0.title.trimmingCharacters(in: .whitespacesAndNewlines) == wanted
        }
        let byIndex = episodes.first { $0.index == index }
        guard let ep = byTitle ?? byIndex, ep.playable else { return nil }
        let book = SharedBridge.card(from: detail.book)
        return FallbackHit(episode: ep, book: book, sourceId: sourceId, episodes: episodes)
    }

    /// 播放链路失败 → 记原因、落进度、给重试
    private func failPlayback(_ msg: String) {
        cancelStartWatchdog(reachedReady: nil)
        CrashLog.playbackFailed(
            book: currentBook?.title ?? "?",
            episode: current?.title ?? "?",
            trackId: current?.trackId ?? 0,
            source: currentSourceId, reason: "PLAY: " + msg)
        saveProgress(force: true)
        // 阶段前缀：加载阶段 / 解码阶段分开，用户截图能直接定位
        let stage: String = state == .playing ? "解码" : "加载"
        errorText = "【" + stage + "】" + msg
        stageHint = .idle
        canRetry = (current != nil)
        // 失败即清队列：AVQueuePlayer 留着 failed item 时会一直挂在 currentItem 上，
        // 后续 resume/skip 全都作用在这个死 item，表现为「点了没反应」
        resetPipeline()
        apply(.error)
        updateNowPlayingInfo()   // 锁屏上的比例要反映「停了」，不能还挂着 playing
    }

    /// 播放页「重试」按钮入口：地址过期/网络恢复后重新取地址起播
    func retry() {
        guard let ep = current else { return }
        playEpisode(ep, book: currentBook, sourceId: currentSourceId, episodes: currentEpisodes)
    }

    // ---------- 锁屏/控制中心/耳机线控 ----------
    // IPA 质检发现：全工程 0 处 MPRemoteCommandCenter，装上后锁屏无播放信息、
    // 耳机线控失效。听书 App 这是体验硬伤（开车/运动场景全靠线控）。
    // 闭包型 target 无法 removeTarget(nil)，object 换成 Player.shared 后，
    // 后续 alloc 出来的实例不再二次挂载；当前远程命令响应一律先查 isLive 守卫。

    private var remoteTargets: [(MPRemoteCommand, Any)] = []

    /// 续播 seek 等 duration 用的 KVO token（见 observeDurationForPendingSeek）
    private var pendingSeekDurationObs: NSKeyValueObservation?

    private func installRemoteCommands() {
        let cc = MPRemoteCommandCenter.shared()
        let guardCmd: () -> Bool = { Player.shared.isLive }

        addRemote(cc.playCommand, guard: guardCmd) { [weak self] _ in
            guard let self else { return .commandFailed }
            // 失败态：线控播放键 = 重试（不用点亮屏幕回 App）
            if self.state == .error { self.retry(); return .success }
            self.resume()
            return .success
        }
        addRemote(cc.pauseCommand, guard: guardCmd) { [weak self] _ in
            self?.pause(); return .success
        }
        addRemote(cc.togglePlayPauseCommand, guard: guardCmd) { [weak self] _ in
            guard let self else { return .commandFailed }
            if self.state == .playing { self.pause() } else { self.resume() }
            return .success
        }
        // [复查I R5] 以前写死 10 秒，用户把快进改成 30 秒后锁屏仍显示 10 秒。
        let seekSecs = NSNumber(value: LocalStore.loadPlayPrefs().seekSeconds)
        cc.skipForwardCommand.preferredIntervals = [seekSecs]
        cc.skipBackwardCommand.preferredIntervals = [seekSecs]
        addRemote(cc.skipForwardCommand, guard: guardCmd) { [weak self] _ in
            self?.skip(true); return .success
        }
        addRemote(cc.skipBackwardCommand, guard: guardCmd) { [weak self] _ in
            self?.skip(false); return .success
        }
        // 蓝牙/车机/耳机线控的上一首/下一首：以前完全没注册，所以只能暂停播放。
        // 映射到章节切换，和播放页左右按钮同一套逻辑。
        cc.nextTrackCommand.isEnabled = true
        cc.previousTrackCommand.isEnabled = true
        addRemote(cc.nextTrackCommand, guard: guardCmd) { [weak self] _ in
            guard let self else { return .commandFailed }
            guard self.canGoNextChapter else { return .noSuchContent }
            self.goToChapter(offset: 1)
            return .success
        }
        addRemote(cc.previousTrackCommand, guard: guardCmd) { [weak self] _ in
            guard let self else { return .commandFailed }
            guard self.canGoPreviousChapter else { return .noSuchContent }
            self.goToChapter(offset: -1)
            return .success
        }
        addRemote(cc.changePlaybackPositionCommand, guard: guardCmd) { [weak self] ev in
            guard let self, let e = ev as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            // P2-6：分母不能是 0/NaN —— safeDuration 已判 isFinite 且 > 0
            self.seek(toFraction: e.positionTime / self.safeDuration)
            return .success
        }
    }

    private func addRemote(
        _ cmd: MPRemoteCommand,
        guard liveGuard: @escaping () -> Bool,
        handler: @escaping (MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus
    ) {
        // P1-04：用 addTarget(_:action:) 而不是闭包。
        // selector 由 Objective-C 运行时在主线程调用，天然隔离正确。
        // 闭包方式可能在任意线程触发，导致 @MainActor 越界。
        // 防御：同一个 command 重复注册会让 remoteHandlers 字典键覆盖、旧 handler 永久失效。
        // 历史上 playCommand 就因此在线控场景失灵过。
        if remoteHandlers[cmd] != nil {
            #if DEBUG
            debugPrint("[Player] 重复注册 remote command，已忽略：" + String(describing: cmd))
            #endif
            return
        }
        let token = cmd.addTarget(self, action: #selector(handleRemoteCommand(_:)))
        remoteTargets.append((cmd, token))
        // 保存 handler 供 selector 调用
        remoteHandlers[cmd] = { ev in
            guard liveGuard() else { return .commandFailed }
            return handler(ev)
        }
    }
    
    private var remoteHandlers: [MPRemoteCommand: (MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus] = [:]
    
    @objc private func handleRemoteCommand(_ event: MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus {
        let cmd = event.command
        return remoteHandlers[cmd]?(event) ?? .commandFailed
    }

    private func updateNowPlayingInfo() {
        // [复查I R1] 上一轮注册 next/previousTrack 时只在 init 里把 isEnabled 设成 true，
        // 之后再没更新过：播第 1 章或最后一章时锁屏/车机仍显示两个键可点，
        // 按下去只返回 .noSuchContent、毫无反应，用户以为按键坏了。
        // 可用态必须跟章节边界一致（与播放页左右按钮同一判据）。
        let cc = MPRemoteCommandCenter.shared()
        cc.nextTrackCommand.isEnabled = canGoNextChapter
        cc.previousTrackCommand.isEnabled = canGoPreviousChapter

        var info: [String: Any] = [:]
        info[MPMediaItemPropertyTitle] = current?.title ?? ""
        // 【S1】锁屏副标题：书名 + 可选的定时状态（未设定时后面什么都不加）
        let bookTitle = currentBook?.title ?? ""
        let sleepSuffix = nowPlayingSleepSuffix
        let artist = sleepSuffix.isEmpty ? bookTitle : "\(bookTitle) · \(sleepSuffix)"
        info[MPMediaItemPropertyArtist] = artist
        // 失败/停止时锁屏不能显示「正在播放」，否则系统会持续把 App 当活动播放器
        let live = (state == .playing)
        info[MPNowPlayingInfoPropertyPlaybackRate] = live ? 1.0 : 0.0
        let dur = currentDuration
        if dur.isFinite && dur > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = dur
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = queue.currentTime().seconds
        }
        // 【build197】锁屏封面也走 Layout.coverURL：协议相对 //imagev2...、未编码中文、旧的
        // 双 host 脏数据直接 URL(string:) 会解析失败或 404，锁屏就只剩灰块。
        if live, let u = currentBook?.coverUrl, let url = Layout.coverURL(u) {
            info[MPMediaItemPropertyArtwork] = Self.makeArtwork(url)
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info.isEmpty ? nil : info
    }

    /// 封面异步取 + 进程内缓存：原实现在 MPMediaItemArtwork 闭包里同步
    /// Data(contentsOf:) —— 锁屏每次布局都会在主线程上发起一次网络请求，
    /// 弱网下直接触发 watchdog 掉帧；断网时每次再等一轮超时。
    private static let artworkLock = NSLock()
    private static var artworkCache: [String: UIImage] = [:]

    private static func makeArtwork(_ url: URL) -> MPMediaItemArtwork {
        let key = url.absoluteString
        artworkLock.lock()
        let cached = artworkCache[key]
        artworkLock.unlock()
        return MPMediaItemArtwork(boundsSize: CGSize(width: 400, height: 400)) { size in
            if let img = cached { return img }
            artworkLock.lock()
            let hit = artworkCache[key]
            artworkLock.unlock()
            if let hit { return hit }
            if let d = try? Data(contentsOf: url), let img = UIImage(data: d) {
                artworkLock.lock(); artworkCache[key] = img; artworkLock.unlock()
                return img
            }
            return UIImage()
        }
    }

    private func clearNowPlaying() {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }
    /// 绑在当前 item 上的 timeObserver。全播放器只保留这一条秒表：
    /// 随 item 生命周期安装/移除（detachItem 配对），不再另挂实例级 observer（R1 B28）。
    private var itemObserver: Any?
    private weak var observedItem: AVPlayerItem?
    private var itemObservation: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?
    private var itemNotificationTokens: [NSObjectProtocol] = []
    private var lastSavedMs: Int64 = 0
    /// 快照恢复只尝试一次；异步 decode 期间重复调用不重复恢复。
    private var didStartSnapshotRestore = false
    /// 快照写盘节流：15s。force 时忽略。
    private var lastSnapshotAt = Date.distantPast
    private static let snapshotMinInterval: TimeInterval = 15
    /// 播放地址请求代际：每点一集 +1，晚到的旧响应丢弃
    private var requestGeneration: Int = 0
    /// 本次起播请求的起点（beginRequest 置位）：日志里量「点播 → 起播」的总耗时
    private var requestStartedAt = Date.distantPast

    /// 计时小工具：日志统一用毫秒，方便在真机上按字段对比改前改后
    static func msSince(_ date: Date) -> Int {
        max(0, Int(Date().timeIntervalSince(date) * 1000))
    }
    /// 当前这次起播是不是「自动连播触发的」。用于把会员限制降级成暂停提示，而不是错误页。
    private var autoAdvancing = false
    /// 下一次 playEpisode 是连播发起的（advanceAfterEnding 置 true，playEpisode 消费后清零）
    private var isAutoAdvancePending = false
    /// 正在后台挂着等地址的那一集（不落进度，避免把续播点写到错误位置）
    private var requestingEpisode = false
    /// 起播超时看门狗：URL 已拿到但 item 迟迟不 readyToPlay → 给可读文案 + 自动降级无 header 重试一次
    private var startWatchdog: Task<Void, Never>?
    /// 「已 ready 但时间不走」哨兵（与起播看门狗分开，ready 之后接手）
    private var progressWatchdog: Task<Void, Never>?
    /// 已经降级重试过的 trackId（同一个 item 只降级一次，防循环）
    private var fallbackTriedTrack: Int64 = -1

    // MARK: 自动换源（阶段 C1，2026-12-11）
    // 取地址失败后自动去别的源找同一集。规则写死在这里，别在 UI 层再长一套：
    // · 同一集只自动换 1 轮、每轮最多 2 个源；试过的源按**集**记（【2.7.1】，原来按书）；
    // · 连续 2 集换源都没命中才对这本书停手（【2.7.1】，手动点播 / 换源命中会清零）；
    // · 只在前台做（后台失败另有「回前台续播」的处理，别抢）；
    // · 切集 / 暂停 / 停止 / 手动操作都会取消它（requestGeneration 换代 + task.cancel）。
    private var autoFallbackBookUrl = ""
    private var autoFallbackAttempts = 0
    /// 【A2】换源次数的复位键（书 + 集）：换集就清零，同一集最多救 1 次。
    private var autoFallbackEpisodeKey = ""
    /// 【2.7.1】试过的源与 autoFallbackAttempts 同一个复位点（按集）。
    private var autoFallbackTriedSources: Set<String> = []
    /// 【2.7.1】连续多少集换源都没命中；>= 2 时对这本书停手。
    private var autoFallbackMissStreak = 0
    private var autoFallbackTask: Task<Void, Never>?
    /// 当前 item 的请求头（降级重试要用）
    private var currentHeaders: [String: String] = [:]
    /// 【R1 B27】当前 headers 里的 User-Agent 是引擎明确给的（true），还是 audioWithDefaultUA
    /// 补出来的（false）。2.7.1 统一补 UA 后 currentHeaders["User-Agent"] 永远非 nil，
    /// 「去 header 降级」需要这个标记才判断得出该不该丢掉 UA。
    private var currentHeadersHadExplicitUA = false
    /// 当前这次起播走的哪条路（local / remote / remote-loader），失败时决定回退策略
    private var viaOfCurrent: String = ""
    /// 当前 item 的源地址（重建立 AVURLAsset 用）
    private var currentAssetURL: URL?
    /// 未包装的原始 http(s) URL（loader 场景下 currentAssetURL 可能被 scheme 替换前的副本）
    private var currentOriginalURL: URL?
    /// 待执行的续播/跳片头位置（毫秒）。ready 之后由 applyPendingStartSeek() 校验后执行。
    private var pendingStartSeekMs: Int64?
    /// 本次起播的墙钟时刻。① 判断 stalled 是不是「起播阶段」 ② 计时播完的自动续章
    private var startedAt: Date = .distantPast
    /// AVAsset 只弱引用 resourceLoader 的 delegate，必须由我们强持有一份，
    /// 否则 item 还没 ready 就被释放 → 永远不 ready（这是最隐蔽的一条）。
    private var loaderRetainer: ResourceLoaderDelegate?

    /// 快进/快退是否可用：只有真的挂着 item 才能 seek（error/stopped 时队列是空的）
    var canSeek: Bool {
        guard state == .playing || state == .paused else { return false }
        return queue.currentItem != nil
    }

    /// 远程命令/后台回调只对活着的那个实例生效
    private var isLive: Bool { Player.shared === self }

    // ===== 睡眠定时 =====
    /// 用户是否手动取消过定时。取消后自动连播换章不得再按 prefs 自动重开。
    private var sleepCancelledByUser = false
    /// 按时间停：到点执行的截止时刻
    private var sleepDeadline: Date?
    /// 按章节停：还剩几章（<0 表示没启用）
    private var sleepChaptersLeft: Int = -1
    /// 「播完本集」模式：当前集自然播完后停止连播（一次性，不落盘）
    private var sleepEpisodeEnd = false
    /// 到点前 30 秒的音量渐弱任务
    private var sleepFadeTask: Task<Void, Never>?
    /// 【F1】渐弱开关由 PlayerView 的 @AppStorage 写入；这里只读同一 key（不新增 PlayPrefs 字段）
    private static let sleepFadeOutKey = "dsh.tingshu.sleep.fadeOut.v1"
    private var sleepFadeOutEnabled: Bool {
        UserDefaults.standard.bool(forKey: Self.sleepFadeOutKey)
    }

    /// 【S1】锁屏副标题要显示的定时状态：只在有时效时返回非空。
    /// 未设定时必须返回空串，拼装端才不会留下「书名 · 」这样的尾巴。
    private var nowPlayingSleepSuffix: String {
        switch sleepKind {
        case .time:
            guard let left = sleepSecondsLeft else { return "" }
            if left >= 60 {
                return String(format: "定时 %d:%02d", left / 60, left % 60)
            }
            return "定时 \(max(0, left))s"
        case .chapters:
            return "剩 \(sleepChaptersLeft) 章"
        case .episodeEnd:
            return "播完本集停"
        case nil:
            return ""
        }
    }

    /// 启动定时（minutes > 0 用时间；chapters > 0 用章节；episodeEnd = true 用「播完本集」）
    func startSleepTimer(minutes: Int, chapters: Int, episodeEnd: Bool = false) {
        sleepCancelledByUser = false
        stopSleepFade()
        var prefs = LocalStore.loadPlayPrefs()
        if episodeEnd {
            sleepDeadline = nil
            sleepChaptersLeft = -1
            sleepEpisodeEnd = true
        } else if minutes > 0 {
            sleepDeadline = Date().addingTimeInterval(TimeInterval(minutes * 60))
            sleepChaptersLeft = -1
            sleepEpisodeEnd = false
            prefs.sleepLastMinutes = minutes
        } else if chapters > 0 {
            sleepDeadline = nil
            sleepChaptersLeft = chapters
            sleepEpisodeEnd = false
            prefs.sleepLastChapters = chapters
        }
        LocalStore.savePlayPrefs(prefs)
        scheduleSleepCheck()
        updateNowPlayingInfo()
    }

    /// 取消定时
    func cancelSleepTimer() {
        sleepCancelledByUser = true
        sleepDeadline = nil
        sleepChaptersLeft = -1
        sleepEpisodeEnd = false
        stopSleepFade()
        sleepTimer?.invalidate()
        sleepTimer = nil
        updateNowPlayingInfo()
    }

    /// 按章节：消耗一章；返回 true 表示该停了
    private func consumeSleepChapter() -> Bool {
        guard sleepChaptersLeft > 0 else { return false }
        sleepChaptersLeft -= 1
        return sleepChaptersLeft == 0
    }

    private var sleepTimer: Timer?

    /// 停掉音量渐弱并还原到设置里的增益（取消定时 / 重新定时 / 定时到点都要还原）
    private func stopSleepFade() {
        sleepFadeTask?.cancel()
        sleepFadeTask = nil
        applyVolumeGain()
    }

    private func scheduleSleepCheck() {
        sleepTimer?.invalidate()
        sleepTimer = nil
        stopSleepFade()
        guard let deadline = sleepDeadline else { return }
        let interval = deadline.timeIntervalSinceNow
        guard interval > 0 else { pause(); cancelSleepTimer(); return }
        // 【F1】到点前 30 秒音量渐弱：按剩余时间把 queue.volume 线性压到 0。
        // 只对「按时间」模式生效；取消/重新定时由 stopSleepFade() 还原。
        if sleepFadeOutEnabled {
            let fadeLead = min(30.0, max(0, interval))
            sleepFadeTask = Task { @MainActor [weak self] in
                guard let self else { return }
                let delay = max(0, interval - 30)
                if delay > 0 {
                    try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                }
                guard !Task.isCancelled, self.sleepDeadline != nil else { return }
                let base = self.queue.volume
                let steps = max(1, Int(min(30, fadeLead)))
                for i in 1...steps {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    guard !Task.isCancelled else { return }
                    let remaining = max(0.0, 1.0 - Double(i) / Double(steps))
                    self.queue.volume = base * Float(remaining)
                }
            }
        }
        let t = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.pause()
                self.cancelSleepTimer()
            }
        }
        // 用 common 模式：默认 default 模式下用户滚动列表时定时器不触发，睡点会延后
        RunLoop.main.add(t, forMode: .common)
        sleepTimer = t
    }

    /// 重启 App 后按上次设置重新定时（prefs.sleepAutoEnable）
    /// 冷启动恢复「上次在听的那一集」。
    ///
    /// 【2026-11-26 修「清后台重开，悬浮条不出现」】
    /// Player 是单例，但进程重启后它的 state 是初始的 .stopped、nowPlaying 是空串，
    /// 而迷你条的显示条件是 `state != .stopped && !nowPlaying.isEmpty` —— 于是永远不显示。
    /// 以前也没有任何地方从历史记录里读回来，等于「重开 App 就忘了你在听什么」。
    ///
    /// 冷启动恢复：优先读 PlaybackSnapshot（队列/索引/进度/倍速），
    /// 快照不存在/损坏/过期/为空时才回落 recent；恢复成 .paused，不自动出声。
    /// 音频地址仍不预取（有时效，等用户点播放再取）。
    func restoreLastPlaybackIfNeeded() {
        guard state == .stopped, current == nil, !didStartSnapshotRestore else { return }
        didStartSnapshotRestore = true
        // 快照可能几百 KB：decode 在 LocalStore 的 detached task 里做，主线程只应用结果。
        Task { @MainActor [weak self] in
            let snapshot = await LocalStore.loadPlaybackSnapshot()
            guard let self, self.state == .stopped, self.current == nil else { return }
            if let snapshot, !snapshot.isExpired, !snapshot.episodes.isEmpty {
                self.restore(from: snapshot)
            } else {
                if snapshot != nil { LocalStore.clearPlaybackSnapshot() }
                self.restoreFromRecentIfNeeded()
            }
        }
    }

    /// 旧路径保留为兜底：快照不存在、损坏、过期或为空时走这里。
    private func restoreFromRecentIfNeeded() {
        guard state == .stopped, current == nil else { return }
        guard let last = LocalStore.loadRecent().first else { return }
        let ep = SharedBridge.EpisodeRow(
            title: last.episodeTitle,
            trackId: last.trackId,
            index: 0,
            durationMs: 0,
            coverUrl: last.coverUrl,
            url: last.episodeUrl
        )
        current = ep
        currentSourceId = last.sourceId
        // 【2026-11-27 修审计发现】光恢复 current 不够：用户按播放键走 resume() → retry()
        // → playEpisode(ep, book: currentBook) —— currentBook 是 nil 时 beginRequest 会把书身份清掉，
        // 于是「进度存到哪本书」丢失，下一次恢复会读错。
        // 用 Recent 里已有的字段拼一个最小 BookCard（只要 bookUrl 用于 BookKey/进度即可）。
        currentBook = SharedBridge.BookCard(
            bookUrl: last.bookUrl,
            title: last.bookTitle,
            author: "",
            coverUrl: last.coverUrl,
            albumId: SharedBridge.albumId(from: last.bookUrl),
            trackCount: 0,
            playCount: 0,
            isFinished: nil,
            intro: "",
            sourceId: last.sourceId
        )
        nowPlaying = last.episodeTitle
        // 恢复成 paused 而不是 playing：界面显示「有一条在听」，但不会自己出声。
        apply(.paused)
        // 进度键是 sourceId:albumId:bookUrl；用 albumId=0 拼 key 永远查不到（review task-12 #1）
        let saved = LocalStore.progress(for: BookKey(sourceId: last.sourceId,
            albumId: SharedBridge.albumId(from: last.bookUrl), bookUrl: last.bookUrl))
        if let saved, saved.trackId == last.trackId, saved.durationMs > 0 {
            position = min(1, max(0, Double(saved.positionMs) / Double(saved.durationMs)))
            elapsedText = fmt(saved.positionMs)
            durationText = fmt(saved.durationMs)
        } else {
            position = 0
            elapsedText = "0:00"
        }
        // 冷启动恢复时也要把这本书的待播列表读进内存：队列本身在 UserDefaults 里活得好好的，
        // 但「哪一条队列属于这本书」要靠 currentBook 定位 —— 不在这里读一次，
        // 杀 App 重开后队列面板就是空的，下一集也回落到章节顺序（用户会以为队列丢了）。
        syncQueueBook()
        CrashLog.write("PLAY", "restore last ep=\(last.episodeTitle) src=\(last.sourceId)")
    }

    /// 用快照恢复队列/索引/进度；不自动出声，状态固定 .paused。
    private func restore(from snapshot: LocalStore.PlaybackSnapshot) {
        guard !snapshot.bookUrl.isEmpty else { restoreFromRecentIfNeeded(); return }
        let sourceId = LocalStore.Progress.normalizeSourceId(snapshot.sourceId)
        let rows: [LocalStore.PlayQueueItem] = snapshot.episodes.map { e in
            LocalStore.PlayQueueItem(
                trackId: e.trackId,
                title: e.title,
                index: e.index,
                durationMs: e.durationMs,
                coverUrl: e.coverUrl,
                url: e.url,
                playable: e.playable,
                hint: e.hint,
                sourceId: sourceId,
                bookUrl: snapshot.bookUrl,
                albumId: snapshot.albumId,
                trackCount: (snapshot.bookTrackCount ?? 0) > 0 ? (snapshot.bookTrackCount ?? 0) : Int64(snapshot.episodes.count),
                bookTitle: snapshot.bookTitle,
                bookAuthor: "",
                bookCoverUrl: snapshot.coverUrl
            )
        }
        guard !rows.isEmpty else { restoreFromRecentIfNeeded(); return }
        let index = min(max(snapshot.currentIndex, 0), rows.count - 1)
        let row = rows[index]
        let ep = LocalStore.episodeRow(from: row)
        currentSourceId = sourceId
        currentBook = SharedBridge.BookCard(
            bookUrl: snapshot.bookUrl,
            title: snapshot.bookTitle,
            author: "",
            coverUrl: snapshot.coverUrl,
            albumId: snapshot.albumId,
            trackCount: (snapshot.bookTrackCount ?? 0) > 0 ? (snapshot.bookTrackCount ?? 0) : Int64(snapshot.episodes.count),
            playCount: 0,
            isFinished: nil,
            intro: "",
            sourceId: sourceId
        )
        current = ep
        nowPlaying = ep.title
        replaceEpisodeList(rows.map { LocalStore.episodeRow(from: $0) }, seed: ep.trackId)
        var restoredQueue = LocalStore.PlayQueue()
        restoredQueue.rows = rows
        restoredQueue.cursor = index
        playQueue = restoredQueue
        // 第一次起播时 beginRequest → syncQueueBook 会从 LocalStore 重读队列；
        // 必须把快照队列写回，否则刚恢复的队列会被旧磁盘队列覆盖。
        LocalStore.savePlayQueue(restoredQueue,
            for: BookKey(sourceId: sourceId, albumId: snapshot.albumId, bookUrl: snapshot.bookUrl))
        let dur = snapshot.durationMs > 0 ? snapshot.durationMs : ep.durationMs
        let pos = min(max(snapshot.positionMs, 0), max(dur, 0))
        position = dur > 0 ? min(1, max(0, Double(pos) / Double(dur))) : 0
        elapsedText = fmt(pos)
        durationText = fmt(dur)
        lastSavedMs = pos
        // 快照里的进度要写回 Progress：第一次点播放走 playEpisode → beginPlayback，
        // pending seek 读的是 LocalStore.progress，不写回会从上一条旧进度起播。
        LocalStore.saveProgress(.init(
            bookUrl: snapshot.bookUrl, title: snapshot.bookTitle,
            trackId: ep.trackId, episodeTitle: ep.title,
            positionMs: pos, durationMs: dur, updatedAt: snapshot.updatedAt,
            sourceId: sourceId, albumId: snapshot.albumId))
        apply(.paused)
        updateNowPlayingInfo()
        CrashLog.write("PLAY", "restore snapshot ep=\(ep.title) idx=\(index)/\(rows.count) pos=\(pos) key=\(snapshot.identityKey)")
    }

    func restoreSleepTimerIfNeeded() {
        // 用户手动取消过 → 本次会话不再自动恢复（否则自动连播会把它"复活"）
        guard !sleepCancelledByUser else { return }
        let prefs = LocalStore.loadPlayPrefs()
        guard prefs.sleepAutoEnable else { return }
        if prefs.sleepLastMinutes > 0 {
            startSleepTimer(minutes: prefs.sleepLastMinutes, chapters: 0)
        }
    }

    /// 当前书生效的播放配置（专辑值 > 全局默认）
    private var effectivePlayback: LocalStore.AlbumPlayback {
        guard let b = currentBook else {
            let prefs = LocalStore.loadPlayPrefs()
            var d = LocalStore.AlbumPlayback()
            d.speed = prefs.defaultSpeed
            d.skipIntroSec = prefs.defaultSkipIntroSec
            d.skipOutroSec = prefs.defaultSkipOutroSec
            d.volumeGainDb = prefs.volumeGainDb
            return d
        }
        let key = BookKey(sourceId: currentSourceId, albumId: b.albumId, bookUrl: b.bookUrl)
        return LocalStore.effective(for: key, prefs: LocalStore.loadPlayPrefs())
    }

    // ===== 供 UI 读取的只读快照 =====

    /// 当前生效倍速（UI 显示）
    var currentSpeed: Double { effectivePlayback.speed }
    /// 当前是否倒序
    var isReverseOrder: Bool { effectivePlayback.reverseOrder }
    /// 当前书生效的播放模式（按专辑存，和 reverseOrder 同一份配置）
    var playMode: PlayMode { effectivePlayback.playMode ?? .sequential }
    /// 当前播放的书（播放页读取配置用）
    var currentBookCard: SharedBridge.BookCard? { currentBook }
    /// 当前书的封面地址与书名，供播放页海报层读取。
    var currentCoverUrl: String { currentBook?.coverUrl ?? "" }
    var currentBookTitle: String { currentBook?.title ?? "" }
    /// 播放页第二行展示的「演播」。
    ///
    /// 【真机反馈 2026-12-12】以前只取 `author`（作者），而专辑页展示的是 `narrator`（演播者）——
    /// 同一本书在专辑页有演播者、进播放页却显示「演播未知」。这里优先取演播者，退回作者。
    var currentAuthor: String {
        guard let book = currentBook else { return "" }
        if !book.narrator.isEmpty { return book.narrator }
        return book.author
    }
    var currentBookUrl: String { currentBook?.bookUrl ?? "" }
    /// 当前书的分类串（喜马给的是 `玄幻,热血` 这种逗号分隔；没有就是空串）。
    /// 「猜你喜欢」用它做同类型过滤（2.8.10）。
    var currentCategories: String { currentBook?.categories ?? "" }
    var currentAlbumId: Int64 { currentBook?.albumId ?? 0 }
    var currentIsFavorite: Bool {
        guard let book = currentBook else { return false }
        return LocalStore.isFavorite(sourceId: currentSourceId,
                                     albumId: book.albumId, bookUrl: book.bookUrl)
    }
    var currentVolumeGainDb: Double { effectivePlayback.volumeGainDb }

    // ===== 音质证据（起播时写入，UI 只读）=====
    // 用户真机质疑「面板有 128k，但播放页一直显示仅标准」：面板读的是**探测结果**，
    // 而播放是不是真按 128k 走，只有起播那一刻的最终 URL 能证明。这里把证据链记下来：
    //   label = 选择阶段认定的档位（qualityPick）或 URL 反查/码率线索；
    //   host  = 最终 URL 的 host（不存完整 URL，避免把签名参数泄到 UI/日志）。
    // 空 label = 还没起播或判断不出来，UI 必须如实显示「未标注」，不能拿偏好冒充实际。
    private(set) var actualQualityLabel: String = ""
    private(set) var actualQualityHost: String = ""
    private(set) var actualQualityClue: String = ""
    private var actualQualityTrackId: Int64 = 0
    private var actualQualitySourceId: String = ""

    /// 证据只对「当前这一集 + 当前源」有效：换集/换源后旧的必须自动失效。
    private var actualQualityIsCurrent: Bool {
        actualQualityTrackId > 0
            && actualQualityTrackId == current?.trackId
            && actualQualitySourceId == currentSourceId
    }
    var currentActualQualityLabel: String { actualQualityIsCurrent ? actualQualityLabel : "" }
    var currentActualQualityHost: String { actualQualityIsCurrent ? actualQualityHost : "" }
    var currentActualQualityClue: String { actualQualityIsCurrent ? actualQualityClue : "" }

    // ===== 真实码率证据（字节 ÷ 时长，解码层能验证）=====
    // 档位 label 只能说明「探测时源说有这一档」，证明不了正在放的码率。
    // 这里用 AVPlayer 实际拿到的总字节（Content-Range/HEAD/本地文件）÷ 实际时长，
    // 算平均码率；拿不到任一项就明确写「无法测量」，绝不按 label 猜。
    private struct BitrateContext {
        let trackId: Int64
        let sourceId: String
        let startedAt: Date
        let urlDurationSec: Double?
        var bytes: Int64?
        var bytesSource: String
        var headTried: Bool
        var headPending: Bool
    }
    private var bitrateContext: BitrateContext?

    /// UI 快照：kbps == nil 时 note 一定非空，说明为什么测不出来
    struct BitrateEvidence {
        let kbps: Double?
        let bytes: Int64
        let seconds: Double
        let source: String
        let note: String
    }

    private(set) var actualBitrateKbps: Double?
    private(set) var actualBitrateBytes: Int64 = 0
    private(set) var actualBitrateSeconds: Double = 0
    private(set) var actualBitrateSource: String = ""
    private(set) var actualBitrateNote: String = ""
    private var actualBitrateTrackId: Int64 = 0
    private var actualBitrateSourceId: String = ""

    private var bitrateIsCurrent: Bool {
        actualBitrateTrackId > 0
            && actualBitrateTrackId == current?.trackId
            && actualBitrateSourceId == currentSourceId
    }

    /// nil = 还没起播/还没测出结果；kbps=nil + note = 明确测不出来
    var currentActualBitrate: BitrateEvidence? {
        guard bitrateIsCurrent, actualBitrateKbps != nil || !actualBitrateNote.isEmpty else { return nil }
        return BitrateEvidence(kbps: actualBitrateKbps, bytes: actualBitrateBytes,
                               seconds: actualBitrateSeconds, source: actualBitrateSource,
                               note: actualBitrateNote)
    }
    var sleepRemainingMinutes: Int {
        guard let sleepDeadline else { return 30 }
        return max(0, Int(ceil(sleepDeadline.timeIntervalSinceNow / 60)))
    }

    /// 当前定时模式。nil = 没开定时。
    /// 定时面板（ui-detail 负责的 PlayerView）用它决定显示「时间 / 章节 / 播完本集」：
    ///   .time       —— 配合 sleepSecondsLeft 画倒计时
    ///   .chapters   —— 配合 sleepChaptersRemaining 显示「还剩 N 章」
    ///   .episodeEnd —— 「播完本集」：当前集自然播完即停，一次性
    enum SleepKind {
        case time
        case chapters
        case episodeEnd
    }

    var sleepKind: SleepKind? {
        if sleepDeadline != nil { return .time }
        if sleepChaptersLeft > 0 { return .chapters }
        if sleepEpisodeEnd { return .episodeEnd }
        return nil
    }

    /// 是否正在定时（面板高亮/按钮文案用）
    var sleepIsActive: Bool { sleepKind != nil }

    /// 按时间定时的剩余秒数；按章节或未开启时为 nil
    var sleepSecondsLeft: Int? {
        guard let d = sleepDeadline else { return nil }
        return Int(max(0, d.timeIntervalSinceNow))
    }

    /// 按章节定时的剩余章数；按时间或未开启时为 0
    var sleepChaptersRemaining: Int { max(0, sleepChaptersLeft) }

    /// 章节列表的 UI 快照，避免视图层接触共享模型。
    struct ChapterSnapshot: Identifiable {
        let id: Int64
        let title: String
        let number: Int
        let trackId: Int64
    }

    var chapterSnapshots: [ChapterSnapshot] {
        currentEpisodes.map {
            ChapterSnapshot(id: $0.trackId, title: $0.title,
                            number: Int($0.index), trackId: $0.trackId)
        }
    }

    /// 这本一共多少章（0 = 上游没给）。章节面板用它显示「20/67」并判断要不要补全。
    var currentChapterTotal: Int { Int(currentBook?.trackCount ?? 0) }

    /// 章节列表是不是已经整本。
    /// total 未知（0）时看这一本有没有真的翻过全量 —— 不能拿「不知道」当理由说它齐了。
    var hasAllEpisodes: Bool { isEpisodeListComplete(total: currentChapterTotal) }

    var currentTrackId: Int64? { current?.trackId }
    /// 当前这一集的**原始地址**（与 `Recent.episodeUrl` 同口径）。书签存它，
    /// 跨源 / 换集跳转时才能直接起播，不必再拿专辑地址去猜单集。
    var currentEpisodeUrl: String { current?.url ?? "" }

    // MARK: - A-B 复读（按 trackId 存，播放页 fullScreenCover 收起后仍保留）
    struct ABRepeat {
        var startMs: Int64
        var endMs: Int64?
    }
    private var abByTrackId: [Int64: ABRepeat] = [:]

    func abStartMs(for trackId: Int64?) -> Int64? {
        guard let trackId, trackId > 0 else { return nil }
        return abByTrackId[trackId]?.startMs
    }

    func abEndMs(for trackId: Int64?) -> Int64? {
        guard let trackId, trackId > 0 else { return nil }
        return abByTrackId[trackId]?.endMs
    }

    /// 设置/清空 A 点。传 nil 等价于删除这一集的整个 A-B 区间。
    func setABStart(_ ms: Int64?, trackId: Int64?) {
        guard let trackId, trackId > 0 else { return }
        if let ms {
            abByTrackId[trackId] = ABRepeat(startMs: ms, endMs: nil)
        } else {
            abByTrackId.removeValue(forKey: trackId)
        }
        objectWillChange.send()
    }

    /// 设置/清空 B 点。没有 A 点时忽略（B 点没有起点可回跳）。
    func setABEnd(_ ms: Int64?, trackId: Int64?) {
        guard let trackId, trackId > 0, var range = abByTrackId[trackId] else { return }
        range.endMs = ms
        abByTrackId[trackId] = range
        objectWillChange.send()
    }

    /// trackId == nil → 清空全部（stop() 用）；否则只清这一集。
    func clearABRepeat(trackId: Int64?) {
        if let trackId, trackId > 0 {
            abByTrackId.removeValue(forKey: trackId)
        } else {
            abByTrackId.removeAll()
        }
        objectWillChange.send()
    }
    /// 上一集是否可点。四种模式同一判据：随机看历史，其它模式看列表邻近项。
    var canGoPreviousChapter: Bool {
        guard current != nil else { return false }
        switch playMode {
        case .shuffle:
            return shufflePicker.canGoBack(after: current?.trackId)
        default:
            return chapter(offset: -1) != nil
        }
    }
    /// 下一集是否可点。单集循环下必须是 false —— 播放页按钮和锁屏/车机「下一集」
    /// 都读这一处，否则会出现「锁屏能按、按了没反应」。
    var canGoNextChapter: Bool {
        guard current != nil else { return false }
        // 队列里有下一集 → 按钮必须亮：goToChapter/advanceAfterEnding 会先走队列。
        // 单集循环除外 —— 那个模式明确要求"不离开这一集"，队列也不该把它顶走。
        if playMode != .single, hasNextInQueue { return true }
        switch playMode {
        case .single:
            return false
        case .shuffle:
            return shufflePicker.canAdvance(after: current?.trackId, episodes: currentEpisodes)
        case .listLoop:
            return currentEpisodes.count > 1
        case .sequential:
            return chapter(offset: 1) != nil
        }
    }
    /// 定时剩余文案：按时间显示 "mm:ss"，按章节显示 "剩 N 章"，播完本集显示「播完本集」，没启用返回 nil
    var sleepRemainingText: String? {
        if let d = sleepDeadline {
            let left = Int(max(0, d.timeIntervalSinceNow))
            return String(format: "定时 %d:%02d", left / 60, left % 60)
        }
        if sleepChaptersLeft > 0 { return "剩 \(sleepChaptersLeft) 章" }
        if sleepEpisodeEnd { return "播完本集" }
        return nil
    }

    /// 把有效增益应用到当前 item。dB → 线性：gain = 10^(dB/20)，再夹到 0...1
    /// 负增益（压音量）能精确生效；正增益受 AVPlayer 上限 1.0 限制，只能到原始音量。
    private func applyVolumeGain() {
        let db = effectivePlayback.volumeGainDb
        let linear = db.isFinite ? pow(10.0, db / 20.0) : 1.0
        // 注意：volume 在 AVPlayer 上，不在 AVPlayerItem 上（后者只有 audioMix）
        queue.volume = Float(min(1.0, max(0.0, linear)))
    }

    /// 设置里改完音量增益，立即生效（不用等下一集）
    func refreshVolumeGain() {
        applyVolumeGain()
    }

    // MARK: - 音效（10 段 EQ / 压缩 / 轻混响，见 AudioEffects.swift）

    /// 当前音效预设。默认「原声」= 旁路，不建链。
    var audioEffectPreset: AudioEffectPreset { AudioEffects.shared.preset }

    /// 切换音效预设：立即对当前 item 生效并持久化。
    /// 切换会重建链路（下次起播复用），所以只在用户点选时调，别放进每秒刷新里。
    func setAudioEffectPreset(_ preset: AudioEffectPreset) {
        guard AudioEffects.shared.preset != preset else { return }
        AudioEffects.shared.setPreset(preset)
        AudioEffects.shared.attach(to: queue.currentItem)
        objectWillChange.send()
        CrashLog.write("PLAY", "audio preset -> " + preset.rawValue)
    }

    /// 运行时改倍速（播放页调用，同时写回专辑配置）
    func setSpeed(_ v: Double) {
        let clamped = min(3.0, max(0.5, v))
        // [复查H R2] 默认 useGlobalSpeed=true，而这里只写专辑值；
        // effectivePlayback 在全局模式下读的是 prefs.defaultSpeed，
        // 于是换集/暂停恢复又回到 1.0x，面板重开也显示旧值。
        // 全局模式必须同时写 defaultSpeed，两种作用域才对得上。
        var prefs = LocalStore.loadPlayPrefs()
        if prefs.useGlobalSpeed, abs(prefs.defaultSpeed - clamped) > 0.001 {
            prefs.defaultSpeed = clamped
            LocalStore.savePlayPrefs(prefs)
        }
        // [回归A R2] AVPlayer 的 rate 是"播放控制"：赋非 0 值就会开播。
        // 暂停时用户在倍速面板点"完成设置"，以前会把播放顶起来。
        // 只有正在播时才立即写；其它状态只记下来，由 resume()/beginPlayback 统一应用。
        if state == .playing {
            queue.rate = Float(clamped)
        }
        persistPlayback { $0.speed = clamped }
        // 【v1.4.6】倍速不是 @Published，改完不通知，底部 dock 的旋转角速度就更新不了
        // （spinSignature 依赖 currentSpeed，没有 objectWillChange 就不会重算）。
        objectWillChange.send()
        savePlaybackSnapshot(force: true)
    }

    /// 运行时改跳过片头/片尾
    func setSkip(intro: Int?, outro: Int?) {
        persistPlayback {
            if let i = intro { $0.skipIntroSec = max(0, i) }
            if let o = outro { $0.skipOutroSec = max(0, o) }
        }
    }

    /// 补章节列表（从最近/首页进播放页时用）。
    /// 只补一次：同一本书已经有 currentEpisodes 就不再请求。
    /// 返回 true = 已经有一份加载在跑（这次发起的，或之前就在跑的）
    @discardableResult
    private func loadEpisodesIfNeeded(book: SharedBridge.BookCard, sourceId: String, aroundTrackId: Int64) -> Bool {
        guard currentEpisodes.isEmpty else { return false }
        // 【build195】同 bookUrl 在不同源下是不同书：只按 bookUrl 判定会把旧源章节写进新源。
        // 检查 key 用 bookUrl，回写条件用 bookUrl + sourceId 双校验。
        let wantKey = book.bookUrl + "|" + sourceId
        guard loadingEpisodesFor != wantKey else { return true }
        // 收藏封面回填和详情共用同源限速队列：起播补章节时先让它停，别让用户干等（模板站单飞最长 45 秒）
        FavCoverFix.cancelAll()
        loadingEpisodesFor = wantKey
        let flag = SharedBridge.CancelFlag()
        episodesCancel?.cancel()
        episodesCancel = flag
        Task { @MainActor in
            defer {
                if self.loadingEpisodesFor == wantKey { self.loadingEpisodesFor = nil }
            }
            guard let d = await SharedBridge.bookDetail(sourceId: sourceId,
                                                        bookUrl: book.bookUrl,
                                                        loadFullPages: true,
                                                        cancel: flag) else {
                CrashLog.write("PLAY", "episodes load failed book=\(book.bookUrl)")
                self.episodesLoadGaveUp()
                return
            }
            let rows = SharedBridge.rows(from: d)
            guard !rows.isEmpty else {
                self.episodesLoadGaveUp()
                return
            }
            // 用户可能已经切书 / 切源 / 切集：只在这本书和源都还是当前时才写回
            guard self.currentBook?.bookUrl == book.bookUrl,
                  self.currentSourceId == sourceId else { return }
            self.episodeFullCounts[wantKey] = rows.count
            // 之前因为「列表是空的」才停下、等着连播的那一次：现在有列表了，接着来
            self.applyEpisodeRows(rows)
            CrashLog.write("PLAY", "episodes loaded book=\(book.bookUrl) n=\(rows.count)")
        }
        return true
    }

    /// 播放页章节面板下拉刷新：不管当前列表是不是只有 20 条，都从详情接口重取全量（最多 800 集）。
    /// 详情页的 80 条/客户端分页和这里不共享状态，用户不用再退回专辑页。
    /// 关闭章节面板 / 离开播放页 / 换书换源时取消在飞的章节请求。
    /// 之前只在下一轮请求开始时 cancel：关掉面板再进别的书，旧请求还会继续跑，
    /// 占着单飞限速队列，用户点「取地址」要等它排完。
    @discardableResult
    func cancelEpisodeReload() -> Bool {
        guard episodesCancel != nil else { return false }
        episodesCancel?.cancel()
        episodesCancel = nil
        return true
    }

    /// 当前有没有章节请求在飞（供 UI 显示「加载中」而不是误报失败）
    var isEpisodeReloading: Bool {
        loadingEpisodesFor != nil
    }

    /// 重取当前书的全部章节。返回 true 表示真的换了章节列表；false = 没有当前书、或没有可下的源。
    /// 「另一个请求在跑」不算失败：返回 false 且 isEpisodeReloading 为真，UI 该显示加载中而不是失败。
    @discardableResult
    func reloadEpisodesForCurrentBook() async -> Bool {
        guard let book = currentBook, !book.bookUrl.isEmpty else { return false }
        if loadingEpisodesFor != nil { return false }
        // 【build195 P1】同一个 bookUrl 在不同源下是不同的书：只校验 bookUrl 会把旧源的
        // 章节写进新源（用户换源后就串了）。这里把 sourceId 一起记下来核对。
        let wantBookUrl = book.bookUrl
        let wantSourceId = currentSourceId
        // 键用 bookUrl|sourceId，和 loadEpisodesIfNeeded 同一口径：
        // 否则「自动补章节」设的是 url|src、「下拉刷新」设的是 url，两者会互相误判成在跑，
        // 或者各自各跑一次、同时往 currentEpisodes 写
        let wantKey = wantBookUrl + "|" + wantSourceId
        loadingEpisodesFor = wantKey
        let flag = SharedBridge.CancelFlag()
        // 关掉面板 / 换书时旧请求还在占限速队列：先取消上一轮
        episodesCancel?.cancel()
        episodesCancel = flag
        defer {
            if loadingEpisodesFor == wantKey { loadingEpisodesFor = nil }
        }
        guard let d = await SharedBridge.bookDetail(sourceId: wantSourceId,
                                                     bookUrl: wantBookUrl,
                                                     loadFullPages: true,
                                                     cancel: flag) else {
            CrashLog.write("PLAY", "chapter refresh failed book=\(wantBookUrl)")
            return false
        }
        let rows = SharedBridge.rows(from: d)
        // 双条件核对：书和源都得还是原来那个
        guard !rows.isEmpty,
              self.currentBook?.bookUrl == wantBookUrl,
              self.currentSourceId == wantSourceId else {
            CrashLog.write("PLAY", "chapter refresh stale (switched book/source)")
            return false
        }
        episodeFullCounts[wantKey] = rows.count
        applyEpisodeRows(rows)
        CrashLog.write("PLAY", "chapter refreshed book=\(wantBookUrl) n=\(rows.count)")
        return true
    }

    /// 打开章节面板时调用：把章节列表补成整本。
    ///
    /// 顺序（从快到慢，别让用户对着 20 章干等）：
    ///   ① 内存详情缓存 peek（零解码、同步微秒级）；
    ///   ② 未命中再 loadOffMain 后台读盘 + 解码（大书几十毫秒，不碰主线程）；
    ///   ③ 缓存没有 / 不全，才走详情接口翻全量分页（最慢，和限速队列共用）。
    /// 返回 true = 现在已经是整本；false = 失败，或另一个章节请求还在跑（UI 看 isEpisodeReloading 分辨）。
    /// 失败不动现有列表：面板照旧显示已经拿到的章节，由 UI 给重试。
    @discardableResult
    func ensureAllEpisodesLoaded() async -> Bool {
        guard let book = currentBook, !book.bookUrl.isEmpty else { return false }
        let wantBookUrl = book.bookUrl
        let wantSourceId = currentSourceId
        let wantKey = wantBookUrl + "|" + wantSourceId
        let total = Int(book.trackCount)
        if isEpisodeListComplete(total: total) { return true }
        // 已经有请求在飞：不重复翻页（详情接口是 1 秒/次的单飞限速，重复请求只会互相排队）
        guard loadingEpisodesFor == nil else { return false }
        loadingEpisodesFor = wantKey
        let flag = SharedBridge.CancelFlag()
        episodesCancel?.cancel()
        episodesCancel = flag
        defer {
            if loadingEpisodesFor == wantKey { loadingEpisodesFor = nil }
        }

        // ① 详情缓存：详情页打开过就有，最多 40 本
        var cached: DetailCache.Loaded?
        if let hit = DetailCache.peek(sourceId: wantSourceId, bookUrl: wantBookUrl) {
            cached = hit
        } else if let loaded = await DetailCache.loadOffMain(sourceId: wantSourceId, bookUrl: wantBookUrl) {
            cached = loaded
        }
        // 读盘期间可能已经换书 / 换源：旧结果直接丢
        guard currentBook?.bookUrl == wantBookUrl, currentSourceId == wantSourceId else { return false }
        if let hit = cached, hit.rows.count > currentEpisodes.count {
            episodeFullCounts[wantKey] = hit.rows.count
            applyEpisodeRows(hit.rows)
            CrashLog.write("PLAY", "chapters from cache book=\(wantBookUrl) n=\(hit.rows.count) total=\(total)")
            if isEpisodeListComplete(total: total) { return true }
        }

        // ② 缓存没有 / 不全：翻全量分页（引擎最多 800 集，和详情页同一个接口）
        guard let d = await SharedBridge.bookDetail(sourceId: wantSourceId,
                                                     bookUrl: wantBookUrl,
                                                     loadFullPages: true,
                                                     cancel: flag) else {
            CrashLog.write("PLAY", "chapters ensure failed book=\(wantBookUrl)")
            return false
        }
        let rows = SharedBridge.rows(from: d)
        guard !rows.isEmpty,
              currentBook?.bookUrl == wantBookUrl,
              currentSourceId == wantSourceId else {
            CrashLog.write("PLAY", "chapters ensure stale book=\(wantBookUrl)")
            return false
        }
        episodeFullCounts[wantKey] = rows.count
        applyEpisodeRows(rows)
        CrashLog.write("PLAY", "chapters ensure ok book=\(wantBookUrl) n=\(rows.count) total=\(Int(d.book.trackCount))")
        return true
    }

    /// 章节列表是不是整本。total > 0 比总数；total == 0 比「这一本翻过的最大条数」——
    /// 后者能挡住「打开一次面板翻一次网络」，也挡不住上游真的又长出新章节（那种情况用户下拉刷新）。
    private func isEpisodeListComplete(total: Int) -> Bool {
        // 先看「这本翻过全量没有」：源给的条数可能少于 trackCount，
        // 只看 total 会让面板每次打开都重翻一次（review B R1）。
        if let book = currentBook, !book.bookUrl.isEmpty,
           let full = episodeFullCounts[book.bookUrl + "|" + currentSourceId],
           currentEpisodes.count >= full {
            return true
        }
        if total > 0 { return currentEpisodes.count >= total }
        return false
    }

    /// 章节列表换新后的统一收尾：通知 UI 重建 + 若有连播正等着列表，接着播。
    private func applyEpisodeRows(_ rows: [SharedBridge.EpisodeRow]) {
        replaceEpisodeList(rows, seed: current?.trackId)
        objectWillChange.send()
        if let waiting = awaitingAdvanceAfterLoad {
            awaitingAdvanceAfterLoad = nil
            advanceAfterEnding(from: waiting, skipped: 0)
        }
    }

    /// 章节列表没拉到：如果有一集正等着它来连播，就别让用户干等
    private func episodesLoadGaveUp() {
        guard let waiting = awaitingAdvanceAfterLoad else { return }
        awaitingAdvanceAfterLoad = nil
        errorText = "章节列表没拉到，暂时没法自动连播（点「重试」或从专辑页进入）"
        CrashLog.write("PLAY", "episodes load gave up while waiting to advance track=\(waiting.trackId)")
    }

    // MARK: - 地址缓存与后台取地址（2026-11-28）

    /// 已经整本取过的书（bookUrl|sourceId → 当时拿到的章节数）。
    /// 上游没给 trackCount 时，用它判断「这一本到底翻过全量没有」：
    /// 没有它就只能靠「列表非空」猜，大书永远停在前 20 章。
    private var episodeFullCounts: [String: Int] = [:]
    /// 正在补章节列表的那本书（防止重复请求）
    private var loadingEpisodesFor: String?
    /// 补章节时的取消令牌（换书要能中止）
    private var episodesCancel: SharedBridge.CancelFlag?

    /// 已解析出来的播放地址缓存：trackId → (url, 存入时间, 过期时间)。
    ///
    /// 会员集的地址要靠网页兜底去换。把接下来几集提前备好，切到下一集时就不必现取。
    private var resolvedURLs: [String: (url: String, storedAt: Date, expires: Date)] = [:]

    /// 地址缓存的 key：源 + 集。trackId 只在单源内唯一，跨源会撞号。
    private static func resolvedURLKey(sourceId: String, trackId: Int64) -> String {
        "\(sourceId)#\(trackId)"
    }
    /// 有一轮预取在跑。**必须串行**：WebViewSniffer 是单例，并发时第二次直接 busy。
    private var prefetchInFlight = false
    /// 预取请求的取消令牌：用户点下一集时立刻取消在飞的预取（释放 1 req/s 的单飞额度）
    private var prefetchCancel: SharedBridge.CancelFlag?
    /// 后台切集没取到地址时挂起的那一集：回到前台自动接着播，而不是报「需要会员」。
    private var pendingAutoResume: SharedBridge.EpisodeRow?
    /// 本集是否已经做过「临结束刷新下一集」
    private var jitRefreshedTrack: Int64 = -1
    /// 队列里当前那个 AVPlayerItem 对应的那一集（trackId, title）。
    /// 进度必须按「它」记，不能按 current：切集时 current 已经是下一集，而队列里还是刚播完的旧 item。
    private var queuedTrack: (trackId: Int64, title: String)?
    /// 「播完」是否已经为当前这个 item 处理过（按 AVPlayerItem 身份）
    private var endHandledItem: ObjectIdentifier?
    /// 正在嗅探的页面数。WebViewSniffer 是单例、同时只接一个，由这里在 Player 内部串行排队。
    private var sniffSlots = 0
    /// 播完后发现章节列表是空的（从「最近 / 首页」进来不传列表）：先补拉，拉回来再接着连播
    private var awaitingAdvanceAfterLoad: SharedBridge.EpisodeRow?

    /// 一个地址能放心用多久。
    ///
    /// 【2026-11-28 修正】原来写死 8 分钟 —— 而一集 13 分钟：第 N 集开头备好的 N+1，
    /// 到真正要用时已经过期 5 分钟，缓存永远在要用它的时候失效。
    /// 实测带签名的链（sign= / buy_key=，duration=1800）有效期 30 分钟，这里只留 2 分钟余量 ——
    /// 留多了会扔掉还能用的地址：两集 13 分钟的连播，第二个地址要在第 26 分钟用。
    /// 不带签名的（free 跳转口、普通直链）本身不带时效，给 6 小时。
    static func urlValidity(_ url: String) -> TimeInterval {
        let signed = url.contains("sign=") || url.contains("buy_key=")
        return signed ? 28 * 60 : 6 * 3600
    }

    /// 从档位标签里取声明码率（128k / M4A_128 → 128）。
    static func kbpsOfLabel(_ label: String) -> Int? {
        let lower = label.lowercased()
        if lower.contains("flac") || lower.contains("fhq") || lower.contains("lossless")
            || lower.contains("无损") || lower == "sq" { return 1500 }
        let digits = label.prefix { $0.isNumber }
        // [真解锁] 无损标签是 "1500k"，实测 1300~2123；原范围 8..2000 会漏掉 2123
        if let n = Int(digits), n >= 8, n <= 4000 { return n }
        let parts = label.split(whereSeparator: { !$0.isNumber })
        return parts.compactMap { Int($0) }.last
    }

    /// 缓存是否「够得着」用户选的档位：体积×8÷时长 估平均码率，低于声明值 70% 就不算。
    /// 拿不到时长时保守判不够（宁可重新取址，也不拿低码率糊弄）。
    static func cachedLooksEnough(_ url: URL, wantedLabel: String) -> Bool {
        guard let wantKbps = kbpsOfLabel(wantedLabel), wantKbps > 0 else { return true }
        guard let size = fileSizeBytes(url), size > 0 else { return false }
        let secs = AVURLAsset(url: url).duration.seconds
        guard secs.isFinite, secs > 1 else { return false }
        let kbps = Double(size) * 8.0 / secs / 1000.0
        return kbps >= Double(wantKbps) * 0.7
    }

    private func cachedURL(for trackId: Int64, sourceId: String) -> String? {
        let key = Self.resolvedURLKey(sourceId: sourceId, trackId: trackId)
        guard let e = resolvedURLs[key] else { return nil }
        if e.expires < Date() { resolvedURLs.removeValue(forKey: key); return nil }
        return e.url
    }

    /// 记一条已解析地址。`expiresInSeconds` 是引擎在 ExtractedAudio 里给的权威时效：
    /// B 站 7200、喜马 3600。自造的 urlValidity 只是上限 —— 两者取小，别把已过期地址当有效。
    private func storeURL(_ url: String, for trackId: Int64, sourceId: String, expiresInSeconds: Int64 = 0) {
        guard trackId > 0, url.hasPrefix("http") else { return }
        let now = Date()
        let validity: TimeInterval
        if expiresInSeconds > 0 {
            validity = min(Self.urlValidity(url), TimeInterval(expiresInSeconds))
        } else {
            validity = Self.urlValidity(url)
        }
        resolvedURLs[Self.resolvedURLKey(sourceId: sourceId, trackId: trackId)] =
            (url, now, now.addingTimeInterval(validity))
        // 简单上限：超 60 条丢最早的，避免长播几小时无限涨
        if resolvedURLs.count > 60 {
            let keep = resolvedURLs.sorted { $0.value.expires > $1.value.expires }.prefix(30)
            resolvedURLs = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
        }
    }

    /// 后台任务句柄。到期回调和正常收尾都会来 end，必须保证**只 end 一次** ——
    /// 对同一个标识调两次 endBackgroundTask 是没定义的行为。
    private final class BgTask {
        var id: UIBackgroundTaskIdentifier = .invalid
        private var ended = false
        func end() {
            guard !ended else { return }
            ended = true
            if id != .invalid { UIApplication.shared.endBackgroundTask(id) }
            id = .invalid
        }
    }

    /// 申请一个后台任务，让「取地址」这段时间不被系统挂起。后台额度约 30 秒。
    /// 用在**切集那一集**的取地址上：一停播 App 就暂时失去后台特权，这几秒最危险。
    private func beginResolveTask() -> BgTask {
        let t = BgTask()
        t.id = UIApplication.shared.beginBackgroundTask(withName: "resolve-audio") {
            CrashLog.write("PLAY", "bg resolve task expired")
            t.end()
        }
        return t
    }

    private func endResolveTask(_ t: BgTask) { t.end() }

    /// 串行嗅探：WebViewSniffer 是单例，同时只接一个；这里让 Player 内部的所有嗅探排队，
    /// 而不是让后来的那个直接 busy 失败（预取和真正要播的那一集会撞）。
    ///
    /// 【2.7.1 P1】排队与嗅探共用同一个 `deadline`：
    ///   · 排队等待每轮开头先看取消 / 截止 —— 原来只 `try? await Task.sleep`：外层 Task 一旦
    ///     cancelled，sleep 立即抛错被 `try?` 吞掉，循环既不退也不让出 @MainActor，
    ///     变成 100% CPU 主线程死旋；现在 catch 到取消直接返回 nil。
    ///   · 拿到槽位后按**当前剩余时间**重算超时（原来调用方进队列前就把 capMs 算死了：
    ///     预取占着嗅探器时主播放先白等一整轮、再跑满 capMs，总耗时穿底）。
    ///   · 剩余不足 500ms 一步都不发：排到了也只够把网页拉起来。
    private func sniffSerialized(page: String, deadline: Date) async -> String? {
        while sniffSlots > 0 {
            if Task.isCancelled || Date() >= deadline { return nil }
            do {
                try await Task.sleep(nanoseconds: 300_000_000)
            } catch {
                return nil
            }
        }
        if Task.isCancelled { return nil }
        sniffSlots += 1
        defer { sniffSlots -= 1 }
        let ms = Int(min(8.0, deadline.timeIntervalSinceNow) * 1000)
        guard ms >= 500 else { return nil }
        return await SharedBridge.sniffAudio(pageUrl: page, timeoutMs: ms)
    }

    /// 把「接下来几集、在轮到它们之前会不够用的地址」依次重解析进缓存。
    ///
    /// 【2026-11-28 重写】上一版这里三个错叠在一起，等于预取从来没跑过：
    ///   ① 入口在 startItem 里，那时 state 还是 .loading，`guard state == .playing` 直接返回；
    ///   ② 三集同时起 Task 去抢单例 WebViewSniffer，后两个立刻 busy；
    ///   ③ 有效期 8 分钟 < 一集 13 分钟，备好了也会在用之前过期。
    /// 现在：起播时 + 真正开始播放时各触发一次；串行；按「轮到它之前够不够用」决定要不要重解析
    /// （否则第 2 集的地址存进去时还有效、轮到它时刚好过期 1 分钟，第二次连播必失败）。
    ///
    /// 只对喜马拉雅源做：别的源引擎当场就能给直链，不需要提前备。
    private func prefetchUpcoming(count: Int) {
        guard !prefetchInFlight, let cur = current else { return }
        let src = currentSourceId
        guard src.hasPrefix("ximalaya") else { return }
        // 「轮到它」大概还有多久：本集剩余 + 前面那几集的时长。在那之前就会过期的，重解析。
        let dur = queue.currentItem?.duration.seconds ?? 0
        let pos = queue.currentTime().seconds
        let remaining = (dur.isFinite && dur > pos) ? dur - pos : 0
        let epLen = (dur.isFinite && dur > 0) ? dur : 780
        let now = Date()
        var neededIn = max(0, remaining)
        var todo: [SharedBridge.EpisodeRow] = []
        var cursor = cur
        for _ in 0..<max(1, count) {
            guard let n = nextEpisode(after: cursor, forward: !effectivePlayback.reverseOrder) else { break }
            cursor = n
            if n.trackId > 0 {
                let left = resolvedURLs[Self.resolvedURLKey(sourceId: src, trackId: n.trackId)]
                    .map { $0.expires.timeIntervalSince(now) } ?? -1
                if left < neededIn + 120 { todo.append(n) }
            }
            neededIn += epLen
        }
        guard !todo.isEmpty else { return }
        let gen = requestGeneration
        let flag = SharedBridge.CancelFlag()
        prefetchCancel?.cancel()
        prefetchCancel = flag
        prefetchInFlight = true
        Task { @MainActor in
            defer {
                prefetchInFlight = false
                if self.prefetchCancel === flag { self.prefetchCancel = nil }
            }
            for ep in todo {
                // 【提速 2026-12-05】用户又点了一集（requestGeneration 变了 / 令牌被取消）：
                // 立刻停掉后面的预取，别让后台探测/取址排在手动点播前面吃 1 req/s 的额度。
                guard gen == self.requestGeneration, !flag.isCancelled else {
                    CrashLog.write("PLAY", "prefetch cancelled gen=\(gen) stopped_before=\(ep.trackId)")
                    break
                }
                // 旧地址先留着，取到新的才替换；预取不抢 WebView 嗅探器
                if let u = await resolveAddress(ep, src: src, cancel: flag, allowSniff: false) {
                    storeURL(u.url, for: ep.trackId, sourceId: src, expiresInSeconds: u.expiresInSeconds)
                }
            }
        }
    }

    /// 临结束前把下一集的地址刷新一遍（开头备的，到结尾可能已经不新鲜）。
    /// 旧地址先留着，新地址取到了才替换 —— 取不到也不会把还能用的那条弄丢。
    /// 不和预取同时跑（二者都要用单例嗅探器）。
    private func refreshNextIfStale() {
        guard !prefetchInFlight, let cur = current, jitRefreshedTrack != cur.trackId else { return }
        jitRefreshedTrack = cur.trackId
        guard let n = nextEpisode(after: cur, forward: !effectivePlayback.reverseOrder),
              n.trackId > 0 else { return }
        // 4 分钟内刚解析过的不折腾
        let src = currentSourceId
        if let e = resolvedURLs[Self.resolvedURLKey(sourceId: src, trackId: n.trackId)],
           Date().timeIntervalSince(e.storedAt) < 240 { return }
        let flag = SharedBridge.CancelFlag()
        prefetchCancel?.cancel()
        prefetchCancel = flag
        prefetchInFlight = true
        Task { @MainActor in
            defer {
                prefetchInFlight = false
                if self.prefetchCancel === flag { self.prefetchCancel = nil }
            }
            if let u = await resolveAddress(n, src: src, cancel: flag, allowSniff: false) {
                storeURL(u.url, for: n.trackId, sourceId: src, expiresInSeconds: u.expiresInSeconds)
            }
        }
    }

    /// 解析一集的地址（不写缓存，由调用方决定存不存）：引擎优先，喜马会员集再走网页兜底。
    /// 预取**不申请**后台任务：那份时间留给真正要播的那一集的取地址，别被预取花掉。
    private func resolveAddress(_ ep: SharedBridge.EpisodeRow, src: String,
                                cancel: SharedBridge.CancelFlag? = nil,
                                allowSniff: Bool = true) async -> (url: String, expiresInSeconds: Int64)? {
        // 预取被用户点播取消后，不再发起新的探测/取址（在飞的那条由 cancelWatched 中止）
        if cancel?.isCancelled == true { return nil }
        // 用户选的档位：显式档位优先用探测结果里的真实 URL；auto 且已知最高只有 64k 时
        // 交给引擎走 trackId（baseInfo + 登录态探测），否则 320k 永远跑不到（review Y1）。
        let pref = SourceSettings.qualityArgument(for: src)
        var input = await Self.qualityInput(ep: ep, src: src, pref: pref)
        if cancel?.isCancelled == true { return nil }
        if SharedBridge.looksLikeWebPage(input), ep.trackId > 0 {
            input = "https://www.ximalaya.com/sound/\(ep.trackId)"
        }
        if input.isEmpty { input = String(ep.trackId) }
        let r = await SharedBridge.audioExCapped(sourceId: src, url: input, seconds: 8, cancel: cancel)
        if let a = r.audio {
            CrashLog.write("PLAY", "prefetch engine ok track=\(ep.trackId)")
            return (a.url, a.expiresInSeconds)
        }
        // 档位地址可能已过期：再用这一集原本的地址兜一次，别直接判死（review N4）
        if !ep.url.isEmpty, input != ep.url, !SharedBridge.looksLikeWebPage(ep.url) {
            let retry = await SharedBridge.audioExCapped(sourceId: src, url: ep.url, seconds: 8, cancel: cancel)
            if let a = retry.audio {
                CrashLog.write("PLAY", "prefetch quality fallback ok track=\(ep.trackId)")
                return (a.url, a.expiresInSeconds)
            }
        }
        guard ep.trackId > 0, src.hasPrefix("ximalaya") else { return nil }
        // 预取不做 WebView 嗅探：单例嗅探器一次只接一个，预取抢先会把真正要播的那一集挤在后面，
        // 而且最多 12s 的网页兜底对「提前备地址」收益太低。留到真正点播时再嗅。
        guard allowSniff else {
            CrashLog.write("PLAY", "prefetch skip webview sniff track=\(ep.trackId)")
            return nil
        }
        let page = "https://www.ximalaya.com/sound/\(ep.trackId)"
        // 【2.7.1】这条路径的预算是「排队 + 嗅探」合计 12 秒；实际嗅探超时由 sniffSerialized
        // 按拿到槽位时的剩余时间重算（上限 8 秒）。目前全仓没有 allowSniff: true 的调用方。
        if let sniffed = await sniffSerialized(page: page, deadline: Date().addingTimeInterval(12)) {
            CrashLog.write("PLAY", "prefetch web ok track=\(ep.trackId) signed=\(Self.urlValidity(sniffed) < 3600)")
            return (sniffed, 0)
        }
        CrashLog.write("PLAY", "prefetch web miss track=\(ep.trackId) active=\(UIApplication.shared.applicationState == .active)")
        return nil
    }

    /// qualityOptions（`label|url` 换行，按码率降序）里挑一档；空/auto → 最高档。
    /// 引擎侧也有 pick，但跨桥要带 KMP 对象，这里用同语义的纯 Swift 版本。
    /// 一集真正的取流输入：显式档位 → 该档 URL（必要时探测）；auto →
    /// 已有大于 64k 的档位就用最高档，否则交 trackId 让引擎探测（喜马 320k 只有登录探测能给）。
    /// 取流选择 + 选择证据。选择规则与旧 qualityInput **完全一致**，只多带一个 label：
    /// 面板里 128k 到底有没有生效，就靠这个 label 与最终 URL 对齐来证明。
    /// label 为空 = 选择阶段判断不出（例如 auto 把 trackId 交给引擎探测）。
    static func qualityPick(ep: SharedBridge.EpisodeRow, src: String, pref: String) async -> (input: String, label: String) {
        let knownBest = pickQualityURL(ep.qualityOptions, pref: "")
        let bestLabel = pickQualityLabel(ep.qualityOptions, pref: "") ?? ""
        guard src.hasPrefix("ximalaya"), ep.trackId > 0 else {
            let input = pickQualityURL(ep.qualityOptions, pref: pref) ?? ep.url
            let label = (pref.isEmpty || pref == "auto")
                ? bestLabel
                : (pickQualityLabel(ep.qualityOptions, pref: pref) ?? bestLabel)
            return (input, label)
        }
        if !pref.isEmpty {
            // 必须是严格匹配：pickQualityURL 找不到会回落最高档，那样探测永远走不到（复审 A）
            if let hit = pickQualityStrict(ep.qualityOptions, pref: pref) {
                // 【提速 2026-12-05】detail 已经带这一档（含 128kbps 这类名字不同但码率相同的）：
                // 直接命中，不再发 1 req/s 的探测请求。
                CrashLog.write("PLAY", "quality hit_options track=\(ep.trackId) pref=\(pref) no_probe=1")
                return (hit, pref)
            }
            // [审查6 R2] 这一步在 beginResolveTask 之前，且 qualities 只 catch 不设超时
            // （最坏能等到 HttpClient 的 45s），用户点播会白卡几十秒。
            // 给一个 2.5s 上限：拿不到就按已知档位回落，宁可用低一档也不要卡住起播。
            let probeStarted = Date()
            let probed = await withTimeoutOrNil(seconds: 2.5) {
                await SharedBridge.qualities(sourceId: src, trackId: ep.trackId, known: ep.qualityOptions)
            } ?? ep.qualityOptions
            let probeMs = Self.msSince(probeStarted)
            if let hit = pickQualityStrict(probed, pref: pref) {
                CrashLog.write("PLAY", "quality probe_hit track=\(ep.trackId) pref=\(pref) took_ms=\(probeMs) bytes=\(probed.count)")
                return (hit, pref)
            }
            // 选了 128k 但源没给：回落最高档，label 如实写回落的那一档（UI 会显示不一致）
            CrashLog.write("PLAY", "quality probe_miss track=\(ep.trackId) pref=\(pref) took_ms=\(probeMs) fallback=\(bestLabel.isEmpty ? "-" : bestLabel)")
            return (knownBest ?? ep.url, bestLabel)
        }
        if knownBest == nil || maxQualityKbps(ep.qualityOptions) <= 64 {
            return (String(ep.trackId), "")
        }
        return (knownBest ?? ep.url, bestLabel)
    }

    /// 秒级超时：超时返回 nil（只用于"拿不到就回落"的增强路径）。
    ///
    /// 【P0 2026-12-09】这里原来和 SharedBridge.withTimeoutOrNil 修掉之前是**同一个 bug**：
    /// `withTaskGroup` + 一个睡眠子任务，结构化并发在闭包返回前要等**全部**子任务结束，
    /// 而桥接子任务挂在 `withCheckedContinuation` 上、根本不响应取消 ——
    /// 于是「档位探测 2.5 秒上限」从来没生效过：引擎慢多久，用户点播就白等多久（最坏 45 秒）。
    /// 现在改成「后台任务 + 结果盒轮询」：到点直接返回 nil，不等那条请求；
    /// 探测晚到的结果仍会被 SharedBridge.qualities 的 120s 缓存记下，下一集直接用得到。
    private static func withTimeoutOrNil<T>(seconds: Double, _ body: @escaping () async -> T) async -> T? {
        let box = PlayerTimeoutBox<T>()
        Task.detached(priority: .userInitiated) {
            box.put(await body())
        }
        let deadline = Date().addingTimeInterval(max(0.1, seconds))
        while !Task.isCancelled {
            let (done, value) = box.take()
            if done { return value }
            if Date() >= deadline { return nil }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        // 跳出循环只有一种可能：调用方 Task 被取消（用户点了别的集）
        return nil
    }

    /// 旧的入口：只要 input。预取不需要档位证据。
    static func qualityInput(ep: SharedBridge.EpisodeRow, src: String, pref: String) async -> String {
        let pick = await qualityPick(ep: ep, src: src, pref: pref)
        return pick.input
    }

    /// 同 pickQualityStrict，但返回 label；pref 为空时返回最高档的 label。
    static func pickQualityLabel(_ raw: String, pref: String) -> String? {
        guard !raw.isEmpty else { return nil }
        var best = ""
        for line in raw.split(separator: "\n") {
            let parts = line.split(separator: "|", maxSplits: 1)
            guard parts.count == 2, parts[1].hasPrefix("http") else { continue }
            let label = String(parts[0])
            if best.isEmpty { best = label }
            if !pref.isEmpty, pref != "auto" {
                if label == pref || label.hasPrefix(pref) { return label }
                if let want = labelKbps(pref), let have = labelKbps(label), want == have { return label }
            }
        }
        return best.isEmpty ? nil : best
    }

    /// 最终 URL 与档位表里的哪一档是同一条流（忽略 query：签名参数不同不代表换了档位）。
    static func qualityLabelForURL(_ url: URL, raw: String) -> String? {
        guard !raw.isEmpty else { return nil }
        let target = normalizedQualityURL(url)
        for line in raw.split(separator: "\n") {
            let parts = line.split(separator: "|", maxSplits: 1)
            guard parts.count == 2, parts[1].hasPrefix("http"),
                  let u = URL(string: String(parts[1])) else { continue }
            if normalizedQualityURL(u) == target { return String(parts[0]) }
        }
        return nil
    }

    /// 只从 path/query 里找能看出码率的**线索**（不是结论）：
    /// 喜马部分地址带 /64/、_128.、bitrate=320 这类标记；找不到就 none，绝不硬猜。
    static func urlBitrateClue(_ url: URL) -> String {
        let path = url.path.lowercased()
        for n in [320, 128, 64, 32, 24] {
            let s = String(n)
            if path.contains("_\(s).") || path.contains("-\(s).")
                || path.contains("/\(s)/") || path.contains("_\(s)_") || path.contains("\(s)k") {
                return "path:\(s)k"
            }
        }
        let query = (url.query ?? "").lowercased()
        for n in [320, 128, 64, 32, 24] {
            if query.contains("bitrate=\(n)") || query.contains("kbps=\(n)") {
                return "query:\(n)k"
            }
        }
        return "none"
    }

    /// 起播证据：选择阶段 label（调用方已确认最终 URL 与选中 URL 一致）优先，
    /// 其次 URL 反查档位表，再次 URL 线索；都没有就如实写「未标注」。
    static func qualityEvidence(url: URL, ep: SharedBridge.EpisodeRow,
                                picked: String, sourceId: String) -> (label: String, clue: String) {
        let clue = urlBitrateClue(url)
        if !picked.isEmpty, picked != "未标注" { return (picked, clue) }
        if let label = qualityLabelForURL(url, raw: ep.qualityOptions) { return (label, clue) }
        if clue != "none" {
            let digits = clue.split(separator: ":").last.map { String($0) } ?? ""
            return (digits.isEmpty ? "未标注" : digits, clue)
        }
        // 源没有任何档位信息时：酷我/B站这类「一条默认流」可以叫「标准」（是事实）；
        // 喜马没有档位通常意味着没探测/会员集，实际可能是 128k/320k，绝不能冒充「标准」。
        if ep.qualityOptions.isEmpty {
            return (sourceId.hasPrefix("ximalaya") ? "未标注" : "标准", clue)
        }
        return ("未标注", clue)
    }

    /// 最终 URL 是否就是选择阶段那条流（忽略 query）。
    static func sameQualityURL(_ a: String, _ b: String) -> Bool {
        guard let ua = URL(string: a), let ub = URL(string: b) else { return a == b }
        return normalizedQualityURL(ua) == normalizedQualityURL(ub)
    }

    private static func normalizedQualityURL(_ u: URL) -> String {
        (u.scheme ?? "").lowercased() + "://" + (u.host ?? "").lowercased() + u.path
    }

    // MARK: - 真实码率测量（字节 ÷ 时长）

    /// 起播时建测量上下文：记录最终 URL 的 duration 参数与起始时刻。
    /// 真正的总字节在 ready / 每秒 tick 里补（Content-Range、HEAD 或本地文件大小）。
    private func prepareBitrateMeasurement(url: URL, ep: SharedBridge.EpisodeRow) {
        actualBitrateTrackId = ep.trackId
        actualBitrateSourceId = currentSourceId
        actualBitrateKbps = nil
        actualBitrateBytes = 0
        actualBitrateSeconds = 0
        actualBitrateSource = ""
        actualBitrateNote = ""
        bitrateContext = BitrateContext(trackId: ep.trackId, sourceId: currentSourceId,
                                        startedAt: Date(),
                                        urlDurationSec: Self.durationSecFromURL(url),
                                        bytes: nil, bytesSource: "",
                                        headTried: false, headPending: false)
    }

    /// 最终 URL 里的 duration 参数（喜马实测是秒，如 &duration=804）。
    /// 只认明确的键名；没有就返回 nil，交给解码出的容器时长。
    static func durationSecFromURL(_ url: URL) -> Double? {
        guard let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return nil }
        for item in items {
            let name = item.name.lowercased()
            guard name == "duration" || name == "dur" || name == "durationms",
                  let raw = item.value, let v = Double(raw), v.isFinite, v > 0 else { continue }
            if name == "durationms" { return v / 1000.0 }
            // 秒值不会超过 24 小时；超过按毫秒折算（个别源混用）
            return v > 86_400 ? v / 1000.0 : v
        }
        return nil
    }

    private static func fileSizeBytes(_ url: URL) -> Int64? {
        guard url.isFileURL else { return nil }
        let values = try? url.resourceValues(forKeys: [.fileSizeKey])
        guard let n = values?.fileSize, n > 0 else { return nil }
        return Int64(n)
    }

    /// 测量入口：startItem 建上下文，ready 与 1Hz tick 都会来。
    /// atReady = true 时才允许「测不出来」下结论，避免起播早期把「还没到」误判成失败。
    private func measureActualBitrateIfNeeded(itemDuration: Double? = nil, atReady: Bool = false) {
        guard var ctx = bitrateContext,
              let ep = current,
              ctx.trackId == ep.trackId,
              ctx.sourceId == currentSourceId else { return }

        // ① 总字节：本地缓存 > loader 的 Content-Range（probe 是静态的，必须校验时间）
        if ctx.bytes == nil {
            if viaOfCurrent == "local" {
                let cached = AudioCache.playableCachedFile(bookUrl: currentBook?.bookUrl ?? "",
                                                           trackId: ep.trackId)
                if let cached, let size = Self.fileSizeBytes(cached) {
                    ctx.bytes = size
                    ctx.bytesSource = "local-file"
                }
            } else {
                let probe = ResourceLoaderDelegate.lastProbe()
                if probe.totalLength > 0, probe.at >= ctx.startedAt {
                    ctx.bytes = probe.totalLength
                    ctx.bytesSource = "content-range"
                }
            }
        }

        // ② 时长：解码出的容器时长优先（real decoded），其次最终 URL 的 duration 参数
        let decoded = itemDuration.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        // [验收 R2] URL 里的 duration 参数**不可信**：真实样本 baseInfo 写 1800，
        // 而容器 mvhd 是 804.5 秒 —— 直接采信会把 48.7kbps 算成 21.8kbps。
        // 只有和容器时长相差 <30% 时才当作校验通过；没有容器时长就干脆不用 URL 值（宁可不测）。
        var seconds = decoded
        var durationSource = "item-duration"
        if decoded == nil, let u = ctx.urlDurationSec {
            seconds = nil          // 无容器时长 → 不测，避免给出错误码率
            durationSource = "unavailable"
            _ = u
        }

        if let bytes = ctx.bytes, bytes > 0, let secs = seconds, secs > 0 {
            let kbps = Double(bytes) * 8.0 / secs / 1000.0
            guard kbps.isFinite, kbps > 0 else {
                finalizeBitrateFailure(ctx, seconds: secs, reason: "算出的码率不合法")
                return
            }
            actualBitrateTrackId = ctx.trackId
            actualBitrateSourceId = ctx.sourceId
            actualBitrateKbps = kbps
            actualBitrateBytes = bytes
            actualBitrateSeconds = secs
            actualBitrateSource = ctx.bytesSource + "+" + durationSource
            // 带视频轨的容器（B站 durl MP4）字节里包含视频，码率只能参考，不能当纯音频事实
            let finalURL = currentOriginalURL ?? currentAssetURL
            let videoContainer = (finalURL?.host ?? "").lowercased().contains("bilivideo")
                || (finalURL?.path.lowercased().hasSuffix(".mp4") ?? false)
            actualBitrateNote = videoContainer ? "容器含视频轨，码率仅参考" : ""
            bitrateContext = nil
            objectWillChange.send()
            CrashLog.write("PLAY", "bitrate measured=" + String(format: "%.1f", kbps) + "kbps"
                            + " bytes=" + String(bytes) + " seconds=" + String(format: "%.1f", secs)
                            + " src=" + actualBitrateSource
                            + " host=" + (currentOriginalURL?.host ?? currentAssetURL?.host ?? "-")
                            + " track=" + String(ctx.trackId))
            return
        }

        // ③ 没齐：ready 时用 HEAD 补总字节（只试一次），再决定是否判「无法测量」
        if atReady, ctx.bytes == nil, !ctx.headTried,
           let url = currentOriginalURL ?? currentAssetURL {
            ctx.headTried = true
            ctx.headPending = true
            bitrateContext = ctx
            requestHeadBytes(for: ctx, url: url)
            return
        }
        bitrateContext = ctx
        guard atReady, !ctx.headPending else { return }
        if seconds == nil || (seconds ?? 0) <= 0 {
            finalizeBitrateFailure(ctx, seconds: 0,
                                   reason: "拿不到时长（容器未就绪，最终 URL 也没有 duration）")
        } else if ctx.bytes == nil {
            finalizeBitrateFailure(ctx, seconds: seconds ?? 0,
                                   reason: "拿不到总字节（Content-Range 和 HEAD 都没有）")
        }
    }

    /// HEAD 补总字节：只读 Content-Length，不下载正文；失败就交给「无法测量」。
    private func requestHeadBytes(for ctx: BitrateContext, url: URL) {
        var req = URLRequest(url: url)
        req.httpMethod = "HEAD"
        req.timeoutInterval = 5
        req.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        for (k, v) in currentHeaders { req.setValue(v, forHTTPHeaderField: k) }
        CrashLog.write("PLAY", "bitrate head probe track=" + String(ctx.trackId))
        URLSession.shared.dataTask(with: req) { [weak self] _, resp, _ in
            let total = (resp as? HTTPURLResponse)?.expectedContentLength ?? 0
            Task { @MainActor in
                guard let self else { return }
                guard var c = self.bitrateContext,
                      c.trackId == ctx.trackId, c.sourceId == ctx.sourceId else { return }
                c.headPending = false
                if total > 0 {
                    c.bytes = total
                    c.bytesSource = "head"
                }
                self.bitrateContext = c
                self.measureActualBitrateIfNeeded(itemDuration: self.observedItem?.duration.seconds,
                                                  atReady: true)
            }
        }.resume()
    }

    private func finalizeBitrateFailure(_ ctx: BitrateContext, seconds: Double, reason: String) {
        guard ctx.trackId == current?.trackId, ctx.sourceId == currentSourceId else { return }
        actualBitrateTrackId = ctx.trackId
        actualBitrateSourceId = ctx.sourceId
        actualBitrateKbps = nil
        actualBitrateBytes = ctx.bytes ?? 0
        actualBitrateSeconds = seconds
        actualBitrateSource = ctx.bytesSource
        actualBitrateNote = reason
        bitrateContext = nil
        objectWillChange.send()
        CrashLog.write("PLAY", "bitrate unmeasurable track=" + String(ctx.trackId) + " reason=" + reason)
    }

    /// qualityOptions 里最高的码率数字（无标签返回 0）
    /// 从档位 label 里读「声明码率」（128k / 128kbps / "2 超清 128kbps"）。
    /// 只用于把用户偏好匹配到档位 URL，不参与「实际码率」判断（实际码率靠字节÷时长）。
    static func labelKbps(_ label: String) -> Int? {
        let lower = label.lowercased()
        if let r = lower.range(of: "[0-9]{1,4}\\s*k(bps)?", options: .regularExpression) {
            let digits = lower[r].filter { $0.isNumber }
            // [S2] 与 kbpsOfLabel 统一到 4000：真机见过 2123k 的无损标签，2000 会把它们判成“没有码率”
            if let n = Int(digits), n >= 8, n <= 4000 { return n }
        }
        let prefix = lower.prefix { $0.isNumber }
        if !prefix.isEmpty, let n = Int(prefix), n >= 8, n <= 4000 { return n }
        return nil
    }

    /// 严格按 label 取：找不到就 nil（不像 pickQualityURL 那样回落最高档）。
    /// label 名字不同但声明码率相同也算命中（"2 超清 128kbps" 与偏好 "128k"），
    /// 这样 detail 已经带了这一档时就不必再发一次 1 req/s 的探测。
    static func pickQualityStrict(_ raw: String, pref: String) -> String? {
        guard !pref.isEmpty, pref != "auto" else { return nil }
        for line in raw.split(separator: "\n") {
            let parts = line.split(separator: "|", maxSplits: 1)
            guard parts.count == 2, parts[1].hasPrefix("http") else { continue }
            let label = String(parts[0])
            if label == pref || label.hasPrefix(pref) { return String(parts[1]) }
            if let want = labelKbps(pref), let have = labelKbps(label), want == have {
                return String(parts[1])
            }
        }
        return nil
    }

    /// 无损档判断（label 里没有固定 kbps，只能按关键字）：用于缩短大文件的前向缓冲目标。
    static func isLosslessQuality(_ raw: String) -> Bool {
        let t = raw.lowercased()
        return t.contains("flac") || t.contains("lossless") || t.contains("无损") || t.contains("hires")
    }

    static func maxQualityKbps(_ raw: String) -> Int {
        var best = 0
        for line in raw.split(separator: "\n") {
            guard let label = line.split(separator: "|", maxSplits: 1).first else { continue }
            let digits = label.filter { $0.isNumber }
            if let v = Int(digits), v > best { best = v }
        }
        return best
    }

    static func pickQualityURL(_ raw: String, pref: String) -> String? {
        guard !raw.isEmpty else { return nil }
        var best = ""
        for line in raw.split(separator: "\n") {
            let parts = line.split(separator: "|", maxSplits: 1)
            guard parts.count == 2, parts[1].hasPrefix("http") else { continue }
            let label = String(parts[0])
            let url = String(parts[1])
            if best.isEmpty { best = url }
            if !pref.isEmpty, pref != "auto" {
                if label == pref || label.hasPrefix(pref) { return url }
                if let want = labelKbps(pref), let have = labelKbps(label), want == have { return url }
            }
        }
        return best.isEmpty ? nil : best
    }

    /// 切档后旧地址作废：下一次取地址重新按新档位解析
    func clearResolvedURLCache() {
        resolvedURLs.removeAll()
    }

    /// 面板里要显示的当前跳过设置（专辑值或全局值，取决于 useGlobalSkip）
    var currentSkip: (intro: Int, outro: Int) {
        (effectivePlayback.skipIntroSec, effectivePlayback.skipOutroSec)
    }

    /// 当前是否用全局跳过
    var isUseGlobalSkip: Bool { LocalStore.loadPlayPrefs().useGlobalSkip }

    /// 保存播放设置面板的结果。
    /// - useGlobal=true：写全局默认，之后所有书都按这个来
    /// - useGlobal=false：只写当前这本书（摸鱼听书同款逻辑）
    func saveSkipSettings(intro: Int, outro: Int, useGlobal: Bool) {
        LocalStore.setUseGlobalSkip(useGlobal)
        if useGlobal {
            LocalStore.setGlobalSkip(intro: intro, outro: outro)
        } else {
            setSkip(intro: intro, outro: outro)
        }
        objectWillChange.send()
    }

    /// 倒序播放
    func setReverseOrder(_ on: Bool) {
        persistPlayback { $0.reverseOrder = on }
    }

    /// 工具条按钮入口：顺序 → 单集 → 列表 → 随机 → 顺序
    func cyclePlayMode() {
        setPlayMode(playMode.next)
    }

    /// 切播放模式。存进 AlbumPlayback（按专辑覆盖），并立刻刷新锁屏命令的可用态。
    func setPlayMode(_ mode: PlayMode) {
        guard currentBook != nil, mode != playMode else { return }
        persistPlayback { $0.playMode = mode }
        // 随机历史只对「这一轮随机」有意义：换模式就按当前集重建，
        // 否则切回随机后「上一集」会跳到一个用户这轮根本没听过的旧随机结果。
        shufflePicker.reset(seed: current?.trackId, episodes: currentEpisodes)
        objectWillChange.send()
        // 锁屏/车机的「下一集」可用态要立刻跟着模式变（单集循环必须马上变灰）
        updateNowPlayingInfo()
        savePlaybackSnapshot(force: true)
        CrashLog.write("PLAY", "play mode=\(mode.rawValue) book=\(currentBookUrl)")
    }

    private func persistPlayback(_ mutate: (inout LocalStore.AlbumPlayback) -> Void) {
        guard let b = currentBook else { return }
        let key = BookKey(sourceId: currentSourceId, albumId: b.albumId, bookUrl: b.bookUrl)
        var cur = LocalStore.albumPlayback(for: key) ?? effectivePlayback
        mutate(&cur)
        LocalStore.saveAlbumPlayback(cur, for: key)
    }

    // MARK: - 播放队列（待播列表，2026-12-08）

    /// # 【关键风险】队列的起播**必须**走 playEpisode(...)，不许碰 AVQueuePlayer
    ///
    /// 本文件里 queue（AVQueuePlayer）只有一个装填点：beginPlayback 里的
    /// `pause → removeAllItems → insert(item, after: nil)`。那里同时还负责
    /// AudioEffects 挂载、loader 租约、pendingStartSeek（续播/跳片头）、armStartWatchdog。
    /// 队列如果自己 insert 一条 item，会和这三件事打架：
    ///   1. 预取：prefetchUpcoming 只有在 playEpisode 链路里才会为"新的当前集"重算预插入，
    ///      自己插进去的那条永远进不了预取窗口（下一集就等着取地址转圈）；
    ///   2. 落盘：saveProgress(force:) 在 beginRequest 里把**旧集**的进度落地，
    ///      persistPlayback / pushRecent 只在这条链上写。绕过它直接换 item，
    ///      结果就是「播放器在放第 9 集，续播点还停在第 7 集」；
    ///   3. 代际：beginRequest 里 requestGeneration &+= 1 作废在飞的旧取址请求，
    ///      绕过它就可能出现"晚到的旧集地址把新集顶掉"。
    ///
    /// 所以这里的纪律是：**队列只负责回答"下一个播谁"，起播一律交给 playEpisode**。
    /// 所有增删改只动内存模型 + LocalStore，碰都不碰播放器。
    @Published private(set) var playQueue: LocalStore.PlayQueue = LocalStore.PlayQueue()

    /// 队列的存储键（和播放进度/倍速共用 BookKey，跨源隔离）
    private var queueKey: BookKey? {
        guard let b = currentBook else { return nil }
        return BookKey(sourceId: currentSourceId, albumId: b.albumId, bookUrl: b.bookUrl)
    }

    /// 这本书的队列是不是"当前正在播的这本"
    /// 只比 bookUrl + sourceId：albumId 有两个来源（专辑页的真实值 / 冷启动推导值），
    /// 拿 key.id 精确比会把同一本书判成两本，队列就会「看不见自己」。
    private func isCurrentQueue(_ key: BookKey) -> Bool {
        guard let b = currentBook else { return false }
        return b.bookUrl == key.bookUrl && currentSourceId == key.sourceId
    }

    private func queueKey(for book: SharedBridge.BookCard?, sourceId: String) -> BookKey? {
        guard let b = book, !b.bookUrl.isEmpty else { return nil }
        let src = sourceId.isEmpty ? currentSourceId : sourceId
        return BookKey(sourceId: src, albumId: b.albumId, bookUrl: b.bookUrl)
    }

    /// 正在播的 trackId（队列算"下一个是谁"的唯一依据）
    private var playingTrackId: Int64? { current?.trackId }

    /// 待播集数：面板顶部「正在播放（N 集）」用
    var queuePendingCount: Int { playQueue.pendingCount(playing: playingTrackId) }

    var queueIsEmpty: Bool { playQueue.isEmpty }

    /// 队列里还有"下一个"吗（「下一集」按钮/锁屏命令的可用态要跟它对齐）
    private var hasNextInQueue: Bool {
        !playQueue.isEmpty && playQueue.nextIndex(playing: playingTrackId) != nil
    }

    /// 书身份（bookUrl + sourceId），用来判断"要不要把队列换成本书的那条"
    private var queueBookSignature: String = ""

    /// 每次起播前调一次（beginRequest 里，current 已经赋值之后）：
    /// · 换书 → 读这本书的队列；
    /// · 同一本换集 → 只把游标对齐到新的当前集（这一集可能正好是队列里的某条），不重读磁盘，
    ///   免得把面板里刚拖动/刚删掉的内存结果覆盖回去。
    private func syncQueueBook() {
        let sig = currentBook.map { $0.bookUrl + "|" + currentSourceId } ?? ""
        if sig != queueBookSignature {
            queueBookSignature = sig
            loadQueueForCurrentBook()
            return
        }
        guard let key = queueKey else { return }
        var q = playQueue
        let before = q.cursor
        q.normalizeCursor(playing: playingTrackId)
        guard q.cursor != before else { return }
        LocalStore.savePlayQueue(q, for: key)
        playQueue = q
    }

    /// 队列改动的唯一落点：读 → 改 → 归游标 → 落盘 → 通知 UI。
    ///
    /// - key 是"这条队列属于哪本书"，不一定是正在播的那本：
    ///   用户在专辑页 A 长按加队列，此时播放器可能正在放 B。
    /// - playing 由调用方给：普通编辑传当前集；"标记这一集开始播"传目标 trackId；
    ///   改别人的队列传 nil。
    private func mutateQueue(for key: BookKey, playing trackId: Int64?,
                             cursorFallback: LocalStore.PlayQueue.CursorFallback = .head,
                             _ mutate: (inout LocalStore.PlayQueue) -> Void) {
        let isLive = isCurrentQueue(key)
        var q = isLive ? playQueue : LocalStore.loadPlayQueue(for: key)
        mutate(&q)
        q.normalizeCursor(playing: trackId, fallback: cursorFallback)
        LocalStore.savePlayQueue(q, for: key)
        if isLive { playQueue = q }
    }

    /// 换书 / 冷启动恢复时把队列读进内存。
    /// 没有书身份（currentBook == nil）就**不参与**：宁可队列不生效，
    /// 也绝不把上一本的队列套到一本不知道是谁的书上播出去。
    private func loadQueueForCurrentBook() {
        guard let key = queueKey else {
            playQueue = LocalStore.PlayQueue()
            return
        }
        var q = LocalStore.loadPlayQueue(for: key)
        q.normalizeCursor(playing: playingTrackId)
        playQueue = q
        CrashLog.write("QUEUE", "load rows=\(q.rows.count) cursor=\(q.cursor) book=\(key.bookUrl.prefix(48))")
    }

    // ----- 公开 API（面板 / 专辑页长按菜单只认这几个）-----

    /// 加入队列末尾。返回 false = 已在队列里（按 trackId 去重，不重复占位）。
    @discardableResult
    func addToQueue(_ ep: SharedBridge.EpisodeRow, book: SharedBridge.BookCard? = nil,
                    sourceId: String? = nil) -> Bool {
        // trackId 是队列里唯一的身份：0 的集既不能去重也不能被游标定位，收了只会在面板里撞 id
        guard ep.trackId > 0 else {
            CrashLog.write("QUEUE", "add rejected trackId=0 title=\(ep.title)")
            return false
        }
        let b = book ?? currentBook
        // 不用 sourceId! / b!.sourceId：三目里保住非空不许 `!`（强制解包在评审里一律不过）
        let src: String = {
            if let s = sourceId, !s.isEmpty { return s }
            if let s = b?.sourceId, !s.isEmpty { return s }
            return currentSourceId
        }()
        guard let key = queueKey(for: b, sourceId: src) else { return false }
        let playing = isCurrentQueue(key) ? playingTrackId : nil
        var added = false
        var size = 0            // 目标队列的行数（不一定是当前这本，所以不能在闭包外读 playQueue）
        mutateQueue(for: key, playing: playing) { q in
            guard q.index(of: ep.trackId) == nil else { return }
            q.rows.append(LocalStore.queueItem(from: ep, book: b, sourceId: src))
            added = true
            size = q.rows.count
        }
        if added {
            CrashLog.write("QUEUE", "add track=\(ep.trackId) src=\(src) rows=\(size)")
        }
        return added
    }

    /// 插到「下一集」的位置（游标之后第一条）。重复加 = 把它挪到下一集，不产生第二条。
    ///
    /// 顺带处理一个"点了菜单却什么都没发生"的坑：当前根本没在播任何东西时，
    /// 「下一集播放」就是「现在就播」——照样走 playEpisode（唯一入口），不另开一条路径。
    @discardableResult
    func enqueueNext(_ ep: SharedBridge.EpisodeRow, book: SharedBridge.BookCard? = nil,
                     sourceId: String? = nil) -> Bool {
        guard ep.trackId > 0 else {
            CrashLog.write("QUEUE", "enqueueNext rejected trackId=0 title=\(ep.title)")
            return false
        }
        let b = book ?? currentBook
        // 不用 sourceId! / b!.sourceId：三目里保住非空不许 `!`（强制解包在评审里一律不过）
        let src: String = {
            if let s = sourceId, !s.isEmpty { return s }
            if let s = b?.sourceId, !s.isEmpty { return s }
            return currentSourceId
        }()
        guard let key = queueKey(for: b, sourceId: src) else { return false }
        let playing = isCurrentQueue(key) ? playingTrackId : nil
        mutateQueue(for: key, playing: playing) { q in
            q.rows.removeAll { $0.trackId == ep.trackId }
            let at = q.nextIndex(playing: playing) ?? q.rows.count
            let item = LocalStore.queueItem(from: ep, book: b, sourceId: src)
            q.rows.insert(item, at: min(max(0, at), q.rows.count))
        }
        // 什么都没在播：直接起播（走唯一入口）
        if current == nil || state == .stopped {
            CrashLog.write("QUEUE", "enqueueNext play now track=\(ep.trackId)")
            playEpisode(ep, book: b, sourceId: src)
            return true
        }
        CrashLog.write("QUEUE", "enqueueNext track=\(ep.trackId) src=\(src)")
        return true
    }

    /// 左滑删除。删的正好是正在播的那一集也可以：播放不停留，只是它不再属于队列。
    func removeFromQueue(trackId: Int64) {
        guard trackId > 0, let key = queueKey, let idx = playQueue.index(of: trackId) else { return }
        let isCurrent = (trackId == playingTrackId)
        // 【游标】删掉的正好是「正在播的那一条」时：音频不受影响（AVQueuePlayer 里那条照放），
        // 但游标必须**退一格**。否则当前集不在 rows 里 → 游标归 -1 → 「下一集」从队首重来，
        // 把早就播过的条目再播一遍。退一格之后 cursor+1 仍是它原来后面那一条。
        mutateQueue(for: key, playing: isCurrent ? nil : playingTrackId,
                    cursorFallback: isCurrent ? .keep : .head) { q in
            q.rows.removeAll { $0.trackId == trackId }
            if isCurrent {
                q.cursor = min(idx - 1, q.rows.count - 1)
            }
        }
        CrashLog.write("QUEUE", "remove track=\(trackId) current=\(isCurrent) rows=\(playQueue.rows.count) cursor=\(playQueue.cursor)")
    }

    /// 拖动排序（直接接 SwiftUI 的 .onMove(from:to:)）。
    /// 不用 Array.move(fromOffsets:toOffset:)：那个扩展来自 SwiftUI，
    /// 引擎层不该为了排个序把 SwiftUI 拖进来 —— 这里按同一套语义手写一遍。
    func moveInQueue(from: IndexSet, to: Int) {
        guard let key = queueKey, playQueue.rows.count > 1 else { return }
        let indices = from.sorted().filter { playQueue.rows.indices.contains($0) }
        guard !indices.isEmpty else { return }
        mutateQueue(for: key, playing: playingTrackId) { q in
            let moving = indices.compactMap { i in q.rows.indices.contains(i) ? q.rows[i] : nil }
            for i in indices.sorted(by: >) where q.rows.indices.contains(i) {
                q.rows.remove(at: i)
            }
            // SwiftUI 的 toOffset 是"插到删除后的第几个槽位"，所以往前拖要先减掉被移走的数量
            var dest = to - indices.filter { $0 < to }.count
            dest = min(max(0, dest), q.rows.count)
            q.rows.insert(contentsOf: moving, at: dest)
        }
        CrashLog.write("QUEUE", "move from=\(from.first ?? -1) to=\(to) rows=\(playQueue.rows.count)")
    }

    /// 倒序：只倒**待播段**（正在播的这一集之前保持不动）。
    /// 把整条队列反过来会把"当前"顶到末尾，下一个就变成空 —— 那不是用户按这个键想要的结果。
    func reverseQueue() {
        guard let key = queueKey, playQueue.rows.count > 1 else { return }
        let playing = playingTrackId
        mutateQueue(for: key, playing: playing) { q in
            let start = q.nextIndex(playing: playing) ?? 0
            guard start < q.rows.count else { return }
            q.rows = Array(q.rows[..<start]) + Array(q.rows[start...].reversed())
        }
        CrashLog.write("QUEUE", "reverse rows=\(playQueue.rows.count) cursor=\(playQueue.cursor)")
    }

    /// 清空待播列表。当前正在播的这一集不受影响（它本来也不归队列管）。
    func clearQueue() {
        guard let key = queueKey, !playQueue.isEmpty else { return }
        // 清空 = 直接把这个键删掉，不写一条空队列：空壳解出来还是空，白占一次编码 + 一个键。
        // 先清内存再删盘：面板要立刻变空态，不能等下一拍。
        playQueue = LocalStore.PlayQueue()
        LocalStore.clearPlayQueue(for: key)
        CrashLog.write("QUEUE", "clear book=\(key.bookUrl.prefix(48))")
    }

    /// 播队列里的一集（面板点行 / 自动连播到队列条目都走这里）。
    ///
    /// 唯一入口纪律见本节开头那段：这里只做"还原成 EpisodeRow + BookCard"，起播交给 playEpisode。
    func playQueueItem(_ item: LocalStore.PlayQueueItem) {
        let ep = LocalStore.episodeRow(from: item)
        let book = LocalStore.bookCard(from: item)
        let src = item.sourceId.isEmpty ? currentSourceId : item.sourceId
        let sameBook = (currentBook?.bookUrl == item.bookUrl) && (currentSourceId == src)
        // 顺序不能换：先补章节列表，再取 currentEpisodes 当 episodes 传下去。
        // 反过来的话传的是补之前的旧数组，playEpisode 会把 currentEpisodes 覆盖回没有这一集的版本，
        // 队列播完第一条就又变成"已播完"。
        if sameBook { insertEpisodeIfMissing(ep) }
        let list: [SharedBridge.EpisodeRow]? = sameBook && !currentEpisodes.isEmpty ? currentEpisodes : nil
        // 先把游标指到这一集再起播：起播可能失败（会员/取不到地址），
        // 但"下一个是谁"必须从这一刻起就是对的，不能用字节的成败决定记忆。
        if let key = queueKey(for: book, sourceId: src) {
            mutateQueue(for: key, playing: ep.trackId) { _ in }
        }
        CrashLog.write("QUEUE", "play queue item track=\(ep.trackId) sameBook=\(sameBook) src=\(src)")
        playEpisode(ep, book: book, sourceId: src, episodes: list)
    }

    /// 队列条目可能不在当前章节列表里（从别的分页、别的入口加进来的）。
    /// 不补的话 nextEpisode(after:) 找不到它，队列播完第一条就变成「已播完」。
    private func insertEpisodeIfMissing(_ ep: SharedBridge.EpisodeRow) {
        guard !currentEpisodes.contains(where: { $0.trackId == ep.trackId }) else { return }
        var rows = currentEpisodes
        let at = rows.firstIndex { $0.index > ep.index } ?? rows.count
        rows.insert(ep, at: at)
        // 必须走唯一写入口 replaceEpisodeList：currentEpisodes 是随机池的唯一来源，
        // 直接 currentEpisodes.insert 会让 shufflePicker 挂在旧池上（随机后会跳回已不存在的集）。
        replaceEpisodeList(rows, seed: ep.trackId)
        CrashLog.write("QUEUE", "chapter list backfill track=\(ep.trackId) at=\(at) size=\(currentEpisodes.count)")
    }

    /// 队列优先的「下一个播谁」：返回 nil = 队列里没有下一个，调用方回落章节顺序。
    /// 顺手把不可播的条目剔掉（每条只剔一次，最多跳 32 条，别在回调里死循环）。
    private func takeNextQueueItem(after ep: SharedBridge.EpisodeRow?) -> LocalStore.PlayQueueItem? {
        guard queueKey != nil, !playQueue.isEmpty else { return nil }
        var hops = 0
        while hops < 32 {
            hops += 1
            guard let idx = playQueue.nextIndex(playing: ep?.trackId),
                  playQueue.rows.indices.contains(idx) else { return nil }
            let item = playQueue.rows[idx]
            if item.playable { return item }
            CrashLog.write("QUEUE", "skip unplayable track=\(item.trackId) hint=\(item.hint.prefix(40))")
            removeFromQueue(trackId: item.trackId)
        }
        return nil
    }

    override init() {
        super.init()
        installRemoteCommands()
        wireLifecycle()
        updateNowPlayingInfo()
    }

    deinit {
        // deinit 是 nonisolated：这里不读 currentBook/current/queue 等 @MainActor 状态。
        // item 级 KVO/通知/时间 observer 已由 stop() → resetPipeline() → detachItem() 成对摘除；
        // 最后一个进度由 stop()/willTerminate 的 saveProgress 落盘。
        // 这里只做 ObjC 观察者注销（纯 Foundation 调用，不碰实例隔离状态）。
        NotificationCenter.default.removeObserver(self)
    }
    // MARK: - 播放

    /// 点一集：先向引擎要播放地址，拿到再起播。地址有时效，不缓存。
    /// 按源播放：先按 sourceId 取真实地址，再交给 AVPlayer。
    /// 和 playEpisode 的区别是取地址走 SourceRegistry 而不是登录版引擎，
    /// 这样 35 个源（含 29 个模板站）都能播。
    func playEpisode(
        _ ep: SharedBridge.EpisodeRow,
        book: SharedBridge.BookCard? = nil,
        sourceId: String,
        episodes: [SharedBridge.EpisodeRow]? = nil
    ) {
        // 现在开始的是新一次播放：是不是连播由调用方（advanceAfterEnding）标记，默认不是。
        autoAdvancing = isAutoAdvancePending
        isAutoAdvancePending = false
        // 【2.7.1】手动点播 / 换源命中（命中后走的也是这条非连播入口）清零换源熔断计数；
        // 连播进来的不清零 —— 「连续 2 集」要连着数。
        if !autoAdvancing { autoFallbackMissStreak = 0 }
        if !autoAdvancing { pendingAutoResume = nil }   // 手动点了别的集，之前挂起的那集不再自动续播
        // 【R1 B1】currentSourceId 不能在这里提前改：beginRequest 第一件事是 saveProgress，
        // 进度键 = sourceId + albumId + bookUrl；先换源会把上一集的进度写到新源键下。
        // 真正的赋值在 beginRequest 内、saveProgress 之后（见该函数）。
        // 关键：把整本集列表存进 currentEpisodes，否则自动连播/倒序永远拿不到"下一集"
        // nil 也要清空：否则首页续播（不传 episodes）会沿用上一本书的列表，
        // trackId 撞号时自动连播跳到完全不相关的书
        replaceEpisodeList(episodes ?? [], seed: ep.trackId)
        // 【2026-11-28】从「最近」/首页续播进来时调用方不传 episodes，
        // 于是章节列表 0 章、上一集/下一集点不动（用户实测）。
        // 这里按 book 异步把整本章节拉回来，拉完 currentEpisodes 就有内容了。
        if currentEpisodes.isEmpty, let b = book, !b.bookUrl.isEmpty {
            loadEpisodesIfNeeded(book: b, sourceId: sourceId, aroundTrackId: ep.trackId)
        }
        beginRequest(ep, book: book, sourceId: sourceId)

        // 【2026-11-25 P0】引擎已经明确告诉我们这集有没有直链了。
        // 以前这里不看 playable，一律去取地址：喜马 VIP 轨 playUrl 空 → 引擎拿网页顶上 →
        // 出口闸拦住 → 用户看到「只给了网页地址」，完全不知道是要钱。
        // 现在直接拿 hint 说话，并且不发那次注定失败的请求。
        guard ep.playable else {
            requestingEpisode = false
            let hint = ep.hint.isEmpty ? "本集暂时无法播放" : ep.hint
            // 【A2 2026-12-11】连播撞上不可播集（喜马 VIP 集多数在列表阶段就 playable == false）：
            // 以前这里直接 failAddress → 错误态 + autoAdvancing 残留，永远走不到下面那条温和路径。
            // 连播走温和呈现 + 自动换源，与取地址失败的会员墙分支共用同一套逻辑。
            if autoAdvancing {
                gentleAutoAdvanceStop(ep: ep,
                                      reason: SourceSettings.displayName(sourceId) + "：" + hint + "（可点重试，或在播放页换个源）")
                return
            }
            failAddress(hint)
            return
        }

        let gen = requestGeneration
        let src = sourceId
        let pref = SourceSettings.qualityArgument(for: src)
        Task { @MainActor in
            let resolveStarted = Date()
            // 【A1 2026-12-11】真·总预算闸：解析起点定死截止时刻，后面每一步（档位探测 / 主通道 /
            // 原地址重试 / ① / ② / ③ / ④）开始前都要问一次还剩多少，各步自己的上限再取 min(原上限, 剩余)。
            let resolveDeadline = resolveStarted.addingTimeInterval(Self.resolveTotalBudget)
            // 【提速 2026-12-05】缓存优先必须放在档位选择之前：
            // 旧顺序是 qualityPick（可能 await 2.5s 档位探测）→ 再查缓存，
            // 命中预取地址也要白等一轮探测。缓存里的 URL 本来就是按当前档位解析的
            //（切档会 clearResolvedURLCache），直接起播不会悄悄降档。
            var audio: SharedBridge.Audio?
            var addressReason: String?
            var pick: (input: String, label: String)?
            var input = ""
            // 【H5】本地导入的书：`ep.url` 已经是 file:// 最终地址，不需要取址、也不写地址缓存。
            // 交给后面的 startItem 直通（`isWebPageURL` 只拦 http(s) 网页，file:// 不受影响）。
            if ep.url.hasPrefix("file://") {
                audio = SharedBridge.makeAudio(url: ep.url)
                addressReason = nil
                CrashLog.write("PLAY", "local file track=\(ep.trackId) src=\(src)")
            }
            if audio == nil, let hit = self.cachedURL(for: ep.trackId, sourceId: src) {
                audio = SharedBridge.makeAudio(url: hit)
                addressReason = nil
                CrashLog.write("PLAY", "resolve cache hit track=\(ep.trackId) took_ms=\(Self.msSince(resolveStarted)) skip_probe=1 skip_fetch=1")
            }
            // 缓存命中的话不能再续期：那条地址的真实有效期是从它签发时算的，续期只会把过期的当地址用
            let cameFromCache = audio != nil

            // 整个取地址流程包在后台任务里：进后台那一刻开始的解析能跑完，
            // 不会被系统在 1 秒内挂起（这正是「前台能播、后台取不到」的根因）。
            let bgTask = self.beginResolveTask()
            defer { self.endResolveTask(bgTask) }

            // 用 audioEx：失败原因随返回值带出来，不再依赖会被别的调用清空的静态字段
            var first: (audio: SharedBridge.Audio?, reason: String?) = (nil, nil)
            if audio == nil, Self.stepAllowed("quality", until: resolveDeadline, track: ep.trackId, started: resolveStarted) {
                // 主播放路径必须按档位选地址：以前只有预取走 resolveAddress，
                // 用户选 64k 后直接点播仍按原地址/最高档播（review audio-dsp #2）。
                // 【A1】档位探测内部自带 2.5s 上限，这里再按剩余预算收紧一次（min(2.5, 剩余)）；
                // 来不及探就按已知档位同步回落，不让它把总预算吃光。
                let picked: (input: String, label: String)
                if let p = await Self.withTimeoutOrNil(seconds: min(2.5, Self.remaining(until: resolveDeadline)),
                                                      { await Self.qualityPick(ep: ep, src: src, pref: pref) }) {
                    picked = p
                } else {
                    picked = (input: ep.url, label: "")
                    CrashLog.write("PLAY", "resolve quality probe skipped by budget track=\(ep.trackId) since_ms=\(Self.msSince(resolveStarted))")
                }
                pick = picked
                input = picked.input
                if SharedBridge.looksLikeWebPage(input), ep.trackId > 0 {
                    input = "https://www.ximalaya.com/sound/\(ep.trackId)"
                }
                // 【2026-11-25】VIP 集的 ep.url 是空串（mobwsa 不给 playUrl），只留了 trackId。
                // 引擎的 extractor 认纯数字 = trackId，所以这里直接把 trackId 当输入，
                // 让它走客户端通道 mobile/v1/track/baseInfo 换地址。
                if input.isEmpty, ep.trackId > 0 {
                    input = String(ep.trackId)
                }
                // 【2026-11-25 排查用】打一行取地址实况：
                //   src  = 走的哪个通道（免登录拿不到 VIP 集的地址，一眼能看出来）
                //   cookie= 引擎侧看到的 Cookie 长度（0 就是登录态没灌进去，不是会员问题）
                //   login= 壳侧认为是否已登录
                CrashLog.write("PLAY", "resolve src=\(src) cookie=\(SharedBridge.engineCookieLength) login=\(SharedBridge.loggedIn) track=\(ep.trackId) pick_ms=\(Self.msSince(resolveStarted))")
                // 【A1】主通道原上限 12s，按剩余预算收紧。
                first = await SharedBridge.audioExCapped(sourceId: src, url: input,
                                                         seconds: min(12.0, Self.remaining(until: resolveDeadline)))
                audio = first.audio
                addressReason = first.reason
                CrashLog.write("PLAY", "resolve fetched track=\(ep.trackId) ok=\(audio != nil) took_ms=\(Self.msSince(resolveStarted))")
            }
            // 首次失败的真实原因必须留住：后面的兜底（换源 / 网页嗅探）不许把它顶掉，
            // 否则酷我的「会员 / 仅客户端」会被覆盖成喜马拉雅的口径（真机日志就是这样）。
            let firstReason = first.reason

            // 档位地址可能已过期：先用这一集原本的地址兜一次，再进换源/嗅探（终审 N4 主路径）
            if audio == nil, !ep.url.isEmpty, input != ep.url,
               Self.stepAllowed("retry", until: resolveDeadline, track: ep.trackId, started: resolveStarted) {
                // 【A1】原地址重试原上限 12s，按剩余预算收紧。
                let retry = await SharedBridge.audioExCapped(sourceId: src, url: ep.url,
                                                             seconds: min(12.0, Self.remaining(until: resolveDeadline)))
                audio = retry.audio
                if let r = retry.reason { addressReason = r }
            }

            // 【2026-11-28 提速】引擎已经明确说「要会员 / 上游没给地址」时，
            // ① ② 两条注定失败（它们打的是同一条 baseInfo 通道），直接跳去网页兜底，
            // 省掉两次网络往返 —— 这条路径每次能快 3~5 秒。
            let memberLike = (first.reason ?? "").contains("会员")
                || (first.reason ?? "").contains("上游没给")
                || (first.reason ?? "").contains("需要登录")

            // 引擎拿不到：兜底依次试，任何一条成功就能播
            // ① 登录版引擎按 trackId 直取（Cookie 已注入时通常最快）
            if audio == nil, ep.trackId > 0, src.hasPrefix("ximalaya"), !memberLike,
               Self.stepAllowed("extract", until: resolveDeadline, track: ep.trackId, started: resolveStarted) {
                // 【A1】原上限 15s（extractSafe 的 timeoutMs 默认 15_000），按剩余预算收紧。
                // 引擎侧那个 timeoutMs 喜马 extractor 只接不用（XimalayaAudioExtractor.extract 不读它），
                // 所以壳侧再套一层硬上限，到点不等它；引擎请求自己跑完，不占这条流程。
                let cap = min(15.0, Self.remaining(until: resolveDeadline))
                let extracted = await Self.withTimeoutOrNil(seconds: cap) {
                    await SharedBridge.extract(url: String(ep.trackId), timeoutMs: Int(cap * 1000))
                }
                audio = extracted ?? nil
            }
            // ② 换免登录源再试一次（登录版被风控时这条常能过）
            // 只对喜马用：拿酷我 / B 站的 URL 去问 ximalaya-open 必然失败，还会把
            // addressReason 覆盖成喜马的文案 —— 真机日志里酷我失败显示成
            // 「喜马拉雅（免登录）只给了网页地址」就是这么来的。
            if audio == nil, src.hasPrefix("ximalaya"), src != "ximalaya-open", !memberLike,
               Self.stepAllowed("ximalaya-open", until: resolveDeadline, track: ep.trackId, started: resolveStarted) {
                // 【A1】原来走 audioEx（完全没有上限，引擎 HttpClient 最坏 45 秒）；
                // 改走带上限、超时即取消的版本，上限取 min(8s, 剩余)。
                let second = await SharedBridge.audioExCapped(sourceId: "ximalaya-open", url: input,
                                                              seconds: min(Self.resolveSecondSourceCap, Self.remaining(until: resolveDeadline)))
                audio = second.audio
                if let r = second.reason { addressReason = r }
            }
            // ④ 会不会跑：会的话 ③ 必须让路（同一个 /sound/{id} 网页嗅两遍 = 白等 16 秒）
            let xmlyPageFallbackWillRun = ep.trackId > 0 && src.hasPrefix("ximalaya")

            // ③ WebView 嗅探（前端渲染的站、直链藏在 JS 里的站）
            // 【P0-1】两个收紧：
            //   · 明显是音频直链 / 中转地址的不喂 WKWebView（只会白等 8 秒）；
            //     注意**不能**反过来要求「必须是网页」——SharedBridge.looksLikeWebPage 只认 6 种页面路径，
            //     模板站的页面地址会被误判成非网页，那条嗅探兜底就没了。
            //   · 喜马拉雅且 ④ 会跑时不在这里做（④ 用同一个 /sound/{id} 网页兜底，重复嗅探纯属浪费）。
            // 【A1】总预算闸同样管这里：剩余不足 1.5s 就不嗅。
            // 【2.7.1】排队 + 嗅探共用 resolveDeadline：原来进队列前就把 capMs 算死，
            // 嗅探器被预取占着时先白等一整轮再跑满 capMs，总耗时穿底；现在排不到就按截止时刻退出。
            if audio == nil, input.hasPrefix("http"),
               !xmlyPageFallbackWillRun, !Self.looksLikeMediaURL(input),
               Self.stepAllowed("sniff", until: resolveDeadline, track: ep.trackId, started: resolveStarted) {
                if let sniffed = await self.sniffSerialized(page: input, deadline: resolveDeadline) {
                    audio = SharedBridge.makeAudio(url: sniffed)
                }
            }
            // ④ 【2026-11-28】喜马会员集：让网页播放器自己去换地址。
            //
            // 事实链：baseInfo 对会员集返回 isAuthorized=true 但所有 playUrl 字段为空；
            // play/v1/audio 被 dws 风控要求浏览器指纹算出的 xm-sign，命令行/引擎侧复刻不了。
            // 但网页播放器**自己会算**——它带着用户的 Cookie 跑在 WKWebView 里，
            // 我们只需要把它请求 play/v1/audio 拿到的地址截下来（WebViewSniffer 的 direct| 通道）。
            if audio == nil, ep.trackId > 0, src.hasPrefix("ximalaya"),
               Self.stepAllowed("vip-page", until: resolveDeadline, track: ep.trackId, started: resolveStarted) {
                let page = "https://www.ximalaya.com/sound/\(ep.trackId)"
                CrashLog.write("PLAY", "webview fallback for vip track=\(ep.trackId)")
                // 【2.7.1】同上：排队 + 嗅探共用 resolveDeadline，超时按拿到槽位时的剩余时间重算。
                if let sniffed = await self.sniffSerialized(page: page, deadline: resolveDeadline) {
                    audio = SharedBridge.makeAudio(url: sniffed)
                    if audio != nil { addressReason = nil }
                    CrashLog.write("PLAY", "webview got url=\(sniffed.prefix(90))")
                } else {
                    // 网页也没给地址时，把网页播放接口的 ret 码带进错误文案 ——
                    // 用户截一张图就能判断是「网页端也没权限」还是「我们没截到」。
                    let ret = WebViewSniffer.lastPageRet
                    let tag = ret.isEmpty ? "page=none" : "page ret=\(ret)"
                    addressReason = (addressReason ?? "") + "（网页：\(tag)）"
                    CrashLog.write("PLAY", "webview found nothing track=\(ep.trackId) \(tag)")
                }
            }
            // 兜底 UA：模板站/嗅探出来的直链常常「裸请求 403、带 UA 就过」
            // （实测 xmcdn 系：不带 UA 直接 deny by rule engine）。
            if let a = audio {
                audio = SharedBridge.audioWithDefaultUA(a)
                // 记住这次拿到的地址：后台连播 / 重试都直接命中（缓存命中的不重复存，见上）
                if !cameFromCache {
                    self.storeURL(a.url, for: ep.trackId, sourceId: src, expiresInSeconds: a.expiresInSeconds)
                }
            }
            
            guard let audio = audio else {
                guard gen == self.requestGeneration else { return }
                self.requestingEpisode = false
                // P0-3：显示真实原因（登录失效/网络异常/触发限流），不再一律「取不到」。
                // 源名 + 真实原因 + 下一步：用户一眼知道是哪个站挂了、该点重试还是换源。
                // 喜马保留网页兜底追加的 tag（现有链路不变）；其它源一律用**第一次**失败的真实原因，
                // 不允许被后续兜底的文案盖掉。
                let primary: String?
                if src.hasPrefix("ximalaya") {
                    primary = addressReason ?? firstReason
                } else {
                    primary = firstReason ?? addressReason
                }
                let detail = primary ?? SharedBridge.lastAudioError ?? Player.fallbackAddressReason(src)
                let reason = SourceSettings.displayName(src) + "：" + detail + "（可点重试，或在播放页换个源）"
                // 【2026-11-28】自动连播时在**后台**没取到地址：不报错，先挂起，
                // 回到前台自动接着播这一集。对会员用户来说，旧的报错文案（「需要会员」）本身就是错的 ——
                // 他就是会员，只是这一刻在后台取不到。这也把「后台到底行不行」变成可观察的事实：
                // 行，就直接播了；不行，也能自己恢复，而不是停在一句误导人的话上。
                // 判据用 == .background：下拉通知中心、来电横幅这些只是 .inactive，不算后台，
                // 那种瞬时的失败走下面的常规报错/降级，不该被挂成「等回前台」。
                if self.autoAdvancing, UIApplication.shared.applicationState == .background {
                    self.autoAdvancing = false
                    self.pause()                       // pause() 会清掉挂起项，所以要先暂停再挂
                    self.pendingAutoResume = ep
                    self.setNowPlayingTitle("第\(ep.index)集：\(ep.title)")
                    self.stageHint = .idle
                    self.errorText = "第\(ep.index)集在后台没能加载，回到 App 会自动继续播放"
                    self.updateNowPlayingInfo()
                    CrashLog.write("PLAY", "auto-advance blocked in background, will resume on foreground track=\(ep.trackId) reason=\(reason.prefix(80))")
                    return
                }
                // 【2026-11-26】自动连播走到「需要会员」的集时，这是**正常的产品边界**，不是故障：
                // 该停下来说清楚，而不是把整个播放页打成错误态（那档次低一档，用户以为坏了）。
                // 判据只看引擎给的原因，不看拼好的文案：源名里可能带「登录」
                //（喜马拉雅免登录），拿 reason 判会把普通失败误判成会员边界。
                if self.autoAdvancing, detail.contains("会员") || detail.contains("登录") {
                    // 【P0-2 2026-12-11】以前这里直接 return：连播撞上会员墙就彻底停播，
                    // 明明酷我 / B 站可能有同一集的免费版本也不再试。
                    // 【A2】现在保持「不进错误态」的克制呈现，但仍然交给自动换源去别的源找同一集：
                    // 找到就接着播，找不到才把文案补成「已自动试过 N 个源」并落回 .paused。
                    // 换源期间不调 self.pause()（见 gentleAutoAdvanceStop）。
                    self.gentleAutoAdvanceStop(ep: ep, reason: reason)
                    return
                }
                self.failAddress(reason)
                return
            }
            guard gen == self.requestGeneration else { return }   // 用户已经点了别的集
            guard let u = URL(string: audio.url) else {
                self.requestingEpisode = false
                self.failAddress("返回的地址无法解析")
                return
            }
            // 只有最终 URL 就是选择阶段那条流时，picked label 才算证据；
            // 走了兜底（ep.url / 网页嗅探）就交给 URL 反查，别把用户偏好当实际。
            let pickInput = pick?.input ?? ""
            let pickLabel = pick?.label ?? ""
            let picked = Self.sameQualityURL(audio.url, pickInput) ? pickLabel : ""
            CrashLog.write("PLAY", "timing resolved track=\(ep.trackId) since_play_ms=\(Self.msSince(requestStartedAt)) cache=\(cameFromCache) picked=\(picked.isEmpty ? "-" : picked)")
            self.startItem(url: u, headers: audio.headers, ep: ep,
                           pickedLabel: picked, requestedLabel: pref)
        }
    }

    func playEpisode(_ ep: SharedBridge.EpisodeRow, book: SharedBridge.BookCard? = nil) {
        // 【2026-12-09 修】原实现硬写 currentSourceId = "ximalaya"。
        // 进度键是 sourceId+albumId+bookUrl，写错源 = 续播永远查不到（表现为「进度丢失」）；
        // 这条旧重载目前没有调用方（全仓走 4 参版本），留着但不能埋雷。
        // 复用调用方已设好的 currentSourceId，不再覆盖。
        beginRequest(ep, book: book)

        guard ep.playable else {
            requestingEpisode = false
            failAddress(ep.hint.isEmpty ? "本集暂时无法播放" : ep.hint)
            return
        }

        let gen = requestGeneration
        let input = ep.trackId > 0 ? String(ep.trackId) : ep.url
        Task { @MainActor in
            guard let audio = await SharedBridge.extract(url: input) else {
                guard gen == self.requestGeneration else { return }
                self.requestingEpisode = false
                self.failAddress("取播放地址失败（该集可能需要登录或已下架）")
                return
            }
            guard gen == self.requestGeneration else { return }
            guard let u = URL(string: audio.url) else {
                self.requestingEpisode = false
                self.failAddress("引擎返回的地址无法解析")
                return
            }
            // 登录版这条链也要补兜底 UA：引擎部分分支返回空 headers，
            // 裸请求打 xmcdn 直接 403（实测 deny by rule engine），表现就是起播超时。
            // 按源那条 playEpisode 早就补了，这条漏了 —— 两条入口行为必须一致。
            let fixed = SharedBridge.audioWithDefaultUA(audio)
            // 这条旧入口不按档位选地址（直接 trackId 取），requested 照实带上偏好：
            // 日志里 requested=128k picked=64k 就能看出这次没按所选档位走。
            self.startItem(url: u, headers: fixed.headers, ep: ep,
                           requestedLabel: SourceSettings.qualityArgument(for: currentSourceId))
        }
    }

    /// 两条 playEpisode 的公共前置：切章先落旧进度 → 换书判定 → 挂 loading → 换代际
    /// - Parameter sourceId: 4 参 playEpisode 传新源；2 参旧入口不传（沿用调用方已设好的源）。
    private func beginRequest(_ ep: SharedBridge.EpisodeRow, book: SharedBridge.BookCard?,
                              sourceId: String? = nil) {
        // 切章：旧集进度必须落地，不能被新集覆盖。
        // 【R1 B1】这一步必须发生在换源之前：saveProgress 用 currentSourceId 拼进度键，
        // 提前换源会把旧书/旧集的进度写进新源的键，LocalStore 续播会读到带错 sourceId 的脏记录。
        saveProgress(force: true)
        // 落盘之后才允许换源：后面的 syncQueueBook / beginPlayback / 进度写点全部按新源走。
        if let sourceId {
            currentSourceId = sourceId
        }
        // 换书取地址途中暂停时，saveProgress 会用 queuedTrack（上一本的集）配 currentBook（新书），
        // 把上一本的位置写进新书的「继续收听」；请求期先清掉集身份（review audio-dsp #3）。
        queuedTrack = nil
        // P1-5：currentBook 之前是「粘性」的 —— 只在新参数非 nil 时覆盖，
        // 跨书播放时（新书没传 book，或传的是同一本书的旧卡）会残留上一本的
        // bookUrl/title，导致续播读的是上一本的位置、lockscreen 显示上一本书名。
        // 这里按 bookUrl 判定换书：url 不同就整本换掉，并清掉续播写点。
        if let b = book {
            let prev = currentBook
            let switchedBook = (prev == nil) || (prev?.bookUrl != b.bookUrl)
            currentBook = b
            if switchedBook {
                lastSavedMs = 0
                position = 0
                elapsedText = "0:00"
                durationText = "0:00"
            }
        } else {
            // 没传书：说明调用方不关心书身份，旧书上下文一律作废，别让重试读到错的书
            currentBook = nil
            lastSavedMs = 0
        }
        // 用户点了新的一集：立刻取消在飞的预取（它可能占着同源 1 req/s 的单飞额度）
        prefetchCancel?.cancel()
        prefetchCancel = nil
        // 新一次播放开始：自动换源必须立刻停手，否则 8 秒后它会把用户刚点的集顶掉
        autoFallbackTask?.cancel()
        autoFallbackTask = nil
        requestGeneration &+= 1
        requestStartedAt = Date()
        requestingEpisode = true
        cancelStartWatchdog(reachedReady: nil)
        fallbackTriedTrack = -1
        currentHeaders = [:]
        currentHeadersHadExplicitUA = false
        currentAssetURL = nil
        // .error 不能直接跳 .loading（apply 的允许集合），先退到 stopped 再进 loading
        if state == .error { apply(.stopped) }
        errorText = nil
        stageHint = .resolving
        // 【F1】换集清旧集的 A-B：A/B 毫秒数只对原集有意义，带到新集会乱跳。
        let previousTrackId = current?.trackId
        nowPlaying = ep.title
        current = ep
        if let previousTrackId, previousTrackId != ep.trackId,
           abByTrackId[previousTrackId] != nil {
            clearABRepeat(trackId: previousTrackId)
        }
        // 队列跟着书/集走：换书读新队列，同一本只把游标对到这一集
        syncQueueBook()
        apply(.loading)
        updateNowPlayingInfo()
    }


    // ---------- 音频缓存辅助（P0-00 补定义） ----------
    
    private func cachedURL(for url: URL) -> URL? {
        guard let book = currentBook, let ep = current else { return nil }
        return AudioCache.cachedFile(bookUrl: book.bookUrl, trackId: ep.trackId)
    }
    
    /// 起播后的后台动作：真正把当前集写到 AudioCache。
    /// 旧实现只做 1 字节 Range 预检，CachePage 却展示「已缓存」——那是假缓存。
    /// 现在下载独立走 URLSession，不占用播放器的 ResourceLoader 连接；先写临时文件，
    /// 校验音频魔数后再原子 move；失败只记日志，不打断当前播放。
    private func cacheInBackground(url: URL, headers: [String: String]) {
        guard let book = currentBook else { return }
        let trackId = current?.trackId ?? 0
        guard trackId > 0 else { return }
        // 用 playableCachedFile 而不是 cachedFile：历史坏 HTML 缓存会被识别并删除，
        // 否则它会永远阻止同一集重新下载。
        guard AudioCache.playableCachedFile(bookUrl: book.bookUrl, trackId: trackId) == nil else { return }
        AudioCache.cacheEpisode(url: url, headers: headers, bookUrl: book.bookUrl, trackId: trackId)

        // 预取随后的最多 N-1 集（N=缓存设置），只处理当前源已经给出直链的集；
        // 网页 URL / 空 URL 不碰，避免把 /sound/ 网页抓成缓存。
        guard let idx = currentEpisodes.firstIndex(where: { $0.trackId == trackId }) else { return }
        // 按缓存设置预取后续集；AudioCache 内部用 NSCondition 串行下载，
        // 不会和正在播放的 ResourceLoader 抢出第二条并发连接。
        let settings = AudioCache.loadSettings()
        let next = currentEpisodes.dropFirst(idx + 1).prefix(max(0, settings.maxEpisodesPerBook - 1))
        for ep in next {
            guard !ep.url.isEmpty, let u = URL(string: ep.url), !isWebPageURL(u) else { continue }
            AudioCache.cacheEpisode(url: u, headers: headers, bookUrl: book.bookUrl, trackId: ep.trackId)
        }
    }


    /// 网页地址判定：复用 SharedBridge.looksLikeWebPage（/sound/ /album/ 门户域），
    /// 再补一条它没覆盖的 —— 路径末段没有扩展名（如 /sound/1011694179 以外的 /v/123）。
    private func isWebPageURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return false }
        if SharedBridge.looksLikeWebPage(url.absoluteString) { return true }
        let path = url.path.lowercased()
        if path.hasSuffix(".html") || path.hasSuffix(".htm") || path.hasSuffix(".php") { return true }
        // 末段没有扩展名 → 也不当音频。但**必须排除**中转型直链：
        // 模板站的 /program/get-source/123 这类是没有扩展名的合法音频口，
        // 一刀切会把它们全拦掉，又是一批源播不了。
        let last = path.split(separator: "/").last.map(String.init) ?? ""
        if last.contains(".") { return false }
        let relayMarks = ["/program/get-source/", "/get-source/", "/play/", "/stream/", "/redirect"]
        let low = url.absoluteString.lowercased()
        if relayMarks.contains(where: { low.contains($0) }) { return false }
        return true
    }

    /// pickedLabel / requestedLabel：本次取地址**选择阶段**的证据（见 qualityPick）。
    /// 调用方只在最终 URL 与选中 URL 一致时才传 pickedLabel；否则留空，由 URL 反查/线索兜底。
    private func startItem(url: URL, headers: [String: String], ep: SharedBridge.EpisodeRow,
                           pickedLabel: String = "", requestedLabel: String = "") {
        // 【P0 2026-11-24】闸：网页地址不许交给 AVPlayer（否则只会得到 -12847）。
        // 真机日志：start remote host=www.ximalaya.com → resp code=200 mime=text/html → OSStatus -12847。
        // 引擎侧已加出口校验（AudioUrlHeaders.requirePlayable），这里是第二道闸：
        // 老版本引擎、payload 兜底、任何绕过引擎的路径都不该把 text/html 塞进播放器。
        if isWebPageURL(url) {
            CrashLog.write("PLAY", "REJECT webpage-as-audio track=\(ep.trackId) src=\(currentSourceId) url=\(url.absoluteString.prefix(120))")
            requestingEpisode = false
            failAddress("源站只给了网页地址，没给音频直链")
            return
        }
        CrashLog.write("PLAY", "start remote track=\(ep.trackId) src=\(currentSourceId) scheme=\(url.scheme ?? "") host=\(url.host ?? "")")
        // 【1.5.61 音质证据】真机上一眼验证「128k 是不是真在放」：
        //   picked     = 最终 URL 对应的档位（选择阶段证据优先，其次 URL 反查/线索）
        //   requested  = 用户偏好（auto 表示自动）
        //   host/clue  = 最终地址的 host 与码率线索；**不打完整 URL、不打 cookie**
        // 两者不一致 = 选了高档但源没给/回落了，播放页必须照实显示。
        let evidence = Self.qualityEvidence(url: url, ep: ep, picked: pickedLabel,
                                            sourceId: currentSourceId)
        let requested = requestedLabel.isEmpty ? "auto" : requestedLabel
        actualQualityTrackId = ep.trackId
        actualQualitySourceId = currentSourceId
        actualQualityLabel = evidence.label
        actualQualityHost = url.host ?? ""
        actualQualityClue = evidence.clue
        // 让播放页的「音质」按钮/面板顶部立刻刷新成实际档位
        objectWillChange.send()
        CrashLog.write("PLAY", "quality picked=\(evidence.label) requested=\(requested) host=\(url.host ?? "-") src=\(currentSourceId) track=\(ep.trackId) clue=\(evidence.clue)")
        // 起播链路计时：beginRequest（点播）→ 拿到最终地址交给 AVPlayer
        CrashLog.write("PLAY", "timing address_done track=\(ep.trackId) since_play_ms=\(Self.msSince(requestStartedAt)) scheme=\(url.scheme ?? "-")")
        // 真实码率证据：这里只建上下文（URL duration 先记下），
        // 总字节/容器时长在 ready 与每秒 tick 里补齐；拿不到就明确「无法测量」。
        prepareBitrateMeasurement(url: url, ep: ep)
        // 起播后按上次配置恢复睡眠定时（sleepAutoEnable 打开时生效）
        if sleepDeadline == nil, sleepChaptersLeft <= 0 { restoreSleepTimerIfNeeded() }
        requestingEpisode = false
        BackgroundSession.activateForPlayback()
        // 【2026-11-28】起播时就触发一次预取（不看 state）。到「真正开始播放」还会再触发一次，
        // 那次多半因为已备好而被跳过。越早越好：用户常常是点完播放一秒内就锁屏，
        // 只靠「真正开始播放」那一次，很可能已经是在后台里跑了。
        prefetchUpcoming(count: 4)

        // 缓存优先：已缓存的集直接播本地文件（离线可用）。
        // 本地文件同样要挂 status 观察 —— 以前走 startItemWithLocalFile 时状态停在 .playing，
        // 文件被系统清掉/截断时界面永远卡「播放中」，也是「点第一集没反应」的一条来源。
        // 【P0 v1.4.8】缓存命中必须做内容校验。
        // 真机日志：命中缓存 → start local → status 永远 0 →「轮盘一直转但没声音」。
        // 缓存里存的是错误页 HTML（模板站对无 Referer 请求回 200 + text/html），
        // 旧代码只判 size>16KB，9780079 字节的 HTML 轻松过关；cachedFile 每次命中还刷 mtime，
        // LRU 永远清不掉，于是每次都播同一个坏文件。
        // [真机] 选了 128k 却实测 49 kbps：缓存里是早先 64k 的文件，命中就直接播了。
        // 规则：用户选了具体档位时，缓存只有在「够得着这个档位」时才用，否则走远程取址。
        let wantLabel = SourceSettings.qualityArgument(for: currentSourceId)
        let wantsSpecific = !wantLabel.isEmpty && wantLabel != "auto"
        if let cached = AudioCache.playableCachedFile(bookUrl: currentBook?.bookUrl ?? "",
                                                 trackId: ep.trackId),
           !wantsSpecific || Self.cachedLooksEnough(cached, wantedLabel: wantLabel) {
            // 必须先记下这一集的远程 URL 与 headers ——
            // 下面的 beginPlayback 会用它收到的 headers 覆盖 currentHeaders，
            // 而 currentOriginalURL 只有 remote 分支才赋值（在 return 之后）。
            // 不在这里补，本地播放失败要回退远程时用的是上一集的陈旧 URL ——
            // 轻则播错书，重则取不到地址。
            currentOriginalURL = url
            let litem = AVPlayerItem(url: cached)
            beginPlayback(litem, ep: ep, via: "local", headers: headers, sourceURL: cached)
            // 【v1.4.9-R4 P0】以前这里写的是 headers: [] 再在下一行补写 currentHeaders。
            // 问题不在补写，在时间窗：beginPlayback 里 detachItem() 会让被摘掉的 item
            // 立刻补一次 .failed(-999)，handleStatus 判到 viaOfCurrent == local 就删缓存并
            // startItem(url: currentOriginalURL, headers: currentHeaders) —— 那一刻
            // currentHeaders 还是刚被清空的空字典，拿空头去打 xmcdn/kuwo 必 403，
            // 用户看到的就是「缓存里的书突然播不了」。现在直接把真 headers 传进去。
            currentOriginalURL = url
            // 幂等保险：防止将来有人把 beginPlayback 的写法改回去。
            currentHeaders = headers
            return
        }

        let (item, loader) = newItemWithLoader(url: url, headers: headers)
        // 【提速 2026-12-05】无损档文件大（实测 61~240MB）：给一个较短的前向缓冲目标，
        // 避免起播前预拉过多；automaticallyWaitsToMinimizeStalling 已关，首包就能 ready，
        // 这里只影响「往后预拉多少」。不降档、不改地址（B 站已设 10s，保持不动）。
        if item.preferredForwardBufferDuration == 0, Self.isLosslessQuality(ep.qualityOptions) {
            item.preferredForwardBufferDuration = 5
        }
        if loader != nil {
            // 带 header 的请求必须记下「原始 URL」，降级重试时还要用
            currentOriginalURL = url
        }
        beginPlayback(item, ep: ep, via: loader != nil ? "remote-loader" : "remote",
                      headers: headers, sourceURL: url, loader: loader)
    }

    /// 引擎没给具体原因时的兜底文案。按源分开，免得用户看到一句万能废话：
    /// 网易云走的是 meting 代理，代理挂了/歌曲下架都表现成「播不了」，
    /// 说成「源站返回了网页」会把排查方向带偏。
    static func fallbackAddressReason(_ sourceId: String) -> String {
        switch sourceId {
        case "netease": return "网易云代理没返回音频（代理可能挂了，或这首歌已下架）"
        case "kuwo": return "酷我没有返回可播地址（可能要会员，或该曲已下架）"
        case "bilibili": return "B 站没有返回可播音频（可能是番剧/付费内容，或该分片已失效）"
        case "qingting": return "蜻蜓没有返回可播地址（该节目可能需要登录或已下架）"
        case "ximalaya", "ximalaya-open": return "喜马拉雅没有返回可播地址（可能需要登录或已下架）"
        default: return "这个源取不到播放地址"
        }
    }
    /// 建 item。三条路，按「能带 header 且不会挂住 asset」的优先级排：
    ///
    /// A. 有 header + http(s) → 自定义 scheme + ResourceLoaderDelegate（主力）。
    ///    只有这条能保证 302 跳转后仍带 header，且不依赖非公开 API。
    /// B. `AVURLAssetHTTPHeaderFieldsKey` 仍然挂上（老系统兜底）。
    ///    注意：这个 key 是非公开 API，iOS 16+ 起不保证生效；更糟的是某些系统版本上
    ///    带一个它不认识的 option 会让 asset 加载挂住 —— 所以 A 生效时 B 只是陪跑，
    ///    delegate 拿到请求后照样自己发，系统那个 attempt 失败不影响播放。
    /// C. 无 header / file:// → 普通 AVURLAsset，绝不下发 options。
    ///
    /// 返回的 delegate 必须被调用方强引用住（AVAsset 只弱引用它），否则会被释放，
    /// 表现就是「有声音但没有回调」或「一直不 ready」。
    private func newItemWithLoader(url: URL, headers: [String: String]) -> (AVPlayerItem, ResourceLoaderDelegate?) {
        let scheme = (url.scheme ?? "").lowercased()
        var assetURL = url
        var loader: ResourceLoaderDelegate?
        var opts: [String: Any] = [:]
        // B站 dash 音频是 m4s，CDN 只回 application/octet-stream，AVPlayer 会 -12847。
        // loader 里晚改 contentType 未必生效，这里给确定性 OutOfBand MIME（review B S1）。
        // 但 durl 是**带视频轨的普通 mp4**：强标 audio/mp4 会让 AVPlayer 按纯音频容器解析，
        // 一直不就绪（真机 durl start timeout 20s）。所以只有 .m4s 分片才标 audio/mp4。
        ResourceLoaderDelegate.resetProbe()
        let host = (url.host ?? "").lowercased()
        // 喜马 playpage 给的高码率地址是 .mnac（AAC 变体，服务端常回 octet-stream）。
        // AVPlayer 认 MIME 不认后缀，这里直接给 audio/mp4，避免 320k/128k 被当未知容器拒播。
        if url.absoluteString.lowercased().contains(".mnac") {
            opts["AVURLAssetOutOfBandMIMETypeKey"] = "audio/mp4"
        }
        if url.absoluteString.lowercased().contains(".m4s") {
            opts["AVURLAssetOutOfBandMIMETypeKey"] = "audio/mp4"
        } else if host.contains("bilivideo") {
            // durl：明确告诉 AVPlayer 这是 mp4 容器（取其中音轨），别让它按 octet-stream 猜。
            opts["AVURLAssetOutOfBandMIMETypeKey"] = ResourceLoaderDelegate.mp4MIMEType(for: url)
        }
        // 与上面 OutOfBand MIME 同源：告诉 loader「这个地址的容器是 audio/mp4」，
        // 这样 CDN 回 application/octet-stream 时首包就能给出正确 Content-Type。
        let hintedMime = opts["AVURLAssetOutOfBandMIMETypeKey"] as? String
        if !headers.isEmpty, scheme == "http" || scheme == "https" {
            if let wrapped = ResourceLoaderDelegate.wrap(url) {
                assetURL = wrapped
                let d = ResourceLoaderDelegate(headers: headers, mimeHint: hintedMime)
                loader = d
                opts["AVURLAssetHTTPHeaderFieldsKey"] = headers     // B：老系统兜底
            }
        }
        let asset = AVURLAsset(url: assetURL, options: opts.isEmpty ? nil : opts)
        if let d = loader {
            // 必须给 .main：URLSession 的回调也在 .main，两边同域才能安全回填
            // （AVAssetResourceLoadingRequest 不是线程安全的，跨线程 respond 会随机崩）
            asset.resourceLoader.setDelegate(d, queue: .main)
        }
        let item = AVPlayerItem(asset: asset)
        // 【2026-12-02 提速】B站 dash 音频单集常见上百 MB：给一个 10s 的前向缓冲目标
        //（默认 0 = 系统自己算，大文件在弱网下会攒很久才开始）。只对 B 站生效，
        // 其它源保持系统默认，避免小文件被这个目标拖成频繁 stall。
        if host.contains("bilivideo") || host.contains("biliapi") {
            item.preferredForwardBufferDuration = 10
        }
        // 【2026-12-09】「跳过无声部分」开关已灰掉（AVPlayer 没有跳静音的能力，
        // 原来这里只是把音高算法换成 .timeDomain，与标签不符，属于假开关）。
        // 这里同步断开：不再读 skipSilence，免得存量值继续产生「看似生效」的副作用。
        // 将来真要实现，需要自建 AVAudioEngine 音频处理管线做 VAD。
        CrashLog.write("PLAY", "asset scheme=\(assetURL.scheme ?? "-") loader=\(loader != nil) hdr=\(headers.count)")
        return (item, loader)
    }

    /// 唯一的挂载入口（remote / local / 降级重试都走这里）。
    /// 顺序不可换：detach 旧观察 → pause → removeAllItems → insert → attach。
    /// 先 pause 再清队列：AVQueuePlayer 在 playing 状态下换 items 会走「等待最小化卡顿」，
    /// 拿 0 速率去看似 ready 的 item 上等，真机上是点进去一直转的直接来源。
    private func beginPlayback(_ item: AVPlayerItem, ep: SharedBridge.EpisodeRow,
                               via: String, headers: [String: String], sourceURL: URL,
                               loader: ResourceLoaderDelegate? = nil) {
        // 主路径是 remote-loader（带 header）；只判 "remote" 等于对 99% 的播放不做探测
        if via.hasPrefix("remote"), AudioCache.loadSettings().autoCacheNext {
            // 边播边缓存：起播后异步取标头（见 cacheHeaders 注释里为何不再整段下载）
            cacheInBackground(url: sourceURL, headers: headers)
        }
        currentHeaders = headers
        // 【R1 B27】记下 UA 来源：audioWithDefaultUA 之后 headers 里人人都有 UA，
        // 只有「值与我们的 fallbackUA 不同」才算引擎明确指定。
        if let ua = headers.first(where: { $0.key.lowercased() == "user-agent" })?.value {
            currentHeadersHadExplicitUA = (ua != SharedBridge.fallbackUA)
        } else {
            currentHeadersHadExplicitUA = false
        }
        currentAssetURL = sourceURL
        viaOfCurrent = via
        // 原样核对引擎给的 header：重复 key（大小写不同）、空值、非法字段都会让
        // AVFoundation 整份丢弃。这里只记 key + 值长度，不落敏感值。
        let hdrDump = headers.sorted { $0.key.lowercased() < $1.key.lowercased() }
            .map { $0.key + ":" + String($0.value.count) }
            .joined(separator: ",")
        CrashLog.write("PLAY", "headers " + (hdrDump.isEmpty ? "-" : hdrDump))
        // 老 loader 释放前先关掉它的 session，避免残留连接把源站并发占满
        loaderRetainer?.tearDown()
        loaderRetainer = loader
        // 注意：pendingStartSeekMs 在这之前刚被赋值（本集的目标位置），
        // detachItem 不能清它 —— 清空只发生在 stop()/retry() 这类「不要续播」的路径。
        detachItem()
        queue.pause()
        queue.removeAllItems()
        // 秒表跟着 item 走：detachItem 已摘掉旧 item 的 observer，下面 installItemTimeObserver
        // 会给本 item 重装唯一一条。再挂实例级 observer 会每秒双写进度、skipOutro 判定分裂。
        // 音效链：必须在 insert 之前挂 audioMix —— AVQueuePlayer 入队那一刻就可能在
        // 后台线程开始渲染，入队后补挂会丢掉开头几百毫秒。预设为「原声」时 attach 是 no-op
        // （不建 tap、不设 audioMix），音频路径与改造前完全一致。
        // pbxproj 里 AudioEffects.swift 的注册由 lead 统一处理。
        AudioEffects.shared.attach(to: item)
        queue.insert(item, after: nil)
        queuedTrack = (ep.trackId, ep.title)     // 从这一刻起，进度按这一集记（见 saveProgress）
        attachItem(item)
        installItemTimeObserver()
        queue.play()
        errorText = nil
        stageHint = .connecting
        durationText = fmt(ep.durationMs)
        // 音量增益：远程路径同样要应用（之前只接了本地缓存分支，等于网播时设置无效）
        applyVolumeGain()
        let sp = effectivePlayback.speed
        queue.rate = Float(sp.isFinite && sp > 0 ? min(3.0, max(0.5, sp)) : 1.0)
        apply(.playing)

        // 续播：**不当场 seek**，只算出目标时间挂起来，等 status == .readyToPlay 再执行。
        // 原因：item 还没 ready 时 duration 是 NaN/0，此时 seek 到 1 分钟以外的位置，
        // 对 1 分钟的短音频 + 片头 30 秒的组合会直接越界（seek 到末尾 → 立即播完 → 自动跳下一集，
        // 用户看到的是「点进去就切走了」）。校验必须拿 ready 之后的真实 duration。
        pendingStartSeekMs = nil
        if let b = currentBook,
           let saved = LocalStore.progress(for: BookKey(sourceId: currentSourceId, albumId: b.albumId, bookUrl: b.bookUrl)),
           saved.trackId == (current?.trackId ?? -1), saved.positionMs > 3000,
           saved.durationMs > 0, Double(saved.positionMs) / Double(saved.durationMs) < 0.95 {
            // 恢复播放时回退：**暂停超过 10 分钟才回退**（产品要求），不足 10 分钟精确续播。
            // 判定与钳制都在引擎纯函数 ResumeRules.resumeOffset 里（有单测），这里只取参数。
            let prefs = LocalStore.loadPlayPrefs()
            let rewind = SharedBridge.resumeOffset(
                lastPositionMs: saved.positionMs,
                updatedAtMs: Int64(saved.updatedAt.timeIntervalSince1970 * 1000),
                nowMs: Int64(Date().timeIntervalSince1970 * 1000),
                rewindSeconds: prefs.resumeRewindSeconds
            )
            pendingStartSeekMs = max(0, saved.positionMs - rewind)
            position = min(1.0, Double(saved.positionMs) / Double(max(saved.durationMs, 1)))
            elapsedText = fmt(max(0, saved.positionMs - rewind))
        } else if effectivePlayback.skipIntroSec > 0 {
            // 跳过片头（每集开头常有一段片头/广告），同样等 ready
            pendingStartSeekMs = Int64(effectivePlayback.skipIntroSec) * 1000
            elapsedText = fmt(pendingStartSeekMs ?? 0)
        }
        // 切集：新 item 已挂上、queuedTrack 已更新，立即写一份新索引的快照。
        // 续播/跳片头的目标位置也要写进去，否则刚恢复就杀 App 会退回 0。
        savePlaybackSnapshot(force: true, positionMs: pendingStartSeekMs ?? 0, durationMs: ep.durationMs)

        startedAt = Date()
        CrashLog.write("PLAY", "start " + via + " track=\(ep.trackId) status=\(item.status.rawValue) hdr=\(headers.count)")
        LocalStore.pushRecent(.init(
            bookUrl: currentBook?.bookUrl ?? "",
            bookTitle: currentBook?.title ?? "",
            trackId: ep.trackId,
            episodeTitle: ep.title,
            playedAt: Date(),
            sourceId: currentSourceId, episodeUrl: ep.url,
            coverUrl: currentBook?.coverUrl ?? ""))
        armStartWatchdog(ep: ep)
    }

    // MARK: - item 观察（异常路径的真身）


    /// P0-01：自然播完 → 自动续下一集
    private func handleItemDidEnd() {
        resetListeningTick()
        guard let ep = current else { return }
        // 【2026-11-28 防重入】跳过片尾是在每秒回调的 time observer 里判定的：
        // 最后那 skipOutro 秒里，每一秒都会进到这里一次。没有闸的话 ——
        //   一秒推进一集、每秒作废上一次取地址、按章睡眠每秒烧一章、把旧集的结束位置写成下一集进度。
        // 同一个 AVPlayerItem 只处理一次；新一集装进队列后身份变了，自然放行。
        if let it = observedItem {
            let key = ObjectIdentifier(it)
            guard endHandledItem != key else { return }
            endHandledItem = key
        }
        CrashLog.write("PLAY", "item ended track=\(ep.trackId) src=\(currentSourceId)")
        // 定时·播完本集：当前集自然播完即停，不走 advanceAfterEnding，定时器清空
        if sleepEpisodeEnd {
            sleepEpisodeEnd = false
            sleepDeadline = nil
            sleepChaptersLeft = -1
            sleepTimer?.invalidate()
            sleepTimer = nil
            stopSleepFade()
            apply(.paused)
            updateNowPlayingInfo()
            return
        }
        // 定时·按章节停：听完当前章就停，不再往下播
        if consumeSleepChapter() {
            apply(.paused)
            updateNowPlayingInfo()
            return
        }
        advanceAfterEnding(from: ep, skipped: 0)
    }

    /// 自动连播的下一条。遇到不可播的集（VIP/付费/已失效）就跳过继续找，
    /// 最多连跳 3 集 —— 整本都不可播时不能无限递归，停下来把原因显示给用户。
    /// 必须带 episodes: currentEpisodes：不传的话 playEpisode 会把队列清空，
    /// 跳一条之后「下一集」就永远拿不到了。
    private func advanceAfterEnding(from ep: SharedBridge.EpisodeRow, skipped: Int,
                                    firstSkipped: SharedBridge.EpisodeRow? = nil,
                                    replayIfNoNext: Bool = false) {
        // 单集循环：本集重播，永远不进下一集。
        // 必须放在最前面：下面「没有下一集」那段会去补章节列表、报「已播完」，
        // 都不是单集循环要的行为。
        if playMode == .single {
            replayCurrentForSingleLoop()
            return
        }
        // 【队列优先 · 2026-12-08】用户显式排的待播列表 > 章节顺序 / 随机 / 列表循环。
        // 队列里还有"当前这一集之后的"条目就先播它；队列空了才回落下面的原有逻辑。
        // 注意这里只决定"下一个播谁"，起播仍然交给 playEpisode（唯一入口，见 playQueueItem 上方）。
        if let item = takeNextQueueItem(after: ep) {
            CrashLog.write("QUEUE", "auto advance to queued track=\(item.trackId) from=\(ep.trackId)")
            isAutoAdvancePending = true
            playQueueItem(item)
            return
        }
        guard let next = episodeAfterEnding(ep) else {
            // 【R1 B22】resume() 从「已播完」态点播放进来：没有下一集就重播当前集，
            // 而不是又走一遍「已播完」提示——那正是点播放没反应的根源。
            if replayIfNoNext {
                CrashLog.write("PLAY", "resume at end: replay current track=\(ep.trackId)")
                playEpisode(ep, book: currentBook, sourceId: currentSourceId, episodes: currentEpisodes)
                return
            }
            // 【2026-11-28】没有「下一集」可找，先分清是「真的到末尾了」还是「章节列表根本没拉回来」。
            // 从「最近 / 首页继续收听」进来不传列表，currentEpisodes 是空的 —— 那不是播完了，是没得找。
            // 之前直接报「已播完」；现在补拉一次，拉回来再接着连播。
            if currentEpisodes.isEmpty, let b = currentBook, !b.bookUrl.isEmpty {
                apply(.paused)
                if loadEpisodesIfNeeded(book: b, sourceId: currentSourceId, aroundTrackId: ep.trackId) {
                    awaitingAdvanceAfterLoad = ep
                    CrashLog.write("PLAY", "no next & episodes empty: loading list before giving up track=\(ep.trackId)")
                    return
                }
            }
            // 播到全书末尾。以前这里静默 pause，用户分不清「播完了」还是「卡住了」。
            // 正常结束不能伪装成错误，所以只给一句提示，状态仍是 paused。
            stageHint = .idle
            errorText = "《\(ep.title)》已播完"
            apply(.paused)
            updateNowPlayingInfo()
            return
        }
        // 【2026-11-28 删除】这里曾有一道「凭 hint 提前判死」的闸：next.hint 非空且 url 为空就
        // 直接停，连试都不试，报「本专辑第 N 集起需要会员」。
        // 但 hint 来自曲目列表，那一层根本不知道当前账号是不是会员：会员用户每一集都是这个形状，
        // 于是「后台连播一直失败」—— 其实前台自然结束也过不去，只有手动点下一集才行。
        // 地址到底拿不拿得到，只有真去取了才知道：交给 playEpisode（缓存 → 引擎 → 网页兜底）。
        guard next.playable else {
            // 随机模式下这一集刚被抽到却不可播：从历史/待抽池里摘掉，
            // 不然「上一集」会回退到一首根本播不了的集（点下去只看到错误提示）。
            if playMode == .shuffle { shufflePicker.discard(next.trackId) }
            let first = firstSkipped ?? next
            // 【R1 B25】被跳过的这一集就是现在最新的「当前集」。不更新 current 的话，
            // 连跳三集放弃时 failAddress → startAutoSourceFallback 仍拿刚播完的旧集
            // 去别的源找，找到了会把上一集重播一遍。
            current = next
            CrashLog.write("PLAY", "auto skip unplayable track=\(next.trackId) skipped=\(skipped + 1)")
            guard skipped < 2 else {
                // 连跳三集都不可播：说清楚是「第几集到第几集」不可播，
                // 而不是只报最后一集的 hint —— 那时界面标题还停在第 2 集，用户会对不上号。
                let low = min(Int(first.index), Int(next.index))
                let high = max(Int(first.index), Int(next.index))
                let reason = next.hint.isEmpty ? "本集不可播" : next.hint
                setNowPlayingTitle("第\(next.index)集：\(next.title)")
                pause()
                failAddress("第\(low)-第\(high)集无法播放，已停止自动连播。\(reason)")
                updateNowPlayingInfo()
                return
            }
            advanceAfterEnding(from: next, skipped: skipped + 1, firstSkipped: first)
            return
        }
        isAutoAdvancePending = true
        playEpisode(next, book: currentBook, sourceId: currentSourceId, episodes: currentEpisodes)
    }
    
    /// 找当前集的下一集（Player 需要持有当前书的章节列表）
    private var currentEpisodes: [SharedBridge.EpisodeRow] = []

    /// 随机播放的抽样状态（remaining / history / cursor）。只有 .shuffle 会用到。
    private var shufflePicker = ShufflePicker()

    /// 整份章节列表的唯一写入口。
    ///
    /// 为什么要判「变没变」：currentEpisodes 是随机池的唯一来源。
    /// 换书 / 换源 / 重新分页都会换一份列表，随机历史必须跟着重建；
    /// 而自动连播每次 playEpisode(episodes: currentEpisodes) 传的是同一份列表 ——
    /// 要是每次都重置，刚听过的随机历史立刻清空，「上一集」永远回不去。
    private func replaceEpisodeList(_ rows: [SharedBridge.EpisodeRow], seed: Int64?) {
        let changed = rows.count != currentEpisodes.count
            || rows.first?.trackId != currentEpisodes.first?.trackId
            || rows.last?.trackId != currentEpisodes.last?.trackId
        currentEpisodes = rows
        if changed {
            shufflePicker.reset(seed: seed, episodes: rows)
        }
    }
    
    /// 方向由倒序播放决定：forward=false 时「下一集」其实是上一集
    private func nextEpisode(after ep: SharedBridge.EpisodeRow, forward: Bool = true) -> SharedBridge.EpisodeRow? {
        guard let idx = currentEpisodes.firstIndex(where: { $0.trackId == ep.trackId }) else { return nil }
        let nextIdx = forward ? idx + 1 : idx - 1
        guard nextIdx >= 0, nextIdx < currentEpisodes.count else { return nil }
        return currentEpisodes[nextIdx]
    }

    // MARK: - 播放模式（顺序 / 单集循环 / 列表循环 / 随机）

    /// 自动连播拿「下一集」的唯一判定口（四种模式都走这里）。
    /// 锁屏「下一集」是用户手动切，走 goToChapter；但可用态和这里是同一套 canGoNextChapter。
    private func episodeAfterEnding(_ ep: SharedBridge.EpisodeRow) -> SharedBridge.EpisodeRow? {
        switch playMode {
        case .single:
            return nil      // 单集循环在 advanceAfterEnding 里直接重播，不经过这里
        case .shuffle:
            // 必须把「刚结束的这一集」传进去：连跳不可播集时 current 还是上一集，
            // 用 current 会让 ShufflePicker 把上一集当成「用户手动点播」再记一遍历史。
            return shuffledEpisode(step: 1, after: ep.trackId)
        case .sequential:
            return nextEpisode(after: ep, forward: !effectivePlayback.reverseOrder)
        case .listLoop:
            if let n = nextEpisode(after: ep, forward: !effectivePlayback.reverseOrder) { return n }
            // 列表循环：走到列表尽头回卷。currentEpisodes 永远是升序规范序，
            // 所以「播放意义上的末集」倒序时是数组第一集、正序时是数组最后一集。
            guard currentEpisodes.count > 1 else { return nil }
            return effectivePlayback.reverseOrder ? currentEpisodes.last : currentEpisodes.first
        }
    }

    /// 随机播放取一集：step > 0 = 下一集（先沿历史前进，走完再抽），step < 0 = 回退历史。
    ///
    /// 【边界·别改错】抽样池只来自 currentEpisodes，也就是**已经加载**的集。
    /// 倒序播放 + 章节分页时，这个数组可能只有一页（20/50/200 条），
    /// 从「最近 / 首页继续收听」进来甚至只有补拉回来的那一段。
    /// 随机只在已加载范围内抽：没加载就没有 trackId/标题/时长，凭空抽一个只会播不了。
    private func shuffledEpisode(step: Int, after trackId: Int64?) -> SharedBridge.EpisodeRow? {
        let id: Int64?
        if step > 0 {
            id = shufflePicker.next(after: trackId, episodes: currentEpisodes)
        } else {
            id = shufflePicker.previous(after: trackId, episodes: currentEpisodes)
        }
        guard let id else { return nil }
        return currentEpisodes.first { $0.trackId == id }
    }

    /// 单集循环：播完回到本集开头。
    ///
    /// 为什么不复用 playEpisode：那会重新取地址（VIP 集要走网页兜底，黑一下才出声），
    /// 而这一集刚还在播，队列和地址都是好的。
    /// 为什么 seek 完成才清 endHandledItem：
    ///   清了才允许下一轮自然结束再进这里（否则「同一 item 只处理一次」的防重入闸把循环卡在第二遍）；
    ///   但要等 seek 落地再清，早了会被同一秒内的片尾判定再触发一次，等于连播两遍。
    private func replayCurrentForSingleLoop() {
        guard let ep = current else { return }
        // 队列已被清空（起播失败 / stop 之后）：seek 无处可落，回本集只能重新取地址
        guard queue.currentItem != nil else {
            playEpisode(ep, book: currentBook, sourceId: currentSourceId,
                        episodes: currentEpisodes)
            return
        }
        CrashLog.write("PLAY", "single loop replay track=\(ep.trackId)")
        let zero = CMTime(seconds: 0, preferredTimescale: 600)
        queue.seek(to: zero, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.endHandledItem = nil
                self.resume()
            }
        }
    }

    /// 相对当前集偏移 offset 集的目标。**纯查询：不抽样、不写状态。**
    /// canGoNextChapter / canGoPreviousChapter 每次界面刷新（含每秒一次的锁屏信息更新）都会问一遍，
    /// 随机抽样要是写在这里，「查一下能不能下一集」也会消耗掉一个随机结果。
    private func chapter(offset: Int) -> SharedBridge.EpisodeRow? {
        guard let current,
              let idx = currentEpisodes.firstIndex(where: { $0.trackId == current.trackId }) else { return nil }
        // 单集循环：没有「下一集」；手动回上一集仍然允许（用户主动切，不算自动连播）
        if playMode == .single, offset > 0 { return nil }
        // 随机：目标由 ShufflePicker 决定，这里连 target 都算不出来
        if playMode == .shuffle { return nil }
        let target = idx + offset
        if playMode == .listLoop, currentEpisodes.count > 1 {
            // 列表循环：首尾相接（末集→首集、首集→末集），手动切和自动连播同一套边界
            let count = currentEpisodes.count
            let wrapped = ((target % count) + count) % count
            return currentEpisodes[wrapped]
        }
        guard target >= 0, target < currentEpisodes.count else { return nil }
        return currentEpisodes[target]
    }

    func goToChapter(offset: Int) {
        // 【队列优先】手动「下一集」也必须先看待播列表：用户在队列里排了 A→B，
        // 点下一集却跳到章节顺序的下一章，队列就成了摆设。
        // 「上一集」不看队列 —— 队列没有"上一集"这个概念，那是章节顺序的事。
        if offset > 0, playMode != .single, let item = takeNextQueueItem(after: current) {
            CrashLog.write("QUEUE", "manual next from queue track=\(item.trackId)")
            playQueueItem(item)
            return
        }
        // 随机模式的目标是抽出来的，不能走 chapter(offset:)（那是个无副作用的查询）
        let episode = playMode == .shuffle
            ? shuffledEpisode(step: offset, after: current?.trackId)
            : chapter(offset: offset)
        guard let episode else { return }
        playEpisode(episode, book: currentBook, sourceId: currentSourceId,
                    episodes: currentEpisodes)
    }

    func playChapter(trackId: Int64) {
        guard let episode = currentEpisodes.first(where: { $0.trackId == trackId }) else { return }
        playEpisode(episode, book: currentBook, sourceId: currentSourceId,
                    episodes: currentEpisodes)
    }

    @discardableResult
    func toggleCurrentFavorite() -> Bool {
        guard let book = currentBook else { return false }
        let favorited = LocalStore.toggleFavorite(
            bookUrl: book.bookUrl, title: book.title, author: book.author,
            coverUrl: book.coverUrl, albumId: book.albumId,
            sourceId: currentSourceId
        )
        // 【R1 B11】播放页收藏与书架的收藏是同一份 LocalStore 数据：
        // 不通知的话书架/首页缓存看不到变化，要等切页签重读。
        // 注意 toggleFavorite 返回 true=新增 / false=取消，两种都要发通知。
        NotificationCenter.default.post(name: .favCoversUpdated, object: nil)
        TagStore.notifyTasteChanged()
        return favorited
    }

    func setVolumeGain(_ db: Double) {
        let value = db.isFinite ? min(12, max(-12, db)) : 0
        // [复查H R1] 同一个坑：默认 useGlobalVolume=true，effectivePlayback 读的是
        // prefs.volumeGainDb（没有任何 UI 写过它，恒 0）→ 拖到 -12dB 声音毫无变化。
        var prefs = LocalStore.loadPlayPrefs()
        if prefs.useGlobalVolume {
            prefs.volumeGainDb = value
            LocalStore.savePlayPrefs(prefs)
        }
        persistPlayback { $0.volumeGainDb = value }
        applyVolumeGain()
    }

    private func attachItem(_ item: AVPlayerItem) {
        observedItem = item
        // ① status：AVPlayerItem 自己会上报 .failed（网络错误、解码失败、404 的 4xx 响应），
        //    但原实现没有任何观察者，failed 就永远没人看 → 界面停在 loading/playing
        itemObservation = item.observe(\.status, options: [.new, .initial]) { [weak self] it, _ in
            Task { @MainActor in self?.handleStatus(it) }
        }
        
        // P0-01：自然播完监听（续章）
        // 身份闸：通知是按 item 注册的，但对象被换掉后系统仍可能补发一次迟到的回调。
        // 之前这三条 handler 只看 self，不看 note.object —— 上一集的「播完」会把新一集
        // 直接跳到再下一集（连跳两章），上一集的 -999 会写进新一集的错误界面。
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
        ) { [weak self] note in
            let ended = note.object as? AVPlayerItem
            Task { @MainActor in
                guard let self, let ended, self.observedItem === ended else { return }
                self.handleItemDidEnd()
            }
        }
        // ② 播到结尾失败：起了播但中途断了（CDN 403、重定向到 HTML 错误页、断网）
        //    此时 status 已是 readyToPlay，只有这条通知能拿到 var error
        let n = NotificationCenter.default
        itemNotificationTokens.append(n.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main
        ) { [weak self] note in
            let e = note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
            let failed = note.object as? AVPlayerItem
            Task { @MainActor in
                guard let self, let failed, self.observedItem === failed else { return }
                self.handleFailedToEnd(e)
            }
        })
        // ③ 卡顿：弱网/断网时 AVPlayer 不报错，只是卡住。给明确的「缓冲中」而不是假装在播
        itemNotificationTokens.append(n.addObserver(
            forName: .AVPlayerItemPlaybackStalled, object: item, queue: .main
        ) { [weak self] note in
            let stalled = note.object as? AVPlayerItem
            Task { @MainActor in
                guard let self, let stalled, self.observedItem === stalled else { return }
                self.handleStalled()
            }
        })
        // ⑤ AVPlayerLooper 语义：同一 item 被重复插入时系统会报这个错，
        //    一律当「起播失败」处理会误导用户；这里只记日志，不算失败。
        itemNotificationTokens.append(n.addObserver(
            forName: AVCompatNames.newErrorLogEntry,
            object: item, queue: .main
        ) { note in
            let it = note.object as? AVPlayerItem
            let ev = it?.errorLog()?.events.last
            CrashLog.write("PLAY", "item errorlog code=\(ev?.errorStatusCode ?? 0) uri=\(ev?.uri ?? "-")")
        })
    }

    private func detachItem() {
        // [复查F R2] 注释说"detachItem 时统一失效"，但之前只 invalidate 了 itemObservation。
        // 不补这条，旧 token 会一直活到旧 item 释放。
        pendingSeekDurationObs?.invalidate()
        pendingSeekDurationObs = nil
        // 先摘音效链：tap 的 finalize 会把引擎标成 retired，随后的 prune 在 beginPlayback /
        // stop 路径上回收内存。放在清观察之前，保证旧 item 的 audioMix 一定被解绑。
        AudioEffects.shared.detach(from: observedItem)
        // 登记「是我们主动摘的」—— 只有这些 item 的失败才该被忽略。
        // AVQueuePlayer 自己踢掉的 failed item 不进这个集合，它们的错误必须报出来。
        if let cur = observedItem { orphanedItems.insert(ObjectIdentifier(cur)) }
        if orphanedItems.count > 8 { orphanedItems.removeAll() }   // 防止无限增长
        itemObservation?.invalidate()
        itemObservation = nil
        let n = NotificationCenter.default
        for t in itemNotificationTokens { n.removeObserver(t) }
        itemNotificationTokens.removeAll()
        removeItemTimeObserver()
        // endObserver 是 NotificationCenter 的 playToEnd 监听，之前从未清理 →
        // 长连播下 token 线性增长（每集一个），最终内存与回调开销都上去了
        if let eo = endObserver {
            NotificationCenter.default.removeObserver(eo)
            endObserver = nil
        }
        // 【R1 B22】旧 item 已摘：它的「播完已处理」标记必须失效。
        // 否则 ObjectIdentifier 地址复用时，新 item 的第一次结束会被误判成重入而吞掉。
        endHandledItem = nil
        observedItem = nil
    }

    /// 执行 beginPlayback 挂起的续播/跳片头。
    ///
    /// 为什么必须等 ready：item 未 ready 时 duration 是 NaN/0，seek 到越界位置会被 AVPlayer
    /// 钳到末尾 -> 立刻触发 end -> 自动跳下一集，用户看到的就是「点进去自己切走了」。
    /// 这里用 ready 之后的真实 duration 做三道校验：
    ///   1 目标 >= duration - 1000ms（差不到 1 秒就播完）-> 放弃续播，从头放；
    ///   2 目标 <= 1000ms -> 等于从头，直接跳过，省一次 seek；
    ///   3 其余情况 seek，并把真实 duration 回填给 UI，进度条立刻正确。
    /// duration 从 indefinite 变成可数时，重试一次挂起的续播 seek。
    /// 用 KVO token 持有，detachItem 时统一失效，避免换集后回调打到旧 item 上。
    private func observeDurationForPendingSeek(_ item: AVPlayerItem) {
        pendingSeekDurationObs?.invalidate()
        pendingSeekDurationObs = item.observe(\.duration, options: [.new]) { [weak self, weak item] _, _ in
            // [复查F R2] AVFoundation 的 duration KVO 不保证主线程。
            // applyPendingStartSeek 会改 @Published 并调 AVPlayer，必须回主线程 ——
            // 同文件的 status 观察者就是这么写的，这里之前漏了。
            Task { @MainActor in
                guard let self, let item, item === self.observedItem else { return }
                let d = item.duration
                guard d.isNumeric, !d.isIndefinite, d.seconds.isFinite, d.seconds > 0 else { return }
                guard self.pendingStartSeekMs != nil else { return }
                self.pendingSeekDurationObs?.invalidate()
                self.pendingSeekDurationObs = nil
                self.applyPendingStartSeek(item)
            }
        }
    }

    /// 跳过片头/片尾的**全部**规则都在这里（代码里没有名为 SkipMarkerRules 的文件/符号，
    /// 上一份任务书按这个名字找会找不到 —— 以此注释为准）：
    ///   ① 目标 >= 时长-1s：差不到 1 秒就播完，放弃跳过，从头播（否则一进去就切下一集）
    ///   ② 目标 <= 1s：等于从头，不必 seek（省一次抖动）
    ///   ③ 时长未定（.m4s/分片常见 indefinite）：不跳，挂起并等 duration KVO（observeDurationForPendingSeek）
    ///   ④ 片尾：只有 `剩余 <= outro 且 剩余 > 0` 才结束本集（item 时间 observer 里判）
    /// 四条合起来就是「四种不跳」：越界不跳、等于开头不跳、时长不明不跳、已经过片尾不重复跳。
    private func applyPendingStartSeek(_ item: AVPlayerItem) {
        guard let targetMs = pendingStartSeekMs else { return }
        pendingStartSeekMs = nil
        let durCM = item.duration
        // readyToPlay != duration 已知。m4s / fragmented MP4 / octet-stream 在这一刻
        // 常常还是 indefinite（.seconds 返回 nan 或 inf）。这时候丢掉续播位置是错的降级：
        // 用户会以为进度丢了。所以挂回去，等 duration KVO 到数再来一次。
        guard durCM.isNumeric, !durCM.isIndefinite else {
            CrashLog.write("PLAY", "pending seek deferred: duration indefinite")
            pendingStartSeekMs = targetMs
            // [回归A R1] 注释一直说"等 duration KVO 再来一次"，但全仓根本没有这个观察者，
            // 于是 B站 dash(.m4s) 这类 ready 时 duration 仍 indefinite 的集，
            // 续播位置和跳过片头会被**静默丢弃**，用户看到从 0:00 开始。
            // 这里补上观察者：duration 变成可数就再来一次（token 随 item 一起失效）。
            observeDurationForPendingSeek(item)
            return
        }
        let durSec = durCM.seconds
        guard durSec.isFinite, durSec > 0 else {
            CrashLog.write("PLAY", "pending seek dropped: duration invalid")
            return
        }
        let durMs = Int64(durSec * 1000)
        if targetMs >= durMs - 1000 {
            CrashLog.write("PLAY", "pending seek dropped: target=\(targetMs) dur=\(durMs)")
            position = 0
            elapsedText = fmt(0)
            return
        }
        if targetMs <= 1000 { return }
        queue.seek(to: CMTime(value: CMTimeValue(targetMs), timescale: 1000),
                   toleranceBefore: .zero, toleranceAfter: .zero)
        position = min(1.0, Double(targetMs) / Double(durMs))
        elapsedText = fmt(targetMs)
        durationText = fmt(durMs)
        CrashLog.write("PLAY", "pending seek applied ms=\(targetMs) dur=\(durMs)")
    }

    /// status 三态。.unknown 是 KVO 的 .initial 首次回调（每个新 item 必来一次），
    /// 此时 asset 还在加载，什么都不该做 —— 更不能当失败。
    /// .failed 要分两种：用户自己换台导致的 -999 与真失败，见 isSelfInflictedCancel。
    private func handleStatus(_ item: AVPlayerItem) {
        guard item === observedItem else { return }
        switch item.status {
        case .readyToPlay:
            cancelStartWatchdog(reachedReady: true)
            // 【1.5.61 音质证据·第二条】item 真的 ready 了：把起播时认定的档位再打一次。
            // startItem 那条证明「交给 AVPlayer 的是哪条流」，这条证明「它确实起播了」——
            // 两条一起看，128k 就不是面板上的装饰，而是真在放。
            if let ep = current {
                let label = currentActualQualityLabel
                if !label.isEmpty {
                    let host = currentActualQualityHost
                    let clue = currentActualQualityClue
                    CrashLog.write("PLAY", "quality playing picked=\(label) host=\(host.isEmpty ? "-" : host) src=\(currentSourceId) track=\(ep.trackId) clue=\(clue.isEmpty ? "none" : clue)")
                }
            }
            // 起播链路计时：beginRequest（点播）→ AVPlayer 真正 ready（用户的「起播耗时」）
            CrashLog.write("PLAY", "timing ready track=\(current?.trackId ?? 0) since_play_ms=\(Self.msSince(requestStartedAt))")
            // 真实码率：ready 时容器时长已知，和 loader 的 Content-Range 一起算一次
            measureActualBitrateIfNeeded(itemDuration: item.duration.isNumeric ? item.duration.seconds : nil,
                                        atReady: true)
            applyPendingStartSeek(item)
            armProgressWatchdog(gen: requestGeneration)     // ready 之后由它盯「播不动」
            if state == .loading || state == .playing { stageHint = .decoding }
            if state == .loading || state == .playing {
                // .playing 也走一次：beginPlayback 是乐观置 playing 的，这里确认后才刷锁屏时长
                if state == .loading { apply(.playing) }
                updateNowPlayingInfo()
                // 【2026-11-28】到这一步才是真的在播。预取接下来 3 集的地址必须在这里触发 ——
                // 之前放在 startItem 里，那时 state 还是 .loading，guard 直接返回，预取从没跑过。
                prefetchUpcoming(count: 4)
            }
        case .failed:
            // 先判取消：换台/清队列时系统会对被摘掉的 item 补一次 .failed(-999)，
            // 这是「操作已停止」在日志里最常见的来源之一。旧 item 的失败不能算到新集头上。
            if isSelfInflictedCancel(item) {
                CrashLog.write("PLAY", "ignore stale item failure track=\(current?.trackId ?? 0)")
                return
            }
            cancelStartWatchdog(reachedReady: false)
            // 【R1 B2】播放失败就作废这一集的已解析地址：否则「重试」会从 resolvedURLs
            // 命中同一条过期地址，永远救不回来。下一次 playEpisode 会重新走引擎解析。
            resolvedURLs.removeValue(forKey: Self.resolvedURLKey(sourceId: currentSourceId,
                                                                 trackId: current?.trackId ?? -1))
            if let ns = item.error as NSError?, ns.code == NSURLErrorCancelled {
                // 当前 item 真被取消：先降级去掉 header 重试一次，不行再报
                if fallbackWithoutHeadersIfPossible(reason: "status cancelled") { return }
            }
            // 本地缓存坏了（status=.failed）→ 删掉这个文件并立刻改走网络，
            // 否则用户点「重试」每次都命中同一个坏文件，永远播不了。
            if viaOfCurrent == "local", let cached = currentAssetURL {
                try? FileManager.default.removeItem(at: cached)
                CrashLog.write("PLAY", "bad local cache deleted track=" + String(current?.trackId ?? 0))
                if let ep = current, let src = currentOriginalURL {
                    let lastLabel = currentActualQualityLabel
                    startItem(url: src, headers: currentHeaders, ep: ep,
                              pickedLabel: lastLabel == "未标注" ? "" : lastLabel,
                              requestedLabel: SourceSettings.qualityArgument(for: currentSourceId))
                    return
                }
                if let ep = current {
                    playEpisode(ep, book: currentBook, sourceId: currentSourceId, episodes: currentEpisodes)
                    return
                }
            }
            failPlayback(Self.describe(item.error))
        default:
            break
        }
    }

    private func handleFailedToEnd(_ error: Error?) {
        if let it = observedItem, isSelfInflictedCancel(it) {
            CrashLog.write("PLAY", "ignore self-inflicted end-error track=\(current?.trackId ?? 0)")
            return
        }
        // 【R1 B2】播到一半失败（CDN 403 / 地址过期）同样作废已解析地址，重试必须重新取。
        resolvedURLs.removeValue(forKey: Self.resolvedURLKey(sourceId: currentSourceId,
                                                             trackId: current?.trackId ?? -1))
        failPlayback(Self.describe(error))
    }

    /// 卡顿：只对「已经在出声音」的 item 生效。
    /// 起播阶段（status != .readyToPlay）不在这里判失败 —— 那是启动看门狗 armStartWatchdog 的职责，
    /// 2 秒窗口在弱网起播时必然误杀。
    private func handleStalled() {
        guard state == .playing, let it = observedItem, it.status == .readyToPlay else { return }
        stageHint = .decoding          // 播着播着卡住：界面显示「正在解码…」，不是「正在连接」
        // 起播后 3 秒内发来的 stalled 属于「首包慢」，交给启动看门狗统一处理；
        // 这里只接「已经播了一会儿又断」的场景。（原判据用 currentTime>1s，但卡住时 currentTime 不动，
        // 播到 0.9 秒才断的集会被永久跳过，界面停在「播放中」不动而没有任何提示。）
        guard Date().timeIntervalSince(startedAt) > 3.0 else { return }
        errorText = nil
        apply(.loading)            // playing → loading 合法：显示「正在缓冲」
        let gen = requestGeneration
        let item = it
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            guard gen == self.requestGeneration, self.state == .loading, self.observedItem === item else { return }
            if item.isPlaybackLikelyToKeepUp {        // 缓冲回来了就回 playing
                self.apply(.playing)
                return
            }
            self.failPlayback("网络中断，播放卡住了")
        }
    }

    /// 判断一个报错的 item 是不是「已经被我们换掉/清掉」的那个。
    /// -999 不带语境，但身份是可靠的：队列里已经不是它，或它已不是 observedItem，
    /// 就说明这个失败属于上一轮操作，不该写进当前界面的 errorText。
    /// 我们**主动**摘掉的 item 集合（detachItem 时登记）。
    /// 判「-999 是不是我们自己造成的」只能看这个集合，不能看「队列里还有没有它」——
    /// AVQueuePlayer 在 item 解码失败时会**自己**把它踢出队列，那种情况 currentItem 也会变 nil，
    /// 用它当判据就会把真实错误当成「换台残响」吞掉（真机日志：ignore stale item failure + 永远转圈）。
    private var orphanedItems = Set<ObjectIdentifier>()

    /// 判断一个报错的 item 是不是「我们已经主动换掉/清掉」的那一个。
    private func isSelfInflictedCancel(_ item: AVPlayerItem) -> Bool {
        orphanedItems.contains(ObjectIdentifier(item))
    }

    /// 起播看门狗。**单一 deadline 驱动**，不是嵌套 sleep + return ——
    /// 原实现在 T+20s 那段 `guard it.status != .readyToPlay else { return }`，
    /// ready 之后整个任务就结束了，「ready 了但时间不走（解码卡死）」没有任何人管。
    ///
    /// 阶段：
    ///   T+6s   未 ready → stageHint = .connecting，不报错（弱网首包 6~15 秒是常态）
    ///   T+20s  未 ready → fallbackWithoutHeadersIfPossible 降级一次；**不结束任务**
    ///   T+20s  已 ready → 进入「推进检查」：每 2 秒采一次 currentTime，
    ///                     连续 30 秒没前进 → failPlayback("【解码】音频已就绪但播不动")
    ///          未 ready → 降级后仍等 14 秒，T+34s 仍未 ready 才报「加载」失败
    private func armStartWatchdog(ep: SharedBridge.EpisodeRow) {
        cancelStartWatchdog(reachedReady: nil)
        let gen = requestGeneration
        let track = ep.trackId
        let start = Date()
        startWatchdog = Task { @MainActor in
            var didWarn6 = false
            var didFallback = false
            var fallbackAt: Date?
            var lastPos: Double = -1
            var lastMoveAt = Date()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                if Task.isCancelled { return }
                // 换台/换集：整个任务作废
                guard gen == self.requestGeneration, self.current?.trackId == track else { return }
                guard let it = self.observedItem else { return }
                let elapsed = Date().timeIntervalSince(start)
                let ready = (it.status == .readyToPlay)

                if !ready {
                    if !didWarn6, elapsed >= 6 {
                        didWarn6 = true
                        self.stageHint = .connecting
                        self.errorText = nil
                        CrashLog.write("PLAY", "watchdog T+6s not ready track=\(track)")
                    }
                    // 大文件（>100MB 的整集音频）首包+解析更慢，20 秒判死太急；按体积放宽到 45 秒。
                    // 总长度来自 loader 的 ResponseProbe（Content-Range 总长），起播后很快就有值；
                    // 还没探到时按小文件处理，避免把普通集也拖到 45 秒。
                    let probedBytes = ResourceLoaderDelegate.lastProbe().totalLength
                    let bigItem = probedBytes > 100_000_000
                    let startDeadline: TimeInterval = bigItem ? 45 : 20
                    if !didFallback, elapsed >= startDeadline {
                        didFallback = true
                        fallbackAt = Date()
                        if self.fallbackWithoutHeadersIfPossible(reason: "start timeout \(Int(startDeadline))s") {
                            // 降级会重建 item 并重启看门狗，本任务到这就交棒
                            return
                        }
                    }
                    if let fa = fallbackAt, Date().timeIntervalSince(fa) >= 14 {
                        self.failPlayback(self.startFailureText(elapsed: Int(startDeadline) + 14))
                        return
                    }
                    // 最后兜底也必须跟着 startDeadline 走：写死 34 会让"大文件 45 秒"永远走不到，
                    // 等于白放宽（这里曾经就是这样，大文件仍然在 34 秒被判死）。
                    if !didFallback, elapsed >= startDeadline + 14 {
                        self.failPlayback(self.startFailureText(elapsed: Int(startDeadline) + 14))
                        return
                    }
                    continue
                }

                // ---- 已 ready：检查时间是否在走 ----
                self.cancelStartWatchdog(reachedReady: true)   // 走完这一步就不再需要「起播」判定
                return
            }
        }
    }

    /// 「已 ready 但播不动」的独立哨兵。与起播看门狗分开：
    /// 起播只关心 status 有没有到 readyToPlay；到了之后卡住是解码/防盗链层面的问题，
    /// 由这个 30 秒无推进判定，文案单列「【解码】音频已就绪但播不动」。
    private func armProgressWatchdog(gen: Int) {
        progressWatchdog?.cancel()
        let track = current?.trackId ?? 0
        progressWatchdog = Task { @MainActor in
            var lastPos = -1.0
            var lastMove = Date()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                if Task.isCancelled { return }
                guard gen == self.requestGeneration, self.current?.trackId == track else { return }
                guard self.state == .playing || self.state == .loading else { return }
                let pos = self.queue.currentTime().seconds
                // 暂停/拖动都会让 pos 变动，只有「同一位置连续 30 秒」才算卡死
                // 播放中 seek 会让 pos 往回跳，这里只认「变了」，不管方向
                if pos != lastPos {
                    lastPos = pos
                    lastMove = Date()
                    continue
                }
                if Date().timeIntervalSince(lastMove) >= 30 {
                    // 【2026-11-28】音频会话没激活成功时，那个错误以前只写进 lastActivationError、没人读，
                    // 用户看到的永远是 30 秒后的这句「播不动」，不知道真正原因。
                    let sessionIssue = BackgroundSession.lastActivationError.map { "；另外：音频会话没激活成功（\($0)）" } ?? ""
                    self.failPlayback("音频已就绪但播不动（30 秒没有前进：可能是解码失败或源站只给了开头一段）" + sessionIssue)
                    return
                }
            }
        }
    }

    private func cancelProgressWatchdog() {
        progressWatchdog?.cancel()
        progressWatchdog = nil
    }

    /// 取消看门狗。reachedReady 只用于日志：判定本身靠「同一个代际 + 同一个 trackId + item 仍未 ready」。
    private func cancelStartWatchdog(reachedReady: Bool?) {
        if let why = reachedReady {
            CrashLog.write("PLAY", "watchdog cancel ready=\(why)")
        }
        startWatchdog?.cancel()
        startWatchdog = nil
        if reachedReady != nil { cancelProgressWatchdog() }   // 只在「确定结束」时停推进哨兵
    }

    /// 起播超时的归因文案。判据全部来自 loader 最近一次响应（首包码 / 总长 / 是否支持 Range）：
    /// · 没有任何响应          → 网络 / DNS
    /// · 4xx / 5xx            → CDN 拒绝
    /// · 200 且无 Accept-Ranges 或长度 0 → CDN 拒绝（只给整包/空包，AVPlayer 要中段）
    /// · 有 206 或合法长度却始终不 ready  → 容器无法解析（MIME/编码不对）
    /// 区分这两类是为了让用户知道「换源/重试」有没有用：CDN 拒绝换源可能过，容器问题换源也没用。
    private func startFailureText(elapsed: Int) -> String {
        let p = ResourceLoaderDelegate.lastProbe()
        if p.status == 0 {
            return "音频加载失败（\(elapsed) 秒内没有任何响应：网络或 DNS 不通，可点重试）"
        }
        if p.status >= 400 {
            return "音频加载失败（CDN 拒绝：HTTP \(p.status)，可点重试或换个源）"
        }
        if p.totalLength <= 0 {
            return "音频加载失败（CDN 拒绝：没返回文件长度，HTTP \(p.status)，可点重试或换个源）"
        }
        if p.status == 200 && !p.rangeOK {
            return "音频加载失败（CDN 拒绝：不支持断点续传（HTTP 200 无 Accept-Ranges），可点重试或换个源）"
        }
        let mb = Double(p.totalLength) / 1024 / 1024
        return "音频加载失败（容器无法解析：已收到 \(p.receivedBytes) 字节 / 共 \(String(format: "%.1f", mb)) MB，"
            + "HTTP \(p.status) \(p.mime)，解码器未就绪）"
    }

    /// 降级重试：去掉自定义请求头重建 AVURLAsset。同一集只试一次。
    /// 依据：300 多个模板站里，部分 CDN 对额外的 Referer/UA 直接回 403 或 302，
    /// 而不带 header 的裸 GET 是能播的；AVFoundation 对这种 403 的反应就是反复重试直到取消。
    private func fallbackWithoutHeadersIfPossible(reason: String) -> Bool {
        // 代际闸：重建 item 是异步链条里的一步，用户可能已经点了下一集。
        // 没有这道闸时，旧集的降级重试会把 item 重新 insert 进队列，把新集顶掉。
        let gen = requestGeneration
        guard let ep = current, let url = currentAssetURL, !currentHeaders.isEmpty else { return false }
        // 去 header 降级只对「额外的 Referer/UA 把 CDN 惹毛」的情况有意义。
        // 但部分 CDN（实测 xmcdn 系列）反过来：**不带 UA 直接 403**，
        // 这时去 header 等于把唯一能用的一条路也堵死，而且 AVPlayer 会反复重试到取消，
        // 最终把「源站拒绝裸请求」误报成「音频无法播放：操作已停止」。
        // 【R1 B27】旧判据是「没有 UA 才允许降级」；2.7.1 统一补 UA 后它永远不成立，
        // 整个降级分支是死代码。改用 currentHeadersHadExplicitUA：只有引擎明确指定 UA 才不降级；
        // 我们补的 fallbackUA 不算显式授权，去掉才可能救回只认裸请求的 CDN。
        guard !currentHeadersHadExplicitUA else {
            CrashLog.write("PLAY", "skip no-header fallback track=\(ep.trackId) reason=\(reason) (explicit UA required)")
            return false
        }
        guard fallbackTriedTrack != ep.trackId else { return false }
        fallbackTriedTrack = ep.trackId
        CrashLog.write("PLAY", "fallback no-header track=\(ep.trackId) reason=\(reason)")
        guard gen == requestGeneration else { return true }   // 已被新的一集取代，别再重挂 item
        let (it, loader) = newItemWithLoader(url: url, headers: [:])
        beginPlayback(it, ep: ep, via: "remote-plain", headers: [:], sourceURL: url, loader: loader)
        return true
    }

    /// AVFoundation 的 NSURLError 原文 → 人话。原文太长，用户看不懂也不该看。
    /// AVFoundationErrorDomain 的 -11800 是「万能壳」，真正原因埋在 userInfo[NSLocalizedFailureReasonErrorKey]
    /// 的 underlying error 里（通常是 NSURLErrorDomain -1008/-1009/-1200 或 -11828 解码失败）。
    /// 以前只打 -11800 等于什么都没说，这次把底层 reason 与 underlying code 一并挖出来。
    private static func describe(_ error: Error?) -> String {
        guard let error = error else { return "音频无法播放（源站没有响应）" }
        let ns = error as NSError
        var code = ns.code
        var domain = ns.domain
        var reason = (ns.userInfo[NSLocalizedFailureReasonErrorKey] as? String) ?? ns.localizedDescription
        if let under = ns.userInfo[NSUnderlyingErrorKey] as? NSError {
            code = under.code
            domain = under.domain
            let r2 = (under.userInfo[NSLocalizedFailureReasonErrorKey] as? String) ?? under.localizedDescription
            if !r2.isEmpty { reason = r2 }
        }
        if domain == NSURLErrorDomain {
            switch code {
            case NSURLErrorTimedOut: return "连接超时（源站没在 15 秒内回第一个包）"
            case NSURLErrorCannotFindHost, NSURLErrorCannotConnectToHost: return "连不上源站服务器"
            case NSURLErrorNetworkConnectionLost: return "网络中断，播放已停止"
            case NSURLErrorNotConnectedToInternet: return "当前没有网络"
            case NSURLErrorSecureConnectionFailed: return "HTTPS 证书不被信任"
            case NSURLErrorBadURL, NSURLErrorUnsupportedURL: return "音频地址不合法（源站返回的地址拼坏了）"
            case 403: return "源站拒绝了这个请求（403，多半是防盗链要 Referer/UA）"
            case 404: return "音频文件不存在（404，源站已下架或地址过期）"
            case NSURLErrorCancelled: return "请求被系统中断（源站主动断开）"
            default: break
            }
        }
        // 解码层：-11828 是「格式不被支持」，常见于源站把错误页当音频返回
        if code == -11828 { return "音频格式不支持（源站可能返回了网页而不是音频）" }
        if code == -11800 { return "音频解码失败：" + reason }
        return reason.isEmpty ? "音频无法播放（错误码 " + String(code) + "）" : ("音频无法播放：" + reason + "（" + String(code) + "）")
    }

    // MARK: - 前后台 / 生命周期

    /// 回到前台 / 从 inactive 回到 active 时要做的事。
    /// - reactivateSession: true 时顺带重新激活音频会话并确认 play()。
    private func onReturnToForeground(reactivateSession: Bool) {
        if reactivateSession {
            // 后台期间 audio session 可能被系统回收（别的 App 抢过焦点），
            // 回前台若仍在播放就重新激活+确认 play()，避免「界面在播但没声音」
            if state == .playing || state == .paused {
                BackgroundSession.activateForPlayback(force: true)
                if state == .playing { playWithCurrentSpeed() }
            }
        }
        // 后台切集没取到地址而挂起的那一集：回前台自动接着播。
        if let p = pendingAutoResume {
            pendingAutoResume = nil
            errorText = nil
            CrashLog.write("PLAY", "resume pending episode on foreground track=\(p.trackId)")
            isAutoAdvancePending = true
            playEpisode(p, book: currentBook, sourceId: currentSourceId, episodes: currentEpisodes)
            return
        }
        // 没有挂起的也顺手把接下来几集的地址刷新一遍（后台做不了网页兜底，前台可以）
        prefetchUpcoming(count: 4)
    }

    private func wireLifecycle() {
        let n = NotificationCenter.default
        // [最终] 音效切换后：零距离 seek 一次，强制 AVFoundation 重建音频处理链。
        // 不这么做，播放中改 audioMix 可能要等下一集才生效（用户点了没反应）。
        n.addObserver(
            forName: .audioEffectChanged, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, let item = self.queue.currentItem else { return }
                let t = item.currentTime()
                guard t.isNumeric else { return }
                self.queue.seek(to: t, toleranceBefore: .zero, toleranceAfter: .zero)
                CrashLog.write("DSP", "refresh pipeline at " + String(format: "%.1f", t.seconds) + "s")
            }
        }
        n.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isLive else { return }
                self.saveProgress(force: true)     // 进后台：系统随时可能挂起，先落地
                // 【2026-11-28】趁系统还给宽限时间，把接下来几集的地址备好（已有就跳过）。
                self.prefetchUpcoming(count: 4)
            }
        }
        n.addObserver(
            forName: UIApplication.willResignActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isLive else { return }
                self.saveProgress(force: true)   // 下拉通知中心/来电弹窗都可能触发，必须先落地
            }
        }
        n.addObserver(
            forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isLive else { return }
                self.onReturnToForeground(reactivateSession: true)
            }
        }
        // 【2026-11-28】只挂 willEnterForeground 是不够的：失败判据是 applicationState == .background，
        // 而从后台回来是 background → inactive → active，willEnterForeground 能覆盖这一段；
        // 但如果那次失败恰好发生在 inactive 期间、App 没有真正进过后台，就只有 didBecomeActive 能把它接回来。
        n.addObserver(
            forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isLive else { return }
                // 只处理挂起项：音频会话的重新激活只在前一条里做，那条每次回前台只跑一遍；
                // didBecomeActive 关个弹窗都会触发，不该反复 setActive。
                self.onReturnToForeground(reactivateSession: false)
            }
        }
        n.addObserver(
            forName: UIApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            // 【2.7.1 P0】willTerminate 是进程被杀前的**同步**钩子：这里原来套了一层
            // Task { @MainActor in … }，新排队的异步任务等不到下一轮 RunLoop 就随进程死了，
            // 最后 5 秒进度与 progressIOQueue 里待写的那条全部丢失。observer 本身就挂在
            // queue: .main 上，直接同步跑；assumeIsolated 把「此刻就在主线程」告诉编译器。
            MainActor.assumeIsolated {
                guard let self, self.isLive else { return }
                self.saveProgress(force: true)
                // 【2026-12-11】进度现在先写内存缓存、编码落盘在后台 IO 队列（LocalStore 的进度缓存）。
                // 退出前必须同步刷一次，否则排在队列里还没写的那条进度会随进程一起没了。
                LocalStore.flushProgressSync()
                // 听书统计同理：内存里最多攒 15 秒，不刷就丢。
                LocalStore.flushListeningStats()
            }
        }
    }

    func pause() {
        resetListeningTick()
        // 【2026-11-28】正在取地址的那几秒里按了暂停（锁屏、控制中心、定时到点、蓝牙断开都会走到这里）：
        // 让在途的取地址作废。否则地址一回来，beginPlayback 会无条件 queue.play()，把这次暂停盖掉 ——
        // 定时停止被绕过、蓝牙断开后从外放接着响。
        if requestingEpisode {
            requestGeneration &+= 1
            requestingEpisode = false
        }
        // 暂停 = 用户不再等着听：自动换源就算找到也不许自己出声
        autoFallbackTask?.cancel()
        autoFallbackTask = nil
        pendingAutoResume = nil      // 用户明确暂停：之前挂起的「回前台自动续播」不再执行
        // 打断期间用户主动暂停 → 打断结束后不要再替他续播（R2）
        BackgroundSession.noteUserPaused()
        queue.pause()
        AmbiencePlayer.shared.pause()
        // 暂停 = 用户不再等着听，30 秒无推进不该算卡死。
        // 旧版不取消：暂停着听到锁屏超时，回来就是一条「播不动」错误页。
        progressWatchdog?.cancel()
        progressWatchdog = nil
        // 【R1 B23】起播看门狗也一起收掉：它按 deadline 每 2 秒轮询，
        // 暂停在「正在连接源站」阶段时，T+20s 的降级 / T+34s 的失败仍会打进来，
        // 表现为暂停后 34 秒突然弹「加载失败」。恢复时 resume() 按 item 状态重建。
        cancelStartWatchdog(reachedReady: nil)
        saveProgress(force: true)
        // playing→paused；loading（正在取地址/缓冲）→paused 也合法；
        // error 态收到远程 pause（比如拔耳机时本来就失败）不动状态，免得把错误界面顶掉
        if state == .playing || state == .loading { apply(.paused) }
        updateNowPlayingInfo()
    }

    /// 起播并把当前倍速写回去。
    /// [回归F] AVPlayer 的 play() 会把 rate 重置成 1.0：
    /// 上一轮给 setSpeed 加了「只有 playing 才写 rate」的守卫（修"暂停改倍速会开播"），
    /// 于是暂停中改的倍速必须在真正起播时补上，否则用户设了 1.5x 还是 1.0x 播。
    private func playWithCurrentSpeed() {
        queue.play()
        let sp = effectivePlayback.speed
        let safe = (sp.isFinite && sp > 0) ? min(3.0, max(0.5, sp)) : 1.0
        if abs(queue.rate - Float(safe)) > 0.001 {
            queue.rate = Float(safe)
        }
    }

    /// 播放/暂停的**唯一契约入口**（2026-12-09，2.1.0 五格底栏）。
    ///
    /// 底栏圆钮、播放页大按钮、任何新加的播放控件都应该调这里，
    /// 而不是各自 switch 一遍 —— 分散的 switch 是上一轮「状态机漏迁移」的温床。
    ///
    /// 契约：
    ///   .playing → pause()
    ///   .paused  → resume()
    ///   .stopped → resume()（内部走 retry() 重新取地址；current == nil 时静默返回，不崩）
    ///   .loading → **什么都不做**（已在取地址/缓冲，再点只会重复发起请求）
    ///   .error   → retry()（无 current 时不崩，静默返回）
    func togglePlayPause() {
        switch state {
        case .playing:
            pause()
        case .paused, .stopped:
            resume()
        case .loading:
            break
        case .error:
            retry()
        }
    }

    func resume() {
        AmbiencePlayer.shared.resume()
        guard let ep = current else { return }
        if state == .error { retry(); return }
        guard let item = queue.currentItem else {
            // 队列空了（播放失败后被清空）：重新取地址，别装着播
            retry()
            return
        }
        // 【2026-11-28】队列里装的是「别的集」（切集取地址途中被暂停，或后台没取到地址挂起了）：
        // 不能把那个已经播完的旧 item 接着播 —— 播了也不出声，30 秒后报「播不动」。
        // 改为重新解析 current 这一集。锁屏上直接按播放也一样：取得到就播，取不到继续挂着。
        if pendingAutoResume != nil || (queuedTrack?.trackId ?? 0) != (current?.trackId ?? 0) {
            CrashLog.write("PLAY", "resume re-resolves current track=\(current?.trackId ?? -1) pending=\(pendingAutoResume != nil)")
            pendingAutoResume = nil
            retry()
            return
        }
        // 【R1 B22】播完 / 按章定时停 / 全书末尾：item 已经走到结尾，endHandledItem 已记过这次结束。
        // 对已结束的 item 调 queue.play() 不会重头播；而 handleItemDidEnd 的防重入闸又会挡住
        // 下一次结束回调 —— 用户看到的就是点播放没反应。这里必须重走 playEpisode 重新解析本集。
        // 时长兜底：endHandledItem 丢失但 item 确实停在末尾（差半秒内）也按已结束处理。
        let atEnd: Bool = {
            if endHandledItem == ObjectIdentifier(item) { return true }
            let d = item.duration.seconds
            let t = item.currentTime().seconds
            return d.isFinite && d >= 1 && t.isFinite && t >= d - 0.5
        }()
        if atEnd {
            endHandledItem = nil
            CrashLog.write("PLAY", "resume replay ended track=\(ep.trackId)")
            // 有下一集/队列条目就按原有连播规则继续（按章定时停后接着听下一章）；
            // 到全书末尾才回到本集开头重播。两者都走 playEpisode 重新解析，绝不 queue.play() 死 item。
            advanceAfterEnding(from: ep, skipped: 0, replayIfNoNext: true)
            return
        }
        BackgroundSession.activateForPlayback(force: state != .playing)
        playWithCurrentSpeed()
        apply(.playing)
        updateNowPlayingInfo()
        // 暂停时 progressWatchdog 已经 return 结束，恢复播放不会重新经过 readyToPlay，
        // 不补这一步的话，暂停过再播的集之后真卡死 30 秒也没人报，界面永远停在「播放中」。
        // 【R1 B23】pause() 现在连 startWatchdog 一起收掉：恢复时 item 还没 ready（暂停在
        // 「正在连接源站」阶段）就必须重新武装起播看门狗，否则起播失败永远没人报；
        // item 已 ready 时才只需要「播不动」哨兵。
        if item.status == .readyToPlay {
            armProgressWatchdog(gen: requestGeneration)
        } else {
            armStartWatchdog(ep: ep)
        }
    }

    func stop() {
        resetListeningTick()
        // 【G4】stop 要把睡眠定时器整套收掉：否则定时器下次触发还会调 pause()，
        // 用户已经明确停止播放，却在几十秒后被一个幽灵定时器改状态。
        stopSleepFade()
        sleepTimer?.invalidate()
        sleepTimer = nil
        sleepDeadline = nil
        sleepChaptersLeft = 0
        sleepEpisodeEnd = false
        saveProgress(force: true)
        // 停止要连「播不动」哨兵一起收掉，否则它会继续跑 30 秒才自己退出
        progressWatchdog?.cancel()
        progressWatchdog = nil
        // 停止后不再续播：挂起的起播位置必须作废，否则下次 playEpisode 会沿用上一次的目标
        pendingStartSeekMs = nil
        requestGeneration &+= 1            // 让在途的取地址响应作废
        requestingEpisode = false
        autoFallbackTask?.cancel()
        autoFallbackTask = nil
        pendingAutoResume = nil            // 停止就是停止，回前台不要自己接着播
        cancelStartWatchdog(reachedReady: nil)
        AmbiencePlayer.shared.stop()
        resetPipeline()
        clearNowPlaying()
        if state != .stopped { apply(.stopped) }
        position = 0
        elapsedText = "0:00"
        durationText = "0:00"
        errorText = nil
        canRetry = false
        // 停止 = 用户明确不听了：把音频会话交还系统，否则别的 App 的音频不会被自动接回、
        // 连续切 App 时偶发「对方播放器不出声」（R4）。暂停 / 切集不走这里，不会误伤。
        BackgroundSession.deactivate()
        // A-B 是会话内的临时区间：stop 清全表。
        clearABRepeat(trackId: nil)
    }

    /// 按偏好秒数快进/快退（对应安卓「快进快退秒数」，默认 10 秒）
    func skip(_ forward: Bool) {
        resetListeningTick()
        defer { updateNowPlayingInfo() }
        guard let item = queue.currentItem, item.duration.isNumeric else { return }
        let secs = Double(LocalStore.loadPlayPrefs().seekSeconds)
        let target = item.currentTime().seconds + (forward ? secs : -secs)
        let clamped = max(0, min(item.duration.seconds, target))
        queue.seek(to: CMTime(seconds: clamped, preferredTimescale: 600))
        saveProgress(force: true)
    }

    func seek(toFraction f: Double, positionMs: Int64? = nil) {
        resetListeningTick()
        guard let item = queue.currentItem else { return }
        let d = item.duration
        guard d.isNumeric else { return }
        let secs = d.seconds * max(0, min(1, f))
        queue.seek(to: CMTime(seconds: secs, preferredTimescale: 600))
        // 【G4】seek 后 currentTime() 可能还没跟上：显式落目标毫秒，别读旧值。
        let targetMs = positionMs ?? Int64(max(0, secs) * 1000)
        saveProgress(force: true, positionMs: targetMs)
    }

    // MARK: - 书签读数 / 跳转（2026-12-09）

    /// 当前播放位置（**毫秒**）。书签与外部面板只读这里，不自己拿 CMTime 换算：
    /// 换算散到各处就会出现"书签存秒、进度存毫秒"的口径分裂。
    var currentPositionMs: Int64 {
        guard let item = queue.currentItem else { return 0 }
        let s = item.currentTime().seconds
        guard s.isFinite, s > 0 else { return 0 }
        return Int64(s * 1000)
    }

    /// 当前这一集的总时长（毫秒）。0 = 时长还没拿到（不能拿它做跳转）。
    var currentDurationMs: Int64 {
        let s = currentDuration
        guard s.isFinite, s > 0 else { return 0 }
        return Int64(s * 1000)
    }

    /// 当前这一集的书签身份：标题用 nowPlaying，序号从章节列表里查（0 = 不在列表里）。
    var currentEpisodeIndex: Int32 {
        guard let id = currentTrackId,
              let ep = currentEpisodes.first(where: { $0.trackId == id }) else { return 0 }
        return ep.index
    }

    /// 跳到毫秒位置（书签跳转唯一入口）。
    /// 时长未知时**不动**：按比例算会把目标算成 0，表现为"点了书签回到开头"。
    func seek(toMs ms: Int64) {
        let total = currentDurationMs
        guard total > 0 else { return }
        let clamped = max(0, min(total, ms))
        // 显式把目标毫秒传给 saveProgress：seek 是异步的，立刻读 currentTime() 会写回旧位置。
        seek(toFraction: Double(clamped) / Double(total), positionMs: clamped)
    }

    /// 系统音频服务重置（AVAudioSession.mediaServicesWereReset）后由 BackgroundSession 调：
    /// 会话已被重配，正在播的补一次 play（静默/暂停状态不擅自出声），否则会出现「在播但没声」。
    func handleMediaServicesReset() {
        guard state == .playing, !queue.items().isEmpty else {
            CrashLog.write("PLAY", "media services reset (idle)")
            return
        }
        playWithCurrentSpeed()
        updateNowPlayingInfo()
        armProgressWatchdog(gen: requestGeneration)
        CrashLog.write("PLAY", "media services reset, re-play")
    }

    /// 打断恢复：interruption .shouldResume 到来时，队列里有章节才续播
    func resumeAfterInterruption() {
        guard !queue.items().isEmpty else { return }
        BackgroundSession.activateForPlayback(force: true)
        playWithCurrentSpeed()
        apply(.playing)
        updateNowPlayingInfo()
        // 打断恢复同样要重新武装「播不动」哨兵：暂停时已经 cancel 掉了，
        // 这条路径不经过 resume()，不补就整段监听缺失（第四轮播放器复检指出）。
        armProgressWatchdog(gen: requestGeneration)
    }

    /// 拔耳机 / 蓝牙断开：暂停并落进度（由 BackgroundSession 路由过来）
    func pauseForRouteChange() {
        guard state == .playing || state == .loading else { return }
        pause()
    }

    // MARK: - 进度

    /// 全播放器唯一的秒表：绑在当前 item 上，随 item 生命周期安装，detachItem 统一摘。
    /// 【R1 B28】原来还有一条 init 里的实例级 observer，两条每秒同时回调、双写进度；
    /// 现在只保留 item 级这一条（切章时不会丢，因为每次 beginPlayback 都会重装）。
    private func installItemTimeObserver() {
        removeItemTimeObserver()
        guard let item = observedItem else { return }
        // AVPlayerItem 没有 addPeriodicTimeObserver，只能向 AVPlayer 注册；
        // 用 observedItem 校验回调仍属于当前 item，换章后旧回调自动忽略。
        itemObserver = queue.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 1, preferredTimescale: 600), queue: .main
        ) { [weak self] t in
            Task { @MainActor in
                guard let self, self.isLive, self.observedItem === item else { return }
                let d = item.duration
                // 每秒补一次码率测量：loader 的 Content-Range 可能比 ready 晚到（或不就绪）
                self.measureActualBitrateIfNeeded(itemDuration: d.isNumeric ? d.seconds : nil)
                // 同上：NaN 转 Int64 会崩
                if t.isNumeric, d.isNumeric, d.seconds > 0 {
                    self.position = min(1.0, max(0, t.seconds / d.seconds))
                    self.elapsedText = self.fmt(Int64(t.seconds * 1000))
                    // 快结束时把下一集的地址刷新一遍：开头备的可能已经不新鲜
                    if d.seconds - t.seconds <= 120 { self.refreshNextIfStale() }
                    // 跳过片尾：到达「总长 - skipOutro」就主动结束本集
                    let outro = Double(self.effectivePlayback.skipOutroSec)
                    // 【2026-12-09 修】片尾必须**短于整集**才允许跳过：
                    // 60 秒片尾遇到 30 秒的短集时，原条件从第 0 秒起就成立，
                    // handleItemDidEnd 每秒推进一集 → 整本书被 1 集/秒 跳完（耗电、进度乱跳）。
                    // handleItemDidEnd 的去重键是 item 身份，换集后就是新 key，拦不住。
                    if outro > 0, d.seconds > outro, d.seconds - t.seconds <= outro, d.seconds - t.seconds > 0 {
                        self.handleItemDidEnd()
                        return
                    }
                }
                // 听书统计：只有真的在播（rate>0、不是缓冲暂停）才记，单 tick 上限 2 秒
                self.recordListeningTick(at: t.seconds)
                self.saveProgress(force: false)
            }
        }
    }

    // MARK: - 听书统计

    private var lastStatsPositionSec: Double?
    private var lastStatsWallClock: Date?

    /// 每秒 tick 记一次真实播放时长。
    /// 用「媒体时间前进量」而不是墙钟差：缓冲时媒体时间不动，天然不计入；
    /// 墙钟差 > 3 秒说明 App 被挂起过，这一次直接跳过，避免一觉醒来补上几小时。
    private func recordListeningTick(at seconds: Double) {
        guard state == .playing, queue.rate > 0 else { return }
        let now = Date()
        defer {
            lastStatsPositionSec = seconds
            lastStatsWallClock = now
        }
        guard let lastPos = lastStatsPositionSec, let lastAt = lastStatsWallClock else { return }
        let wall = now.timeIntervalSince(lastAt)
        let media = seconds - lastPos
        // media 跳变超过 4 秒 = 用户拖了进度条 / 切了集，不是连续收听：这次不记，只更新基准
        guard wall >= 0, wall <= 3.0, media > 0, media <= 4.0 else { return }
        // 按播放倍速换算成「真实收听时长」：2 倍速听 30 分钟媒体时间 = 听了 60 分钟。
        // LocalStore 内部还会再钳到单次 2 秒，这里不重复钳。
        let rate = max(0.25, min(4.0, queue.rate))
        LocalStore.addListeningTime(seconds: media * Double(rate), at: now)
    }

    /// 暂停 / 停止 / 切集：清掉基准点，恢复播放时不把暂停时长算进去
    private func resetListeningTick() {
        lastStatsPositionSec = nil
        lastStatsWallClock = nil
    }

    private func removeItemTimeObserver() {
        if let t = itemObserver {
            queue.removeTimeObserver(t)
        }
        itemObserver = nil
    }

    /// 失败后重来：清队列 → 重新装 observation → 重新装秒表。
    /// 这是「点下一集能不能救回来」的关键路径，原来这里没有对应处理，
    /// error 之后秒表和 item 观察全断，再点一集只有声音没进度。
    private func resetPipeline() {
        detachItem()
        queue.pause()               // 先停速率再清，避免 AVQueuePlayer 在清空瞬间触发一次 -999
        queue.removeAllItems()
        queuedTrack = nil                       // 队列空了，进度不再落任何一集
        // 秒表随 item 走：detachItem 已经摘掉旧 item 的 observer，下次起播由 beginPlayback 重装。
    }

    private func saveProgress(force: Bool, positionMs: Int64? = nil) {
        // 【2026-11-28】按「队列里实际在播的那个 item」记进度，不按 current。
        // 切集时 current 已经是下一集，而队列里还是刚播完的旧 item —— 这时一暂停，
        // 就会把旧集的结束位置（比如 13:16）记到下一集头上，回前台就从 13 分钟处开始播。
        guard let playing = queuedTrack, currentBook != nil, queue.currentItem != nil else { return }
        guard !requestingEpisode else { return }   // 地址还没回来，currentTime 是旧集的
        let t = queue.currentTime()
        let nowMs: Int64
        if let positionMs {
            // 【G4】seek(toMs:) 传入的精确目标：seek 刚发起时 currentTime() 可能仍是旧位置。
            nowMs = max(0, positionMs)
        } else {
            guard t.isNumeric else { return }      // NaN 转 Int64 会崩
            nowMs = Int64(t.seconds * 1000)
        }
        // 【2026-12-09 修】原来要求 nowMs > 0：用户把进度拖回 0:00 再暂停时写入被丢掉，
        // 下次续播从旧位置（例如 12:00）开始 —— 典型的「进度错乱」。
        // 队列里确实有 item 且不在取地址期（上面两条 guard）时，0 是合法位置。
        guard nowMs >= 0 else { return }
        // 强制保存不受 5 秒窗口约束（暂停/切章/退出/拖动必须落）
        if !force, abs(nowMs - lastSavedMs) < 5_000 { return }
        lastSavedMs = nowMs
        let durMs: Int64 = {
            if let d = queue.currentItem?.duration, d.isNumeric, d.seconds > 0 {
                return Int64(d.seconds * 1000)
            }
            return currentEpisodes.first(where: { $0.trackId == playing.trackId })?.durationMs ?? 0
        }()
        guard let b = currentBook else { return }
        LocalStore.saveProgress(.init(
            bookUrl: b.bookUrl, title: b.title,
            trackId: playing.trackId, episodeTitle: playing.title,
            positionMs: nowMs, durationMs: durMs, updatedAt: Date(),
            sourceId: currentSourceId, albumId: b.albumId))
        // 快照与进度同一时机写；内部 15s 节流，force 时（暂停/切集/后台/退出）立即落。
        savePlaybackSnapshot(force: force, positionMs: nowMs, durationMs: durMs)
    }

    /// 把当前队列/索引/进度写成一份原子快照；超过 300 集时只保留当前项前后各 150。
    /// 编码在 LocalStore 的后台串行队列，主线程只做值拷贝。
    private func savePlaybackSnapshot(force: Bool, positionMs: Int64? = nil,
                                      durationMs: Int64? = nil) {
        // 【R1 B26】队列为空时 queue.currentTime() 恒为 0：此时改倍速 / 播放模式若照写快照，
        // 会把冷启动要用的 positionMs 覆盖成 0（下次打开从 0:00 开始）。没有当前集不写；
        // 有集但队列空同样不写 —— 等真正起播（beginPlayback 已 insert item）再落。
        guard let book = currentBook, let ep = current, !queue.items().isEmpty else { return }
        if !force, Date().timeIntervalSince(lastSnapshotAt) < Self.snapshotMinInterval { return }
        let playingId = queuedTrack?.trackId ?? ep.trackId
        var rows: [LocalStore.PlayQueueItem] = []
        var index = 0
        // 队列里有当前集 → 保留用户队列顺序；否则用章节列表重建；再否则至少存当前一集。
        if let i = playQueue.index(of: playingId) {
            rows = playQueue.rows
            index = i
        } else if !currentEpisodes.isEmpty {
            rows = currentEpisodes.map {
                LocalStore.queueItem(from: $0, book: book, sourceId: currentSourceId)
            }
            index = currentEpisodes.firstIndex(where: { $0.trackId == playingId }) ?? 0
        } else if !playQueue.rows.isEmpty {
            rows = playQueue.rows
            index = max(0, playQueue.cursor)
            if !rows.contains(where: { $0.trackId == playingId }) {
                rows.insert(LocalStore.queueItem(from: ep, book: book, sourceId: currentSourceId), at: 0)
                index = 0
            }
        } else {
            rows = [LocalStore.queueItem(from: ep, book: book, sourceId: currentSourceId)]
            index = 0
        }
        guard !rows.isEmpty else { return }
        if index < 0 || index >= rows.count { index = 0 }
        // 队列上限 300：只保留当前项前后各 150，当前项永远在。
        if rows.count > 300 {
            let start = min(max(0, index - 150), rows.count - 300)
            rows = Array(rows[start..<(start + 300)])
            index -= start
        }
        guard rows.indices.contains(index) else { return }
        let row = rows[index]
        let pos: Int64 = {
            if let positionMs { return max(0, positionMs) }
            let t = queue.currentTime()
            guard t.isNumeric else { return 0 }
            return max(0, Int64(t.seconds * 1000))
        }()
        let dur: Int64 = {
            if let durationMs, durationMs > 0 { return durationMs }
            if row.durationMs > 0 { return row.durationMs }
            if let d = queue.currentItem?.duration, d.isNumeric, d.seconds > 0 {
                return Int64(d.seconds * 1000)
            }
            return 0
        }()
        let episodes = rows.map { r in
            LocalStore.PlaybackSnapshot.Episode(
                trackId: r.trackId, title: r.title, index: r.index,
                durationMs: r.durationMs, url: r.url, coverUrl: r.coverUrl,
                playable: r.playable, hint: r.hint)
        }
        lastSnapshotAt = Date()
        LocalStore.savePlaybackSnapshot(.init(
            sourceId: currentSourceId,
            bookUrl: book.bookUrl,
            albumId: book.albumId,
            bookTitle: book.title,
            coverUrl: book.coverUrl.isEmpty ? ep.coverUrl : book.coverUrl,
            bookTrackCount: book.trackCount,
            episodes: episodes,
            currentIndex: index,
            positionMs: pos,
            durationMs: dur,
            speed: effectivePlayback.speed,
            repeatMode: playMode.rawValue,
            updatedAt: Date()), synchronously: force)
    }

    private func fmt(_ ms: Int64) -> String {
        let s = ms / 1000
        if s >= 3600 { return String(format: "%d:%02d:%02d", s/3600, (s%3600)/60, s%60) }
        return String(format: "%d:%02d", s/60, s%60)
    }
}

/// 随机播放的抽样器。只负责两件事：下一集抽谁、上一集回哪。
///
/// 三个字段的含义：
///   - remaining：这一轮还没抽到过的 trackId（抽完一轮后按当前集重洗，保证不立即重复）
///   - history：真正播过的顺序；cursor 指向「当前集」在 history 里的位置
///   - cursor：-1 = 还没开始（没有当前集）
///
/// 为什么随机也要留历史：苹果音乐/播客的「上一集」在随机模式下不是随机再抽一个，
/// 而是回到上一首真正播过的 —— 不然用户想「刚才那集再听一遍」永远回不去。
///
/// 上限 5000：一本 5000 集的书连听也不会让 history 无限长，超了从最旧的一端丢。
///
/// 【边界·别改错】这个结构不认识章节列表，池子由调用方（Player.shufflePicker）按
/// currentEpisodes 传入 —— 也就是**只包含已加载的集**。倒序播放 + 章节分页时列表可能
/// 只有一页，随机不会、也不能去碰还没加载的集（没 trackId 就没法播）。
struct ShufflePicker {
    /// history 上限。超出后丢最旧的，cursor 跟着前移。
    static let historyLimit = 5000

    private(set) var remaining: [Int64] = []
    private(set) var history: [Int64] = []
    private(set) var cursor: Int = -1
    /// 已经确认不可播的集。只用于让 sync 不要把「刚被跳过的集」当成用户手动点播记进历史。
    private(set) var discarded: Set<Int64> = []

    /// 换书 / 换章节列表 / 切播放模式时重建：以当前集为起点，历史清空。
    mutating func reset(seed: Int64?, episodes: [SharedBridge.EpisodeRow]) {
        history = []
        cursor = -1
        discarded.removeAll()
        remaining = episodes.map { $0.trackId }
        guard let seed, remaining.contains(seed) else { return }
        remaining.removeAll { $0 == seed }
        history = [seed]
        cursor = 0
    }

    /// 让历史游标对齐「当前正在播的集」。
    /// 用户从章节列表直接点了别的集时，随机历史里没有这一条 —— 以它续一条，
    /// 并把「前进方向」上的旧历史截掉（和普通播放器里点播新歌后「上一首」是刚才那首一致）。
    private mutating func sync(to current: Int64?) {
        // 被跳过（不可播）的集不是「用户点播」，不能补进历史，
        // 否则自动连播跳集后 cursor 会停在那一集上，把真正在播的那集挤出「上一集」。
        guard let current, !discarded.contains(current) else { return }
        if cursor >= 0, cursor < history.count, history[cursor] == current { return }
        if cursor + 1 < history.count { history.removeSubrange((cursor + 1)..<history.count) }
        history.append(current)
        trim()
        cursor = history.count - 1
    }

    private mutating func trim() {
        let overflow = history.count - Self.historyLimit
        guard overflow > 0 else { return }
        history.removeFirst(overflow)
        cursor -= overflow
    }

    /// 下一集。先沿历史前进（点过「上一集」后再点「下一集」要回到原来那一集，
    /// 而不是重新抽一个）；前面没有历史才从 remaining 里抽；只剩当前集时返回 nil
    /// （随机一集没有意义，交给调用方报「已播完」）。
    mutating func next(after current: Int64?, episodes: [SharedBridge.EpisodeRow]) -> Int64? {
        sync(to: current)
        // 历史里还有没走完的前进方向
        if cursor + 1 < history.count {
            while cursor + 1 < history.count {
                cursor += 1
                let id = history[cursor]
                if episodes.contains(where: { $0.trackId == id }) { return id }
                // 那一集已经不在当前列表（换源 / 重新分页）：继续沿历史往下找
            }
        }
        var pool = remaining.filter { id in
            id != current && episodes.contains { $0.trackId == id }
        }
        if pool.isEmpty {
            // 一轮抽完（或首次进入时 remaining 还没建）：按当前已加载的集重洗，
            // 排除当前集 —— 这就是「随机不立即重复」的兜底。
            remaining = episodes.map { $0.trackId }.filter { $0 != current }
            pool = remaining
        }
        guard let pick = pool.randomElement() else { return nil }
        remaining.removeAll { $0 == pick }
        history.append(pick)
        trim()
        cursor = history.count - 1
        return pick
    }

    /// 抽到的集确认不可播（VIP/失效/地址取不到）：从历史和待抽池里摘掉，
    /// 别让「上一集」回退到一首点下去只会报错的集。
    mutating func discard(_ trackId: Int64) {
        discarded.insert(trackId)
        remaining.removeAll { $0 == trackId }
        guard let idx = history.lastIndex(of: trackId) else { return }
        history.remove(at: idx)
        if idx <= cursor { cursor -= 1 }
    }

    /// 上一集：只回退历史。随机模式下「上一集」没有确定答案，回退到上一首真正播过的。
    mutating func previous(after current: Int64?, episodes: [SharedBridge.EpisodeRow]) -> Int64? {
        sync(to: current)
        while cursor > 0 {
            cursor -= 1
            let id = history[cursor]
            if episodes.contains(where: { $0.trackId == id }) { return id }
        }
        return nil
    }

    /// 有没有可去的下一集（纯查询，不抽样）。锁屏和播放页每次刷新都会问。
    func canAdvance(after current: Int64?, episodes: [SharedBridge.EpisodeRow]) -> Bool {
        if cursor + 1 < history.count { return true }
        // 已加载的集里除了当前集还有别的，就还能抽（remaining 空了会自动重洗）
        return episodes.contains { $0.trackId != current }
    }

    /// 能不能回上一集（纯查询）。游标之前有历史，或者用户刚点播了历史外的一集
    /// （那一集的「上一集」就是 history 末尾那首）。
    func canGoBack(after current: Int64?) -> Bool {
        if cursor > 0 { return true }
        guard !history.isEmpty else { return false }
        if cursor >= 0, cursor < history.count, history[cursor] == current { return false }
        return true
    }
}
/// 超时结果盒（Player 专用）：桥接调用放进后台任务照常跑完，这边按点轮询取结果。
///
/// 为什么不用 withTaskGroup：结构化并发在闭包返回前要等**全部**子任务，
/// 而桥接子任务挂在 withCheckedContinuation 上、不响应取消 —— 超时形同虚设。
/// 用 NSLock 而不是 actor：只在同步代码里读写，不引入额外挂起点。
private final class PlayerTimeoutBox<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    private var value: T?

    func put(_ v: T) {
        lock.lock()
        defer { lock.unlock() }
        if !done {
            done = true
            value = v
        }
    }

    func take() -> (Bool, T?) {
        lock.lock()
        defer { lock.unlock() }
        return (done, value)
    }
}
