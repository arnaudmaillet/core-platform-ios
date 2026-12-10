import UIKit

/// A horizontal pager: full-height pages in one paging scroll view, one page
/// per surface. Swiping between them IS the tab change.
///
/// Built for the Messages inbox (All / Requests / Suggestions) and reused by
/// the profile's relationship lists (Followers / Following / Friends). It knows
/// nothing about either — it takes views and reports a fractional position — so
/// it pairs with `PagedTabBar`, which consumes exactly that signal.
///
/// Nesting works because the axes never compete: this scroll view pages
/// horizontally only (its content height equals its frame height, and it never
/// bounces vertically), so UIKit's standard pan arbitration hands vertical
/// drags to each page's own list and horizontal drags here. That is the same
/// arrangement `ProfileGalleryPagerView` documents — minus the height-syncing,
/// which full-height pages don't need.
///
/// Unlike a `UIPageViewController`, a scroll view exposes a *continuous*
/// position: `onProgress` fires every frame of the drag with a fractional page
/// index, which is what lets the header's selection pill track the finger
/// rather than snap at the end.
public final class HorizontalPagerView: UIView {
    /// Fractional page position (e.g. `1.42` — 42% of the way from Requests to
    /// Suggestions), emitted on every scroll tick, drag or animation.
    public var onProgress: ((CGFloat) -> Void)?
    /// A page became active: a settled finger swipe or a finished programmatic
    /// page. Not fired when the index is unchanged.
    public var onSettled: ((Int) -> Void)?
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
    public var onActiveScrollViewChanged: ((UIScrollView) -> Void)?

    /// The pan that pages; exposed so the owner can subordinate it to the
    /// navigation stack's interactive pop.
    public var horizontalPan: UIPanGestureRecognizer { scrollView.panGestureRecognizer }

    /// Paging is suspended while the active surface is in multi-selection
    /// editing — swiping a half-made selection off screen has no good outcome.
    public var isPagingEnabled: Bool {
        get { scrollView.isScrollEnabled }
        set { scrollView.isScrollEnabled = newValue }
    }

    /// Whether a drag pushing PAST the pager's own ends is left to whatever
    /// lies under it, rather than rubber-banding here. Off by default — the
    /// inbox, the search results and the relationship lists keep their
    /// spring. A sector whose last page has horizontal gestures of its own
    /// (the For You sector's feed: its leftward swipe chain, #1703) turns it
    /// on, so the pager claims only the drags that change its page.
    public var yieldsPastEnds: Bool {
        get { scrollView.yieldsPastEnds }
        set { scrollView.yieldsPastEnds = newValue }
    }

    /// What a drag pulling PAST either end drives — the main tab beside a
    /// tab root (#2821). Set, a drag past an end in `endPullEnds` is this
    /// pager's own (never yielded past the end) and pulls the target instead
    /// of rubber-banding. Nil: unchanged.
    public var endPullTarget: (any PagerEndPullTarget)? {
        get { endPull.target }
        set {
            endPull.target = newValue
            scrollView.pullsPastEnds = newValue == nil ? [] : endPull.ends
        }
    }

    /// The ends that pull (`endPullTarget`): both by default.
    public var endPullEnds: Set<PagerEnd> {
        get { endPull.ends }
        set {
            endPull.ends = newValue
            if endPull.target != nil { scrollView.pullsPastEnds = newValue }
        }
    }

    /// Whether a drag starting in the leading strip is left to the navigation
    /// stack's back swipe (`PagedScreenDismissalPolicy.edgeZone`). On by
    /// default; a stack ROOT has no back swipe and turns it off, so its tabs
    /// page — and reach the tab before — from the very edge too (#1739, #2821).
    public var reservesLeadingEdge: Bool {
        get { scrollView.reservesLeadingEdge }
        set { scrollView.reservesLeadingEdge = newValue }
    }

    private let endPull = PagerEndPullTracker()

