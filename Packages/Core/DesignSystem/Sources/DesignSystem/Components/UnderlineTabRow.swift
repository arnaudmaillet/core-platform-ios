import UIKit

/// A page selector with no glass (#2694): each tab its glyph, the selected
/// one its glyph and title (#2953), a line under the selected tab, a
/// hairline under the row.
///
/// ```
///      ▣ Posts        📣        ⟲        🏷
///      ‾‾‾‾‾‾‾
/// ─────────────────────────────────────────── hairline
/// ```
///
/// - **Glyphs, and the selected tab's title** (#2953, the owner 2026-12-15,
///   X's profile; it reverses #2694's labels only): a tab is its glyph,
///   outline at rest and fill when selected (#2777); the selected tab adds
///   its title, one line, never cut. A tab with no glyph keeps its title
///   (`SelectorTab`).
/// - **The title unfolds with the pages**: while they are swiped, the title
///   of the tab they leave folds and the one they head for unfolds, in step
///   with the pager (`SelectorTab.labelShare(of:at:)`); the neighbours slide
///   to make room, nothing jumps. A tap is one move of the same kind while
///   the pages slide (`HeroPageSelector.animatesPageChanges`): the row flies
///   to the tab, and the pages' progress is not followed until they land.
/// - **Few tabs spread across the column** with EQUAL SPACING (#2953): when
///   every tab fits between the page margins with the widest title out,
///   nothing scrolls, the same air lies between every two tabs and half of
///   it at both ends (each tab's tap target is its ink and that air), the
///   selected tab wider than the others. One tab sits in the middle.
/// - **Too many to fit: a free scroll** (the owner, 2026-12-04, "Libre"):
///   each tab at its own width, a fixed gap between two; at rest the first
///   starts on the page margin and the row reaches the screen's edges
///   (`screenMargin`), so the tabs run out under both, which says there is
///   more. No arrows.
/// - **The selection stays in view, just enough** (the owner's choice,
///   "Juste assez"): a tab partly hidden is brought in by the least move that
///   shows it whole inside the page margins; a tab in view moves nothing.
///   During a swipe the row moves WITH the pages, so the tab arrives as its
///   page lands and the line never runs off the screen first (the owner's
///   recording, 2026-12-04).
/// - **The indicator**: a line under the selected tab's glyph and title, in
///   the primary ink, on the hairline. It follows the pager's progress
///   continuously, tab to tab, with the selectors' stretch
///   (`SelectorPillMotion`).
/// - **VoiceOver**: a tab bar; every tab reads its full title whether it
///   shows or not ("Channels, tab, 2 of 3"); moving through the tabs
///   scrolls the row.
///
/// The profile's header wears it at rest; past the threshold the bar's glass
/// strip (`PagedTabBar`, the same tabs) takes over, kept in step by
/// `HeroPageSelector`.
public final class UnderlineTabRow: UIControl {
    /// The air between two tabs when the row scrolls, and the least the
    /// spread leaves; half of it either side of a tab is part of its tap
    /// target.
    public static let labelGap: CGFloat = Spacing.xl
    /// Between a glyph and its title.
    public static let iconTitleGap: CGFloat = 6
    /// The indicator's thickness.
    public static let indicatorHeight: CGFloat = 3

    public private(set) var tabs: [SelectorTab]
    public var titles: [String] { tabs.map(\.title) }
    public private(set) var selectedIndex = 0
    /// A tap on the selected tab.
    public var onReselect: ((Int) -> Void)?
    /// How far the screen's edges lie past the row's sides: the tabs and the
    /// hairline reach them, and at rest the first tab of a scrolling row
    /// starts on the row's leading edge (the page margin).
    public var screenMargin: CGFloat = 0 { didSet { if screenMargin != oldValue { needsRestingOffset = true; setNeedsLayout() } } }

