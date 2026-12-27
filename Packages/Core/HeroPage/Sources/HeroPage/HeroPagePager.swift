import DesignSystem
import PostGrid
import UIKit

/// The hero page's horizontal pager (#1651, slice #1653): a page kind's pages
/// in one paging scroll view, each exactly one viewport tall and scrolling
/// itself — the profile's tabs, a place's. Keyed by the page kind's own tab
/// type; what a page SHOWS (its posts, its menus, its taps) is the page kind's
/// to wire, everything that makes the pages one surface is here.
///
/// Born as the profile's (`ProfileGalleryPagerView`, now its subclass).
///
/// ⚠️ **The pager's height is fixed and its pages own all vertical motion.**
/// It used to be the other way around — the profile had one outer scroll view,
/// the pages were non-scrolling and self-sizing, and this container was pinned
/// to whichever page was active. That is where every layout defect on this
/// screen came from: a container that resizes has to be interpolated during a
/// swipe, floored so a short tab cannot clamp the scroll, unclipped so a long
/// tab is not cropped mid-gesture, expanded before a tap animates, and guarded
/// against its own `layoutSubviews`. None of that exists here, because nothing
/// resizes. It also meant no cell was ever recycled: measured at 26 built and
/// 26 after scrolling to the end, where the equivalent For You surface went
/// 34 → 54.
///
/// The header is not in this view. It floats above the pages and is moved
/// by the host from whichever page is being read (`HeroScrollCoordinator`),
/// which is what keeps a tab switch from jumping — see `alignedOffset`.
@MainActor
open class HeroPagePager<Tab: Equatable>: UIView {
    /// Pager order == selector order. The tabs on show, in order: every tab
    /// the page has, less the ones it hides (`setVisibleTabs`).
    public private(set) var pageOrder: [Tab]
    /// Every tab the page has, whether shown or not.
    public let allTabs: [Tab]
    /// Every page built so far, in `allTabs` order, shown or not — for the
    /// page kind to wire what its pages show. A pager that builds its pages
    /// itself (`init(tabs:shown:makePage:)`) builds a tab's the first time
    /// that tab is shown (#2125), so a tab never shown costs nothing.
    public var allPages: [any PostGridPage] { slots.compactMap { $0 } }
    /// One per tab, in `allTabs` order: nil until that tab's page is built.
    private var slots: [(any PostGridPage)?]
    /// Builds a tab's page the first time it is shown; nil for a pager handed
    /// every page built.
    private let makePage: ((Tab) -> any PostGridPage)?

    /// Fired when a swipe settles on a page (not for programmatic paging) —
    /// the selector mirrors it.
    public var onPageSettled: ((Tab) -> Void)?
    /// Fired once when a finger lets the pages go toward another one than the
    /// page in front, before they get there: its index. A swipe let go back
    /// toward the page in front says nothing.
    public var onSwipeCommitted: ((Int) -> Void)?
    /// The page a swipe still settling was last let go toward.
    private var committedPage: Int?

    /// The page in front changed which scroll view the chrome should follow.
    ///
    /// ⚠️ **A SCREEN WITH AN ACCESSORY CANNOT DO THIS FOR ITSELF.** The tab
    /// bar's minimize rides one named scroll view
    /// (`setContentScrollView(_:for: .bottom)`), and only the pager knows which
    /// page is in front. Asked from the host instead — at `viewDidAppear`, or
    /// even at `viewDidLayoutSubviews` — the answer is a page that has not been
    /// sized yet, so nothing is registered and nothing ever asks again:
    /// measured by UITest on the Messages inbox as `named=0` for a whole run,
    /// on wiring that was otherwise correct. Published from here, it is right
    /// from the first layout because it does not depend on geometry at all.
    ///
    /// Exact here rather than searched: a gallery page IS a
    /// `PostGridPage` and owns its scroll view.
    ///
    /// ⚠️ PUBLISHED AGAIN WHEN WIRED (#1191). The first layout could publish
    /// before the host set this, and the one-shot guard then never named the
    /// page again: the Profile root's accessory was armed with no scroll view
    /// to ride (`-accessory-collapse-probe`: `armed=1;named=0`), and did not
    /// collapse while the Messages one did.
    public var onActiveScrollViewChanged: ((UIScrollView) -> Void)? {
        didSet { republishActiveScrollView() }
    }

    /// Names the active page again, even if it already was — for a host that
    /// (re)wires the callback or reappears.
    public func republishActiveScrollView() {
        publishedScroller = nil
        publishActiveScrollView()
    }
    /// Fractional page position, emitted on every scroll tick.
    ///
    /// This is what lets the selector's lens track the finger instead of
    /// snapping when the swipe ends — the same continuous readout For You's and
    /// the inbox's pagers give the bar they share with this screen.
    public var onProgress: ((CGFloat) -> Void)?
    /// The active page's vertical offset, every tick. The header rides this.
    public var onVerticalScroll: ((CGFloat) -> Void)?
    /// A page asked for a refresh — its failed state's "Try Again". A
    /// finger's pull is the header's indicator's to decide, from
    /// `onVerticalScroll` (`HeroPullToRefreshView`, #2235).
    public var onPullToRefresh: (() -> Void)?