    /// The paging scroll view as a plain `UIScrollView`. Tests drive
    /// fractional offsets through it, which is the only way to exercise the
    /// continuous progress signal without a real gesture.
    public var pagingScrollView: UIScrollView { scrollView }

    /// The page the pager is on (or animating to). Offset math reads this.
    public private(set) var activeIndex: Int
    /// The last index handed to `onSettled`. Tracked separately from
    /// `activeIndex` because a tap sets the TARGET immediately and only
    /// arrives a beat later — comparing the landing against `activeIndex`
    /// alone would make every tap-driven page change look like a no-op, and
    /// the destination surface would never be woken or publish its chrome.
    private var reportedIndex: Int
    private let scrollView = HorizontalPagerScrollView()
    private let pages: [UIView]
    /// One maker per page for a pager built with `init(lazyPages:)`; nil once
    /// that page's view has been made and installed in its host.
    private var makers: [(() -> UIView)?]
    private var lastLayoutWidth: CGFloat = 0
    /// Weak, and compared by identity: a page rebuilt behind the pager gets a
    /// new scroller, and republishing the same one on every layout pass would
    /// hand UIKit a change it has to react to sixty times a second.
    private weak var publishedScroller: UIScrollView?

    /// - Parameter prefersClearTopEdge: whether the pager hides the system's
    ///   edge effect under the header over it (`UIScrollView.prefersClearTopEdge`).
    ///   True for every host but one: the media picker leaves its effect
    ///   alone, and says why where it builds its pager.
    public convenience init(pages: [UIView], initialIndex: Int = 0, prefersClearTopEdge: Bool = true) {
        self.init(pages: pages, makers: [], initialIndex: initialIndex, prefersClearTopEdge: prefersClearTopEdge)
    }

    /// A pager whose pages are MADE when they are about to be seen, not when
    /// the pager is.
    ///
    /// ⚠️ **THIS IS WHAT KEEPS A CONTAINER'S PUSH TO ONE PAGE'S COST (charter
    /// P3).** A container that hands over `children.map(\.view)` loads every
    /// child's view in its own init — the relationship lists rendered three
    /// skeleton pages, the inbox four surfaces, in the turn that pushed them.
    /// Here each page is a closure; the one at `initialIndex` runs at once
    /// (the page on screen must be there at frame 0), and every other runs the
    /// first time a scroll, a scrub or a `setActivePage` brings it within
    /// reach — from `scrollViewDidScroll`, which is not an animation block, so
    /// a page made mid-swipe lays out outside anyone's animation (P15).
    ///
    /// Each lazy page lives in a plain host view so the page chain, the
    /// constraints and `OnScreenScroller` see the same hierarchy either way.
    public convenience init(lazyPages: [() -> UIView], initialIndex: Int = 0, prefersClearTopEdge: Bool = true) {
        let hosts = lazyPages.map { _ in UIView() }
        self.init(pages: hosts, makers: lazyPages, initialIndex: initialIndex, prefersClearTopEdge: prefersClearTopEdge)
        installPageIfNeeded(activeIndex)
    }