    private let scroller = UIScrollView()
    private var views: [Tab] = []
    private let hairline = UIView()
    private var progress: CGFloat = 0
    /// Whether the tabs fit the column with the widest title out: decided
    /// on the row's width and its tabs, never on the progress, so a swipe
    /// never flips the row between spreading and scrolling.
    private var fits = false
    /// The next layout puts the row at its start, the selected tab in view:
    /// a new row, new tabs, a new margin.
    private var needsRestingOffset = true
    /// A swipe in flight: the tab it left and the row's offset then. The row
    /// moves from there toward the neighbour the pages head for.
    private var swipe: (base: Int, offset: CGFloat)?
    /// A tapped tab whose pages are still sliding: their progress is not
    /// followed until they land there (or a beat passes, a swipe taking over).
    private var tapTarget: Int?
    private var tapRelease: DispatchWorkItem?
    /// A tap's move: the row's own progress, eased from where it stood to
    /// the tapped tab, while the pages slide.
    private var flight: (from: CGFloat, to: CGFloat, elapsed: CFTimeInterval)?
    private var flightLink: CADisplayLink?
    private var lastFlightTick: CFTimeInterval = 0
    private lazy var motion = SelectorPillMotion(tint: .label) { [weak self] in self?.indicatorModel ?? .zero }
    /// Whether a tap flies: in a window, Reduce Motion off. A test overrides
    /// it to step a flight by hand.
    lazy var tapFlies: () -> Bool = { [weak self] in self?.window != nil && !MotionPreference.reducesMotion }

    public convenience init(titles: [String]) {
        self.init(tabs: SelectorTab.titled(titles))
    }

    public init(tabs: [SelectorTab]) {
        self.tabs = tabs
        super.init(frame: .zero)
        clipsToBounds = false
        scroller.showsHorizontalScrollIndicator = false
        scroller.showsVerticalScrollIndicator = false
        scroller.alwaysBounceHorizontal = false
        scroller.contentInsetAdjustmentBehavior = .never
        scroller.clipsToBounds = true
        // The tabs are one tab bar to VoiceOver: "tab, 2 of 7".
        scroller.accessibilityTraits = .tabBar
        addSubview(scroller)
        scroller.addSubview(motion.body)
        hairline.backgroundColor = .separator
        hairline.isUserInteractionEnabled = false
        addSubview(hairline)
        rebuildTabs()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (row: UnderlineTabRow, _: UITraitCollection) in
            row.views.forEach { $0.refreshMeasures() }
            row.setNeedsLayout()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: - The tabs

    public func setTitles(_ titles: [String]) {
        setTabs(SelectorTab.titled(titles))
    }

    public func setTabs(_ tabs: [SelectorTab]) {
        guard tabs != self.tabs else { return }
        self.tabs = tabs
        selectedIndex = min(selectedIndex, max(0, tabs.count - 1))
        progress = CGFloat(selectedIndex)
        rebuildTabs()
    }

    /// Selects `index` without sending an action: the pager's settle, a
    /// mirror of the bar's strip.
    public func select(_ index: Int) {
        guard tabs.indices.contains(index) else { return }
        endFlight()
        selectedIndex = index
        applyProgress(CGFloat(index))
    }

    /// The pager's position in pages (`2.4` is between the third and the
    /// fourth tab): the titles fold and unfold with it, the indicator
    /// follows it, the nearest tab is selected, and a settled page brings
    /// its tab into the row.
    public func setProgress(_ progress: CGFloat) {
        guard !tabs.isEmpty else { return }
        if let target = tapTarget {
            // The pages slide to a tapped tab: the row flies there already.
            guard abs(progress - CGFloat(target)) < 0.001 else { return }
            endTap()
        }
        // A flight still on its way lands on that page itself.
        guard flight == nil else { return }
        applyProgress(progress)
    }

    private func applyProgress(_ progress: CGFloat) {
        guard !tabs.isEmpty else { return }
        self.progress = min(max(0, progress), CGFloat(tabs.count - 1))
        let nearest = Int(self.progress.rounded())
        selectedIndex = nearest
        for (index, tab) in views.enumerated() {
            tab.isSelected = index == nearest
            tab.share = SelectorTab.labelShare(of: index, at: self.progress)
        }
        layOutTabs()
        motion.modelMoved()
        if abs(self.progress - CGFloat(nearest)) < 0.001 {
            swipe = nil
            bringIntoView(nearest, animated: window != nil)
        } else {
            followSwipe()
        }
    }

    /// Moves the row with a swipe between pages: from its offset when the
    /// swipe left `base`, toward the least move that shows the neighbour
    /// the pages head for, in step with them. A tab in view on both ends
    /// moves nothing.
    private func followSwipe() {
        guard scroller.isScrollEnabled, !scroller.isDragging, !scroller.isDecelerating else { return }
        if swipe == nil { swipe = (Int(progress.rounded()), scroller.contentOffset.x) }
        guard var swipe else { return }
        // Past a whole page without landing: the swipe goes on from the tab
        // it passed.
        while abs(progress - CGFloat(swipe.base)) > 1 {
            swipe = (swipe.base + (progress > CGFloat(swipe.base) ? 1 : -1), scroller.contentOffset.x)
        }
        self.swipe = swipe
        let ahead = progress >= CGFloat(swipe.base)
        let neighbour = min(max(0, swipe.base + (ahead ? 1 : -1)), views.count - 1)
        let t = abs(progress - CGFloat(swipe.base))
        let target = Self.offsetShowing(
            views[neighbour].inkFrame, from: swipe.offset, width: scroller.bounds.width,
            margin: screenMargin, range: offsetRange
        )
        scroller.contentOffset.x = swipe.offset + (target - swipe.offset) * t
    }

    private func rebuildTabs() {
        endFlight()
        views.forEach { $0.removeFromSuperview() }
        views = tabs.enumerated().map { index, item in
            let tab = Tab(item)
            tab.isSelected = index == selectedIndex
            tab.share = SelectorTab.labelShare(of: index, at: CGFloat(selectedIndex))
            // ⚠️ `.touchUpInside`, NOT `.primaryActionTriggered`: a plain
            // `UIControl` never sends the latter (only `UIButton` and the
            // system controls do), so a tap on a label did nothing on the
            // device (the owner, 2026-12-04, #2694).
            tab.addAction(UIAction { [weak self] _ in self?.tapped(index) }, for: .touchUpInside)
            tab.onFocus = { [weak self] in self?.bringIntoView(index, animated: false) }
            scroller.insertSubview(tab, belowSubview: motion.body)
            return tab
        }
        needsRestingOffset = true
        motion.snapOnNextMove()
        setNeedsLayout()
    }

    /// Tab `index`'s icon plays its animation (#3179): a tap on it, or a swipe
    /// of the pages let go toward it (`HeroPageSelector`). Never a selection
    /// made in code.
    public func playIcon(at index: Int) {
        guard views.indices.contains(index) else { return }
        views[index].playIcon()
    }

    private func tapped(_ index: Int) {
        playIcon(at: index)
        guard index != selectedIndex else { return onReselect?(index) ?? () }
        // The row flies to the tab now; the pages' progress, sliding there
        // behind it, is not followed until they land (the owner,
        // 2026-12-04: "ca serai mieux que le contenu slide vers le bon
        // onglet").
        tapTarget = index
        tapRelease?.cancel()
        let release = DispatchWorkItem { [weak self] in self?.endTap() }
        tapRelease = release
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.tapSlideAllowance, execute: release)
        let from = progress
        selectedIndex = index
        if tapFlies() {
            startFlight(from: from, to: CGFloat(index))
        } else {
            applyProgress(CGFloat(index))
        }
        sendActions(for: .valueChanged)
    }

