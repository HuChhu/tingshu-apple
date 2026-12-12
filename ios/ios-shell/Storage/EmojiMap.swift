import Foundation

/// 喜马拉雅官方评论表情表（2026-12-09，对齐 XMGO 的 xmly_comment_emojis.dart）。
///
/// 来源是官方评论渲染脚本里的名字→文件名映射，图片仍留在官方 CDN：
/// `https://s1.xmcdn.com/css/img/face/<文件名>`。我们只存**名字与文件名的对应关系**
/// （事实数据），不下载、不再分发图片。
///
/// 为什么要这张表：喜马评论正文里的表情是 `[哈哈]` 这种方括号名字，
/// 不还原就是一行行方括号。命中的名字换成图片，**没命中的方括号原样保留**——
/// 宁可显示 `[某个新表情]` 也不能把用户正文吃掉。
enum EmojiMap {

    /// 图片根地址。只拼路径，不做域名轮换：官方页面用的是同一个 host。
    static let baseURL = "https://s1.xmcdn.com/css/img/face/"

    /// 名字 → 文件名（110 条，与官方脚本一致）。
    static let files: [String: String] = [
        "呵呵": "d_hehe.gif",
        "嘻嘻": "d_xixi.gif",
        "哈哈": "d_haha.gif",
        "太开心": "d_taikaixin.gif",
        "亲亲": "d_qinqin.gif",
        "酷": "d_ku.gif",
        "拜拜": "d_baibai.gif",
        "可爱": "d_keai.gif",
        "馋嘴": "d_chanzui.gif",
        "花心": "d_huaxin.gif",
        "爱你": "d_aini.gif",
        "汗": "d_han.gif",
        "鄙视": "d_bishi.gif",
        "怒": "d_nu.gif",
        "失望": "d_shiwang.gif",
        "害羞": "d_haixiu.gif",
        "可怜": "d_kelian.gif",
        "悲伤": "d_beishang.gif",
        "泪": "d_lei.gif",
        "闭嘴": "d_bizui.gif",
        "委屈": "d_weiqu.gif",
        "挖鼻屎": "d_wabishi.gif",
        "思考": "d_sikao.gif",
        "疑问": "d_yiwen.gif",
        "嘘": "d_xu.gif",
        "晕": "d_yun.gif",
        "书呆子": "d_shudaizi.gif",
        "阴险": "d_yinxian.gif",
        "做鬼脸": "d_zuoguilian.gif",
        "黑线": "d_heixian.gif",
        "吃惊": "d_chijing.gif",
        "衰": "d_shuai.gif",
        "怒骂": "d_numa.gif",
        "愤怒": "d_fennu.gif",
        "左哼哼": "d_zuohengheng.gif",
        "右哼哼": "d_youhengheng.gif",
        "哼": "d_heng.gif",
        "懒得理你": "d_landelini.gif",
        "打哈气": "d_dahaqi.gif",
        "钱": "d_qian.gif",
        "偷笑": "d_touxiao.gif",
        "鼓掌": "d_guzhang.gif",
        "生病": "d_shengbing.gif",
        "感冒": "d_ganmao.gif",
        "困": "d_kun.gif",
        "睡觉": "d_shuijiao.gif",
        "抓狂": "d_zhuakuang.gif",
        "吐": "d_tu.gif",
        "顶": "d_ding.gif",
        "男孩儿": "d_nanhaier.gif",
        "女孩儿": "d_nvhaier.gif",
        "兔子": "d_tuzi.gif",
        "熊猫": "d_xiongmao.gif",
        "猪头": "d_zhutou.gif",
        "奥特曼": "d_aoteman.gif",
        "互粉": "f_hufen.gif",
        "神马": "f_shenma.gif",
        "萌": "f_meng.gif",
        "囧": "f_jiong.gif",
        "给力": "f_geili.gif",
        "心": "l_xin.gif",
        "爱心传递": "l_aixinchuandi.gif",
        "伤心": "l_shangxin.gif",
        "帅": "f_shuai.gif",
        "威武": "f_v5.gif",
        "喜": "f_xi.gif",
        "发红包": "o_fahongbao.gif",
        "握手": "h_woshou.gif",
        "耶": "h_ye.gif",
        "赞": "h_zan.gif",
        "ok": "h_ok.gif",
        "good": "h_good.gif",
        "弱": "h_ruo.gif",
        "最差": "h_zuicha.gif",
        "不要": "h_buyao.gif",
        "拳头": "h_quantou.gif",
        "haha": "h_haha.gif",
        "太阳": "w_taiyang.gif",
        "月亮": "w_yueliang.gif",
        "蛋糕": "o_dangao.gif",
        "咖啡": "o_kafei.gif",
        "干杯": "o_ganbei.gif",
        "西瓜": "o_xigua.gif",
        "礼物": "o_liwu.gif",
        "鲜花": "w_xianhua.gif",
        "落叶": "w_luoye.gif",
        "绿丝带": "o_lvsidai.gif",
        "红丝带": "o_hongsidai.gif",
        "围观": "o_weiguan.gif",
        "雪人": "w_xueren.gif",
        "钟": "o_zhong.gif",
        "微风": "w_weifeng.gif",
        "下雨": "w_xiayu.gif",
        "雪": "w_xue.gif",
        "沙尘暴": "w_shachenbao.gif",
        "浮云": "w_fuyun.gif",
        "足球": "o_zuqiu.gif",
        "手套": "o_shoutao.gif",
        "围脖": "o_weibo.gif",
        "温暖帽子": "o_wennuanmaozi.gif",
        "自行车": "o_zixingche.gif",
        "汽车": "o_qiche.gif",
        "飞机": "o_feiji.gif",
        "手机": "o_shouji.gif",
        "音乐": "o_yinyue.gif",
        "话筒": "o_huatong.gif",
        "照相机": "o_zhaoxiangji.gif",
        "电影": "o_dianying.gif",
        "风扇": "o_fengshan.gif",
        "实习": "o_shixi.gif",
    ]