    private init(pages: [UIView], makers: [() -> UIView], initialIndex: Int, prefersClearTopEdge: Bool) {
        self.pages = pages
        self.makers = makers
        let start = pages.indices.contains(initialIndex) ? initialIndex : 0
        activeIndex = start
        reportedIndex = start
        super.init(frame: .zero)

        scrollView.isPagingEnabled = true
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.delegate = self
        scrollView.alwaysBounceVertical = false
        // ⚠️ THE PAGER NEEDS IT AS WELL AS ITS PAGES. Its scroll view spans the
        // header too, and its OWN top edge effect is drawn: with only the pages
        // hidden, the pager's band still cut the header off (measured on the
        // Messages inbox and For You). See `prefersClearTopEdge`.
        if prefersClearTopEdge { scrollView.prefersClearTopEdge() }
        scrollView.contentInsetAdjustmentBehavior = .never
        // Rows must highlight the instant a finger lands, exactly as they do
        // in a plain table: without this the enclosing scroll view holds
        // touches back to decide whether they're a page drag, and every tap
        // inside the inbox feels a frame late.
        scrollView.delaysContentTouches = false
        scrollView.onForwardsTopFadeClearance = { [weak self] in self?.forwardTopFadeClearance() }
        scrollView.pin(to: self)

        NSLayoutConstraint.activate([
            scrollView.contentLayoutGuide.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor)
        ])
        buildPageChain()
    }

    /// Keeps the offset page-aligned through width changes — the first real
    /// layout and rotation — because offsets are in points and `activeIndex` is
    /// not.
    ///
    /// ⚠️ **This is what makes a launch-time route land on the right page.**
    /// `-open-messages requests`, and a push payload opening a category, reach
    /// `setCategory` after the view exists but before it has ever been laid
    /// out. `setActivePage` records the index and returns without scrolling,
    /// since a zero-width pager has no offset to scroll to — so without this
    /// the header's lens sat on Requests while the All list stayed on screen,
    /// and only a manual swipe put the two back in agreement. For You's own
    /// pager (removed in #2453) carried the same override for the same reason.
    override public func layoutSubviews() {
        super.layoutSubviews()
        // Outside the width guard below: the scroller is published on the FIRST
        // layout, whose width has not changed from any earlier one.
        publishActiveScrollView()
        guard bounds.width != lastLayoutWidth, bounds.width > 0 else { return }
        lastLayoutWidth = bounds.width
        reassertActivePage()
    }

    /// Re-states where the pager is: snaps the offset onto the active page and
    /// republishes its progress.
    ///
    /// Needed because an animated page change can be interrupted — a row tap
    /// pushes a thread mid-scroll, and the scroll animation that was in flight
    /// never reports its settle. The offset lands on the target but the last
    /// progress anyone heard is from part-way through, so the header's lens is
    /// left pointing at a different tab than the one on screen. Called when
    /// the inbox returns, which is BEFORE the pop draws its first frame.
    /// Makes a lazy page's view and pins it into its host; nothing for an
    /// eager pager or a page already made.
    private func installPageIfNeeded(_ index: Int) {
        guard makers.indices.contains(index), let make = makers[index] else { return }
        makers[index] = nil
        let page = make()
        page.pin(to: pages[index])
        if scrollView.forwardsTopFadeClearance { forwardTopFadeClearance(to: index) }
    }

    /// ⚠️ THE TITLED BLUR'S CLEARANCE REACHES THE PAGES (#2240). The blur is
    /// drawn by this pager's scroll view — UIKit draws none for a list
    /// nested in it (#1628) — but this content never scrolls under the bar:
    /// each page's list does, and its first row is what sat in the fade at
    /// rest (Relationships, the owner's report). So every page made gets
    /// the clearance on its own vertical list; a lazy page, when it is made.
    private func forwardTopFadeClearance() {
        pages.indices.forEach(forwardTopFadeClearance(to:))
    }

    private func forwardTopFadeClearance(to index: Int) {
        // A lazy page not made yet gets it from `installPageIfNeeded`.
        if makers.indices.contains(index), makers[index] != nil { return }
        OnScreenScroller.vertical(in: pages[index])?.installTopFadeClearance()
    }

    /// The pages a fractional progress touches: both neighbours of a
    /// position between two pages, one page when settled on it.
    private func installPages(around progress: CGFloat) {
        guard !makers.isEmpty else { return }
        installPageIfNeeded(Int(progress.rounded(.down)))
        installPageIfNeeded(Int(progress.rounded(.up)))
    }

    public func reassertActivePage() {
        guard bounds.width > 0, pages.indices.contains(activeIndex) else { return }
        scrollView.setContentOffset(CGPoint(x: offsetX(for: activeIndex), y: 0), animated: false)
        reportedIndex = activeIndex
        onProgress?(CGFloat(activeIndex))
        publishActiveScrollView()
    }

    /// Names the active page's own vertical scroller, when it is not the one
    /// already named.
    ///
    /// ⚠️ NEVER FROM `onProgress`. Mid-swipe two pages share the screen and
    /// neither is the answer. For You's own pager (removed in #2453) published
    /// at its commit points for the same reason.
    private func publishActiveScrollView() {
        guard pages.indices.contains(activeIndex),
              let scroller = OnScreenScroller.vertical(in: pages[activeIndex]),
              scroller !== publishedScroller
        else { return }
        publishedScroller = scroller
        onActiveScrollViewChanged?(scroller)
    }

    /// Pages chain horizontally, each exactly one viewport wide and tall — the
    /// content guide's height is tied to the frame, so this axis never scrolls
    /// and the pages' own lists own all vertical motion.
    private func buildPageChain() {
        var pageConstraints: [NSLayoutConstraint] = []
        let content = scrollView.contentLayoutGuide
        let frame = scrollView.frameLayoutGuide
        var leading = content.leadingAnchor
        for page in pages {
            scrollView.addSubview(page)
            page.translatesAutoresizingMaskIntoConstraints = false
            pageConstraints += [
                page.topAnchor.constraint(equalTo: content.topAnchor),
                page.bottomAnchor.constraint(equalTo: content.bottomAnchor),
                page.leadingAnchor.constraint(equalTo: leading),
                page.widthAnchor.constraint(equalTo: frame.widthAnchor),
                page.heightAnchor.constraint(equalTo: frame.heightAnchor)
            ]
            leading = page.trailingAnchor
        }
        pageConstraints.append(leading.constraint(equalTo: content.trailingAnchor))
        NSLayoutConstraint.activate(pageConstraints)
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Header tap → smooth page. The scroll animation reports progress every
    /// frame, so a tap drives the header through exactly the same path a finger
    /// does; `onSettled` fires on arrival, so lazy surfaces wake the same way
    /// they do after a swipe.
    ///
    /// ⚠️ **`setContentOffset(animated:)`, and it must stay that way** — this was
    /// character-for-character what For You's own pager did (removed in #2453),
    /// and the two screens wore the same `PagedTabBar`. A display-link spring
    /// was built here and removed: it moved the lens just as continuously (34
    /// fractional samples across the flight, monotonic) but on a different
    /// curve to the other screen's, and one tab bar that eases differently
    /// depending on which tab you are in is worse than either curve on its own.
    /// The claim it was built on — that UIKit's scroll animation does not
    /// report intermediate offsets to `scrollViewDidScroll` — was simply wrong.
    public func setActivePage(_ index: Int, animated: Bool) {
        guard pages.indices.contains(index), index != activeIndex else { return }
        installPageIfNeeded(index)
        activeIndex = index
        guard bounds.width > 0 else { return }
        scrollView.setContentOffset(CGPoint(x: offsetX(for: index), y: 0), animated: animated)
        publishActiveScrollView()
        if !animated {
            onProgress?(CGFloat(index))
            settle()
        }
    }

    // MARK: - Driven by the bar's own drag

    /// Drives the pager from something other than its own pan — the tab bar's
    /// selection pill, which can be picked up and dragged like the pages
    /// themselves. Unanimated by design: this is called per frame of a finger.
    ///
    /// Lives here rather than in the caller so the index↔offset conversion (and
    /// with it the RTL mirroring) stays in one place; a caller writing
    /// `contentOffset` itself would be right in English and wrong in Arabic.
    ///
    /// ⚠️ It does NOT move `activeIndex`. Mid-drag there is no active page —
    /// two of them share the screen — and the index that matters is the one
    /// `settleAfterScrub` commits to. Everything a swipe does per frame still
    /// happens, because assigning the offset runs `scrollViewDidScroll` exactly
    /// as a finger on the pages would.
    public func scrub(to progress: CGFloat) {
        guard bounds.width > 0, pages.count > 1 else { return }
        let clamped = min(max(progress, 0), CGFloat(pages.count - 1))
        installPages(around: clamped)
        let slot = isRTL ? CGFloat(pages.count - 1) - clamped : clamped
        scrollView.setContentOffset(CGPoint(x: slot * bounds.width, y: 0), animated: false)
    }

    /// Ends a scrub on a whole page, carrying the fling through: a flick that
    /// barely moved still lands on the next page, the same way the pager's own
    /// pan behaves.
    ///
    /// ⚠️ **`settle()` will not do this job.** It runs off the scroll view's own
    /// deceleration, and a scrub never decelerates — the offset was being
    /// written directly, frame by frame — so a release with nothing here would
    /// leave the pages parked between two of them with no callback coming to
    /// rescue them. `onSettled` still fires, from the end of the animation this
    /// starts.
    public func settleAfterScrub(velocityInPages: CGFloat) {
        guard bounds.width > 0, pages.count > 1 else { return }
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
        let here = progress
        let projected = min(max(here + velocityInPages * 0.5, here - 1), here + 1)
        let landing = min(max(Int(projected.rounded()), 0), pages.count - 1)
        activeIndex = landing
        publishActiveScrollView()
        // Always travel, even when the landing is the page it started on: that
        // case is a scrub that did not commit, and it still has to come back
        // from wherever the finger left it. It is also the case
        // `setActivePage` cannot serve — it returns early on an unchanged
        // index, which is exactly the state this arrives in.
        //
        // ⚠️ **UNLESS THERE IS NOTHING TO TRAVEL, and then the landing is
        // announced HERE.** A drag released past the last tab clamps to an
        // offset the pages are already sitting on, and an animated scroll of
        // zero distance is not something to hang a callback on — `onSettled` is
        // what five of the six hosts commit their model from, so a release that
        // silently skipped it would leave the screen on one tab and its view
        // model on another.
        let target = offsetX(for: landing)
        guard abs(scrollView.contentOffset.x - target) > 0.5 else { return settle() }
        scrollView.setContentOffset(CGPoint(x: target, y: 0), animated: true)
    }

    // MARK: - Index ↔ offset

    /// Right-to-left languages lay the pages out mirrored (the constraints use
    /// leading/trailing), but `contentOffset.x` still counts from the left
    /// edge. Every conversion goes through these two, so the rest of the pager
    /// — and the whole header — can think in logical page indices only.
    private var isRTL: Bool { effectiveUserInterfaceLayoutDirection == .rightToLeft }

    private func offsetX(for index: Int) -> CGFloat {
        let slot = isRTL ? pages.count - 1 - index : index
        return CGFloat(slot) * bounds.width
    }

    /// The fractional *logical* page position for the current offset.
    private var progress: CGFloat {
        guard bounds.width > 0 else { return CGFloat(activeIndex) }
        let slot = scrollView.contentOffset.x / bounds.width
        let clamped = min(max(slot, 0), CGFloat(pages.count - 1))
        return isRTL ? CGFloat(pages.count - 1) - clamped : clamped
    }
}

