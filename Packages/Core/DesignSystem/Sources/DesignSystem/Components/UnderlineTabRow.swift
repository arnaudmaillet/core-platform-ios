import UIKit

/// A page selector with no glass (#2694): labels at their own width, a line
/// under the selected label, a hairline under the row.
///
/// ```
///   Posts   Channels   Reposts   Tagged   Sav|
///   ‾‾‾‾‾
/// ─────────────────────────────────────────── hairline
/// ```
///
/// - **The labels** (the owner, 2026-12-04: "prendre le taille intrasec en
///   largeur, laisser sortir sur la droite et gauche de l'ecran les labels
///   et retirer completement les chevrons"): each at its natural width, a
///   fixed gap between two, never cut. At rest the first starts on the page
///   margin; the row reaches the screen's edges (`screenMargin`), so the
///   labels run out under both, which says there is more. No arrows.
/// - **The scroll**: free, no snap (the owner's choice, "Libre").
/// - **Few tabs share the width** (the owner, 2026-12-04: "quand il y a peu
///   de tab, il faut que les tab prennent toute la largeur disponible et
///   soit repartie equitablement"): when every label fits between the page
///   margins, nothing scrolls and the tabs fill the column — in equal shares,
///   each label centred in its own, or, when a share would be narrower than
///   a label, at their natural widths with the room left shared equally.
/// - **The selection stays in view, just enough** (the owner's choice,
///   "Juste assez"): a tab partly hidden is brought in by the least move that
///   shows it whole inside the page margins; a tab in view moves nothing.
///   During a swipe the row moves WITH the pages, so the tab arrives as its
///   page lands and the line never runs off the screen first (the owner's
///   recording, 2026-12-04).
/// - **A tap flies the line to the tab** while the host slides the pages
///   (`HeroPageSelector.animatesPageChanges`): the pages' progress is not
///   followed until they land, so the line never goes back to travel again.
/// - **The indicator**: a line as wide as the selected label, in the primary
///   ink, on the hairline. It follows the pager's progress continuously,
///   label to label, with the selectors' stretch (`SelectorPillMotion`).
/// - **VoiceOver**: a tab bar ("Posts, tab, 1 of 7, selected"); moving
///   through the tabs scrolls the row.
///
/// The profile's header wears it at rest; past the threshold the bar's glass
/// strip (`PagedTabBar`) takes over, kept in step by `HeroPageSelector`.
public final class UnderlineTabRow: UIControl {
    /// The air between two labels; half of it either side of a label is
    /// part of its tap target.
    public static let labelGap: CGFloat = Spacing.xl
    /// The indicator's thickness.
    public static let indicatorHeight: CGFloat = 3

    public private(set) var titles: [String]
    public private(set) var selectedIndex = 0
    /// A tap on the selected tab.
    public var onReselect: ((Int) -> Void)?
    /// How far the screen's edges lie past the row's sides: the labels and
    /// the hairline reach them, and the first label rests on the row's
    /// leading edge (the page margin).
    public var screenMargin: CGFloat = 0 { didSet { if screenMargin != oldValue { needsRestingOffset = true; setNeedsLayout() } } }

    private let scroller = UIScrollView()
    private var tabs: [Tab] = []
    private let hairline = UIView()
    private var progress: CGFloat = 0
    /// The next layout puts the row at its start, the selected tab in view:
    /// a new row, new titles, a new margin.
    private var needsRestingOffset = true
    /// A swipe in flight: the tab it left and the row's offset then. The row
    /// moves from there toward the neighbour the pages head for.
    private var swipe: (base: Int, offset: CGFloat)?
    /// A tapped tab whose pages are still sliding: their progress is not
    /// followed until they land there (or a beat passes, a swipe taking over).
    private var tapTarget: Int?
    private var tapRelease: DispatchWorkItem?
    private lazy var motion = SelectorPillMotion(tint: .label) { [weak self] in self?.indicatorModel ?? .zero }

