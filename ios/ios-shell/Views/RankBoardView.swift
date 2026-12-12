import SwiftUI

/// 旧榜单页（revision/rank/v3/element，一次拉 6 榜 × 10 本）已作废（T3）。
///
/// 首页「看更多」仍从这个壳进来 —— 保留 `RankBoardView(focusTitle:)` 的调用点不变，
/// 页面本体统一换成新的 RankListView（分类 3 的三榜 + 分页），不再两套并存。
struct RankBoardView: View {
    /// 旧入口按榜名定位；新页的三榜名对不上就落到第一个榜
    var focusTitle: String = ""

    var body: some View {
        RankListView(categoryId: 3, focusTitle: focusTitle)
    }
}