// MARK: - UIScrollViewDelegate

extension HorizontalPagerView: UIScrollViewDelegate {
    public func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard bounds.width > 0 else { return }
        endPull.scrollViewDidScroll(scrollView)
        installPages(around: progress)
        onProgress?(progress)
    }

    public func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        settle()
    }

    /// A drag released without enough velocity to decelerate still lands on a
    /// page; without this the header would keep the old selection.
    public func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        endPull.scrollViewDidEndDragging(scrollView)
        if !decelerate { settle() }
    }

    public func scrollViewWillEndDragging(
        _ scrollView: UIScrollView, withVelocity velocity: CGPoint, targetContentOffset: UnsafeMutablePointer<CGPoint>
    ) {
        endPull.scrollViewWillEndDragging(scrollView, targetContentOffset: targetContentOffset)
    }

    public func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        settle()
    }

    private func settle() {
        let landed = Int(progress.rounded())
        guard pages.indices.contains(landed), landed != reportedIndex else { return }
        activeIndex = landed
        reportedIndex = landed
        publishActiveScrollView()
        onSettled?(landed)
    }
}

// MARK: - Yielding scroll view

/// A paging scroll view that knows when a horizontal drag is not its own.
///
/// Two rules, both about giving the gesture up:
///
/// 1. **The leading edge strip** belongs to a navigation stack's interactive
///    pop, outright. A tab root has nothing to pop today, but the rule costs
///    nothing and keeps the container correct the day it is pushed — the same
///    guarantee `ProfileGalleryPagerView` makes.
/// 2. **Content under the touch with somewhere left to go IN THE DRAG'S
///    DIRECTION** owns it. Not "content that scrolls horizontally", which was
///    the first version of this rule and half of one: a carousel parked at
///    either end still scrolls, and still had nothing to spend the drag on.
///
/// ⚠️ PUBLIC because this app has more than one pager, and the second one did
/// not have these rules. The tab-swipe fix was written here first and changed
/// nothing on the surface it was reported against: the Messages inbox uses this
/// pager, For You had its own pager (removed in #2453), and a post card lived
/// in the latter. Two twins, one defect, one of them fixed — which a real drag
/// on the simulator caught and a unit test on this class had just called green.
/// Sharing the class is what stops it happening a third time.
public final class HorizontalPagerScrollView: UIScrollView {
    /// See `HorizontalPagerView.yieldsPastEnds`.
    public var yieldsPastEnds = false
    /// The ends a drag pulls past (`HorizontalPagerView.endPullTarget`).
    public var pullsPastEnds: Set<PagerEnd> = []
    /// See `HorizontalPagerView.reservesLeadingEdge`.
    public var reservesLeadingEdge = true
    /// Set by the titled contract (`prefersSoftTopEdge`, #2240): this scroll
    /// view carries the header's soft blur, and the pages' own lists are
    /// what scroll under it — so they, not this one, keep their first row
    /// below the fade. `HorizontalPagerView` hands them the space.
    var forwardsTopFadeClearance = false {
        didSet { if forwardsTopFadeClearance, !oldValue { onForwardsTopFadeClearance?() } }
    }
    var onForwardsTopFadeClearance: (() -> Void)?

