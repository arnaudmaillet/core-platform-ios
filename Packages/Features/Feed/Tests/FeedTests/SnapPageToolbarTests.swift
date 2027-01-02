import CoreModels
import CoreNavigation
import DesignSystem
import MediaCore
import MediaCoreFixtures
import Testing
import UIKit
@testable import Feed
@testable import ThreadKit

/// **The full-screen page's toolbar, one item per function on a text page and
/// on a media page alike (#3090).**
///
/// ```
///   text page    [↑↓]  [ Add a comment…            ]  [💬→ 12]
///   media page         [ Add a comment…            ]  [💬→ 27]
/// ```
///
/// The page is stood in; the bar's presence across pages is
/// `SnapLayoutsTests`'.
@MainActor
struct SnapPageToolbarTests {
    typealias ID = SnapPageToolbar.ID
    typealias Page = SnapPageToolbar.Page

    private final class Screen: UIViewController, SnapPageToolbarHost {
        var state = Screen.locked
        var counts: [PostID: Int] = [:]
        var takesVoiceComments = true
        var unavailablePostIDs: Set<PostID> = []
        var runChanges = 0
        var composed: [PostID] = []
        var sheets: [PostID] = []
        var held: [(CommentsInputBar.VoiceHoldEvent, PostID)] = []

        /// A text page as it opens: 40 comments not shown.
        static let locked = TextPageToolbarState(
            arrow: .down, arrowEnabled: false, moreCount: 40, moreEnabled: true, moreBusy: false
        )

        var panel: PostDetailViewController?

        func textPagePanel(for id: PostID) -> PostDetailViewController? { panel }
        func standInToolbarState(for id: PostID) -> TextPageToolbarState? { state }
        func commentCount(for id: PostID) -> Int { counts[id] ?? 0 }
        func composeComment(on id: PostID, from field: UIView) { composed.append(id) }
        func holdVoiceComment(_ event: CommentsInputBar.VoiceHoldEvent, on id: PostID, field: UIView) {
            held.append((event, id))
        }
        func openCommentsSheet(for id: PostID) { sheets.append(id) }
        func pageToolbarRunChanged() { runChanges += 1 }
    }

    private static let text = Page(id: PostID("t"), isText: true)
    private static let media = Page(id: PostID("m"), isText: false)

    private func ids(_ items: [UIBarButtonItem]) -> [String] { items.compactMap(\.identifier) }

    private func label(_ id: String, in items: [UIBarButtonItem]) throws -> StretchedBarLabel {
        try #require(items.first { $0.identifier == id }?.customView as? StretchedBarLabel)
    }

    // MARK: - The same items on both kinds

    /// The field and the read item, by function, the same instances whatever
    /// the page when the count reads the same (R2, R3), each in its own bubble.
    @Test func bothKindsCarryTheSameWriteAndReadItems() {
        let screen = Screen()
        screen.counts = [PostID("m"): 40]
        let toolbar = SnapPageToolbar(host: screen)
        let onText = toolbar.items(for: Self.text)
        let onMedia = toolbar.items(for: Self.media)
        #expect(ids(onText) == [ID.write, ID.read] && ids(onMedia) == [ID.write, ID.read])
        #expect(onText.count == 3, "the items share a bubble")
        #expect(onText.elementsEqual(onMedia, by: ===), "the items were made again")
        #expect(toolbar.items(for: Self.text).elementsEqual(onText, by: ===))
    }