    /// The section the page in front has scrolled into, once its title has
    /// gone under the bar — the profile's History days (#1344); nil on every
    /// other page. The host names it in its bar (`PinnedSectionBarBinding`).
    public var onPinnedSectionChanged: ((PostGridPinnedSection?) -> Void)?
    /// What `onPinnedSectionChanged` last said.
    public private(set) var pinnedSection: PostGridPinnedSection?

    /// The pan that pages; exposed so the owner can subordinate it to the
    /// navigation stack's edge-swipe pop.
    public var horizontalPan: UIPanGestureRecognizer { scrollView.panGestureRecognizer }

    /// Whether a drag pages to the other tabs — and pulls past the first.
    /// Off while a page holds the viewer in a mode of its own (the
    /// profile's History selecting, the owner 2026-11-08).
    public var allowsPaging: Bool {
        get { scrollView.isScrollEnabled }
        set { scrollView.isScrollEnabled = newValue }
    }
    /// Which page is live — read by the dismissal gate, which may only claim
    /// the whole surface when there is no page to the left.
    public var activePageIndex: Int { activeIndex }

    /// What a drag pulling past either end drives — the main tab beside the
    /// profile tab root (#2821), with this pager's own pan. Nil by default: a
    /// pushed profile's first tab belongs to its dismissal.
    public var endPullTarget: (any PagerEndPullTarget)? {
        get { scrollDelegate.endPull.target }
        set {
            scrollDelegate.endPull.target = newValue
            // One tab is one page of content: without the bounce the pan
            // would never move, and the tab beside could not be reached.
            scrollView.alwaysBounceHorizontal = newValue != nil
        }
    }

    /// Whether a drag starting in the leading strip is left to the stack's back
    /// swipe. On by default; a stack root, which has none, turns it off (#1739).
    public var reservesLeadingEdge: Bool {
        get { scrollView.reservesLeadingEdge }
        set { scrollView.reservesLeadingEdge = newValue }
    }

    private let scrollView = PagerScrollView()
    /// The scroll view's delegate: a generic class cannot implement an
    /// Objective-C protocol in an extension, so a plain object forwards.
    private let scrollDelegate = PagerScrollDelegate()
    /// True while the SELECTOR's pill is driving the horizontal offset.
    ///
    /// ⚠️ A scrub writes `contentOffset` directly, so the scroll view reports
    /// neither dragging nor decelerating — and `layoutSubviews` re-aligns the
    /// offset to the active page on exactly that condition. Without this flag a
    /// layout pass landing mid-drag snaps the pages back under the finger while
    /// the pill keeps following it.
    private var isScrubbing = false
    /// The pages on show, in `pageOrder`. Every page built is configured
    /// alike (`adopt`); only these are laid out and paged.
    private var pages: [any PostGridPage] = []
    /// The horizontal chain the shown pages hang from — rebuilt when a tab
    /// comes or goes.
    private var chainConstraints: [NSLayoutConstraint] = []
    private var activeIndex = 0 {
        didSet {
            syncAutoplay()
            publishPinnedSection()
        }
    }
    /// Whether this screen may autoplay at all — set by the owner's appearance
    /// callbacks and ANDed with per-page activity below.
    private var isSurfaceActive = false

    /// - Parameters:
    ///   - tabs: every tab the page has, in order.
    ///   - pages: their pages, one per tab, built by the page kind.
    public init(tabs: [Tab], pages built: [any PostGridPage]) {
        precondition(tabs.count == built.count && !tabs.isEmpty, "one page per tab")
        pageOrder = tabs
        allTabs = tabs
        slots = built
        makePage = nil
        super.init(frame: .zero)
        setUp()
    }

    /// A pager that builds its own pages, each the first time its tab is
    /// shown (#2125).
    ///
    /// ⚠️ **A page built late is told everything its elders were**: the
    /// hosted insets, the occlusion, the travel, the detents, the pin line
    /// (`adopt`), and then whatever the page kind replays in `didBuildPage`.
    /// Anything new this pager tells its pages has to be remembered for the
    /// pages still to come.
    ///
    /// - Parameters:
    ///   - tabs: every tab the page has, in order.
    ///   - shown: the tabs on show from the start (`setVisibleTabs`); every
    ///     tab when nil.
    ///   - makePage: a tab's page, built by the page kind.
    public init(tabs: [Tab], shown: [Tab]? = nil, makePage: @escaping (Tab) -> any PostGridPage) {
        let ordered = shown.map { shown in tabs.filter(shown.contains) } ?? tabs
        precondition(!ordered.isEmpty, "a pager shows at least one tab")
        pageOrder = ordered
        allTabs = tabs
        slots = tabs.map { _ in nil }
        self.makePage = makePage
        super.init(frame: .zero)
        setUp()
    }

    private func setUp() {
        scrollView.isPagingEnabled = true
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollDelegate.setOwner(self)
        scrollView.delegate = scrollDelegate
        // This scroll view pages horizontally ONLY; each page scrolls itself
        // vertically, so the two axes never arbitrate for the same drag.
        scrollView.alwaysBounceVertical = false
        // ⚠️ The pager needs it as well as its pages: its own top edge effect is
        // drawn under the header too, so pages alone would leave the system's
        // band in place. Same finding as `HorizontalPagerView`. See
        // `prefersClearTopEdge`.
        scrollView.prefersClearTopEdge()
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.pin(to: self)

        for (tab, page) in zip(allTabs, slots) {
            if let page { adopt(page, for: tab) }
        }
        pages = pageOrder.compactMap(page(for:))
        installPages()
    }