    /// Matches the system's edge-gesture strip — see
    /// `PagedScreenDismissalPolicy.edgeZone`, which is the one definition. This
    /// pager yielding a band the screen above it does not claim is a drag that
    /// belongs to nobody.
    private static var popEdgeZone: CGFloat { PagedScreenDismissalPolicy.edgeZone }

    override public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        // ⚠️ Asked at the drag's ORIGIN: by this callback the pan has already
        // travelled its slop, and the finger is well past the leading strip
        // it started in.
        if let pan = gestureRecognizer as? UIPanGestureRecognizer, pan === panGestureRecognizer {
            let location = pan.location(in: self)
            let translation = pan.translation(in: self)
            let origin = CGPoint(x: location.x - translation.x, y: location.y - translation.y)
            if shouldYield(at: origin, velocity: pan.velocity(in: self)) { return false }
        }
        return super.gestureRecognizerShouldBegin(gestureRecognizer)
    }

    /// Whether a drag beginning at `point` belongs to something other than this
    /// pager, with no direction to go on. Split out of the delegate callback so
    /// it can be asked directly: the callback only fires for the scroll view's
    /// OWN recognizer, and a test cannot make a real one report a location.
    ///
    /// - Parameter point: in this scroll view's content coordinates.
    public func shouldYield(at point: CGPoint) -> Bool {
        shouldYield(at: point, velocity: .zero)
    }

    /// The same question asked of a drag whose DIRECTION is known, which is what
    /// the recognizer itself always has.
    ///
    /// - Parameters:
    ///   - point: in this scroll view's content coordinates.
    ///   - velocity: the pan's, in this view's space. `.zero` means "direction
    ///     unknown" and answers exactly as this rule did before it could tell
    ///     the two apart, so a caller holding a location and no pan keeps the
    ///     behaviour it had.
    public func shouldYield(at point: CGPoint, velocity: CGPoint) -> Bool {
        // ⚠️ FIRST AND ABSOLUTE, ahead of any question about direction or
        // travel. Remove the offset to get the viewport-relative x the edge zone
        // is defined in.
        // (Not on a stack root, which has no back swipe: `reservesLeadingEdge`.)
        if reservesLeadingEdge, point.x - contentOffset.x <= Self.popEdgeZone { return true }
        // A horizontal drag that STARTS on content with somewhere to go belongs
        // to that content, not to the tab pager.
        //
        // Two `UIScrollView` pans do not recognise simultaneously and UIKit
        // picks no winner by depth, so without this the pager took every drag
        // and a post card's carousel could not be swiped at all — it changed
        // tab instead. Reported exactly that way.
        //
        // ⚠️ "SOMEWHERE TO GO" USED TO MEAN "SCROLLS HORIZONTALLY AT ALL", and
        // the half it was missing is the one `ProfileDismissalPolicy` states for
        // tabs: a carousel on its FIRST page has nothing to its left, so a
        // rightward drag there could only rubber-band. Holding it swallowed a
        // movement the tenant had no use for and left the surface around it —
        // the previous tab, the screen's dismissal — with nothing. The mirror
        // holds at the other end for the same reason, and holds harder here than
        // anywhere else: leftward is the direction a pager moves FORWARD in, so
        // the drag buys a real page change rather than a dead spring.
        //
        // ⚠️ THIS IS STILL DECIDED ONCE, AT BEGIN, and the older rule it does
        // not touch: the inner view owns the gesture for its whole DURATION,
        // including past its last page. Handing the pager the overflow mid-drag
        // would mean a gesture that starts as a carousel and finishes as a tab
        // change, and one whose meaning depends on how far it got is worse than
        // one that ends against a stop. Direction is read from the pan's
        // velocity at that single moment; nothing re-asks it later.
        // Past its own ends, the drag can only rubber-band here: given away
        // when the owner asked (`yieldsPastEnds`).
        // A drag past an end that pulls the tab beside instead keeps it
        // (`pullsPastEnds`, #2821).
        if yieldsPastEnds, velocity.x != 0, !Self.hasTravel(self, towardsVelocityX: velocity.x),
           !pullsPastEnds.contains(velocity.x > 0 ? .leading : .trailing) {
            return true
        }
        // Something around this pager, or inside its page, that holds
        // horizontal drags right now — a side list open over the page — closes
        // with this one (`HorizontalDragClaiming`, #2007).
        if Self.ancestorClaimsHorizontalDrag(of: self, velocity: velocity) { return true }
        if let hit = hitTest(point, with: nil),
           Self.ownsHorizontalDrag(hit, within: self, velocity: velocity) {
            return true
        }
        return false
    }

    /// Whether `view` sits inside something — other than `container` — that owns
    /// a horizontal drag heading the way `velocity` says: a scroll view with
    /// travel left in that direction, or a view that declares it owns drags.
    ///
    /// The travel test matters twice over. The feed's own vertical collection
    /// view is a scroll view on this path too, and its content is exactly as
    /// wide as it is — without a width test the pager would refuse every drag in
    /// the list. And a carousel parked against one of its ends is that same
    /// case, in one direction only.
    ///
    /// ⚠️ THE DECLARED CASE IS UNCONDITIONAL, and must stay so: a control that
    /// scrubs with a pan recognizer rather than by scrolling has no content size
    /// and no offset to interrogate, so there is no direction in which it can be
    /// shown to have "nothing left". Asking it the travel question would answer
    /// from a `contentOffset` of zero it never moves, and silently take every
    /// rightward drag away from it.
    private static func ownsHorizontalDrag(
        _ view: UIView, within container: UIView, velocity: CGPoint
    ) -> Bool {
        var node: UIView? = view
        while let current = node, current !== container {
            if current is HorizontalDragOwning { return true }
            if Self.claims(current, velocity: velocity) { return true }
            if let scrollView = current as? UIScrollView,
               hasTravel(scrollView, towardsVelocityX: velocity.x) {
                return true
            }
            node = current.superview
        }
        return false
    }

    /// Whether anything up `view`'s responder chain — a view, or the
    /// controller that owns one — claims a horizontal drag heading the way
    /// `velocity` says (`HorizontalDragClaiming`).
    private static func ancestorClaimsHorizontalDrag(of view: UIView, velocity: CGPoint) -> Bool {
        var responder: UIResponder? = view.next
        while let current = responder {
            if let claimer = current as? HorizontalDragClaiming, claimer.claimsHorizontalDrag(velocity: velocity) {
                return true
            }
            responder = current.next
        }
        return false
    }

    /// Whether `view`, or the controller whose view it is, claims the drag.
    private static func claims(_ view: UIView, velocity: CGPoint) -> Bool {
        if let claimer = view as? HorizontalDragClaiming, claimer.claimsHorizontalDrag(velocity: velocity) { return true }
        if let owner = view.next as? UIViewController, owner.viewIfLoaded === view,
           let claimer = owner as? HorizontalDragClaiming, claimer.claimsHorizontalDrag(velocity: velocity) {
            return true
        }
        return false
    }

    /// The slack every travel test allows, so a sub-point offset left behind by
    /// a snap does not read as somewhere to go.
    private static let travelSlack: CGFloat = 0.5

    /// Whether `scrollView` can still move horizontally under a finger pushing
    /// it at `velocityX`.
    ///
    /// ⚠️ The signs run opposite, which is the easy thing to get backwards: a
    /// RIGHTWARD finger (`velocityX > 0`) drags the content back towards its
    /// start, so it needs offset BEHIND the current one; a leftward finger needs
    /// room before the maximum.
    ///
    /// Zero is "direction unknown" and answers the older, weaker question — is
    /// there anywhere to go at all.
    private static func hasTravel(
        _ scrollView: UIScrollView, towardsVelocityX velocityX: CGFloat
    ) -> Bool {
        let maximum = scrollView.contentSize.width - scrollView.bounds.width
        guard maximum > travelSlack else { return false }
        let offset = scrollView.contentOffset.x
        if velocityX > 0 { return offset > travelSlack }
        if velocityX < 0 { return offset < maximum - travelSlack }
        return true
    }
}

