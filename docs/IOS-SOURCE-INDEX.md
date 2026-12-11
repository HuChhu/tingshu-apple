# iOS 源码位置索引

> 由源码自动生成（2026-12-11 重新生成）；当前共 73 个 Swift 文件。声明与行号以实际代码为准。

主交接文档：`../HANDOFF.md`。本索引只回答「文件在哪里、里面声明了什么」。


## Engine

### `ios/ios-shell/Engine/Actual/AudioEffects.swift`

- 行数：1445；字节：63677
- 顶格声明：L37 `enum AudioEffectPreset`；L119 `struct AudioEffectSettings`；L188 `struct AudioDSPState`；L412 `class AudioDSPEngine`；L860 `class AmbiencePlayer`；L1111 `class AudioEffects`；L1441 `extension Notification.Name`

### `ios/ios-shell/Engine/Actual/BackgroundSession.swift`

- 行数：151；字节：7431
- 顶格声明：L10 `enum BackgroundSession`

### `ios/ios-shell/Engine/Actual/CookieStore.swift`

- 行数：105；字节：5268
- 顶格声明：L8 `enum CookieStore`

### `ios/ios-shell/Engine/Actual/Player.swift`

- 行数：4808；字节：271230
- 顶格声明：L11 `enum AVCompatNames`；L38 `class ResourceLoaderDelegate`；L523 `class Player`；L4672 `struct ShufflePicker`；L4788 `class PlayerTimeoutBox`

### `ios/ios-shell/Engine/Actual/WebViewContainer.swift`

- 行数：176；字节：7454
- 顶格声明：L11 `struct WebViewContainer`；L46 `struct WebViewRepresentable`

### `ios/ios-shell/Engine/Actual/WebViewSniffer.swift`

- 行数：271；字节：12628
- 顶格声明：L16 `class WebViewSniffer`；L124 `extension WebViewSniffer`；L156 `extension WebViewSniffer`；L166 `extension WebViewSniffer`

### `ios/ios-shell/Engine/Actual/XmlyEffects.swift`

- 行数：293；字节：15623
- 顶格声明：L22 `struct XmlyEffectPreset`；L106 `enum XmlyEffects`

### `ios/ios-shell/Engine/Bridge/WebSearchBridge.swift`

- 行数：289；字节：12026
- 顶格声明：L19 `class WebSearchBridge`；L263 `extension WebSearchBridge`；L275 `extension WebSearchBridge`


## Storage

### `ios/ios-shell/Storage/AudioCache.swift`

- 行数：411；字节：20270
- 顶格声明：L18 `enum AudioCache`

### `ios/ios-shell/Storage/BackupManager.swift`

- 行数：453；字节：21799
- 顶格声明：L17 `enum BackupManager`

### `ios/ios-shell/Storage/CatalogStore.swift`

- 行数：68；字节：2285
- 顶格声明：L6 `enum CatalogStore`

### `ios/ios-shell/Storage/ChapterPager.swift`

- 行数：147；字节：6584
- 顶格声明：L6 `struct ChapterPageMeta`；L34 `enum ChapterPager`

### `ios/ios-shell/Storage/CrashLog.swift`

- 行数：702；字节：35807
- 顶格声明：L18 `enum CrashLog`；L390 `enum CrashScene`；L469 `extension CrashLog`；L633 `struct CrashReportPage`

### `ios/ios-shell/Storage/DeepLinkRouter.swift`

- 行数：73；字节：2995
- 顶格声明：L7 `struct DeepLinkAlbum`；L33 `enum DeepLinkRouter`

### `ios/ios-shell/Storage/DesignTokens.swift`

- 行数：789；字节：44156
- 顶格声明：L15 `enum DS`；L584 `struct DSRevealModifier`；L639 `struct DSSkeletonPulseModifier`；L657 `class DSRevealMemo`；L673 `extension View`；L718 `struct DSGlassModifier`；L773 `extension View`

### `ios/ios-shell/Storage/DetailCache.swift`

- 行数：463；字节：21885
- 顶格声明：L14 `struct DetailCache`

### `ios/ios-shell/Storage/DiskCache.swift`

- 行数：107；字节：4550
- 顶格声明：L10 `struct CacheEnvelope`；L17 `enum DiskCache`

### `ios/ios-shell/Storage/DownloadResumeStore.swift`

- 行数：88；字节：3714
- 顶格声明：L11 `enum DownloadResumeStore`

### `ios/ios-shell/Storage/EmojiMap.swift`

- 行数：192；字节：7755
- 顶格声明：L12 `enum EmojiMap`

### `ios/ios-shell/Storage/FavCoverFix.swift`

