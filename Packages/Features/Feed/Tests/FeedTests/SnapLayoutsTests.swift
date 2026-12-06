import CoreModels
import CoreStorage
import DesignSystem
import EmoteKit
import LaunchArguments
import MediaCore
import MediaCoreFixtures
import PostGrid
import Testing
import ThreadKit
import UIKit
@testable import Feed
@testable import PostSurfaces
@testable import ThreadKit

/// **#2651's layout of the full-screen media page, the default** (the owner
/// validated it on the device, 2026-12-02); the classic screen stays behind
/// `-snap-layout-classic`.
///
/// ```
///   TOP     [‹] alone
///   COLUMN  (☆/↗) in one bubble, then ◉
///   PAGE    (◉) name (Follow) over the caption, the strip edge to edge
///   FOOTER  [( 💬 Add a comment… )][❤️ 😆 🔥 … the emotes, counts under]
/// ```
///
/// No balance in the bars (it heads the heart's stake menu), no emote wheel,
/// one comment surface above the author line (#2759), no like pill (the ❤️
/// is the like). A text page,
/// and the classic layout, keep everything as it was (the other suites hold
/// them).
@MainActor
struct SnapLayoutsTests {
    static let frame = CGRect(x: 0, y: 0, width: 390, height: 844)
    static let heart = SnapFooterEmoteStrip.heartID

    // MARK: - Fixtures

    private struct Screen {
        let feed: SnapFeedViewController
        let graph: LayoutsFollowGraph
        let window: UIWindow?
    }

    /// `wholePage`: the picture under the bar, as before #2748 made the
    /// picture area the default (`SnapMediaArea`).
    private static func screen(
        _ layout: SnapPageLayout? = nil, onScreen: Bool = false, wholePage: Bool = false
    ) -> Screen {
        let graph = LayoutsFollowGraph()
        let feed = SnapFeedViewController(
            viewModel: FeedViewModel(repository: LayoutsProvider(),
                                     unavailablePosts: UnavailablePosts(viewerEvents: ViewerEvents())),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            reporting: LayoutsReporter(),
            socialGraph: graph,
            followRelations: graph,
            bookmarks: PostBookmarkStore(scope: StorageScope()),
            savedSounds: SavedSoundStore(scope: StorageScope()),
            viewer: { ProfileID("me") }
        )
        if let layout { feed.layout = layout }
        if wholePage { feed.mediaAboveBar = false }
        let nav = UINavigationController(rootViewController: UIViewController())
        nav.pushViewController(feed, animated: false)
        var window: UIWindow?
        if onScreen {
            let made = UIWindow(frame: frame)
            made.rootViewController = nav
            made.isHidden = false
            made.layoutIfNeeded()
            window = made
        }
        feed.loadViewIfNeeded()
        feed.view.frame = frame
        return Screen(feed: feed, graph: graph, window: window)
    }

    private static func model(
        id: String = "p1", authorID: String = "tessa", comments: Int64? = 0, likes: Int64 = 0, media: Bool = true
    ) -> FeedItemDisplayModel {
        FeedItemDisplayModel(
            id: PostID(id), authorID: ProfileID(authorID), authorName: "Tessa Lima",
            metaText: "@\(authorID) · 2h", avatarURL: nil, caption: "c",
            mediaURL: media ? URL(string: "https://example.test/\(id).mp4") : nil, mediaKind: .video,
            thumbnailURL: nil, audioText: nil, likeCount: likes,
            cardMetrics: PostCardMetrics(reactions: 3, comments: comments), authorHandle: authorID
        )
    }

    /// The page settled: the bars as the screen draws them for it.
    private static func settle(_ feed: SnapFeedViewController, on models: [FeedItemDisplayModel]) {
        feed.seedProjection(models)
        feed.settledPageChrome.updateBarChrome(at: 0)
    }

    private static func streams(_ texts: [String]) -> FeedViewModel.CommentStreams {
        FeedViewModel.CommentStreams(
            reactions: texts.enumerated().map { TickerCommentModel(id: "c\($0.offset)", text: $0.element) },
            subtitles: [], commentCount: texts.count
        )
    }

    private static func toolbarIDs(_ feed: SnapFeedViewController) -> [String] {
        (feed.toolbarItems ?? []).compactMap(\.identifier)
    }

    private static func chrome(_ layout: SnapPageLayout, media: Bool = true) -> SnapChromeView {
        let chrome = SnapChromeView(frame: frame)
        chrome.setFixedInsets(UIEdgeInsets(top: 103, left: 0, bottom: 83, right: 0))
        chrome.actionColumn.setLayout(layout)
        chrome.commentSurfaces.setOnePerPage(layout.hasPageFooter, above: nil)
        chrome.configure(with: model(media: media))
        chrome.setSoundFace(SnapSoundFace(coverURL: nil, isAvailable: true))
        chrome.setSlotSharesPost(media, holdArmsShare: media)
        chrome.layoutIfNeeded()
        return chrome
    }