    /// A tab's page, built the first time it is asked for.
    private func page(for tab: Tab) -> (any PostGridPage)? {
        guard let index = allTabs.firstIndex(of: tab) else { return nil }
        if let page = slots[index] { return page }
        guard let makePage else { preconditionFailure("a page handed in built went missing") }
        let page = makePage(tab)
        slots[index] = page
        adopt(page, for: tab)
        return page
    }

    /// Makes a page one of the surface, built up front or late: what makes the
    /// pages one surface is here; what they show is the page kind's to wire
    /// (`didBuildPage`).
    private func adopt(_ page: any PostGridPage, for tab: Tab) {
        // The header draws the pull's indicator (`HeroPullToRefreshView`).
        page.handPullToHost()
        // Hosted from birth: the header floats over the pages and their
        // insets are this screen's (`contentInsetAdjustmentBehavior =
        // .never`), the minimum travel counted before the header has
        // measured.
        page.setHostedInsets(top: hostedTopInset, bottom: hostedBottomInset)
        // A page built late takes what its elders were told; one built up
        // front has been told nothing yet.
        if let chromeOcclusion { page.setChromeOcclusion(chromeOcclusion) }
        if let minimumScrollTravel { page.setMinimumScrollTravel(minimumScrollTravel) }
        if let detents {
            page.snapDetents = detents.snap
            page.catchDetents = detents.catching
        }
        if let pinLineInset { page.setPinLineInset(pinLineInset) }
        // `isActive`, not `pages[activeIndex]`: a page is adopted before
        // `pages` holds it, at birth while `pages` is still empty.
        page.onVerticalScroll = { [weak self] offset in
            guard let self, isActive(page) else { return }
            onVerticalScroll?(offset)
        }
        page.onRefresh = { [weak self] in self?.onPullToRefresh?() }
        page.onPinnedSectionChanged = { [weak self] _ in self?.publishPinnedSection() }
        didBuildPage(page, for: tab)
    }

    /// A tab's page, if it has been built.
    public func builtPage(for tab: Tab) -> (any PostGridPage)? {
        allTabs.firstIndex(of: tab).flatMap { slots[$0] }
    }

    /// A page joined the pager — handed in built, or built the first time
    /// its tab was shown. The page kind wires what the page shows here, and
    /// tells it what it already told the others.
    open func didBuildPage(_ page: any PostGridPage, for tab: Tab) {}

    @available(*, unavailable)
    public required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Whether `page` is the one being read.
    public func isActive(_ page: any PostGridPage) -> Bool {
        pages.indices.contains(activeIndex) && pages[activeIndex] === page
    }

    /// Hangs the shown pages side by side, one viewport each, and takes the
    /// others out of the scroll view.
    private func installPages() {
        NSLayoutConstraint.deactivate(chainConstraints)
        chainConstraints = []
        for page in allPages where !pages.contains(where: { $0 === page }) {
            page.setPageActive(false)
            page.removeFromSuperview()
        }
        let content = scrollView.contentLayoutGuide
        let frame = scrollView.frameLayoutGuide
        var leading = content.leadingAnchor
        for page in pages {
            if page.superview !== scrollView { scrollView.addSubview(page) }
            page.translatesAutoresizingMaskIntoConstraints = false
            chainConstraints += [
                page.topAnchor.constraint(equalTo: content.topAnchor),
                page.leadingAnchor.constraint(equalTo: leading),
                page.widthAnchor.constraint(equalTo: frame.widthAnchor),
                // Every page is exactly one viewport tall. This is the line the
                // whole refactor turns on.
                page.heightAnchor.constraint(equalTo: frame.heightAnchor)
            ]
            leading = page.trailingAnchor
        }
        chainConstraints += [
            leading.constraint(equalTo: content.trailingAnchor),
            content.heightAnchor.constraint(equalTo: frame.heightAnchor)
        ]
        NSLayoutConstraint.activate(chainConstraints)
    }

    /// Shows `tabs` — in the page's own order — and only them (the profile's
    /// sources with nothing in them have no page, #742). The page being read
    /// stays where it is; if it is the one going, the first takes its place.
    public func setVisibleTabs(_ tabs: [Tab]) {
        let ordered = allTabs.filter(tabs.contains)
        guard !ordered.isEmpty, ordered != pageOrder else { return }
        let active = pageOrder.indices.contains(activeIndex) ? pageOrder[activeIndex] : ordered[0]
        pageOrder = ordered
        pages = ordered.compactMap(page(for:))
        installPages()
        let index = ordered.firstIndex(of: active) ?? 0
        activeIndex = index
        layoutIfNeeded()
        scrollView.contentOffset = CGPoint(x: CGFloat(index) * scrollView.bounds.width, y: 0)
        publishActiveScrollView()
        reportVerticalOffset()
    }

    /// The page being read — what a post opened from the page flies out of
    /// and lands back on.
    public var activePage: (any PostGridPage)? {
        pages.indices.contains(activeIndex) ? pages[activeIndex] : nil
    }

