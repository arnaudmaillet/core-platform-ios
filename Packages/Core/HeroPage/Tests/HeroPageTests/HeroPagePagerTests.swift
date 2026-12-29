import DesignSystem
import PostGrid
import Testing
import UIKit
@testable import HeroPage

/// The hero page's pager (#1653): what makes a page kind's pages one surface,
/// keyed by its own tabs — tested here on stand-in pages, so the profile's and
/// a place's are not needed to pin it.
@MainActor
@Suite(.serialized)
struct HeroPagePagerTests {
    private enum Tab: Equatable { case posts, saved, liked }

    private func makePager(_ tabs: [Tab] = [.posts, .saved, .liked]) -> (HeroPagePager<Tab>, [StubPage]) {
        let pages = tabs.map { _ in StubPage() }
        let pager = HeroPagePager(tabs: tabs, pages: pages)
        pager.frame = CGRect(x: 0, y: 0, width: 400, height: 800)
        pager.layoutIfNeeded()
        return (pager, pages)
    }

    /// Hiding a tab keeps the page being read; hiding THAT one falls back to
    /// the first.
    @Test func hidingTabsKeepsThePageBeingRead() {
        let (pager, _) = makePager()
        pager.setActivePage(.saved, animated: false)
        pager.setVisibleTabs([.posts, .saved])
        #expect(pager.pageOrder == [.posts, .saved])
        #expect(pager.debugActiveTab == .saved)
        pager.setVisibleTabs([.posts, .liked])
        #expect(pager.pageOrder == [.posts, .liked])
        #expect(pager.debugActiveTab == .posts, "the page going away was the one being read")
    }

    /// Below the dock line every page shares the screen's offset — the
    /// header is one object; above it each keeps its own place, never above
    /// its first row.
    @Test func aTabSwitchAlignsTheArrivingPage() {
        let (pager, pages) = makePager()
        pager.setSharedTravel(dockLine: 100, contentFloor: 160)

        pages[0].setVerticalOffset(50, animated: false)
        pager.setActivePage(.saved, animated: false)
        #expect(pages[1].verticalOffset == 50, "below the dock line the arriving page did not follow")

        pages[1].setVerticalOffset(300, animated: false)
        pages[2].setVerticalOffset(400, animated: false)
        pager.setActivePage(.liked, animated: false)
        #expect(pages[2].verticalOffset == 400, "above the dock line a page lost its own place")

        pages[0].setVerticalOffset(20, animated: false)
        pager.setActivePage(.posts, animated: false)
        #expect(pages[0].verticalOffset == 160, "a docked arrival sat above its first row")
    }

    /// A swipe is told as the finger leaves, once, only toward another page
    /// (#3179): not while it is held, nor let go back, nor by code.
    @Test func aSwipeIsToldOnceWhenItIsLetGo() {
        let (pager, _) = makePager()
        var told: [Int] = []
        pager.onSwipeCommitted = { told.append($0) }
        func letGo(toward page: Int) {
            var target = CGPoint(x: CGFloat(page) * 400, y: 0)
            let scroller = pager.debugScrollView
            scroller.delegate?.scrollViewWillEndDragging?(scroller, withVelocity: .zero, targetContentOffset: &target)
        }
        pager.scrub(to: 0.7)
        #expect(told.isEmpty, "the finger is still down")
        letGo(toward: 0)
        #expect(told.isEmpty, "let go back where it started")
        letGo(toward: 1)
        letGo(toward: 1)
        #expect(told == [1], "caught and let go again toward the same page")
        pager.scrub(to: 1)
        pager.debugScrollView.delegate?.scrollViewDidEndDecelerating?(pager.debugScrollView)
        #expect(pager.debugActiveTab == .saved && told == [1])
        letGo(toward: 0)
        #expect(told == [1, 0])
        pager.setActivePage(.liked, animated: false)
        #expect(told == [1, 0], "a page chosen in code")
    }