- 行数：312；字节：16077
- 顶格声明：L3 `extension Notification.Name`；L15 `enum FavCoverFix`

### `ios/ios-shell/Storage/HotLibraryStore.swift`

- 行数：113；字节：5345
- 顶格声明：L9 `struct HotLibrarySnapshot`；L50 `enum HotLibraryStore`

### `ios/ios-shell/Storage/IRStore.swift`

- 行数：32；字节：1309
- 顶格声明：L6 `enum IRStore`

### `ios/ios-shell/Storage/Layout.swift`

- 行数：250；字节：12779
- 顶格声明：L11 `enum Layout`；L164 `enum AppTheme`；L229 `class ThemeStore`；L246 `enum Theme`

### `ios/ios-shell/Storage/LibraryDB.swift`

- 行数：377；字节：16583
- 顶格声明：L22 `enum LibraryDB`；L330 `enum LibraryDBError`；L342 `enum StorageFlags`；L358 `enum LibraryDBWriter`

### `ios/ios-shell/Storage/LocalStore.swift`

- 行数：1884；字节：86617
- 顶格声明：L8 `struct BookKey`；L33 `enum PlayMode`；L62 `enum LocalStore`

### `ios/ios-shell/Storage/LoginEndpoints.swift`

- 行数：52；字节：2523
- 顶格声明：L15 `enum LoginEndpoints`

### `ios/ios-shell/Storage/ProMotionSupport.swift`

- 行数：51；字节：2507
- 顶格声明：L17 `enum ProMotionSupport`；L45 `extension View`

### `ios/ios-shell/Storage/RecommendPrefs.swift`

- 行数：161；字节：8151
- 顶格声明：L3 `extension Notification.Name`；L23 `enum RecommendPrefs`

### `ios/ios-shell/Storage/SourceSettings.swift`

- 行数：238；字节：12655
- 顶格声明：L14 `enum SourceSettings`；L214 `struct AudioQualityOption`

### `ios/ios-shell/Storage/SourceSpeed.swift`

- 行数：146；字节：5735
- 顶格声明：L6 `enum SourceSpeed`

### `ios/ios-shell/Storage/TabRouter.swift`

- 行数：14；字节：734
- 顶格声明：L6 `enum TabRouter`

### `ios/ios-shell/Storage/XmlyDSP.swift`

- 行数：42；字节：1634
- 顶格声明：L5 `enum XmlyDSP`


## Views

### `ios/ios-shell/Views/AlbumReviewsView.swift`

- 行数：528；字节：20390
- 顶格声明：L10 `struct AlbumReviewsView`；L261 `struct ReviewRow`；L327 `struct StarRow`；L343 `struct ReviewAvatar`；L374 `struct TagFlow`；L410 `enum ReviewFormat`；L435 `class AlbumReviewsModel`

### `ios/ios-shell/Views/AlbumView.swift`

- 行数：2065；字节：118482
- 顶格声明：L7 `struct AlbumView`；L2053 `struct CardZoomTransition`

### `ios/ios-shell/Views/AnchorProfilePage.swift`

- 行数：428；字节：16567
- 顶格声明：L13 `struct AnchorProfileInfo`；L23 `struct AnchorTrackItem`；L31 `enum AnchorTab`；L40 `class AnchorProfileModel`；L174 `extension AnchorProfilePage`；L184 `struct AnchorProfilePage`

### `ios/ios-shell/Views/BackupView.swift`

- 行数：230；字节：10242
- 顶格声明：L5 `struct BackupView`；L208 `struct BackupAlert`；L215 `struct BackupDocument`

### `ios/ios-shell/Views/BookmarksView.swift`

- 行数：276；字节：12255
- 顶格声明：L20 `struct BookmarksView`；L240 `struct NoteEditor`

### `ios/ios-shell/Views/BottomDock.swift`

- 行数：1114；字节：67846
- 顶格声明：L19 `enum BottomBarStyle`；L59 `struct BottomDock`；L1051 `class CoverRotationClock`；L1099 `struct DockGlassStyle`

### `ios/ios-shell/Views/BrowseView.swift`

- 行数：1361；字节：69299
- 顶格声明：L14 `struct CategoryView`；L39 `enum HotLibraryBuildGate`；L44 `struct CategoryPage`；L1252 `extension SharedBridge.BookCard`；L1262 `struct BookRow`；L1294 `struct EpisodeListView`

### `ios/ios-shell/Views/CategoryBanner.swift`

- 行数：144；字节：6071
- 顶格声明：L14 `struct CategoryBannerItem`；L23 `struct CategoryBannerView`

### `ios/ios-shell/Views/CategoryBrowse.swift`