    #if DEBUG
    /// The active page's revealed tile, in window space, once settled.
    public func debugRevealedTileInWindow() -> CGRect? {
        (activePage as? any PostGridPageDebugging)?.debugRevealedTileInWindow()
    }

    /// Taps a tile on whichever page is active.
    public func debugSelectItem(at index: Int) -> Bool {
        (activePage as? any PostGridPageDebugging)?.debugSelectItem(at: index) ?? false
    }

    /// Holds the pages part way between two (in pages: `0.5` is half way
    /// from the first to the second), as a finger would mid-swipe: the
    /// selector's captures (#2953). Nothing settles until a real swipe.
    public func debugHoldProgress(_ progress: CGFloat) {
        scrub(to: progress)
    }
    #endif

    /// Only the page being read may hold pool slots — the other tabs are laid
    /// out and would otherwise play video nobody can see.
    public func setAutoplayActive(_ active: Bool) {
        isSurfaceActive = active
        syncAutoplay()
    }

    /// Only the page being read may hold pool slots. Re-run whenever EITHER
    /// fact changes — the screen's visibility or which page is active.
    ///
    /// The second half is easy to forget and silent when missed: a page that
    /// was switched off because another tab was active never gets switched
    /// back on, so the tab the viewer is actually looking at sits with a
    /// coordinator that refuses to start anything.
    private func syncAutoplay() {
        for (index, page) in pages.enumerated() {
            page.setPageActive(isSurfaceActive && index == activeIndex)
        }
    }

    /// The chrome that stays over the pages when the header has scrolled away.
    ///
    /// The chrome that STAYS — the docked selector and the status bar — not
    /// the header's reserved height, which scrolls away with the content.
    public func setStickyTopOcclusion(_ height: CGFloat) {
        stickyTopOcclusion = height
        applyOcclusion()
    }

    private var stickyTopOcclusion: CGFloat = 0
    private var hostedTopInset: CGFloat = 0
    private var hostedBottomInset: CGFloat = 0
    /// What the pages were last told, for the pages still to be built
    /// (`adopt`): nil, nothing yet.
    private var chromeOcclusion: UIEdgeInsets?
    private var minimumScrollTravel: CGFloat?
    private var detents: (snap: [CGFloat], catching: [CGFloat])?
    private var pinLineInset: CGFloat?

    private func applyOcclusion() {
        let occlusion = UIEdgeInsets(top: stickyTopOcclusion, left: 0, bottom: hostedBottomInset, right: 0)
        chromeOcclusion = occlusion
        allPages.forEach { $0.setChromeOcclusion(occlusion) }
    }

    private func applyHostedInsets() {
        allPages.forEach { $0.setHostedInsets(top: hostedTopInset, bottom: hostedBottomInset) }
        applyOcclusion()
    }

    /// Settles a tapped tile clear of the chrome while the post covers this
    /// screen. Asked of every page; only the one holding a pending reveal acts.
    public func applyPendingReveal() {
        pages.forEach { $0.applyPendingReveal() }
    }

    /// The pull's indicator is the header's; nothing to end on the pages.
    public func endRefreshing() {}

    /// How far the pages' content starts below their own top — the height of
    /// the header floating over them.
    public func setContentTopInset(_ inset: CGFloat) {
        guard hostedTopInset != inset else { return }
        hostedTopInset = inset
        applyHostedInsets()
    }

    /// Clearance below the last row — the tab bar, the tray, the transparent
    /// bar's glass capsules.
    public func setContentBottomInset(_ inset: CGFloat) {
        guard hostedBottomInset != inset else { return }
        hostedBottomInset = inset
        applyHostedInsets()
    }

    /// How far every page must be able to travel — the header's distance.
    public func setMinimumScrollTravel(_ travel: CGFloat) {
        minimumScrollTravel = travel
        allPages.forEach { $0.setMinimumScrollTravel(travel) }
    }

    /// Whether the header's bar wears UIKit's soft top edge (#2268): the
    /// pager's own scroll view spans the bar, so its edge effect is the one
    /// drawn there — soft once the screen says its bar is titled, clear
    /// otherwise (`prefersClearTopEdge`, the default every hero page keeps).
    public private(set) var hasSoftTopEdge = false

    public func setSoftTopEdge(_ soft: Bool) {
        guard soft != hasSoftTopEdge else { return }
        hasSoftTopEdge = soft
        if soft { scrollView.prefersSoftTopEdge() } else { scrollView.prefersClearTopEdge() }
    }

    /// The active page's vertical offset.
    public var verticalOffset: CGFloat {
        pages[activeIndex].verticalOffset
    }

    /// Puts every page at the same vertical offset.
    ///
    /// ⚠️ **This is what keeps the HEADER still, and it has to reach the pages
    /// that are NOT being looked at.** A page keeps its own offset; left alone,
    /// swiping to a neighbour would arrive at wherever that neighbour was last
    /// left, and the header — which rides whichever page is active — would snap
    /// with it.
    ///
    /// A page whose content is too short to reach the offset takes as much of it
    /// as it can, which is the same clamp UIKit would apply, done deliberately
    /// rather than discovered on arrival.
    public func setVerticalOffset(_ offset: CGFloat, excluding excluded: (any PostGridPage)? = nil) {
        for page in pages where page !== excluded {
            page.setVerticalOffset(offset, animated: false)
        }
    }