    /// The selector's look on show plays, the other stays still (#3179).
    @Test func aSwipesTabIconMovesInTheLookOnShow() throws {
        let (pager, _) = makePager()
        let selector = HeroPageSelector(bar: PagedTabBar(titles: ["Posts", "Saved", "Liked"]), placement: .header)
        selector.setTabs([
            SelectorTab(title: "Posts", symbol: .postsGrid), SelectorTab(title: "Saved", symbol: .save),
            SelectorTab(title: "Liked", symbol: .like),
        ])
        selector.bind(to: pager) { _ in }
        let row = try #require(selector.headerRow)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
        for view in [row, selector.bar] as [UIView] {
            view.frame = CGRect(x: 0, y: 100, width: 400, height: 48)
            window.addSubview(view)
        }
        window.isHidden = false
        window.layoutIfNeeded()
        selector.select(2)
        #expect(row.debugMovingIcon == nil && selector.bar.debugMovingIcon == nil, "a selection made in code")
        // Let go toward it, then caught and let go again, then landed: once (#3221).
        let scroller = pager.debugScrollView
        for _ in 0 ..< 2 {
            var target = CGPoint(x: 400, y: 0)
            scroller.delegate?.scrollViewWillEndDragging?(scroller, withVelocity: .zero, targetContentOffset: &target)
        }
        pager.scrub(to: 1)
        scroller.delegate?.scrollViewDidEndDecelerating?(scroller)
        selector.select(1)
        #expect(row.debugMovingIcon == 1 && selector.bar.debugMovingIcon == nil)
        #expect(row.debugIconStarts(at: 1) == 1, "one swipe starts it once")
    }

    /// The bar's blur (#2268): the pager spans the bar, so its own edge
    /// effect is the one drawn there — clear by default, UIKit's soft edge
    /// once the screen says its bar is titled, clear again after.
    @Test func thePagersTopEdgeIsClearUntilAskedSoft() throws {
        let (pager, _) = makePager()
        let paging = try #require(pager.subviews.compactMap { $0 as? UIScrollView }.first)
        #expect(!pager.hasSoftTopEdge)
        #expect(paging.topEdgeEffect.isHidden)
        pager.setSoftTopEdge(true)
        #expect(pager.hasSoftTopEdge)
        #expect(!paging.topEdgeEffect.isHidden && paging.topEdgeEffect.style == .soft)
        pager.setSoftTopEdge(false)
        #expect(paging.topEdgeEffect.isHidden)
    }

    /// Only the page being read reports its scroll and its pull.
    @Test func onlyTheActivePageDrivesTheHeader() {
        let (pager, pages) = makePager()
        var told: [CGFloat] = []
        pager.onVerticalScroll = { told.append($0) }
        pages[1].onVerticalScroll?(80)
        #expect(told.isEmpty, "a page off screen drove the header")
        pages[0].onVerticalScroll?(40)
        #expect(told == [40])
        #expect(pager.isActive(pages[0]) && !pager.isActive(pages[1]))
    }

    /// One tab: nothing to scrub.
    @Test func aSingleTabCannotBeScrubbed() {
        let (pager, _) = makePager([.posts])
        pager.scrub(to: 0.7)
        #expect(pager.debugContentOffsetX == 0)
        #expect(!pager.debugIsScrubbing)
    }

    /// Every page is hosted under the floating header from birth.
    @Test func everyPageIsHandedToTheHost() {
        let (_, pages) = makePager()
        #expect(pages.allSatisfy { $0.handedPull && $0.hostedInsets == .zero })
    }

    /// A pager that builds its own pages builds a tab's the first time it is
    /// shown (#2125), once, and tells it everything its elders were told.
    @Test func aTabsPageIsBuiltWhenFirstShownAndToldWhatTheOthersWere() {
        var built: [Tab] = []
        var made: [StubPage] = []
        let pager = HeroPagePager<Tab>(tabs: [.posts, .saved, .liked], shown: [.posts]) { tab in
            built.append(tab)
            let page = StubPage()
            made.append(page)
            return page
        }
        pager.frame = CGRect(x: 0, y: 0, width: 400, height: 800)
        pager.layoutIfNeeded()
        #expect(built == [.posts], "a tab not on show built its page")

        pager.setContentTopInset(300)
        pager.setContentBottomInset(40)
        pager.setStickyTopOcclusion(100)
        pager.setMinimumScrollTravel(500)
        pager.setSnapDetents([0, 120, 200])
        pager.setVisibleTabs([.posts, .liked])
        #expect(built == [.posts, .liked])
        let late = made[1]
        #expect(late.handedPull)
        #expect(late.hostedInsets == UIEdgeInsets(top: 300, left: 0, bottom: 40, right: 0))
        #expect(late.chromeOcclusion == UIEdgeInsets(top: 100, left: 0, bottom: 40, right: 0))
        #expect(late.minimumScrollTravel == 500)
        #expect(late.snapDetents == [0, 120, 200])
        #expect(late.pinLineInset != nil, "the late page never heard where titles pin")
        #expect(made[0].chromeOcclusion == late.chromeOcclusion)

        var told: [CGFloat] = []
        pager.onVerticalScroll = { told.append($0) }
        pager.setActivePage(.liked, animated: false)
        told = []
        late.onVerticalScroll?(80)
        #expect(told == [80], "the late page does not drive the header")

        pager.setVisibleTabs([.posts])
        pager.setVisibleTabs([.posts, .liked])
        #expect(built == [.posts, .liked], "a page shown again was built again")
        #expect(pager.builtPage(for: .saved) == nil)
        #expect(pager.allPages.count == 2)
    }
}