    /// 表情图片地址；未登记的名字返回 nil（调用方回落成原文）。
    static func url(for name: String) -> URL? {
        guard let file = files[name] else { return nil }
        return URL(string: baseURL + file)
    }

    /// 正文切片：普通文字 / 已登记的表情。
    enum Token: Equatable {
        case text(String)
        /// name = 表情名（查表用），raw = 原文 `[名字]`（图片失败时回落显示它）
        case emoji(name: String, raw: String)
    }

    /// 官方口径：`[名字]`，名字 1–16 字、不含方括号与换行。
    /// 用 NSRegularExpression 而不是手写扫描：名字里可能含 emoji/组合字符，
    /// 手写索引很容易把 Character 边界算错。
    /// 不用 try!：模式是常量、今天必然合法，但 try! 一旦失败就是**整个 App 崩**。
    /// 改成可选 —— 万一以后有人改了模式写错，退化行为是「不解析表情、正文原样显示」，
    /// 而不是闪退。两个调用点都做了 nil 兜底。
    private static let regex: NSRegularExpression? = try? NSRegularExpression(
        pattern: "\\[([^\\[\\]\\r\\n]{1,16})\\]",
        options: []
    )

    /// 把正文切成 token。**未登记的名字不作为表情**：它会被并进普通文字里原样显示。
    static func tokens(in text: String) -> [Token] {
        guard !text.isEmpty, let regex else { return text.isEmpty ? [] : [.text(text)] }
        let ns = text as NSString
        let matches = regex.matches(in: text, options: [], range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return [.text(text)] }

        var out: [Token] = []
        var cursor = 0
        for m in matches {
            guard m.numberOfRanges > 1,
                  let nameRange = Range(m.range(at: 1), in: text) else { continue }
            let name = String(text[nameRange])
            guard files[name] != nil else { continue }      // 未登记：交给后面的普通文字
            if m.range.location > cursor {
                out.append(.text(ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor))))
            }
            out.append(.emoji(name: name, raw: ns.substring(with: m.range)))
            cursor = m.range.location + m.range.length
        }
        if cursor < ns.length {
            out.append(.text(ns.substring(with: NSRange(location: cursor, length: ns.length - cursor))))
        }
        return out
    }

    /// 有没有至少一个能还原的表情（列表页可以先做这个便宜判断，避免白建任务）。
    static func hasEmoji(_ text: String) -> Bool {
        guard !text.isEmpty, let regex else { return false }
        let ns = text as NSString
        for m in regex.matches(in: text, options: [], range: NSRange(location: 0, length: ns.length)) {
            guard let r = Range(m.range(at: 1), in: text) else { continue }
            if files[String(text[r])] != nil { return true }
        }
        return false
    }
}