    #if DEBUG
    /// Scrolls the active page and reports whether the offset actually took.
    ///
    /// `-profile-scroll` used to fire on a fixed delay and silently clamp to the
    /// top while a page's content was still loading, so a run meant to drive a
    /// tile tucked under the chrome quietly tested one at rest instead. The
    /// caller polls on this instead of trusting a delay.
    /// Returns false ONLY while the page is still gaining ground.
    ///
    /// A page shorter than the request clamps, and "did it reach the target"
    /// then never becomes true — the caller polled forever and kept re-applying
    /// the offset long after the run had moved on, overwriting the reveal it was
    /// there to observe. Clamped is a finished answer, not a failed one.
    ///
    /// ⚠️ **BUT ONLY A CLAMP AGAINST LOADED CONTENT IS AN ANSWER.** The old
    /// test was `after == before`, which a page still in its skeleton — or
    /// not laid out yet, clamping to zero — satisfies on the very first call:
    /// the poll stopped at once and reported success from the top of the page,
    /// the exact false pass the polling was added to prevent. It also compared
    /// the RAW content offset against a TRAVELLED one, which differ by the
    /// whole header inset, so "reached the target" could never be true and the
    /// clamp branch was the only exit there was. Now: reached the requested
    /// travel, or held at the page's end (the clamp in `setVerticalOffset`
    /// measures that end after laying out) with real content in place, a
    /// non-zero travel and nothing gained since the last try.
    public func debugSetVerticalOffset(_ offset: CGFloat) -> Bool {
        guard pages.indices.contains(activeIndex) else { return false }
        let page = pages[activeIndex]
        let before = page.verticalOffset
        page.setVerticalOffset(offset, animated: false)
        let after = page.verticalOffset
        if abs(after - offset) < 1 { return true }
        let clampedAtEnd = after < offset && abs(after - before) < 1
        return clampedAtEnd && (page as? any PostGridPageDebugging)?.debugShowsSkeleton != true && after > 0
    }
    #endif

    /// How far the screen scrolls before the header has finished travelling —
    /// the line either side of which the offset means a different thing.
    private var dockLine: CGFloat = 0
    /// The least a tab may sit at once the header is docked: the offset that
    /// puts its FIRST ROW directly under the navigation bar.
    ///
    /// ⚠️ **Not the same number as `dockLine`, and the difference is a visible
    /// gap.** The header docks once its selector reaches the bar, but the pages
    /// are inset by the header's whole height — selector slot included — so at
    /// the dock line a tab's first row still sits a slot's height lower. A tab
    /// arriving at `dockLine` therefore opens with an empty band under the
    /// chrome. (Measured: 60pt of white above the first tile.)
    private var contentFloor: CGFloat = 0

    public func setSharedTravel(dockLine: CGFloat, contentFloor: CGFloat) {
        self.dockLine = max(0, dockLine)
        self.contentFloor = max(0, contentFloor)
    }

    /// Where a release rests while the header is on screen — the same
    /// detents on every page, since the header is one object.
    public func setSnapDetents(_ detents: [CGFloat], catching: [CGFloat] = []) {
        self.detents = (detents, catching)
        for page in allPages {
            page.snapDetents = detents
            page.catchDetents = catching
        }
    }

    /// Where a page should sit, given where the screen currently is.
    ///
    /// **The offset is two things stacked, and only one of them belongs to the
    /// tab.** BELOW `dockLine` the header is still travelling, and a header
    /// is one object that cannot be in two places: every page has to agree, or
    /// changing tabs teleports the identity block. ABOVE it the header is docked
    /// and stays docked whatever the number is — so each tab is free to keep its
    /// own place in its own content, which is the whole point of there being
    /// three of them.
    ///
    /// This is the one rule that reconciles two things that sound contradictory:
    /// every tab remembers where it was, AND switching tabs moves the chrome by
    /// nothing. What it costs is that scrolling back up past the dock line
    /// carries every tab up with it — unavoidable, because up there the tabs and
    /// the header are the same number. A tab therefore remembers its place for
    /// exactly as long as the viewer stays below the line, which is the whole
    /// time the memory is worth anything.
    private func alignedOffset(for page: any PostGridPage) -> CGFloat {
        let current = verticalOffset
        guard dockLine > 0, current >= dockLine else { return current }
        return max(page.verticalOffset, contentFloor)
    }

    /// A tap on the tab already showing: take the viewer back to the top of it.
    ///
    /// **The top of THAT TAB, not of the profile.** A tab's top is its first row
    /// under the docked bar — `contentFloor` — because that is where a tab
    /// starts now that each keeps its own place. Carrying on past it to the
    /// identity block would answer a different question, and it would drag the
    /// other two tabs up on the way, since below the dock line the offset stops
    /// belonging to the tab and starts belonging to the screen.
    ///
    /// Never downwards. From above the line the list is already showing its
    /// first row, and a "back to the top" that scrolled DOWN to get there is a
    /// surprise rather than a service.
    public func scrollActivePageToTop() {
        let page = pages[activeIndex]
        guard page.verticalOffset > contentFloor + 0.5 else { return }
        page.setVerticalOffset(contentFloor, animated: true)
    }