/// The hero page's selector (#1653): placed once in its home, removed when
/// one tab is left, and in step with the pager both ways.
@MainActor
@Suite(.serialized)
struct HeroPageSelectorTests {
    private enum Tab: Equatable { case posts, saved }

    @Test func aToolbarPlacementHandsTheScreenItsItemsOnceAndTakesThemBack() {
        let screen = UIViewController()
        let selector = HeroPageSelector(bar: PagedTabBar(titles: ["Posts", "Saved"], style: .navigationTitle), placement: .toolbar)
        selector.place(on: screen)
        let item = selector.item
        #expect(item != nil && screen.toolbarItems?.first === item)
        #expect(selector.barItem == nil && !selector.headerSlot.hostsStrip)
        selector.place(on: screen)
        #expect(selector.item === item, "placed twice")
        selector.remove(from: screen)
        #expect(!selector.isPlaced && (screen.toolbarItems ?? []).isEmpty)
    }

    /// `.header` (#2475): the strip in the header's slot at rest, out of it
    /// and in a fresh bar item past the threshold, back in the slot after —
    /// ONE strip, never in two places, the same page selected throughout.
    /// Since #2694 the header wears its row at rest (no glass), the strip
    /// only the bar; the two are never shown at once.
    @Test func aHeaderPlacementMovesOneStripBetweenTheHeaderAndTheBar() throws {
        let screen = UIViewController()
        let bar = PagedTabBar(titles: ["Posts", "Saved", "History"], style: .navigationTitle)
        let selector = HeroPageSelector(bar: bar, placement: .header, barItemID: "test.selector")
        var placed: [Bool] = []
        selector.onPlacedChange = { placed.append($0) }
        selector.place(on: screen)
        #expect(placed == [true])
        #expect(screen.toolbarItems == nil, "a header placement wrote the toolbar")
        let row = try #require(selector.headerRow)
        #expect(row.superview === selector.headerSlot && selector.headerSlot.hostsRow && !selector.headerSlot.hostsStrip)
        #expect(bar.fadesCutEdges, "the bar's strip's cut side does not fade")
        selector.select(2)
        #expect(row.selectedIndex == 2, "the row did not follow the selection")
        #expect(selector.animatesPageChanges, "a tap on the row at rest does not slide the pages")

        let first = try #require(selector.moveIntoBar())
        #expect(!selector.animatesPageChanges, "the bar's instant strip slides the pages")
        #expect(selector.isInBar && !selector.headerSlot.hostsStrip, "the strip is in the header")
        #expect(row.alpha == 0, "the row shows beside the bar's strip")
        #expect(first.item.customView === bar && first.item.identifier == "test.selector")
        #expect(bar.hosting == .platter, "the bar's strip draws a second glass in the platter")
        #expect(bar.selectedIndex == 2)

        selector.moveIntoHeader()
        #expect(!selector.isInBar && row.alpha == 1 && selector.headerSlot.hostsRow)
        #expect(bar.selectedIndex == 2 && row.selectedIndex == 2)

        let again = try #require(selector.moveIntoBar())
        #expect(again === first, "the bar selector is kept")
        #expect(again.item.identifier == "test.selector", "a re-minted item lost its identifier")

        selector.remove(from: screen)
        #expect(placed == [true, false] && !selector.isInBar && selector.barItem == nil && bar.superview == nil)
        #expect(selector.moveIntoBar() == nil, "a removed strip came into the bar")
    }