    /// The comments item plays its own animation when it is tapped (#3179), on
    /// a text page and on a media page; the text page's loader ends it.
    @Test func theCommentsItemMovesOnATapUntilItsLoaderShows() throws {
        let screen = Screen(), window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 200))
        let toolbar = SnapPageToolbar(host: screen)
        let read = try label(ID.read, in: toolbar.items(for: Self.text))
        read.frame = CGRect(x: 0, y: 0, width: 80, height: 44)
        window.addSubview(read)
        window.isHidden = false
        #expect(!read.debugGlyphMoves)
        read.debugTap()
        #expect(read.debugGlyphMoves)
        screen.state = TextPageToolbarState(arrow: .down, arrowEnabled: false, moreCount: 30, moreEnabled: true, moreBusy: true)
        _ = toolbar.items(for: Self.text)
        #expect(!read.debugGlyphMoves && read.isBusy)
        let onMedia = try label(ID.read, in: toolbar.items(for: Self.media))
        onMedia.frame = read.frame
        window.addSubview(onMedia)
        onMedia.debugTap()
        #expect(onMedia.debugGlyphMoves && screen.sheets == [PostID("m")])
    }

    /// The field reads as one: stretched, its placeholder leading; it leaves the screen's leading edge to the back swipe.
    @Test func theWriteItemReadsAsAField() throws {
        let screen = Screen()
        let toolbar = SnapPageToolbar(host: screen)
        let field = try label(ID.write, in: toolbar.items(for: Self.media))
        #expect(field.stretches && field.leadsItsWords && field.leavesBackSwipeEdge)
        #expect(field.title == "Add a comment…")
        let read = try label(ID.read, in: toolbar.items(for: Self.media))
        #expect(!read.stretches && read.image != nil)
    }

    /// The placeholder's ink (#3136): the page's own until the bar's look is
    /// lent, then what it is lent for, whatever page is handed over next.
    @Test func thePlaceholdersInkFollowsWhatTheBarStandsOn() throws {
        for page in [Self.text, Self.media] {
            let screen = Screen()
            let toolbar = SnapPageToolbar(host: screen)
            let own: PlaceholderInk.Ground = page.isText ? .page : .media
            let field = try label(ID.write, in: toolbar.items(for: page))
            #expect(field.ink == PlaceholderInk.color(on: own))
            for lent in [PlaceholderInk.Ground.media, .page] {
                toolbar.stand(on: lent)
                #expect(field.ink == PlaceholderInk.color(on: lent))
                _ = toolbar.items(for: Self.text)
                _ = toolbar.items(for: Self.media)
                #expect(field.ink == PlaceholderInk.color(on: lent), "a page handed over turned the ink")
            }
        }
    }

    /// The bar's own glass (#3170, the owner 2026-12-25: the back chevron's),
    /// on the field and on the read item, whatever they stand on.
    @Test func theBarsGlassIsNeverTinted() {
        for page in [Self.text, Self.media] {
            let screen = Screen()
            let toolbar = SnapPageToolbar(host: screen)
            let made = toolbar.items(for: page).filter { $0.customView != nil }
            #expect(made.count == 2)
            for ground in [PlaceholderInk.Ground.media, .page] {
                toolbar.stand(on: ground)
                #expect(made.allSatisfy { $0.style == .plain && $0.tintColor == nil && !$0.hidesSharedBackground })
            }
            withExtendedLifetime(screen) {}
        }
    }

    /// The read item's place goes with the field's to a voice take (#3170),
    /// while it is in the bar.
    @Test func theReadItemIsTheFieldsNeighbour() throws {
        let screen = Screen()
        let toolbar = SnapPageToolbar(host: screen)
        let items = toolbar.items(for: Self.text)
        let field = try label(ID.write, in: items), read = try label(ID.read, in: items)
        #expect(field.neighbour === read)
        read.isLent = true
        #expect(items.last?.hidesSharedBackground == true)
        read.isLent = false
        screen.state = TextPageToolbarState(
            arrow: .down, arrowEnabled: false, moreCount: 0, moreEnabled: false, moreBusy: false
        )
        #expect(!ids(toolbar.items(for: Self.text)).contains(ID.read) && field.neighbour == nil)
    }

    /// Reduce Transparency (#3147): UIKit then draws the stack's bottom band
    /// as an opaque strip over the screens. A field standing in the page was
    /// cut in two by it; the screen's bar stands in the stack, over the band.
    @Test func theFieldStandsOverTheStacksBottomBand() async throws {
        let screen = Screen()
        let toolbar = SnapPageToolbar(host: screen)
        let stack = UINavigationController(rootViewController: screen)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.rootViewController = stack
        window.isHidden = false
        defer { window.isHidden = true }
        let band = BottomEdgeBlurView.install(in: stack)
        let items = toolbar.items(for: Self.media)
        let bar = SnapReaderBar()
        bar.stand(in: stack.view)
        bar.setItems(items, animated: false)
        let fields = [try label(ID.write, in: items), try label(ID.read, in: items)]
        for _ in 0..<100 where fields.contains(where: { $0.window == nil }) {
            window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(20))
        }
        let layers = stack.view.subviews
        let bandIndex = try #require(layers.firstIndex(of: band))
        for field in fields {
            let host = try #require(layers.firstIndex { field.isDescendant(of: $0) }, "no bar hosts the item")
            #expect(host > bandIndex, "the band is drawn over \(field.title ?? "the read item")")
        }
    }

    // MARK: - What a tap shows

    /// All the comments on a media page, the glyph alone at 0; those not
    /// shown yet on a text page. Compact.
    @Test func theReadItemCountsWhatATapShows() throws {
        let screen = Screen()
        let toolbar = SnapPageToolbar(host: screen)
        screen.counts = [PostID("m"): 27]
        #expect(try label(ID.read, in: toolbar.items(for: Self.media)).title == "27")
        #expect(try label(ID.read, in: toolbar.items(for: Self.text)).title == "40")
        screen.counts = [PostID("m"): 1_240]
        let compact = CountFormatter.compactString(for: 1_240)
        #expect(try label(ID.read, in: toolbar.items(for: Self.media)).title == compact)
        screen.counts = [:]
        let empty = toolbar.items(for: Self.media)
        #expect(ids(empty) == [ID.write, ID.read], "a media page with no comment lost its door")
        #expect(try label(ID.read, in: empty).title.isEmpty)
    }

    /// Another post whose count reads differently (#3263): the read item alone is
    /// made again, for UIKit to turn one into the other. The one that leaves
    /// keeps its words, and what points at it follows the new one.
    @Test func anotherCountOnAnotherPostIsAnotherItem() throws {
        let screen = Screen()
        let toolbar = SnapPageToolbar(host: screen)
        screen.counts = [PostID("m"): 27, PostID("n"): 3]
        let first = toolbar.items(for: Self.media), old = try label(ID.read, in: first)
        let next = toolbar.items(for: Page(id: PostID("n"), isText: false)), new = try label(ID.read, in: next)
        #expect(new !== old && new.title == "3" && old.title == "27", "the old item reads \(old.title)")
        #expect(ids(next) == ids(first) && next.count == first.count)
        #expect(zip(first, next).dropLast().allSatisfy { $0 === $1 }, "more than the count was made again")
        let field = try label(ID.write, in: next)
        #expect(field.neighbour === new)
        new.debugTap()
        #expect(screen.sheets == [PostID("n")])
        // To a text page and back, its words as unlike.
        let onText = try label(ID.read, in: toolbar.items(for: Self.text))
        #expect(onText !== new && onText.title == "40" && new.title == "3")
        #expect(try label(ID.write, in: toolbar.items(for: Self.media)) === field)
    }

    /// The same words on another post, the same post again, or the post the bar
    /// was waiting for: nothing is made again (#3263).
    @Test func theSameCountOrTheSamePostKeepsTheItem() throws {
        let screen = Screen()
        let toolbar = SnapPageToolbar(host: screen)
        let other = Page(id: PostID("n"), isText: false)
        let read = try label(ID.read, in: toolbar.items(for: Page(id: nil, isText: false)))
        screen.counts = [PostID("m"): 1_240, PostID("n"): 1_241]
        #expect(try label(ID.read, in: toolbar.items(for: Self.media)) === read, "the first post known was taken for another")
        #expect(try label(ID.read, in: toolbar.items(for: other)) === read, "the same words were made again")
        // A count that lands late, a comment sent: in place.
        screen.counts[PostID("n")] = 9
        toolbar.refresh(for: PostID("n"))
        #expect(read.title == "9" && screen.runChanges == 0)
        #expect(try label(ID.read, in: toolbar.items(for: other)) === read)
        // None on both.
        screen.counts = [:]
        toolbar.refresh(for: PostID("n"))
        #expect(try label(ID.read, in: toolbar.items(for: Self.media)) === read && read.title.isEmpty)
    }

    /// The comments landing change the count in place, on the page in front
    /// alone, with no new run.
    @Test func theCountFollowsInPlace() throws {
        let screen = Screen()
        let toolbar = SnapPageToolbar(host: screen)
        let read = try label(ID.read, in: toolbar.items(for: Self.media))
        screen.counts = [PostID("m"): 28]
        toolbar.refresh(for: PostID("another"))
        #expect(read.title.isEmpty)
        toolbar.refresh(for: PostID("m"))
        #expect(read.title == "28" && screen.runChanges == 0)
    }

    /// ⚠️ NOTHING LEFT TO READ, NOTHING IN THE BAR: on a text page the item
    /// leaves and the field takes its width — never while its loader runs,
    /// the run handed over once.
    @Test func theReadItemLeavesATextPageAtZero() throws {
        let screen = Screen()
        let toolbar = SnapPageToolbar(host: screen)
        let read = try label(ID.read, in: toolbar.items(for: Self.text))
        // The tap: the loader in the glyph's place, the count kept.
        screen.state.moreBusy = true
        screen.state.moreEnabled = false
        toolbar.refresh(for: PostID("t"))
        #expect(read.isBusy && read.title == "40" && screen.runChanges == 0)
        screen.state = TextPageToolbarState(
            arrow: .down, arrowEnabled: false, moreCount: 0, moreEnabled: false, moreBusy: false
        )
        toolbar.refresh(for: PostID("t"))
        #expect(screen.runChanges == 1 && !toolbar.showsRead)
        #expect(ids(toolbar.items(for: Self.text)) == [ID.write])
        // Back on a media page, the same item.
        let back = toolbar.items(for: Self.media)
        #expect(ids(back) == [ID.write, ID.read])
        #expect(try label(ID.read, in: back) === read && !read.isBusy)
    }

    /// Each to its own door, on a media page; no door on a post no one may
    /// act on, nor before the page is known.
    @Test func theFieldWritesAndTheReadItemReads() throws {
        let screen = Screen()
        let toolbar = SnapPageToolbar(host: screen)
        let items = toolbar.items(for: Self.media)
        try label(ID.write, in: items).debugTap()
        #expect(screen.composed == [PostID("m")] && screen.sheets.isEmpty)
        try label(ID.read, in: items).debugTap()
        #expect(screen.composed.count == 1 && screen.sheets == [PostID("m")])
        screen.unavailablePostIDs = [PostID("m")]
        toolbar.refresh(for: PostID("m"))
        try label(ID.write, in: items).debugTap()
        try label(ID.read, in: items).debugTap()
        toolbar.debugHold(.began)
        #expect(screen.composed.count == 1 && screen.sheets.count == 1 && screen.held.isEmpty)
        _ = toolbar.items(for: Page(id: nil, isText: false))
        try label(ID.write, in: items).debugTap()
        #expect(screen.composed.count == 1)
    }

    /// ⚠️ A TAP ON A TEXT PAGE STILL STANDING IN IS KEPT (its panel, which
    /// holds the composer, not mounted yet) and goes to the panel as it
    /// mounts; a page left forgets it.
    @Test func aTapBeforeThePanelIsKeptUntilItMounts() throws {
        let screen = Screen()
        let toolbar = SnapPageToolbar(host: screen)
        try label(ID.write, in: toolbar.items(for: Self.text)).debugTap()
        #expect(toolbar.awaitedWrite == PostID("t") && screen.composed.isEmpty)
        toolbar.refresh(for: PostID("t"))
        #expect(toolbar.awaitedWrite == PostID("t"), "forgotten before the panel came")
        screen.panel = PostDetailViewController(
            viewModel: PostDetailViewModel(postID: PostID("t"), repository: NoPosts()),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher())
        )
        toolbar.refresh(for: PostID("t"))
        #expect(toolbar.awaitedWrite == nil, "the panel mounted and the tap still waits")

        screen.panel = nil
        toolbar.debugWrite()
        #expect(toolbar.awaitedWrite == PostID("t"))
        _ = toolbar.items(for: Self.media)
        _ = toolbar.items(for: Self.text)
        #expect(toolbar.awaitedWrite == nil, "a page left opens a composer on the way back")
    }

    /// The field held records a voice comment, on a media page as on a text
    /// page; the finger's travel is relayed to the page the hold began on.
    @Test func theFieldHeldRecordsAVoiceComment() throws {
        let screen = Screen()
        let toolbar = SnapPageToolbar(host: screen)
        let field = try label(ID.write, in: toolbar.items(for: Self.media))
        #expect(field.gestureRecognizers?.contains(toolbar.debugHoldGesture) == true, "the field takes no hold")
        #expect(toolbar.debugHoldGesture.minimumPressDuration == 0.3)
        toolbar.debugHold(.began)
        toolbar.debugHold(.moved(leading: 0, up: 12))
        toolbar.debugHold(.ended(leading: 0))
        #expect(screen.held.map(\.0) == [.began, .moved(leading: 0, up: 12), .ended(leading: 0)])
        #expect(screen.held.allSatisfy { $0.1 == PostID("m") })
    }

    // MARK: - A guest

    /// A guest reads "Sign up to comment", with no word of a voice; signing
    /// in gives the member's words back, in the same item.
    @Test func aGuestIsInvitedToSignUp() throws {
        let screen = Screen()
        let gate = MemberGate(isMember: false)
        let shell = Shell(gate: gate)
        shell.addChild(screen)
        shell.view.addSubview(screen.view)
        let toolbar = SnapPageToolbar(host: screen)
        let write = try label(ID.write, in: toolbar.items(for: Self.media))
        #expect(write.title == "Sign up to comment" && write.accessibilityLabel == "Sign up to comment")
        #expect(write.accessibilityHint == nil)

        gate.isMember = true
        toolbar.viewerDidChange()

        #expect(write.title == "Add a comment…" && write.accessibilityLabel == "Add a comment")
        #expect(write.accessibilityHint == "Hold to record a voice comment.")
        #expect(toolbar.items(for: Self.media).first?.customView === write)
    }

    private final class Shell: UIViewController, MemberGateProviding {
        let memberGate: any MemberGating
        init(gate: any MemberGating) {
            memberGate = gate
            super.init(nibName: nil, bundle: nil)
        }
        required init?(coder: NSCoder) { fatalError() }
    }

    // MARK: - VoiceOver

    /// "Add a comment", with the hold as its hint where the source takes a
    /// voice; then "Comments" on a media page and "More comments" on a text
    /// one, the count as the value.
    @Test func voiceOverReadsEachItemByItsFunction() throws {
        let screen = Screen()
        screen.counts = [PostID("m"): 27]
        let toolbar = SnapPageToolbar(host: screen)
        let items = toolbar.items(for: Self.media)
        let write = try label(ID.write, in: items), read = try label(ID.read, in: items)
        for item in [write, read] {
            #expect(item.isAccessibilityElement && item.accessibilityTraits.contains(.button))
        }
        #expect(write.accessibilityLabel == "Add a comment" && write.accessibilityValue == nil)
        #expect(write.accessibilityHint == "Hold to record a voice comment.")
        #expect(read.accessibilityLabel == "Comments" && read.accessibilityValue == "27 comments")
        screen.counts = [PostID("m"): 1]
        toolbar.refresh(for: PostID("m"))
        #expect(read.accessibilityValue == "1 comment")
        screen.counts = [:]
        toolbar.refresh(for: PostID("m"))
        #expect(read.accessibilityLabel == "Comments" && read.accessibilityValue == nil)
        // Another post's count is another item (#3263).
        let more = try label(ID.read, in: toolbar.items(for: Self.text))
        #expect(more.accessibilityLabel == "More comments" && more.accessibilityValue == "40 comments")
        screen.takesVoiceComments = false
        toolbar.refresh(for: PostID("t"))
        #expect(write.accessibilityHint == nil, "a hint for a hold that does nothing")
    }

    // MARK: - The jump (#3020)

    /// Out of the bar while locked; the jump comes once what a tap loaded is
    /// in (never while the loader runs), the run handed over once, the
    /// staying items the same instances (R3); a ↓ ↔ ↑ is a change in place;
    /// the next post, or a media page, takes it away.
    @Test func theJumpComesAndGoesWithTheSameItems() throws {
        let screen = Screen()
        let toolbar = SnapPageToolbar(host: screen)
        let opened = toolbar.items(for: Self.text)
        #expect(ids(opened) == [ID.write, ID.read], "a locked page shows the jump: \(ids(opened))")

        // The tap: unlocked, the loader running — nothing moves yet.
        screen.state.moreBusy = true
        screen.state.arrowEnabled = true
        toolbar.refresh(for: PostID("t"))
        #expect(screen.runChanges == 0 && !toolbar.showsJump, "the jump came while the loader ran")

        // The comments are in and the list scrolls: the jump comes, once.
        screen.state.moreBusy = false
        toolbar.refresh(for: PostID("t"))
        #expect(screen.runChanges == 1 && toolbar.showsJump)
        let loaded = toolbar.items(for: Self.text)
        #expect(ids(loaded) == [ID.jump, ID.write, ID.read], "\(ids(loaded))")
        let staying = { (items: [UIBarButtonItem]) in items.filter { [ID.write, ID.read].contains($0.identifier) } }
        #expect(staying(opened).elementsEqual(staying(loaded), by: ===), "the staying items were made again")
        let jump = try #require(loaded.first)
        #expect(jump.isEnabled, "the jump is in the bar greyed")

        // Scrolled down: ↑, in place — no new run.
        screen.state.arrow = .up
        toolbar.refresh(for: PostID("t"))
        #expect(screen.runChanges == 1 && toolbar.items(for: Self.text).first === jump)

        #expect(ids(toolbar.items(for: Self.media)) == [ID.write, ID.read], "a media page shows the jump")
        // The next post, locked again.
        screen.state = Screen.locked
        #expect(ids(toolbar.items(for: Page(id: PostID("t2"), isText: true))) == [ID.write, ID.read])
    }
}

/// No post: the panel is never read, only mounted.
private final class NoPosts: FeedProviding, @unchecked Sendable {
    private struct None: Error {}
    func cachedFirstPage() async -> [FeedEntry]? { nil }
    func loadFirstPage() async throws -> FeedPage { throw None() }
    func loadPage(afterToken token: String) async throws -> FeedPage { throw None() }
    func loadPost(_ id: PostID) async throws -> FeedEntry { throw None() }
}