    /// Back to the HEADER's top — the identity block and its action tray at
    /// rest: the profile's bar pill tapped, the one place it stands in for
    /// (the owner, 2026-10-15). Unlike a tab reselect
    /// (`scrollActivePageToTop`), this carries on past the dock line.
    public func scrollActivePageToHeaderTop() {
        let page = pages[activeIndex]
        guard page.verticalOffset > 0.5 else { return }
        page.setVerticalOffset(0, animated: true)
    }

    /// Selector tap → smooth page.
    public func setActivePage(_ tab: Tab, animated: Bool) {
        guard let index = pageOrder.firstIndex(of: tab), index != activeIndex else { return }
        // The destination takes its position BEFORE it travels, so the page
        // sliding in is already where it belongs rather than arriving somewhere
        // else and correcting.
        pages[index].setVerticalOffset(alignedOffset(for: pages[index]), animated: false)
        activeIndex = index
        publishActiveScrollView()
        scrollView.setContentOffset(CGPoint(x: CGFloat(index) * bounds.width, y: 0), animated: animated)
        reportVerticalOffset()
    }

    /// ⚠️ **Tells the header where the new page ACTUALLY landed.** A page too
    /// short to reach the offset takes as much of it as it has content for, so
    /// the number the header is riding can be stale the instant a tab changes —
    /// and a header that thinks it is still docked while its page sits at the
    /// top stays hidden, leaving the tab's first rows behind the chrome. The
    /// offset is re-read from the page rather than assumed from the request.
    private func reportVerticalOffset() {
        onVerticalScroll?(verticalOffset)
    }

    private var lastLayoutWidth: CGFloat = 0
    private weak var publishedScroller: UIScrollView?

    /// Names the active page's collection view, when it is not the one already
    /// named. Never from `onProgress`: mid-swipe neither page is the answer.
    private func publishActiveScrollView() {
        guard pages.indices.contains(activeIndex) else { return }
        let scroller = pages[activeIndex].scrollView
        guard scroller !== publishedScroller else { return }
        publishedScroller = scroller
        onActiveScrollViewChanged?(scroller)
    }

    /// Says which day the page in front has scrolled into, when that changed.
    private func publishPinnedSection() {
        let next = pages.indices.contains(activeIndex) ? pages[activeIndex].pinnedSection : nil
        guard next != pinnedSection else { return }
        pinnedSection = next
        onPinnedSectionChanged?(next)
    }

    /// Puts a day of the page in front under the bar — a tap on its name.
    public func scrollActivePageToSection(_ index: Int) {
        activePage?.scrollToSection(index)
    }

    open override func layoutSubviews() {
        super.layoutSubviews()
        publishActiveScrollView()
        // The pages are inset by the whole floating header, but their titles
        // go under the BAR — the header docks away (#1344).
        pinLineInset = safeAreaInsets.top
        for case let page? in slots { page.setPinLineInset(safeAreaInsets.top) }
        // Keep the offset page-aligned through width changes (first layout,
        // rotation) — offsets are in points, not page indices.
        let target = CGFloat(activeIndex) * bounds.width
        // "Neither dragging nor decelerating" is not the whole of "nobody is
        // holding it": a scrub holds this offset by assigning it, which the
        // scroll view reports as neither. See `isScrubbing`.
        if !isScrubbing, !scrollView.isDragging, !scrollView.isDecelerating,
           scrollView.contentOffset.x != target {
            scrollView.contentOffset = CGPoint(x: target, y: 0)
        }
        lastLayoutWidth = bounds.width
    }
}

#if DEBUG
public extension HeroPagePager {
    /// Whether a drag currently owns the horizontal offset — the flag that
    /// keeps `layoutSubviews` from snapping the pages back under a finger.
    var debugIsScrubbing: Bool { isScrubbing }

    var debugActiveTab: Tab { pageOrder[activeIndex] }
    var debugActiveIndex: Int { activeIndex }
    var debugContentOffsetX: CGFloat { scrollView.contentOffset.x }
    var debugScrollView: UIScrollView { scrollView }
    var debugVerticalOffsets: [CGFloat] { pages.map(\.verticalOffset) }
    /// Every page's full reloads, items updated in place (reconfigured, or
    /// only their counters rewritten), and empty-state fitting passes, summed.
    private var debugPages: [any PostGridPageDebugging] {
        pages.compactMap { $0 as? any PostGridPageDebugging }
    }
    var debugReloadCount: Int { debugPages.map(\.debugReloadCount).reduce(0, +) }
    var debugReconfiguredItems: Int {
        debugPages.map { $0.debugReconfiguredItems + $0.debugRecountedItems }.reduce(0, +)
    }
    var debugRecountedItems: Int { debugPages.map(\.debugRecountedItems).reduce(0, +) }
    /// Whether any page is showing its bones.
    var debugShowsSkeleton: Bool { debugPages.contains(where: \.debugShowsSkeleton) }
    /// Where a given page would be put for the screen's current position —
    /// the split between the screen's share of the offset and the tab's, which
    /// is otherwise only observable by switching tabs and looking.
    func debugAlignedOffset(forPage index: Int) -> CGFloat {
        alignedOffset(for: pages[index])
    }