    /// A strip that comes back into the bar is a FRESH item under the same
    /// identifier (#2475): UIKit keeps a custom view's wrapper with its
    /// item, and the strip left that wrapper while it lived in the header.
    @Test func aStripBackFromTheHeaderComesIntoTheBarAsAFreshItem() throws {
        let screen = UIViewController()
        let bar = PagedTabBar(titles: ["Posts", "Saved"], style: .navigationTitle)
        let selector = HeroPageSelector(bar: bar, placement: .header)
        selector.place(on: screen)
        let first = try #require(selector.moveIntoBar()).item
        selector.moveIntoHeader()
        let second = try #require(selector.moveIntoBar()).item
        #expect(second !== first)
        #expect(second.identifier == first.identifier)
    }

    /// The lens follows the pages, a tap selects through `onSelect`, a
    /// selection already shown says nothing.
    @Test func theStripAndThePagerStayInStep() {
        let pager = HeroPagePager<Tab>(tabs: [.posts, .saved], pages: [StubPage(), StubPage()])
        pager.frame = CGRect(x: 0, y: 0, width: 400, height: 800)
        pager.layoutIfNeeded()
        let bar = PagedTabBar(titles: ["Posts", "Saved"], style: .navigationTitle)
        let selector = HeroPageSelector(bar: bar, placement: .toolbar)
        var selected: [Int] = []
        selector.bind(to: pager) { selected.append($0) }

        selector.select(1)
        #expect(selected == [1])
        selector.select(1)
        #expect(selected == [1], "re-selecting the segment on show echoed")
        #expect(pager.onProgress != nil, "the lens does not follow the pages")
    }
}

/// A page with an offset and nothing else.
@MainActor
final class StubPage: UIView, PostGridPage {
    private(set) var verticalOffset: CGFloat = 0
    private(set) var handedPull = false
    private(set) var hostedInsets: UIEdgeInsets?
    private(set) var chromeOcclusion: UIEdgeInsets?
    private(set) var minimumScrollTravel: CGFloat?
    private(set) var pinLineInset: CGFloat?
    let scrollView = UIScrollView()

    func show(_ state: PostGridPageState) {}
    func setCorpusComplete(_ complete: Bool) {}
    var showsTileInfo = false
    var staking: PostCardStaking?
    var onPostTapped: ((GalleryPost, [GalleryPost], Bool) -> Void)?
    var onNearEnd: (() -> Void)?
    var onViewAllTapped: (() -> Void)?
    var onAuthorTapped: ((GalleryPost) -> Void)?
    var postMenuActions: ((PostGridAuthorMenuContext) -> [PostCardMenuAction])?
    var onRefresh: (() -> Void)?
    func refreshAuthorMenus() {}
    var onVerticalScroll: ((CGFloat) -> Void)?
    func setVerticalOffset(_ offset: CGFloat, animated: Bool) { verticalOffset = offset }
    func setHostedInsets(top: CGFloat, bottom: CGFloat) {
        hostedInsets = UIEdgeInsets(top: top, left: 0, bottom: bottom, right: 0)
    }
    func setMinimumScrollTravel(_ travel: CGFloat) { minimumScrollTravel = travel }
    func setChromeOcclusion(_ occlusion: UIEdgeInsets?) { chromeOcclusion = occlusion }
    var snapDetents: [CGFloat] = []
    func handPullToHost() { handedPull = true }
    func setPinLineInset(_ inset: CGFloat?) { pinLineInset = inset }
    var onPinnedSectionChanged: ((PostGridPinnedSection?) -> Void)?
    var pinnedSection: PostGridPinnedSection?
    func scrollToSection(_ index: Int) {}
    func setPageActive(_ active: Bool) {}
    func applyPendingReveal() {}
    func heroOrigin(
        opening tapped: GalleryPost, stream: [GalleryPost], in host: UIView,
        opensComments: Bool,
        willStageDismissal: @escaping () -> Void, pinsBeforeClose: Bool,
        continuation: SnapFeedContinuation?
    ) -> SnapFeedHeroOrigin {
        fatalError("not opened in these tests")
    }
    func openHoldingStill(from host: UIViewController, _ open: () -> Void) { open() }
    func endPlaybackHandoff() {}
}