    /// Longer than the pages' slide: past it, the row follows the pages
    /// again whatever they did (a swipe that took over).
    static let tapSlideAllowance: TimeInterval = 0.6

    private func endTap() {
        tapTarget = nil
        tapRelease?.cancel()
        tapRelease = nil
    }

    // MARK: - A tap's flight

    /// As long as the pages' own slide (`UIScrollView`'s animated offset).
    static let flightDuration: CFTimeInterval = 0.3

    private func startFlight(from: CGFloat, to: CGFloat) {
        flight = (from, to, 0)
        guard flightLink == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(stepFlight))
        link.add(to: .main, forMode: .common)
        flightLink = link
        lastFlightTick = CACurrentMediaTime()
    }

    @objc private func stepFlight(_ link: CADisplayLink) {
        let now = link.timestamp
        advanceFlight(by: min(max(now - lastFlightTick, 0), 1.0 / 30))
        lastFlightTick = now
    }

    /// One step of the flight: the row's progress eased in and out from
    /// where the tap found it to the tapped tab.
    private func advanceFlight(by dt: CFTimeInterval) {
        guard var flight else { return }
        flight.elapsed += dt
        let done = CGFloat(min(1, flight.elapsed / Self.flightDuration))
        let eased = done < 0.5 ? 2 * done * done : 1 - pow(-2 * done + 2, 2) / 2
        self.flight = done < 1 ? flight : nil
        applyProgress(flight.from + (flight.to - flight.from) * eased)
        if done >= 1 { endFlight() }
    }

    private func endFlight() {
        flight = nil
        flightLink?.invalidate()
        flightLink = nil
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        // A display link retains its target: a row taken off screen mid-flight
        // lands at once rather than ticking on.
        if window == nil, let flight {
            endFlight()
            applyProgress(flight.to)
        }
    }

    // MARK: - Layout

    public override func layoutSubviews() {
        super.layoutSubviews()
        let hairlineHeight = Surface.hairline(for: traitCollection)
        scroller.frame = CGRect(
            x: -screenMargin, y: 0, width: bounds.width + 2 * screenMargin, height: bounds.height - hairlineHeight
        )
        fits = Self.fits(folded: views.map(\.foldedWidth), unfolded: views.map(\.unfoldedWidth), in: bounds.width)
        layOutTabs()
        hairline.frame = CGRect(
            x: -screenMargin, y: bounds.height - hairlineHeight, width: bounds.width + 2 * screenMargin, height: hairlineHeight
        )
        if needsRestingOffset, bounds.width > 0 {
            needsRestingOffset = false
            scroller.contentOffset.x = offsetRange.lowerBound
            bringIntoView(selectedIndex, animated: false)
        } else {
            scroller.contentOffset.x = min(max(scroller.contentOffset.x, offsetRange.lowerBound), offsetRange.upperBound)
        }
        motion.snap()
    }

    /// The tabs' frames for the titles' shares now: spread across the column
    /// when they fit, at their own widths with the fixed gap when not.
    private func layOutTabs() {
        let widths = Self.tabWidths(views.map(\.inkWidth), fits: fits, in: bounds.width)
        var x: CGFloat = 0
        for (tab, width) in zip(views, widths) {
            tab.frame = CGRect(x: x, y: 0, width: width, height: scroller.bounds.height)
            x += width
        }
        // Spreading: the tabs span the column, margin to margin. Scrolling:
        // the first tab's ink on the row's leading edge, the last's on its
        // trailing edge at the end of the scroll.
        let inset = fits ? screenMargin : max(0, screenMargin - Self.labelGap / 2)
        scroller.contentInset = UIEdgeInsets(top: 0, left: inset, bottom: 0, right: inset)
        scroller.contentSize = CGSize(width: x, height: scroller.bounds.height)
        scroller.isScrollEnabled = offsetRange.upperBound > offsetRange.lowerBound + 0.5
    }

    /// Whether tabs whose inks are `folded` wide with their titles in, and
    /// `unfolded` with them out, fit a column `width` wide with the widest
    /// title out and the fixed gap between two (the least the spread
    /// leaves). Asked of the widest title, so no swipe changes the answer.
    static func fits(folded: [CGFloat], unfolded: [CGFloat], in width: CGFloat) -> Bool {
        guard !folded.isEmpty, width > 0 else { return false }
        let widestTitle = zip(unfolded, folded).map { $0 - $1 }.max() ?? 0
        return folded.reduce(0, +) + widestTitle + labelGap * CGFloat(folded.count - 1) <= width + 0.5
    }

    /// Each tab's width for inks `inks` wide: when they fit, the ink and an
    /// equal share of the room left, so the same air lies between every two
    /// inks and half of it at both ends (EQUAL SPACING, #2953); when they
    /// don't, the ink and the fixed gap.
    static func tabWidths(_ inks: [CGFloat], fits: Bool, in width: CGFloat) -> [CGFloat] {
        guard fits, !inks.isEmpty else { return inks.map { $0 + labelGap } }
        let air = max(0, width - inks.reduce(0, +)) / CGFloat(inks.count)
        return inks.map { $0 + air }
    }

    /// The offsets the row scrolls between: its start, the first tab on
    /// the page margin, and its end, the last tab on the far margin.
    private var offsetRange: ClosedRange<CGFloat> {
        let lower = -scroller.contentInset.left
        let upper = scroller.contentSize.width + scroller.contentInset.right - scroller.bounds.width
        return lower...max(lower, upper)
    }

    // MARK: - The indicator

    /// The line under the tab the progress stands on, in the row's content:
    /// between two tabs, their centres and widths interpolated.
    private var indicatorModel: CGRect {
        guard !views.isEmpty else { return .zero }
        let lower = Int(progress.rounded(.down)), upper = min(lower + 1, views.count - 1)
        let t = progress - CGFloat(lower)
        let a = views[lower].inkFrame, b = views[upper].inkFrame
        let width = a.width + (b.width - a.width) * t
        let centre = a.midX + (b.midX - a.midX) * t
        let y = scroller.bounds.height - Self.indicatorHeight
        return CGRect(x: centre - width / 2, y: y, width: width, height: Self.indicatorHeight)
    }

    // MARK: - Scrolling

    /// Brings `index`'s tab inside the page margins by the least move; a
    /// tab already inside moves nothing ("Juste assez", the owner
    /// 2026-12-04).
    public func bringIntoView(_ index: Int, animated: Bool) {
        guard views.indices.contains(index), scroller.bounds.width > 0 else { return }
        let target = Self.offsetShowing(
            views[index].inkFrame, from: scroller.contentOffset.x, width: scroller.bounds.width,
            margin: screenMargin, range: offsetRange
        )
        guard abs(target - scroller.contentOffset.x) > 0.5 else { return }
        scroller.setContentOffset(CGPoint(x: target, y: 0), animated: animated && !MotionPreference.reducesMotion)
    }

    /// The offset nearest `offset` that shows `ink` whole between the
    /// margins of a scroller `width` wide, within `range`.
    static func offsetShowing(
        _ ink: CGRect, from offset: CGFloat, width: CGFloat, margin: CGFloat, range: ClosedRange<CGFloat>
    ) -> CGFloat {
        var target = offset
        if ink.minX < offset + margin {
            target = ink.minX - margin
        } else if ink.maxX > offset + width - margin {
            target = ink.maxX - width + margin
        }
        return min(max(target, range.lowerBound), range.upperBound)
    }

    #if DEBUG
    /// Tests: the geometry, the indicator, the tabs.
    var debugOffset: CGFloat { scroller.contentOffset.x }
    var debugScrolls: Bool { scroller.isScrollEnabled }
    var debugIndicatorFrame: CGRect { indicatorModel }
    var debugTabs: [UIControl] { views }
    /// A tab's ink (glyph and title) in the row's coordinates (the row's 0 is
    /// the page margin).
    func debugInkInRow(at index: Int) -> CGRect { scroller.convert(views[index].inkFrame, to: self) }
    func debugInkFrame(at index: Int) -> CGRect { views[index].inkFrame }
    /// How much of a tab's title shows (0 folded, 1 out).
    func debugTitleShare(at index: Int) -> CGFloat { views[index].share }
    /// A tab's glyph: its image and whether it is the fill.
    func debugGlyph(at index: Int) -> (image: UIImage?, isFill: Bool)? { views[index].debugGlyph }
    /// The tab whose icon moves.
    public var debugMovingIcon: Int? { views.firstIndex { $0.animatedGlyph?.isMoving == true } }
    /// How many times a tab's icon has started.
    public func debugIconStarts(at index: Int) -> Int { views[index].animatedGlyph?.debugStarts ?? 0 }
    func debugTitleWidth(at index: Int) -> CGFloat { views[index].titleWidth }
    func debugScroll(to offset: CGFloat) { scroller.contentOffset.x = offset }
    func debugTap(_ index: Int) { tapped(index) }
    var debugAwaitsTapLanding: Bool { tapTarget != nil }
    var debugIsFlying: Bool { flight != nil }
    func debugAdvanceFlight(by seconds: CFTimeInterval) { advanceFlight(by: seconds) }
    #endif
}