    /// Leaves one page somewhere without moving the others, which is what a
    /// viewer does by scrolling a tab and then switching away from it.
    func debugSetOffset(_ offset: CGFloat, forPage index: Int) {
        pages[index].setVerticalOffset(offset, animated: false)
    }
    /// Parks the active page in its pulled-down region, so the banner's
    /// stretch-over-overscroll can be screenshotted without touch injection.
    func debugOverscroll(by distance: CGFloat) {
        pages[activeIndex].setVerticalOffset(-distance, animated: false)
    }
}
#endif

// MARK: - Driven by the selector's own drag

public extension HeroPagePager {
    /// Drives the pager from something other than its own pan — the selector's
    /// selection pill, which can be picked up and dragged like the pages
    /// themselves. Unanimated by design: this is called per frame of a finger.
    func scrub(to progress: CGFloat) {
        guard bounds.width > 0, pages.count > 1 else { return }
        isScrubbing = true
        let clamped = min(max(progress, 0), CGFloat(pages.count - 1))
        scrollView.setContentOffset(CGPoint(x: clamped * bounds.width, y: 0), animated: false)
    }

    /// The finger let go: commit to a page.
    ///
    /// ⚠️ **`settle()` will not do this job.** It only runs on the scroll view's
    /// own deceleration, and a scrub never decelerates — the offset was being
    /// written directly, frame by frame, so releasing mid-way would leave the
    /// pager parked between two pages with no callback coming to rescue it.
    func settleAfterScrub(velocityInPages: CGFloat) {
        guard bounds.width > 0, pages.count > 1 else {
            isScrubbing = false
            return
        }
        // Half a page of "throw" per unit velocity — enough that a flick
        // commits, small enough that a slow drag released mid-way falls back to
        // whichever page it is actually nearest.
        //
        // ⚠️ **AND NEVER MORE THAN ONE PAGE, which is what a paging scroll view
        // does and what the velocity's units make necessary.** The bar measures
        // the flick in PAGES PER SECOND against a SEGMENT's width — about a
        // quarter of a page of travel — so an ordinary flick across one tab
        // reports six or seven pages a second, and an unclamped throw would
        // hand it three tabs. A flick advances one, or falls back; it never
        // skips what it flew over.
        let here = scrollView.contentOffset.x / bounds.width
        let landing = (here + velocityInPages * 0.5)
            .clamped(to: (here - 1)...(here + 1))
            .rounded()
            .clamped(to: 0...CGFloat(pages.count - 1))
        let index = Int(landing)
        let changedPage = index != activeIndex
        // The index is true before the travel starts, so nothing can re-align to
        // the page being left.
        pages[index].setVerticalOffset(alignedOffset(for: pages[index]), animated: false)
        activeIndex = index
        publishActiveScrollView()
        let target = landing * bounds.width
        if scrollView.contentOffset.x == target {
            isScrubbing = false
        } else {
            scrollView.setContentOffset(CGPoint(x: target, y: 0), animated: true)
        }
        reportVerticalOffset()
        guard changedPage else { return }
        onPageSettled?(pageOrder[index])
    }
}

// MARK: - UIScrollViewDelegate

extension HeroPagePager {
    fileprivate func pagerDidScroll(_ scrollView: UIScrollView) {
        guard scrollView === self.scrollView, bounds.width > 0 else { return }
        onProgress?(scrollView.contentOffset.x / bounds.width)
        // ⚠️ Mid-swipe both pages are on screen, so the one arriving has to be
        // settled every frame rather than on release — a viewer watching a
        // neighbour slide in and then correct itself has already seen the jump.
        //
        // Where it settles TO is `alignedOffset`'s to decide: level with this
        // page while the header is still travelling, its own remembered place
        // once the header is docked.
        let active = pages[activeIndex]
        for page in pages where page !== active {
            page.setVerticalOffset(alignedOffset(for: page), animated: false)
        }
    }

    /// The finger is up: `target` is where the paging will bring the pages.
    fileprivate func pagerWillEndDragging(_ scrollView: UIScrollView, target: CGFloat) {
        guard scrollView === self.scrollView, bounds.width > 0 else { return }
        let page = Int((target / bounds.width).rounded()).clamped(to: 0...max(0, pages.count - 1))
        // Caught and let go again toward the same page: said already.
        guard page != activeIndex, page != committedPage else { return committedPage = page == activeIndex ? nil : page }
        committedPage = page
        onSwipeCommitted?(page)
    }

    /// A release that does not throw the pages far enough to decelerate never
    /// reaches `didEndDecelerating`, so it settles from here instead.
    fileprivate func pagerDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        guard scrollView === self.scrollView else { return }
        // ⚠️ The claim is released by a FINGER on the pages too. A settle
        // animation that a new swipe interrupts never reaches
        // `didEndScrollingAnimation`, and a claim left raised switches layout's
        // ownership off for the life of the screen.
        isScrubbing = false
        guard !decelerate else { return }
        settle()
    }

    fileprivate func pagerDidEndDecelerating(_ scrollView: UIScrollView) {
        guard scrollView === self.scrollView else { return }
        isScrubbing = false
        settle()
    }

    /// The end of an animated horizontal travel — a settle after a scrub, or a
    /// selector tap through `setActivePage`. The claim on the offset is released
    /// here because a settle with distance to cover keeps it raised for the
    /// length of the animation, and a claim left raised switches layout's
    /// ownership off for the life of the screen.
    fileprivate func pagerDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        guard scrollView === self.scrollView else { return }
        isScrubbing = false
    }

    /// A finger swipe settled on a page: adopt it and tell the selector.
    private func settle() {
        committedPage = nil
        guard bounds.width > 0 else { return }
        let landed = Int((scrollView.contentOffset.x / bounds.width).rounded())
            .clamped(to: 0...(pages.count - 1))
        guard landed != activeIndex else { return }
        activeIndex = landed
        publishActiveScrollView()
        reportVerticalOffset()
        onPageSettled?(pageOrder[landed])
    }
}