    /// A media page's chrome as the screen lays it out, its footer in place.
    private static func page(
        _ feed: SnapFeedViewController, _ model: FeedItemDisplayModel = model()
    ) throws -> (SnapChromeView, SnapPageFooterView) {
        let chrome = Self.chrome(feed.layout, media: model.mediaURL != nil)
        feed.applyColumnLayout(to: chrome, for: model)
        chrome.layoutIfNeeded()
        return (chrome, try #require(SnapPageFooter.installed(in: chrome)))
    }

    // MARK: - The default and the classic switch

    /// The layout is the default: no flag asks for it, the classic one is
    /// the dashboard's only switch, and v2 and the earlier variants are gone.
    @Test func theLayoutIsTheDefaultAndClassicIsTheOnlySwitch() {
        let arguments = DebugFlags.all.map(\.argument)
        #expect(arguments.contains("-snap-layout-classic"))
        #expect(DebugFlags.all.first { $0.argument == "-snap-layout-classic" }?.title == "Snap: classic layout")
        for gone in ["-snap-layout-v2", "-snap-layout-1", "-snap-layout-1-emotes"] {
            #expect(!arguments.contains(gone), "\(gone) is still a flag")
        }
        #expect(!DebugFlags.isOn("-snap-layout-classic", arguments: [], defaults: Self.emptyDefaults()))
        #expect(DebugFlags.isOn("-snap-layout-classic", arguments: ["app", "-snap-layout-classic"],
                                defaults: Self.emptyDefaults()))
        #expect(Self.screen().feed.layout == SnapPageLayout.fromFlags())
        #expect(SnapPageLayout.authorOnTop.hasPageFooter && !SnapPageLayout.classic.hasPageFooter)
    }

    /// The classic switch gives the screen before #2651: the pill in the
    /// toolbar, the wheel and the like pill in the column, no footer.
    @Test func theClassicSwitchGivesTheClassicScreen() throws {
        let feed = Self.screen(.classic).feed
        Self.settle(feed, on: [Self.model()])
        #expect((feed.toolbarItems ?? []).first?.customView is SnapAuthorIdentityView)
        #expect(!feed.layoutBars.wearsLayout)
        let chrome = Self.chrome(.classic)
        feed.applyColumnLayout(to: chrome, for: Self.model())
        #expect(SnapPageFooter.installed(in: chrome) == nil, "the classic page got the footer")
        #expect(chrome.debugWheelInstalled)
        #expect(!chrome.boostButton.isHidden, "the classic page lost its like pill")
    }

    private static func emptyDefaults() -> UserDefaults {
        let name = "SnapLayoutsTests.\(UUID().uuidString)"
        let store = UserDefaults(suiteName: name) ?? .standard
        store.removePersistentDomain(forName: name)
        return store
    }

    // MARK: - The column

    /// ☆ over Share as ONE bubble — one shape of two slots, ☆ right on
    /// Share's frame — then ◉, the sound, below; no like pill (the ❤️ is the
    /// footer's) and no emote wheel.
    @Test func theColumnIsSaveOverShareThenTheSound() throws {
        let feed = Self.screen().feed
        let (chrome, footer) = try Self.page(feed)
        typealias Item = SnapChromeActionColumn.ColumnItem
        #expect(chrome.debugColumnItems == [[Item.save, Item.share], [Item.sound]])
        #expect(chrome.boostButton.isHidden, "the like pill stayed in the column")
        #expect(!chrome.debugWheelInstalled, "the emote wheel is still in the column")
        #expect(!chrome.debugSoundBubble.sharesPost, "◉ wears Share")
        #expect(chrome.actionColumn.shareBubble.sharesPost)
        let frames = chrome.debugColumnFrames
        let save = try #require(frames[Item.save])
        let share = try #require(frames[Item.share])
        let sound = try #require(frames[Item.sound])
        #expect(abs(save.maxY - share.minY) < 0.5, "☆ and ↗ are not one bubble: \(save) over \(share)")
        #expect(share.maxY < sound.minY, "◉ is not below Share")
        #expect(abs(share.width - sound.width) < 0.5 && abs(share.midX - sound.midX) < 0.5, "◉ is off the column")
        let roots = chrome.actionColumn.layoutInteractionRoots
        for view in [chrome.actionColumn.saveBubble, chrome.actionColumn.shareBubble, chrome.actionColumn.authorLine,
                     footer.emoteStrip, footer.commentInput] as [UIView] {
            #expect(roots.contains(view), "the cell's play/pause takes \(type(of: view))'s taps")
        }
    }

    /// Classic, and a text page under any layout: the column as it was.
    @Test func theClassicColumnAndATextPagesKeepTheWheel() {
        let classic = Self.chrome(.classic)
        #expect(classic.debugWheelInstalled)
        #expect(classic.actionColumn.shownLayout == .classic)
        #expect(classic.actionColumn.layoutInteractionRoots.isEmpty)
        let text = Self.chrome(.authorOnTop, media: false)
        #expect(text.actionColumn.shownLayout == .classic, "a text page took the layout")
        #expect(text.actionColumn.saveBubble.isHidden)
    }

    // MARK: - The bars, the danmaku, the band

    /// The toolbar has no items over a media page (#2667: not even an
    /// invisible one); the top bar's trailing end empty: no pill, no balance.
    @Test func theToolbarHasNoItems() {
        let feed = Self.screen().feed
        Self.settle(feed, on: [Self.model()])
        #expect(Self.toolbarIDs(feed).isEmpty, "the toolbar holds \(Self.toolbarIDs(feed))")
        #expect(feed.ownTrailingBarItems.isEmpty, "the top bar's trailing end holds \(feed.ownTrailingBarItems)")
        #expect(feed.walletBadgeItem == nil)
    }

    // MARK: - The bar only with items (#2667)

    /// A media page arriving leaves the stack's bar hidden — even one another
    /// screen left up — so a profile popped off it takes its bar with it; a
    /// text page has no bar either: its composer is the bottom bar (#2704).
    @Test func noPageShowsTheStacksBar() throws {
        let media = Self.screen(onScreen: true)
        let mediaStack = try #require(media.feed.navigationController)
        Self.settle(media.feed, on: [Self.model()])
        media.feed.toolbarComposer.presentToolbar()
        #expect(mediaStack.isToolbarHidden, "the media page shows an empty bar")
        mediaStack.setToolbarHidden(false, animated: false)
        media.feed.toolbarComposer.presentToolbar()
        #expect(mediaStack.isToolbarHidden, "the media page re-showed a bar left up over it")

        let text = Self.screen(onScreen: true)
        let textStack = try #require(text.feed.navigationController)
        Self.settle(text.feed, on: [Self.model(media: false)])
        text.feed.toolbarComposer.presentToolbar()
        #expect(textStack.isToolbarHidden, "the text page shows a bar")
        #expect(Self.toolbarIDs(text.feed).isEmpty, "the text page has toolbar items")
        withExtendedLifetime((media.window, text.window)) {}
    }

    /// Paging from a text page to a media page and back: the stack's bar
    /// never shows (#2704), and each page finds its bottom safe area where it
    /// left it — the media page holds the bar's zone itself
    /// (`SnapToolbarZone`), so the caption, the strip and the column stay put.
    @Test func eachPagesBottomSafeAreaHoldsAcrossAPageChange() throws {
        let zone = SnapToolbarZone.height
        defer { SnapToolbarZone.height = zone }
        let screen = Self.screen(onScreen: true)
        let feed = screen.feed
        let stack = try #require(feed.navigationController)
        let text = Self.model(id: "t", media: false)
        let media = Self.model(id: "m")
        feed.seedProjection([text, media])
        feed.settledPageChrome.updateBarChrome(at: 0)
        feed.toolbarComposer.presentToolbar()
        stack.view.layoutIfNeeded()
        let textBottom = feed.view.safeAreaInsets.bottom
        #expect(stack.isToolbarHidden, "the text page shows the stack's bar")

        feed.settledPageChrome.updateBarChrome(at: 1)
        stack.view.layoutIfNeeded()
        let mediaBottom = feed.view.safeAreaInsets.bottom
        #expect(stack.isToolbarHidden, "the media page shows the stack's bar")

        feed.settledPageChrome.updateBarChrome(at: 0)
        stack.view.layoutIfNeeded()
        #expect(stack.isToolbarHidden)
        #expect(feed.view.safeAreaInsets.bottom == textBottom, "the text page's bottom moved")

        feed.settledPageChrome.updateBarChrome(at: 1)
        stack.view.layoutIfNeeded()
        #expect(feed.view.safeAreaInsets.bottom == mediaBottom, "the media page's bottom moved")
        withExtendedLifetime(screen.window) {}
    }

    /// The zone's rule: the page adds only what UIKit leaves out.
    @Test func theZoneAddsOnlyWhatTheBarDoesNotGive() {
        let rule = SnapToolbarZone.extraInset
        #expect(rule(true, 34, 34, 49) == 49, "the bar down: the zone")
        #expect(rule(true, 83, 34, 49) == 0, "the bar up: nothing")
        #expect(rule(false, 34, 34, 49) == 0, "a text page reserves nothing")
        #expect(rule(true, 0, 0, 49) == 49, "no home indicator")
    }

    /// A text page's author is in its post's card (#2704): not in the top
    /// bar, and no toolbar to hold a pill.
    @Test func aTextPagesAuthorIsInItsCardNotTheBars() {
        let feed = Self.screen().feed
        Self.settle(feed, on: [Self.model(media: false)])
        #expect(!feed.ownTrailingBarItems.contains { $0.customView is SnapAuthorIdentityView })
        #expect(!(feed.toolbarItems ?? []).contains { $0.customView is SnapAuthorIdentityView })
    }

    /// One comment surface above the author line (#2759): the band for
    /// these reactions, seated on the line; the footer keeps its field and
    /// strip alone; the classic page keeps its band (#2339).
    @Test func oneCommentSurfaceSitsAboveTheAuthorLine() throws {
        let feed = Self.screen().feed
        let (chrome, footer) = try Self.page(feed, Self.model(comments: 12))
        chrome.updateCommentStreams(Self.streams(["so good", "GG"]))
        chrome.layoutIfNeeded()
        #expect(chrome.commentSurfaces.shown == .band && !chrome.debugCommentTicker.isHidden)
        #expect(chrome.subtitleView.isHidden, "the stream shows beside the band")
        let line = chrome.actionColumn.authorLine
        #expect(abs(chrome.debugCommentTicker.frame.maxY - (line.frame.minY - Spacing.md)) < 0.5)
        #expect(Set(footer.subviews.map { ObjectIdentifier($0) })
                == [ObjectIdentifier(footer.emoteStrip), ObjectIdentifier(footer.commentInput)],
                "the footer holds more than the field and the strip")
        let classic = Self.chrome(.classic)
        classic.updateCommentStreams(Self.streams(["so good", "GG"]))
        #expect(classic.debugCommentTicker.reservesBand, "classic lost its band")
    }

    /// The band over a picture that runs under the bar (`wholePage`): from
    /// the strip's top to the bottom, over the scrim, every row composing to
    /// `target`; a text page and the classic page have none. The picture
    /// area's solid band, the default since #2748, is `SnapMediaAreaTests`'.
    @Test func mediaPagesSitTheFooterOnAnEvenDarkBand() throws {
        let feed = Self.screen(wholePage: true).feed
        func ground(_ chrome: SnapChromeView) -> SnapBarGround.GroundView? {
            chrome.subviews.compactMap { $0 as? SnapBarGround.GroundView }.first
        }
        let (media, _) = try Self.page(feed)
        let band = try #require(ground(media))
        #expect(!band.isHidden)
        let order = media.subviews
        let scrim = order.firstIndex(of: media.scrimClip) ?? -2
        #expect(order.firstIndex(of: band) == scrim + 1, "not over the scrim")
        #expect(abs(band.frame.minY - media.mediaPageBar.frame.minY) < 0.5, "the band does not start at the strip")
        #expect(abs(band.frame.maxY - media.bounds.maxY) < 0.5, "the band stops short of the bottom")
        let rows = Array(stride(from: CGFloat(0), through: band.bounds.height, by: 4))
        let composites = rows.map { 1 - (1 - band.scrimAlpha(atBandY: $0)) * (1 - band.bandAlpha(atBandY: $0)) }
        #expect(composites.allSatisfy { abs($0 - SnapBarGround.target) < 0.001 }, "uneven: \(composites)")
        feed.applyColumnLayout(to: media, for: Self.model(media: false))
        #expect(band.isHidden, "a text page kept the band")
        let classicFeed = Self.screen(.classic).feed
        let classic = Self.chrome(.classic)
        classicFeed.applyColumnLayout(to: classic, for: Self.model())
        #expect(ground(classic) == nil, "classic got the band")
    }

    /// The page strip runs edge to edge on these pages; the classic page and
    /// a text page keep it inside the content's insets.
    @Test func thePageStripRunsEdgeToEdge() throws {
        let feed = Self.screen().feed
        let (chrome, footer) = try Self.page(feed)
        #expect(footer.hasFullWidthStrip)
        #expect(abs(chrome.mediaPageBar.frame.minX) < 0.5 && abs(chrome.mediaPageBar.frame.maxX - Self.frame.width) < 0.5,
                "the strip is not edge to edge: \(chrome.mediaPageBar.frame)")
        feed.applyColumnLayout(to: chrome, for: Self.model(media: false))
        chrome.layoutIfNeeded()
        #expect(!footer.hasFullWidthStrip, "a text page kept the edge-to-edge strip")
        let classic = Self.chrome(.classic)
        #expect(abs(classic.mediaPageBar.frame.minX - classic.captionLabel.frame.minX) < 0.5)
    }

    // MARK: - The side list's reveal

    /// The foot fades and the strip narrows with the side list's progress:
    /// 1 − smoothstep(0, 0.35), back the same way; open, it takes no touches.
    @Test func theFootFadesWithTheSideListsReveal() throws {
        #expect(SnapFooterReveal.amount(0) == 0)
        #expect(abs(SnapFooterReveal.amount(0.175) - 0.5) < 0.001)
        #expect(SnapFooterReveal.amount(0.35) == 1 && SnapFooterReveal.amount(1) == 1)
        let feed = Self.screen().feed
        let (chrome, footer) = try Self.page(feed)
        let ground = try #require(chrome.subviews.compactMap { $0 as? SnapBarGround.GroundView }.first)
        SnapFooterReveal.apply(0.175, to: chrome)
        #expect(abs(footer.alpha - 0.5) < 0.001 && abs(ground.alpha - 0.5) < 0.001)
        #expect(abs(footer.stripInset - 8) < 0.001 && footer.isUserInteractionEnabled)
        chrome.layoutIfNeeded()
        #expect(abs(chrome.mediaPageBar.frame.minX - 8) < 0.5, "the strip did not narrow: \(chrome.mediaPageBar.frame)")
        SnapFooterReveal.apply(1, to: chrome)
        #expect(footer.alpha == 0 && footer.stripInset == SnapFooterReveal.narrowInset)
        #expect(!footer.isUserInteractionEnabled, "the hidden foot takes touches")
        SnapFooterReveal.apply(0, to: chrome)
        #expect(footer.alpha == 1 && ground.alpha == 1 && footer.stripInset == 0 && footer.isUserInteractionEnabled)
        // A settle replays the mapping on its timing: early on open, late on close.
        let open = try #require(SnapFooterReveal.timing(from: 0, to: 1))
        #expect(open.start == 0 && open.end < 0.2)
        let close = try #require(SnapFooterReveal.timing(from: 1, to: 0))
        #expect(close.start > 0.2 && close.end == 1)
        #expect(SnapFooterReveal.timing(from: 0.5, to: 1) == nil, "a move past the range animated the foot")
    }

    // MARK: - The field

    /// Its width follows the strip's offset: the rest width, less the
    /// distance slid, down to a circle; pulled past the start (the rubber
    /// band), wider with no limit (#2665).
    @Test func theFieldsWidthFollowsTheOffset() {
        let rest: CGFloat = 176
        #expect(SnapFooterCommentInput.width(expanded: rest, offset: 0) == rest)
        #expect(SnapFooterCommentInput.width(expanded: rest, offset: 60) == rest - 60)
        #expect(SnapFooterCommentInput.width(expanded: rest, offset: 500) == SnapFooterCommentInput.height)
        #expect(SnapFooterCommentInput.width(expanded: rest, offset: -30) == rest + 30, "the overscroll left it behind")
        #expect(SnapFooterCommentInput.width(expanded: rest, offset: -400) == rest + 400, "the overscroll is clamped")
    }

    /// Pulled past its start, the strip drags the field's trailing end with
    /// its first emote, the gap kept; the field's 💬 and words stay where
    /// they rest, left-aligned and whole (#2665).
    @Test func theFieldFollowsTheStripsOverscroll() throws {
        let feed = Self.screen().feed
        let (_, footer) = try Self.page(feed)
        let input = footer.commentInput
        let strip = footer.emoteStrip
        let restContent = input.content.frame
        for offset in [CGFloat(-12), -60, -140, 0] {
            strip.contentOffset = CGPoint(x: offset, y: 0)
            let emote = try #require(strip.debugEmoteFrame(0))
            let emoteX = strip.convert(emote, to: footer).minX
            #expect(input.frame.width == input.expandedWidth - offset, "width \(input.frame.width) at \(offset)")
            #expect(abs(emoteX - input.frame.maxX - SnapFooterEmoteStrip.iconGap) < 0.5, "unglued at \(offset)")
            #expect(input.content.frame == restContent, "the words moved or stretched at \(offset)")
            #expect(input.content.wordsAlpha == 1)
        }
        // ⚠️ A pull survives the footer's layout (the field's own frame
        // change lays it out every frame): a scroll view's frame setter put
        // the offset back to 0, and the pull stopped at ~10 pt.
        strip.contentOffset = CGPoint(x: -220, y: 0)
        footer.setNeedsLayout()
        footer.layoutIfNeeded()
        #expect(strip.contentOffset.x == -220, "the footer's layout cut the pull")
        #expect(input.frame.width == input.expandedWidth + 220)
    }

    /// At rest the field is 45 % wide on the caption's edge, the strip's
    /// content 16 pt after it; slid, it narrows in lockstep and stays put,
    /// the strip's fade on its trailing edge; slid back, it widens again.
    @Test func theFieldIsStickyAndFollowsTheStripInLockstep() throws {
        let feed = Self.screen().feed
        let (chrome, footer) = try Self.page(feed)
        let input = footer.commentInput
        let strip = footer.emoteStrip
        let leading = chrome.captionLabel.convert(chrome.captionLabel.bounds, to: footer).minX
        let rest = (footer.bounds.width * SnapFooterCommentInput.expandedShare).rounded()
        #expect(input.frame.minX == leading && input.frame.width == rest)
        #expect(input.frame.height == SnapFooterCommentInput.height)
        #expect(strip.leadingInset == leading + rest + SnapFooterEmoteStrip.iconGap)
        #expect(abs(input.frame.midY - footer.rowCenterY) < 1 && abs(strip.frame.midY - footer.rowCenterY) < 1)
        for (offset, width) in [(CGFloat(50), rest - 50), (400, SnapFooterCommentInput.height), (20, rest - 20), (0, rest)] {
            strip.contentOffset = CGPoint(x: offset, y: 0)
            #expect(input.frame.minX == leading, "the field moved at \(offset)")
            #expect(input.frame.width == width, "width \(input.frame.width) at \(offset)")
        }
        #expect(input.content.wordsAlpha == 1)
        strip.contentOffset = CGPoint(x: 400, y: 0)
        #expect(input.content.wordsAlpha == 0, "the words stayed in the circle")
        #expect(input.backgroundColor == SnapFooterCommentInput.fill, "the field lost its own capsule")
    }

    /// A drag never leaves the field half open: a fling by its direction,
    /// a slow release to the nearer state; past the collapse, free.
    @Test func aDragNeverRestsWithTheFieldHalfOpen() {
        let collapse: CGFloat = 136
        #expect(SnapFooterEmoteStrip.snapTarget(target: 30, velocity: 0, collapse: collapse) == 0)
        #expect(SnapFooterEmoteStrip.snapTarget(target: 100, velocity: 0, collapse: collapse) == collapse)
        #expect(SnapFooterEmoteStrip.snapTarget(target: 30, velocity: 1, collapse: collapse) == collapse)
        #expect(SnapFooterEmoteStrip.snapTarget(target: 100, velocity: -1, collapse: collapse) == 0)
        #expect(SnapFooterEmoteStrip.snapTarget(target: 200, velocity: 0, collapse: collapse) == nil)
        #expect(SnapFooterEmoteStrip.snapTarget(target: -10, velocity: 0, collapse: collapse) == nil)
        #expect(SnapFooterEmoteStrip.snapTarget(target: 0, velocity: 2, collapse: collapse) == nil)
    }

    /// A tap on the field opens the composer, open or collapsed.
    @Test func theFieldOpensTheComposerInBothStates() throws {
        let feed = Self.screen().feed
        let (_, footer) = try Self.page(feed)
        footer.commentInput.debugTap()
        footer.emoteStrip.contentOffset = CGPoint(x: 400, y: 0)
        #expect(footer.commentInput.frame.width == SnapFooterCommentInput.height)
        footer.commentInput.debugTap()
        let opening = SnapLayoutBars.CommentOpening(post: PostID("p1"), composing: true)
        #expect(feed.layoutBars.debugCommentOpenings == [opening, opening])
    }

    // MARK: - The emotes

    /// The wheel's reaction emotes, most counted first (stable: ties keep
    /// the wheel's order), the ❤️ counted by the post's real likes.
    @Test func theEmotesAreSortedByCountTheHeartByItsLikes() throws {
        let payload = SnapShortcutRailView.payload(for: PostID("p1"))
        try #require(payload.count >= 5)
        let counts = [payload[1].id: 5, payload[2].id: 5, payload[4].id: 9]
        let ordered = SnapFooterEmoteStrip.ordered(Array(payload.prefix(5))) { counts[$0.id] ?? 0 }
        #expect(ordered.map(\.id) == [payload[4], payload[1], payload[2], payload[0], payload[3]].map(\.id))
        #expect(payload.contains { $0.id == Self.heart }, "the wheel has no ❤️ to be the like")

        let feed = Self.screen().feed
        let (_, footer) = try Self.page(feed, Self.model(likes: 1_000_000))
        let strip = footer.emoteStrip
        #expect(strip.emotes.first?.id == Self.heart, "a million likes did not come first")
        #expect(Set(strip.emotes.map(\.id)) == Set(payload.map(\.id)), "an emote was added or lost")
        #expect(strip.debugCountText(for: Self.heart) == "1M")
        footer.setLikeCount(1_240_000)
        #expect(strip.debugCountText(for: Self.heart) == "1.2M", "the live count did not reach the heart")
        #expect(strip.emotes.first?.id == Self.heart, "a live count reordered the strip")
    }

    /// The counts: compact, the app's spelling, none at 0; stable per post
    /// (fake until the backend counts reactions), a mix of none and many.
    @Test func theCountsAreCompactAndHiddenAtZero() throws {
        let payload = SnapShortcutRailView.payload(for: PostID("p1"))
        let post = PostID("p1")
        let values = payload.map { FakeEmoteCounts.count(for: $0, on: post) }
        #expect(values == payload.map { FakeEmoteCounts.count(for: $0, on: post) }, "the fake counts moved")
        #expect(values.contains(0) && values.contains { $0 >= 1_000 }, "no mix: \(values)")
        let feed = Self.screen().feed
        let (_, footer) = try Self.page(feed, Self.model(likes: 0))
        let strip = footer.emoteStrip
        for emote in strip.emotes where emote.id != Self.heart {
            let value = FakeEmoteCounts.count(for: emote, on: post)
            #expect(strip.debugCountText(for: emote.id) == (value > 0 ? CountFormatter.compactString(for: value) : nil))
        }
        #expect(strip.debugCountText(for: Self.heart) == nil, "a 0 like count shows")
        #expect(strip.emotes.last.map { FakeEmoteCounts.count(for: $0, on: post) == 0 } ?? false,
                "the zeros are not at the end")
    }

    /// A reaction emote's tap reacts and counts +1 at once; the ❤️'s is the
    /// like pill's own tap (a like through the screen's stakes), never a
    /// reaction.
    @Test func aTapReactsAndTheHeartsTapLikes() throws {
        let feed = Self.screen().feed
        let (chrome, footer) = try Self.page(feed, Self.model(likes: 0))
        var spends: [WalletStakeSpend] = []
        chrome.onBoostRequested = { spends.append($0) }
        let strip = footer.emoteStrip
        let other = try #require(strip.emotes.firstIndex { $0.id != Self.heart })
        let before = FakeEmoteCounts.count(for: strip.emotes[other], on: PostID("p1"))
        strip.debugTap(other)
        #expect(feed.layoutBars.debugReactions == [strip.emotes[other].id])
        #expect(strip.debugCountText(for: strip.emotes[other].id) == CountFormatter.compactString(for: before + 1))
        let heart = try #require(strip.emotes.firstIndex { $0.id == Self.heart })
        strip.debugTap(heart)
        #expect(spends == [.likes(WalletStore.Policy.defaultStakeAmount)], "the heart did not like")
        #expect(feed.layoutBars.debugReactions.count == 1, "the heart reacted")
        #expect(strip.debugCountText(for: Self.heart) == "1")
        #expect(strip.icons[heart].accessibilityLabel == "Like")
    }

    /// The whole slot is the emote's tap (#2665): its count, its edge, the
    /// band's height — one pitch wide, so slots meet and never overlap; a tap
    /// anywhere in it pops the emote and counts +1. The ❤️'s slot is its
    /// stake-menu button whole, so its long press opens from the count too.
    @Test func anEmotesWholeSlotIsItsTap() throws {
        let feed = Self.screen().feed
        let (_, footer) = try Self.page(feed, Self.model(likes: 0))
        let strip = footer.emoteStrip
        let index = try #require(strip.emotes.firstIndex { $0.id != Self.heart })
        let id = strip.emotes[index].id
        let emote = try #require(strip.debugEmoteFrame(index))
        let slot = strip.icons[index].frame
        let pitch = SnapFooterEmoteStrip.iconSide + SnapFooterEmoteStrip.iconGap
        #expect(slot.width == pitch && slot.height == strip.bounds.height && abs(slot.midX - emote.midX) < 0.01)
        #expect(emote.width == SnapFooterEmoteStrip.iconSide, "the emote stretched with its slot")
        if strip.icons.indices.contains(index + 1) {
            #expect(strip.icons[index + 1].frame.minX == slot.maxX, "the slots overlap or leave a gap")
        }
        let before = FakeEmoteCounts.count(for: strip.emotes[index], on: PostID("p1"))
        let countCentre = CGPoint(
            x: emote.midX, y: emote.maxY + SnapFooterEmoteStrip.countGap + SnapFooterEmoteStrip.countHeight / 2
        )
        for (taps, point) in [(1, countCentre), (2, CGPoint(x: slot.minX + 1, y: slot.midY))] {
            let hit = try #require(strip.hitTest(point, with: nil))
            let chain = sequence(first: hit, next: { $0.superview })
            let button = try #require(chain.first { $0 is UIButton } as? UIButton)
            #expect(button === strip.icons[index], "a tap at \(point) missed the emote")
            button.sendActions(for: .primaryActionTriggered)
            #expect(strip.debugCountText(for: id) == CountFormatter.compactString(for: before + taps))
        }
        #expect(feed.layoutBars.debugReactions == [id, id])
        let heart = try #require(strip.emotes.firstIndex { $0.id == Self.heart })
        let heartEmote = try #require(strip.debugEmoteFrame(heart))
        let heartCount = CGPoint(x: heartEmote.midX, y: heartEmote.maxY + SnapFooterEmoteStrip.countGap + 4)
        let hit = try #require(strip.hitTest(heartCount, with: nil))
        #expect(sequence(first: hit, next: { $0.superview }).contains { $0 === strip.icons[heart] })
        #expect(strip.icons[heart] is StakeMenuButton, "the ❤️'s slot is not its menu button")
    }

    /// The ❤️'s long press is the pill's stake menu, the balance on top; a
    /// stake-menu button, so a guest gets none.
    @Test func theHeartsLongPressIsTheStakeMenuWithTheBalance() throws {
        let feed = Self.screen().feed
        let (chrome, footer) = try Self.page(feed)
        chrome.actionColumn.setBoostContext(balance: 250, undoable: 0)
        let strip = footer.emoteStrip
        let heart = try #require(strip.emotes.firstIndex { $0.id == Self.heart })
        let button = try #require(strip.icons[heart] as? StakeMenuButton)
        #expect(!button.showsMenuAsPrimaryAction && button.menu != nil)
        let titles = (strip.likeMenu?() ?? []).compactMap { ($0 as? UIAction)?.title }
        #expect(titles.first == "250 likes left")
        #expect(titles == chrome.boostButton.currentMenuActions().compactMap { ($0 as? UIAction)?.title })
        let line = try #require(strip.likeMenu?().first as? UIAction)
        #expect(line.attributes.contains(.disabled), "the balance line acts")
        let classic = Self.chrome(.classic)
        classic.actionColumn.setBoostContext(balance: 250, undoable: 0)
        let classicTitles = classic.boostButton.currentMenuActions().compactMap { ($0 as? UIAction)?.title }
        #expect(Array(titles.dropFirst()) == classicTitles, "the menu's choices changed")
    }

    /// The flight's replica is laid out the same way: the same strip, in the
    /// same order, at rest — even when the page had slid it.
    @Test func theReplicaCarriesTheFooterAtRest() throws {
        let feed = Self.screen().feed
        let (page, pageFooter) = try Self.page(feed)
        pageFooter.emoteStrip.contentOffset = CGPoint(x: 90, y: 0)
        let (_, replicaFooter) = try Self.page(feed)
        #expect(pageFooter.emoteStrip.emotes == replicaFooter.emoteStrip.emotes)
        #expect(replicaFooter.emoteStrip.contentOffset == .zero)
        #expect(replicaFooter.commentInput.frame.width == replicaFooter.commentInput.expandedWidth)
        // Another post resets the page's.
        feed.applyColumnLayout(to: page, for: Self.model(id: "p2"))
        #expect(pageFooter.emoteStrip.contentOffset == .zero)
        #expect(pageFooter.emoteStrip.icons.map(\.frame) == replicaFooter.emoteStrip.icons.map(\.frame))
    }

    // MARK: - Gestures

    /// A touch on a moving strip catches it, as on any scroll view: its pan
    /// begins whatever the direction, and no emote reacts. At rest, the pan
    /// begins on a horizontal drag only and the emote takes the tap.
    @Test func aCatchBeginsInAnyDirectionAndATapDuringMotionDoesNotReact() {
        #expect(SnapFooterEmoteStrip.panBegins(caughtMoving: true, velocity: .zero))
        #expect(SnapFooterEmoteStrip.panBegins(caughtMoving: true, velocity: CGPoint(x: 0, y: 300)))
        #expect(SnapFooterEmoteStrip.panBegins(caughtMoving: true, velocity: CGPoint(x: -200, y: 0)))
        #expect(!SnapFooterEmoteStrip.panBegins(caughtMoving: false, velocity: .zero))
        #expect(!SnapFooterEmoteStrip.panBegins(caughtMoving: false, velocity: CGPoint(x: 10, y: 300)))
        #expect(SnapFooterEmoteStrip.panBegins(caughtMoving: false, velocity: CGPoint(x: 300, y: 10)))
        let strip = SnapFooterEmoteStrip()
        let emote = UIButton()
        #expect(SnapFooterEmoteStrip.touchTarget(hit: emote, strip: strip, moving: true) === strip)
        #expect(SnapFooterEmoteStrip.touchTarget(hit: emote, strip: strip, moving: false) === emote)
        #expect(SnapFooterEmoteStrip.touchTarget(hit: nil, strip: strip, moving: true) == nil)
    }

    /// The strip and the field own their drags (a pager's pull into the
    /// notifications drawer, the full-surface back swipe), but leave the
    /// screen's first 24 pt to the back swipe.
    @Test func theStripAndTheFieldOwnTheirDragsButNotTheEdge() throws {
        let screen = Self.screen(onScreen: true)
        let (chrome, footer) = try Self.page(screen.feed)
        let window = try #require(screen.window)
        window.addSubview(chrome)
        chrome.layoutIfNeeded()
        #expect((footer.emoteStrip as UIView) is HorizontalDragOwning)
        #expect((footer.commentInput as UIView) is HorizontalDragOwning)
        let onStrip = footer.convert(CGPoint(x: footer.bounds.width - 30, y: footer.rowCenterY), to: chrome)
        let onField = footer.convert(CGPoint(x: footer.commentInput.frame.midX, y: footer.rowCenterY), to: chrome)
        #expect(SnapPageFooter.ownsDrag(at: onStrip, in: chrome))
        #expect(SnapPageFooter.ownsDrag(at: onField, in: chrome))
        #expect(!SnapPageFooter.ownsDrag(at: CGPoint(x: 200, y: 300), in: chrome), "the picture owns a drag")
        #expect(!screen.feed.allowsContentPop(beginningAt: onStrip, in: chrome), "the back swipe took the strip")
        let strip = footer.emoteStrip
        #expect(!strip.point(inside: strip.convert(CGPoint(x: 10, y: 0), from: nil).with(y: strip.bounds.midY), with: nil))
        #expect(strip.point(inside: strip.convert(CGPoint(x: 40, y: 0), from: nil).with(y: strip.bounds.midY), with: nil))
        chrome.removeFromSuperview()
    }

    // MARK: - The author line

    @Test(arguments: [
        (FollowRelation.notFollowing, AuthorFollowOffer.follow),
        (.followedBy, .followBack),
        (.requested, .requested),
    ])
    func theAuthorLineOffersFollow(_ relation: FollowRelation, _ offer: AuthorFollowOffer) throws {
        let feed = Self.screen().feed
        feed.followStore.setRelation(relation, for: ProfileID("tessa"))
        let chrome = Self.chrome(.authorOnTop)
        feed.bindAuthorLine(of: chrome, to: Self.model())
        chrome.layoutIfNeeded()
        let line = chrome.actionColumn.authorLine
        #expect(!line.isHidden)
        #expect(line.nameLabel.name == "Tessa Lima")
        #expect(line.followButton.offer == offer)
        #expect(!line.followButton.isHidden, "no Follow on the author line")
        #expect(line.followButton.aspect == .pill(.prominent), "Follow is not the page's filled control")
        let lineFrame = line.convert(line.bounds, to: chrome)
        let caption = chrome.captionLabel.convert(chrome.captionLabel.bounds, to: chrome)
        #expect(lineFrame.maxY <= caption.minY + 0.5, "the line is not above the caption: \(lineFrame) \(caption)")
        #expect(abs(line.followButton.bounds.height - SnapAuthorLineView.Metrics.followHeight) < 1)
        #expect(line.avatarView.bounds.width == SnapAuthorLineView.Metrics.faceSide)
        #expect(chrome.actionColumn.layoutInteractionRoots.contains(line), "the line takes no taps")
        #expect(!line.subviews.contains { $0 is SnapAuthorIdentityView }, "the line wears a pill")
    }

    /// Followed, or the viewer's own post: no button; the face and the name
    /// stay. A follow from the line flips it at once.
    @Test func aFollowedAuthorsLineKeepsTheFaceAndTheName() throws {
        let feed = Self.screen().feed
        feed.followStore.setRelation(.notFollowing, for: ProfileID("tessa"))
        let chrome = Self.chrome(.authorOnTop)
        feed.bindAuthorLine(of: chrome, to: Self.model())
        let line = chrome.actionColumn.authorLine
        line.followButton.onFollow?()
        #expect(feed.followStore.relation(for: ProfileID("tessa")) == .following, "the tap did not follow")
        #expect(line.followButton.isHidden, "Follow did not fold")
        #expect(!line.isHidden && line.nameLabel.name == "Tessa Lima")
        feed.followStore.setRelation(.viewer, for: ProfileID("me"))
        feed.bindAuthorLine(of: chrome, to: Self.model(id: "p2", authorID: "me"))
        #expect(line.followButton.isHidden, "a Follow on the viewer's own post")
    }

    /// Classic and a text page: no author line.
    @Test func onlyTheLayoutsMediaPageHasTheAuthorLine() {
        let feed = Self.screen(.classic).feed
        let chrome = Self.chrome(.classic)
        feed.bindAuthorLine(of: chrome, to: Self.model())
        #expect(!chrome.actionColumn.layoutInteractionRoots.contains { $0 is SnapAuthorLineView })
        let text = Self.chrome(.authorOnTop, media: false)
        #expect(!text.actionColumn.layoutInteractionRoots.contains { $0 is SnapAuthorLineView })
        let page = Self.chrome(.authorOnTop)
        let line = page.actionColumn.authorLine
        page.actionColumn.setLayout(.classic)
        #expect(line.isHidden, "the line stayed for the classic layout")
    }

    /// Repost leaves the footer for the share sheet, and Unfollow joins it.
    @Test func theShareSheetHoldsRepostAndUnfollow() {
        let feed = Self.screen().feed
        feed.seedProjection([Self.model()])
        feed.followStore.setRelation(.following, for: ProfileID("tessa"))
        #expect(feed.shareSheetActions(for: PostID("p1")).map(\.title) == ["Repost", "Unfollow", "Not interested", "Report"])
        let classic = Self.screen(.classic).feed
        classic.seedProjection([Self.model()])
        #expect(!classic.shareSheetActions(for: PostID("p1")).map(\.title).contains("Repost"), "the classic footer keeps ⇄")
    }

    // MARK: - Dark from the first frame

    /// The bars are lent the dark style before the page is known: a cold
    /// open (from the map, `-open-post`) has no arrival model, and a page
    /// not known yet is a media post.
    @Test func theBarsAreDarkBeforeThePageIsKnown() throws {
        let screen = Self.screen(onScreen: true)
        let feed = screen.feed
        #expect(feed.arrivalModel == nil)
        #expect(feed.arrivalHasMedia, "an unknown page is not a media post")
        let nav = try #require(feed.navigationController)
        feed.toolbarComposer.presentToolbar()
        nav.view.layoutIfNeeded()
        feed.applyChromeTheme(hasMedia: feed.arrivalHasMedia)
        #expect(nav.toolbar.overrideUserInterfaceStyle == .dark)
        #expect(nav.navigationBar.overrideUserInterfaceStyle == .dark)
        #expect(feed.overrideUserInterfaceStyle == .dark)
        withExtendedLifetime(screen.window) {}
    }

    /// …unless the route said TEXT (#2723): a map text marker's cold push.
    /// Lent dark, the text ground it slides in on resolved to black and its
    /// loading page drew white on black; it is lent the text page's theme.
    @Test func aColdTextOpeningLendsTheTextThemeBeforeThePageIsKnown() throws {
        let screen = Self.screen(onScreen: true)
        let feed = screen.feed
        SnapFeedAssembly.groundColdOpening(feed, opening: .text)
        #expect(feed.arrivalModel == nil)
        #expect(!feed.arrivalHasMedia)
        let nav = try #require(feed.navigationController)
        feed.toolbarComposer.presentToolbar()
        nav.view.layoutIfNeeded()
        feed.applyChromeTheme(hasMedia: feed.arrivalHasMedia)
        #expect(feed.overrideUserInterfaceStyle == SnapChromeTheme.style(hasMedia: false))
        #expect(nav.navigationBar.overrideUserInterfaceStyle == SnapChromeTheme.style(hasMedia: false))
        withExtendedLifetime(screen.window) {}
    }
}