/// Something that holds horizontal drags for as long as a state of its own
/// lasts — a side list open over a page, a drawer pulled out — so that every
/// `HorizontalPagerView` around it or inside it gives its drag away meanwhile
/// (#2007).
///
/// The nested-scrolling contract other platforms state outright (Android's
/// `NestedScrollingParent.onNestedPreScroll`, Compose's
/// `NestedScrollConnection.onPreScroll`): the surface holding the state has
/// first refusal on a drag, before the scroller the finger is on. UIKit has no
/// hand-off between two scroll views' pans mid-gesture, so here the question
/// is asked once, as the pager's pan begins, of the responder chain above it
/// (a view or a controller) and of the views between the touch and the pager.
/// Adopted by the screen that owns the state; no pager needs to know it.
@MainActor
public protocol HorizontalDragClaiming: AnyObject {
    /// Whether a horizontal drag beginning now, heading the way `velocity`
    /// says, is this one's.
    func claimsHorizontalDrag(velocity: CGPoint) -> Bool
}

/// A view that handles horizontal drags itself, without being a scroll view.
///
/// `HorizontalPagerScrollView` yields to horizontally scrollable content by
/// MEASURING it — content wider than its frame. A control that scrubs with a
/// pan recognizer has nothing to measure, so it declares instead. Conforming is
/// a statement about gestures only; it adds no requirements.
public protocol HorizontalDragOwning: UIView {}