/// One tab: its glyph, and its title as far as `share` lets it out, the two
/// centred in its tap target.
private final class Tab: UIControl {
    let item: SelectorTab
    private let outline = UIImageView()
    private let fill = UIImageView()
    /// Clips the title to its share.
    private let titleClip = UIView()
    private let label = UILabel()
    var onFocus: (() -> Void)?
    /// How much of the title shows: 0 folded, 1 out. A tab with no glyph
    /// always shows its title.
    var share: CGFloat = 0 {
        didSet { if abs(share - oldValue) > 0.0001 { applyShare(); setNeedsLayout() } }
    }
    private(set) var titleWidth: CGFloat = 0
    private var glyphSize: CGSize = .zero

    init(_ item: SelectorTab) {
        self.item = item
        super.init(frame: .zero)
        for view in [outline, fill] {
            view.contentMode = .center
            view.isUserInteractionEnabled = false
            addSubview(view)
        }
        outline.tintColor = .secondaryLabel
        fill.tintColor = .label
        titleClip.clipsToBounds = true
        titleClip.isUserInteractionEnabled = false
        addSubview(titleClip)
        label.text = item.title
        label.numberOfLines = 1
        label.adjustsFontForContentSizeCategory = true
        label.isUserInteractionEnabled = false
        titleClip.addSubview(label)
        isAccessibilityElement = true
        // The full title, whether it shows or not (#2953).
        accessibilityLabel = item.title
        refreshMeasures()
        applySelection()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private var hasGlyph: Bool { item.symbol != nil }

    private static var glyphConfiguration: UIImage.SymbolConfiguration { AppSymbol.textStyle(.subheadline, scale: .large) }
    /// The glyph as it moves (#3179), made by the first tap or swipe onto it.
    private(set) var animatedGlyph: AnimatedGlyphIcon?

    /// Both faces alike, so the outline fading into the fill is one icon.
    func playIcon() {
        if animatedGlyph == nil, let symbol = AnimatedIcon.Symbol(tab: item.symbol) {
            animatedGlyph = AnimatedGlyphIcon(
                symbol, on: fill, outline: outline, configuration: { Self.glyphConfiguration },
                rest: { [weak self] in self?.showStillGlyphs() }
            )
        }
        animatedGlyph?.tapped()
    }

    private func showStillGlyphs() {
        outline.image = item.image(selected: false, Self.glyphConfiguration)
        fill.image = item.image(selected: true, Self.glyphConfiguration)
    }

    /// The glyphs and the title's width at the text size now.
    func refreshMeasures() {
        let font = UIFont.scaledFont(forTextStyle: .subheadline, weight: .semibold)
        label.font = font
        titleWidth = ceil((item.title as NSString).size(withAttributes: [.font: font]).width)
        animatedGlyph?.stop()
        showStillGlyphs()
        let sizes = [outline.image?.size, fill.image?.size].compactMap { $0 }
        glyphSize = CGSize(width: ceil(sizes.map(\.width).max() ?? 0), height: ceil(sizes.map(\.height).max() ?? 0))
        applyShare()
        setNeedsLayout()
    }

    override var isSelected: Bool { didSet { if isSelected != oldValue { applySelection() } } }

    private func applySelection() {
        accessibilityTraits = isSelected ? [.button, .selected] : .button
        if !hasGlyph {
            // A title-only tab: the selected one in the primary ink.
            label.textColor = isSelected ? .label : .secondaryLabel
        }
    }

    /// The glyph's outline crossfades to its fill, and the title fades in
    /// as it unfolds.
    private func applyShare() {
        guard hasGlyph else {
            outline.isHidden = true
            fill.isHidden = true
            label.alpha = 1
            return
        }
        label.textColor = .label
        outline.alpha = 1 - share
        fill.alpha = share
        label.alpha = share
    }

    /// The ink with the title folded in: the glyph alone, or a title-only
    /// tab's title.
    var foldedWidth: CGFloat { hasGlyph ? glyphSize.width : titleWidth }
    /// The ink with the title out.
    var unfoldedWidth: CGFloat { hasGlyph ? glyphSize.width + UnderlineTabRow.iconTitleGap + titleWidth : titleWidth }
    /// The ink now.
    var inkWidth: CGFloat { foldedWidth + (unfoldedWidth - foldedWidth) * (hasGlyph ? share : 1) }

    /// The ink, in the row's content: centred in the tab.
    var inkFrame: CGRect {
        CGRect(x: frame.midX - inkWidth / 2, y: frame.minY, width: inkWidth, height: frame.height)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let inkX = (bounds.width - inkWidth) / 2
        guard hasGlyph else {
            titleClip.frame = CGRect(x: inkX, y: 0, width: titleWidth, height: bounds.height)
            label.frame = titleClip.bounds
            return
        }
        let glyph = CGRect(
            x: inkX, y: (bounds.height - glyphSize.height) / 2, width: glyphSize.width, height: glyphSize.height
        )
        outline.frame = glyph
        fill.frame = glyph
        titleClip.frame = CGRect(x: glyph.maxX, y: 0, width: max(0, inkWidth - glyphSize.width), height: bounds.height)
        label.frame = CGRect(x: UnderlineTabRow.iconTitleGap, y: 0, width: titleWidth, height: bounds.height)
    }

    override func accessibilityElementDidBecomeFocused() {
        super.accessibilityElementDidBecomeFocused()
        onFocus?()
    }

    #if DEBUG
    var debugGlyph: (image: UIImage?, isFill: Bool)? {
        guard hasGlyph else { return nil }
        let isFill = share >= 0.5
        return (isFill ? fill.image : outline.image, isFill)
    }
    #endif
}