- 行数：1032；字节：48202
- 顶格声明：L5 `enum KeywordPresets`；L15 `enum CategoryBrowseMode`；L29 `enum CategoryFilterSort`；L47 `enum CategorySearchSort`；L81 `enum BrowseMode`；L91 `enum BrowseInbox`；L96 `struct SiteCategory`；L115 `class CategoryModel`

### `ios/ios-shell/Views/CategoryTiles.swift`

- 行数：438；字节：21114
- 顶格声明：L4 `struct CategoryTile`；L59 `struct CategoryTileGrid`；L106 `struct TilePressStyle`；L123 `struct CategoryTileCell`；L303 `struct GridPosterCard`；L425 `struct CardTransitionSource`

### `ios/ios-shell/Views/CoverImage.swift`

- 行数：206；字节：9933
- 顶格声明：L15 `struct CoverImage`；L73 `class CoverLoader`；L130 `class CoverPrefetcher`

### `ios/ios-shell/Views/DSErrorShake.swift`

- 行数：130；字节：6030
- 顶格声明：L13 `enum DSErrorShake`；L35 `struct DSErrorShakeModifier`；L73 `struct DSErrorShell`；L114 `extension View`

### `ios/ios-shell/Views/DiscoverFeed.swift`

- 行数：347；字节：19327
- 顶格声明：L24 `enum DiscoverFallback`；L330 `enum CountFmt`

### `ios/ios-shell/Views/DownloadView.swift`

- 行数：1394；字节：66264
- 顶格声明：L8 `enum DownloadQuality`；L55 `enum DownloadMode`；L95 `class DownloadSession`；L166 `class DownloadManager`；L866 `struct ExportItem`；L872 `struct DownloadView`；L1006 `struct BookDownloadCard`；L1057 `struct DownloadBookView`；L1263 `struct DownloadRow`

### `ios/ios-shell/Views/EmojiText.swift`

- 行数：110；字节：4608
- 顶格声明：L15 `struct EmojiText`

### `ios/ios-shell/Views/FollowedAnchorsView.swift`

- 行数：136；字节：6632
- 顶格声明：L14 `struct FollowedAnchorsView`

### `ios/ios-shell/Views/HomeSections.swift`

- 行数：1129；字节：58417
- 顶格声明：L6 `struct HomeSection`；L29 `enum HomeBookKey`；L44 `enum DSCrossfade`；L90 `enum HomeSnapshot`；L154 `class HomeSectionsModel`；L779 `struct SectionPosterCard`；L819 `struct PlayCountCapsule`；L839 `enum TasteKey`；L912 `enum GuessRank`；L1061 `enum GuessReason`

### `ios/ios-shell/Views/HomeView.swift`

- 行数：567；字节：29735
- 顶格声明：L8 `struct HomeView`；L561 `struct HomeSectionRow`

### `ios/ios-shell/Views/HqBooksView.swift`

- 行数：217；字节：8832
- 顶格声明：L5 `struct HqBook`；L36 `enum HqBooksStore`；L82 `struct HqBooksView`；L140 `struct HqRow`；L180 `struct HqEntryBanner`

### `ios/ios-shell/Views/LicensesView.swift`

- 行数：99；字节：4339
- 顶格声明：L7 `struct LicensesView`

### `ios/ios-shell/Views/LiquidGlass.swift`

- 行数：165；字节：7814
- 顶格声明：L15 `extension View`；L46 `struct LiquidGlassDispatch`；L100 `enum GlassPathLog`；L112 `struct LiquidGlassModifier`

### `ios/ios-shell/Views/LiquidGlassNative.swift`

- 行数：101；字节：4318
- 顶格声明：L24 `enum LiquidGlassNative`

### `ios/ios-shell/Views/MineView.swift`

- 行数：748；字节：35441
- 顶格声明：L10 `struct MineView`；L593 `struct LogViewerPage`；L657 `struct ShareSheet`；L667 `struct ListeningStatsPage`

### `ios/ios-shell/Views/MiniBarSpacer.swift`

- 行数：109；字节：5610
- 顶格声明：L18 `struct MiniBarSpacer`；L79 `extension MiniBarSpacer`；L95 `struct MiniBarSpacerModifier`

### `ios/ios-shell/Views/MiniPlayerBar.swift`

- 行数：317；字节：16597
- 顶格声明：L20 `struct MiniPlayerBar`；L267 `struct MiniBarLog`；L278 `enum PlayerFlipSlot`；L289 `enum PlayerFlipAnchor`；L302 `struct FlipAnchorReader`

### `ios/ios-shell/Views/MultiSourceSearch.swift`