    public init(titles: [String]) {
        self.titles = titles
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
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: - The tabs

    public func setTitles(_ titles: [String]) {
        guard titles != self.titles else { return }
        self.titles = titles
        selectedIndex = min(selectedIndex, max(0, titles.count - 1))
        progress = CGFloat(selectedIndex)
        rebuildTabs()
    }

    /// Selects `index` without sending an action: the pager's settle, a
    /// mirror of the bar's strip.
    public func select(_ index: Int) {
        guard titles.indices.contains(index) else { return }
        selectedIndex = index
        applyProgress(CGFloat(index))
    }

    /// The pager's position in pages (`2.4` is between the third and the
    /// fourth tab): the indicator follows it, the nearest label is selected,
    /// and a settled page brings its tab into the row.
    public func setProgress(_ progress: CGFloat) {
        guard !titles.isEmpty else { return }
        if let target = tapTarget {
            // The pages slide to a tapped tab: the line flew there already.
            guard abs(progress - CGFloat(target)) < 0.001 else { return }
            endTap()
        }
        applyProgress(progress)
    }

    private func applyProgress(_ progress: CGFloat) {
        guard !titles.isEmpty else { return }
        self.progress = min(max(0, progress), CGFloat(titles.count - 1))
        let nearest = Int(self.progress.rounded())
        selectedIndex = nearest
        for (index, tab) in tabs.enumerated() { tab.isSelected = index == nearest }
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
        let neighbour = min(max(0, swipe.base + (ahead ? 1 : -1)), tabs.count - 1)
        let t = abs(progress - CGFloat(swipe.base))
        let target = Self.offsetShowing(
            tabs[neighbour].inkFrame, from: swipe.offset, width: scroller.bounds.width,
            margin: screenMargin, range: offsetRange
        )
        scroller.contentOffset.x = swipe.offset + (target - swipe.offset) * t
    }

    private func rebuildTabs() {
        tabs.forEach { $0.removeFromSuperview() }
        tabs = titles.enumerated().map { index, title in
            let tab = Tab(title: title)
            tab.isSelected = index == selectedIndex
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

    private func tapped(_ index: Int) {
        guard index != selectedIndex else { return onReselect?(index) ?? () }
        // The line flies to the tab now; the pages' progress, sliding there
        // behind it, is not followed until they land (the owner,
        // 2026-12-04: "ca serai mieux que le contenu slide vers le bon
        // onglet").
        tapTarget = index
        tapRelease?.cancel()
        let release = DispatchWorkItem { [weak self] in self?.endTap() }
        tapRelease = release
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.tapSlideAllowance, execute: release)
        selectedIndex = index
        applyProgress(CGFloat(index))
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

    // MARK: - Layout

    public override func layoutSubviews() {
        super.layoutSubviews()
        let hairlineHeight = Surface.hairline(for: traitCollection)
        scroller.frame = CGRect(
            x: -screenMargin, y: 0, width: bounds.width + 2 * screenMargin, height: bounds.height - hairlineHeight
        )
        let layout = Self.tabWidths(tabs.map(\.titleWidth), in: bounds.width)
        var x: CGFloat = 0
        for (tab, width) in zip(tabs, layout.widths) {
            tab.frame = CGRect(x: x, y: 0, width: width, height: scroller.bounds.height)
            x += width
        }
        // Filling: the tabs span the column, margin to margin. Scrolling: the
        // first label's ink on the row's leading edge, the last's on its
        // trailing edge at the end of the scroll.
        let inset = layout.fills ? screenMargin : max(0, screenMargin - Self.labelGap / 2)
        scroller.contentInset = UIEdgeInsets(top: 0, left: inset, bottom: 0, right: inset)
        scroller.contentSize = CGSize(width: x, height: scroller.bounds.height)
        scroller.isScrollEnabled = offsetRange.upperBound > offsetRange.lowerBound + 0.5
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

    /// Each tab's width for labels `titleWidths` wide in a column `width`
    /// wide: equal shares when every label fits in one; natural widths plus
    /// an equal part of the room left when they fit side by side; natural
    /// widths, scrolling, when they don't. `fills`: the tabs span the column.
    static func tabWidths(_ titleWidths: [CGFloat], in width: CGFloat) -> (widths: [CGFloat], fills: Bool) {
        let natural = titleWidths.map { $0 + labelGap }
        guard !titleWidths.isEmpty, width > 0,
              titleWidths.reduce(0, +) + labelGap * CGFloat(titleWidths.count - 1) <= width else {
            return (natural, false)
        }
        let share = width / CGFloat(titleWidths.count)
        if natural.allSatisfy({ $0 <= share }) { return (titleWidths.map { _ in share }, true) }
        let extra = (width - natural.reduce(0, +)) / CGFloat(titleWidths.count)
        return (natural.map { $0 + extra }, true)
    }

    /// The offsets the row scrolls between: its start, the first label on
    /// the page margin, and its end, the last label on the far margin.
    private var offsetRange: ClosedRange<CGFloat> {
        let lower = -scroller.contentInset.left
        let upper = scroller.contentSize.width + scroller.contentInset.right - scroller.bounds.width
        return lower...max(lower, upper)
    }

    // MARK: - The indicator

    /// The line under the label the progress stands on, in the row's
    /// content: between two labels, their centres and widths interpolated.
    private var indicatorModel: CGRect {
        guard !tabs.isEmpty else { return .zero }
        let lower = Int(progress.rounded(.down)), upper = min(lower + 1, tabs.count - 1)
        let t = progress - CGFloat(lower)
        let a = tabs[lower].inkFrame, b = tabs[upper].inkFrame
        let width = a.width + (b.width - a.width) * t
        let centre = a.midX + (b.midX - a.midX) * t
        let y = scroller.bounds.height - Self.indicatorHeight
        return CGRect(x: centre - width / 2, y: y, width: width, height: Self.indicatorHeight)
    }

    // MARK: - Scrolling

    /// Brings `index`'s label inside the page margins by the least move; a
    /// label already inside moves nothing ("Juste assez", the owner
    /// 2026-12-04).
    public func bringIntoView(_ index: Int, animated: Bool) {
        guard tabs.indices.contains(index), scroller.bounds.width > 0 else { return }
        let target = Self.offsetShowing(
            tabs[index].inkFrame, from: scroller.contentOffset.x, width: scroller.bounds.width,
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
    /// Tests: the geometry, the indicator, the labels.
    var debugOffset: CGFloat { scroller.contentOffset.x }
    var debugScrolls: Bool { scroller.isScrollEnabled }
    var debugIndicatorFrame: CGRect { indicatorModel }
    var debugTabs: [UIControl] { tabs }
    /// A label's ink in the row's coordinates (the row's 0 is the page margin).
    func debugInkInRow(at index: Int) -> CGRect { scroller.convert(tabs[index].inkFrame, to: self) }
    func debugInkFrame(at index: Int) -> CGRect { tabs[index].inkFrame }
    func debugScroll(to offset: CGFloat) { scroller.contentOffset.x = offset }
    func debugTap(_ index: Int) { tapped(index) }
    var debugAwaitsTapLanding: Bool { tapTarget != nil }
    #endif
}

/// One tab: its label at its natural width, centred in its tap target.
private final class Tab: UIControl {
    private let label = UILabel()
    var onFocus: (() -> Void)?

    init(title: String) {
        super.init(frame: .zero)
        label.text = title
        label.textAlignment = .center
        label.adjustsFontForContentSizeCategory = true
        label.isUserInteractionEnabled = false
        addSubview(label)
        isAccessibilityElement = true
        accessibilityLabel = title
        applySelection()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isSelected: Bool { didSet { if isSelected != oldValue { applySelection() } } }

    /// The selected label in semibold and the primary ink, the others in
    /// the secondary.
    private func applySelection() {
        label.font = UIFont.scaledFont(forTextStyle: .subheadline, weight: isSelected ? .semibold : .regular)
        label.textColor = isSelected ? .label : .secondaryLabel
        accessibilityTraits = isSelected ? [.button, .selected] : .button
        setNeedsLayout()
    }

    /// The label's width at the selected weight, so the row never shifts as
    /// the selection moves.
    var titleWidth: CGFloat {
        let font = UIFont.scaledFont(forTextStyle: .subheadline, weight: .semibold)
        return ceil(((label.text ?? "") as NSString).size(withAttributes: [.font: font]).width)
    }

    /// The label's ink, in the row's content.
    var inkFrame: CGRect {
        CGRect(x: frame.midX - titleWidth / 2, y: frame.minY, width: titleWidth, height: frame.height)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = bounds
    }

    override func accessibilityElementDidBecomeFocused() {
        super.accessibilityElementDidBecomeFocused()
        onFocus?()
    }
}