/// Forwards the paging scroll view's callbacks to its generic pager.
@MainActor
private final class PagerScrollDelegate: NSObject, UIScrollViewDelegate {
    /// Overscroll past either end as a pull (`HeroPagePager.endPullTarget`).
    let endPull = PagerEndPullTracker()
    private var scroll: ((UIScrollView) -> Void)?
    private var willEndDragging: ((UIScrollView, CGFloat) -> Void)?
    private var endDragging: ((UIScrollView, Bool) -> Void)?
    private var endDecelerating: ((UIScrollView) -> Void)?
    private var endAnimation: ((UIScrollView) -> Void)?

    func setOwner<Tab: Equatable>(_ pager: HeroPagePager<Tab>) {
        scroll = { [weak pager] in pager?.pagerDidScroll($0) }
        willEndDragging = { [weak pager] in pager?.pagerWillEndDragging($0, target: $1) }
        endDragging = { [weak pager] in pager?.pagerDidEndDragging($0, willDecelerate: $1) }
        endDecelerating = { [weak pager] in pager?.pagerDidEndDecelerating($0) }
        endAnimation = { [weak pager] in pager?.pagerDidEndScrollingAnimation($0) }
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        endPull.scrollViewDidScroll(scrollView)
        scroll?(scrollView)
    }
    func scrollViewWillEndDragging(
        _ scrollView: UIScrollView, withVelocity velocity: CGPoint, targetContentOffset: UnsafeMutablePointer<CGPoint>
    ) {
        endPull.scrollViewWillEndDragging(scrollView, targetContentOffset: targetContentOffset)
        willEndDragging?(scrollView, targetContentOffset.pointee.x)
    }
    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        endPull.scrollViewDidEndDragging(scrollView)
        endDragging?(scrollView, decelerate)
    }
    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { endDecelerating?(scrollView) }
    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) { endAnimation?(scrollView) }
}

private extension Int {
    func clamped(to range: ClosedRange<Int>) -> Int {
        Swift.min(Swift.max(self, range.lowerBound), range.upperBound)
    }
}

private extension CGFloat {
    func clamped(to range: ClosedRange<CGFloat>) -> CGFloat {
        Swift.min(Swift.max(self, range.lowerBound), range.upperBound)
    }
}

// MARK: - Edge-yielding scroll view

/// The pager's scroll view, with one deviation from stock: its pan REFUSES
/// touches originating in the screen's leading edge zone, so the navigation
/// stack's interactive pop owns that strip outright. The `require(toFail:)`
/// the owner installs covers recognizer-level ordering; this covers the
/// product contract absolutely — an edge-origin drag must never page, even
/// if the pop recognizer declines the touch (stack root, mid-transition).
private final class PagerScrollView: UIScrollView {
    /// Matches the system's edge-gesture strip.
    /// See `PagedScreenDismissalPolicy.edgeZone` — one definition, because two
    /// surfaces disagreeing about where the edge ends is a band where each
    /// believes the other has the drag.
    private static var popEdgeZone: CGFloat { PagedScreenDismissalPolicy.edgeZone }

    /// See `HeroPagePager.reservesLeadingEdge`.
    var reservesLeadingEdge = true

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === panGestureRecognizer {
            // Location is in content coordinates; remove the offset to get
            // the viewport-relative x the edge zone is defined in.
            let viewportX = gestureRecognizer.location(in: self).x - contentOffset.x
            if reservesLeadingEdge, viewportX <= Self.popEdgeZone { return false }
            // ⚠️ AND A CAROUSEL WITH SOMEWHERE TO GO KEEPS ITS DRAG (#691) — the
            // shared pager's rule (`HorizontalPagerScrollView.shouldYield`): a
            // rightward drag on photograph 2/3 goes to 1/3, not to the previous
            // tab; a leftward drag on the LAST photograph has nowhere to go
            // and turns the tab. Asked at the drag's origin, in the direction
            // it is going.
            let pan = panGestureRecognizer
            let velocity = pan.velocity(in: self)
            if abs(velocity.x) > abs(velocity.y) {
                let location = pan.location(in: self)
                let translation = pan.translation(in: self)
                let origin = CGPoint(x: location.x - translation.x, y: location.y - translation.y)
                if !MediaCarouselTouchRouting.dragPassesThroughCarousel(
                    at: origin, in: self, towardsPageDelta: velocity.x > 0 ? -1 : 1
                ) {
                    return false
                }
            }
        }
        return super.gestureRecognizerShouldBegin(gestureRecognizer)
    }
}