- 行数：517；字节：24978
- 顶格声明：L5 `enum SourceStyle`；L44 `class MultiSourceSearch`；L481 `struct SourceCapsule`；L500 `struct GlassButtonStyle`

### `ios/ios-shell/Views/NativeGlassBackground.swift`

- 行数：60；字节：2394
- 顶格声明：L12 `struct NativeGlassBackground`

### `ios/ios-shell/Views/PlayQueueSheet.swift`

- 行数：556；字节：28952
- 顶格声明：L14 `enum PanelRow`；L43 `struct PanelCard`；L73 `struct PanelSwipeRow`；L233 `struct PanelEmptyState`；L276 `struct PlayQueueSheet`

### `ios/ios-shell/Views/PlayerView.swift`

- 行数：3206；字节：159958
- 顶格声明：L4 `struct PlayerView`；L2527 `struct ImmersivePosterBackground`；L2557 `struct PlayerPosterImage`；L2579 `struct ChapterSheet`；L2830 `struct SheetContainer`；L2847 `struct SheetTitle`；L2871 `struct DSButtonLoadingKey`；L2872 `struct DSButtonFocusedKey`；L2874 `extension EnvironmentValues`；L2885 `extension View`；L2896 `struct SheetPrimaryButtonStyle`；L2903 `struct SheetPrimaryChrome`；L2949 `struct SheetSecondaryButtonStyle`；L2955 `struct SheetSecondaryChrome`；L2992 `struct SkipRowView`；L3089 `struct FlipFrameKey`；L3098 `struct FlipFrameReader`；L3116 `struct FlipInModifier`；L3151 `struct PlayerPressButtonStyle`；L3157 `struct PlayerPressChrome`；L3198 `extension View`

### `ios/ios-shell/Views/RankBoardView.swift`

- 行数：15；字节：572
- 顶格声明：L7 `struct RankBoardView`

### `ios/ios-shell/Views/RankListView.swift`

- 行数：399；字节：16539
- 顶格声明：L6 `struct RankGroupItem`；L14 `struct RankAlbumPage`；L21 `class RankListModel`；L143 `struct RankListView`；L382 `enum RankCrossfade`

### `ios/ios-shell/Views/RecommendPrefsView.swift`

- 行数：176；字节：7441
- 顶格声明：L11 `struct RecommendPrefsView`

### `ios/ios-shell/Views/SettingsView.swift`

- 行数：114；字节：4789
- 顶格声明：L9 `enum DeviceInfo`；L70 `struct SurfaceEmptyState`；L94 `extension Notification.Name`；L107 `extension Bundle`

### `ios/ios-shell/Views/ShelfView.swift`

- 行数：825；字节：40858
- 顶格声明：L7 `struct ShelfView`；L702 `struct FlowChips`；L751 `struct PosterThumb`；L808 `extension Notification.Name`；L819 `enum ShelfSearchInbox`

### `ios/ios-shell/Views/SourcesView.swift`

- 行数：537；字节：23996
- 顶格声明：L7 `struct SourcesView`

### `ios/ios-shell/Views/TagStore.swift`

- 行数：360；字节：17198
- 顶格声明：L6 `struct TaggedBook`；L37 `extension Notification.Name`；L41 `enum TagStore`；L186 `enum TasteCore`；L239 `struct MoodSection`；L327 `struct MoodCard`

### `ios/ios-shell/Views/TrackCommentsPanel.swift`

- 行数：330；字节：12037
- 顶格声明：L7 `struct TrackCommentsPanel`；L152 `struct CommentRow`；L202 `struct CommentAvatar`；L232 `enum CommentFormat`；L253 `class TrackCommentsModel`

### `ios/ios-shell/Views/UndoBar.swift`

- 行数：330；字节：13706
- 顶格声明：L24 `struct UndoTask`；L44 `class UndoCenter`；L139 `struct UndoBar`；L236 `extension View`；L252 `struct HoldConfirmButton`

### `ios/ios-shell/Views/VipStatusProbe.swift`

- 行数：295；字节：13063
- 顶格声明：L8 `enum VipTier`；L27 `struct VipStatus`；L61 `class VipStatusProbe`；L219 `extension VipStatusProbe`；L239 `enum VipStatusStore`


## Shared

### `ios/ios-shell/Shared/SharedBridge.swift`

- 行数：1935；字节：102014
- 顶格声明：L20 `enum SharedBridge`


## Other

### `ios/ios-shell/ios_shellApp.swift`

- 行数：316；字节：18738
- 顶格声明：L5 `struct TingshuRootApp`；L68 `struct RootTabView`；L304 `struct MaybeHideTabBar`