private extension CGPoint {
    func with(y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
}


/// A follow graph that answers at once.
@MainActor
private final class LayoutsFollowGraph: SocialGraphReading, SocialGraphWriting {
    private(set) var follows: [ProfileID] = []
    func followRelation(to profileID: ProfileID) async throws -> FollowRelation { .notFollowing }
    func setFollowing(_ following: Bool, for profileID: ProfileID) async throws {
        if following { follows.append(profileID) }
    }
    func follow(_ profileID: ProfileID) async throws -> FollowOutcome {
        follows.append(profileID)
        return .following
    }
    func withdrawFollowRequest(to profileID: ProfileID) async throws {}
}

private struct LayoutsReporter: ContentReporting {
    func report(_ subject: ReportSubject, reason: ReportReason, surface: String) async throws {}
}

/// No pages: the tests seed them.
private final class LayoutsProvider: FeedProviding, @unchecked Sendable {
    func cachedFirstPage() async -> [FeedEntry]? { nil }
    func loadFirstPage() async throws -> FeedPage { FeedPage(entries: [], nextPageToken: nil, isCold: false) }
    func loadPage(afterToken token: String) async throws -> FeedPage {
        FeedPage(entries: [], nextPageToken: nil, isCold: false)
    }
    func loadPost(_ id: PostID) async throws -> FeedEntry { throw URLError(.fileDoesNotExist) }
}
