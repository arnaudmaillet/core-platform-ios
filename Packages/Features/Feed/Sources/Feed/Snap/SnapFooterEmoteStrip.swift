import CoreModels
import DesignSystem
import EmoteKit
import ThreadKit
import UIKit

/// The footer's emote strip (#2651, the owner):
/// in the page's footer, behind the "Add a comment…" field, a HORIZONTAL strip of the
/// reaction emotes the removed vertical wheel showed
/// (`SnapShortcutRailView.payload`, its order, its `EmoteTileView`s). A tap
/// reacts at once (`onEmote`) — anywhere in the emote's slot (#2665, the
/// owner): the emote, its count and the band's height, one pitch wide.
///
/// ```
///   ───── page strip ─────
///   😆  😳  🤣  ❤️  🔥  👏  😊  ⚡  ⭐  🎉 →→     scrolls, momentum, no indicator
///   ↑ the caption's leading edge
/// ```
///
/// - **Raw**, like the wheel: the art's own alpha on the dark band, no glass,
///   no bubble. Still on their poster frames at rest, playing while the strip
///   moves (`EmoteScrollPlayback`, the wheel's rule).
/// - **The page's view**, in the footer: it flies inside the card with the
///   rest of the page, from the replica, at rest — the page lands on the
///   same picture.
/// - ⚠️ **The gestures**: its pan begins on a HORIZONTAL drag only, so the
///   page's vertical paging keeps every vertical swipe; and its touches start
///   `SnapFooterEmoteStrip.backSwipeEdge` in from the screen's left edge, so a
///   drag from the edge is the stack's back swipe.
///
/// - **Owns its drags** (`HorizontalDragOwning`): a pager around the page
///   (the drawer's "page −1" pull) and the full-surface back swipe never take
///   a drag that begins on it, at either end.
/// - **The like is its heart** (`heartID`, the wheel's ❤️): its count is the
///   post's real like count, its tap the like pill's tap (`onLike`), its long
///   press the pill's stake menu (`likeMenu`) — the column has no pill then.
/// - ⚠️ **A finger on it while it moves catches it**, as on any scroll view:
///   a new drag follows the finger, a tap only stops it (`caughtMoving`).
final class SnapFooterEmoteStrip: UIScrollView, UIScrollViewDelegate, HorizontalDragOwning {
    /// A tap on an emote: the reaction, at once.
    var onEmote: ((Emote) -> Void)?
    /// The heart's tap: a like, the pill's own action (`SnapPageFooter`).
    var onLike: (() -> Void)?
    /// The heart's long press: the pill's stake menu, built when it opens.
    var likeMenu: (() -> [UIMenuElement])?
    /// The like's emote: the wheel's ❤️ (`SnapShortcutRailView.reactionIDs`).
    static let heartID = "noto:2764_fe0f"

    /// The wheel's size, leaving room for the count under it; the gap
    /// between two.
    static let iconSide: CGFloat = 28
    static let iconGap: CGFloat = Spacing.lg
    /// The count under each emote: 11 pt semibold, white at 70 %, 2 pt under.
    static let countFont = UIFont.systemFont(ofSize: 11, weight: .semibold)
    static let countGap: CGFloat = 2
    static var countHeight: CGFloat { ceil(countFont.lineHeight) }
    /// Emote, gap and count, centred on the footer's line.
    static var blockHeight: CGFloat { iconSide + countGap + countHeight }
    /// The strip's height: the block and room for the tap's pop, which the
    /// leading fade (a mask on the bounds) would otherwise clip.
    static var height: CGFloat { blockHeight + 2 * ceil(iconSide * 0.2) }

    private(set) var emotes: [Emote] = []
    /// One button per emote, as wide as its slot (the pitch) and as tall as
    /// the strip: a tap on the count, or between two emotes, is the emote's
    /// (#2665). The emote's tile sits in it, the count over it (no touches).
    private(set) var icons: [UIButton] = []
    private var tiles: [EmoteTileView] = []
    private var countLabels: [UILabel] = []
    /// The counts shown, by emote id, for `countsPost`; a tap adds one here
    /// for the page's life.
    private var counts: [String: Int] = [:]
    private(set) var countsPost: PostID?
    private var countSource: ((Emote) -> Int)?
    /// How far the strip slides before the field in front is a circle
    /// (`SnapPageFooterView`): no drag comes to rest inside it.
    var collapseDistance: CGFloat = 0
    /// Where it may rest inside the footer's fold instead (#2779, the icons'
    /// notches, `SnapFooterActionGroup.notches`): nil, the field's two states.
    var restNotches: [CGFloat]?
    /// The notches in force: the icons' or the field's open and closed.
    var notches: [CGFloat] { restNotches ?? [0, collapseDistance] }
    /// How many notches the offset is at or past: a tick when it changes
    /// under the finger (the icons' notches only).
    private var notchesPassed = 0
    /// A drag released inside the collapse with no fling: settled by
    /// `scrollViewDidEndDragging`.
    private var pendingSnap: CGFloat?
    /// The snap's glide is running (`setContentOffset(_:animated:)`).
    private var isGliding = false
    /// The touch under way landed while the strip moved (momentum or the
    /// snap's glide): its pan begins whatever its direction, and no emote
    /// sees it (`hitTest`).
    private var caughtMoving = false
    /// Where the first emote starts: the caption's leading edge, in this
    /// view's coordinates (`SnapPageFooterView`).
    var leadingInset: CGFloat = Spacing.lg {
        didSet { if leadingInset != oldValue { setNeedsLayout() } }
    }
    var engine: EmoteEngine = .shared
    /// Every frame the strip moves (`scrollViewDidScroll`): the field in front
    /// follows the offset (`SnapFooterCommentInput`).
    var onScroll: (() -> Void)?
    /// The leading fade, right of the field in front: emotes pass under the
    /// field hidden and come out of it through `fadeLength` of dissolve.
    private let leadingFade = CAGradientLayer()
    private var fadeEdge: CGFloat?
    static let fadeLength: CGFloat = 14
    /// Touches start this far in from the screen's left edge: the strip
    /// there is the stack's back swipe's (the field's too).
    static let backSwipeEdge: CGFloat = 24
    private lazy var playback = EmoteScrollPlayback(scrollView: self) { [weak self] in self?.tiles ?? [] }

    override init(frame: CGRect) {
        super.init(frame: frame)
        accessibilityIdentifier = "feed.snap.emote-strip"
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        alwaysBounceHorizontal = true
        alwaysBounceVertical = false
        contentInsetAdjustmentBehavior = .never
        scrollsToTop = false
        // The content scrolls out past the screen's edges.
        clipsToBounds = false
        delaysContentTouches = false
        canCancelContentTouches = true
        delegate = self
        leadingFade.startPoint = CGPoint(x: 0, y: 0.5)
        leadingFade.endPoint = CGPoint(x: 1, y: 0.5)
        let clear = UIColor.clear.cgColor, opaque = UIColor.black.cgColor
        leadingFade.colors = [clear, clear, opaque, opaque]
    }

    /// Hides what passes under the field (`edge`, in this view's visible
    /// coordinates — the field's trailing end) and dissolves the emotes out
    /// of it; nil, no fade.
    func setLeadingFade(edge: CGFloat?) {
        fadeEdge = edge
        applyLeadingFade()
    }

    private func applyLeadingFade() {
        guard let edge = fadeEdge, bounds.width > 0 else {
            layer.mask = nil
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // The mask rides the bounds, whose origin is the offset.
        leadingFade.frame = bounds
        let start = max(0, min(1, edge / bounds.width))
        let end = max(start, min(1, (edge + Self.fadeLength) / bounds.width))
        leadingFade.locations = [0, NSNumber(value: Double(start)), NSNumber(value: Double(end)), 1]
        if layer.mask !== leadingFade { layer.mask = leadingFade }
        CATransaction.commit()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The emotes it offers; an unchanged list keeps the strip where it is.
    func setEmotes(_ emotes: [Emote]) {
        guard emotes != self.emotes else { return }
        for icon in icons { icon.removeFromSuperview() }
        self.emotes = emotes
        UIView.performWithoutAnimation {
            tiles = emotes.map { _ in
                let tile = EmoteTileView()
                tile.finishWait = nil
                return tile
            }
            icons = zip(emotes, tiles).map { emote, tile in
                let button = emote.id == Self.heartID ? makeHeartButton() : UIButton(type: .custom)
                button.backgroundColor = .clear
                button.accessibilityLabel = emote.id == Self.heartID ? "Like" : emote.name
                // Placed in `layoutSubviews`: the slot, the emote inside it.
                tile.isUserInteractionEnabled = false
                button.addSubview(tile)
                button.addAction(UIAction { [weak self, weak button] _ in
                    guard let self, let button else { return }
                    self.tapped(emote, button: button)
                }, for: .primaryActionTriggered)
                return button
            }
        }
        for icon in icons { addSubview(icon) }
        for label in countLabels { label.removeFromSuperview() }
        countLabels = emotes.map { _ in
            let label = UILabel()
            label.font = Self.countFont
            label.textColor = UIColor(white: 1, alpha: 0.7)
            label.textAlignment = .center
            label.isUserInteractionEnabled = false
            addSubview(label)
            return label
        }
        contentOffset = CGPoint(x: -contentInset.left, y: 0)
        dress()
        if let source = countSource { reloadCounts(source) }
        setNeedsLayout()
    }

    /// The counts for `post` (`FakeEmoteCounts` for now); the same post keeps
    /// the counts it shows, local taps included.
    func setPost(_ post: PostID, counts source: @escaping (Emote) -> Int) {
        guard post != countsPost else { return }
        countsPost = post
        countSource = source
        reloadCounts(source)
    }

    /// The heart's count: the post's live like count (the store's, the
    /// viewer's stakes included), nil when the author hides it.
    func setHeartCount(_ count: Int64?) {
        guard let index = emotes.firstIndex(where: { $0.id == Self.heartID }) else { return }
        counts[Self.heartID] = Int(max(0, count ?? 0))
        showCount(at: index)
    }

    /// The heart's button: a stake-menu button (a member's long press raises
    /// the pill's menu, a guest's nothing — `StakeMenuButton`), whose tap
    /// still fires the strip's action.
    private func makeHeartButton() -> UIButton {
        let button = StakeMenuButton(type: .custom)
        button.showsMenuAsPrimaryAction = false
        button.menu = UIMenu(
            title: StakeMenu.title,
            children: [
                UIDeferredMenuElement.uncached { [weak self] completion in
                    completion(self?.likeMenu?() ?? [])
                },
            ]
        )
        return button
    }

    /// `emotes` by count, the most counted first; ties (the zeros included)
    /// keep the wheel's order — a stable sort.
    static func ordered(_ emotes: [Emote], by count: (Emote) -> Int) -> [Emote] {
        emotes.enumerated()
            .map { (index: $0.offset, emote: $0.element, count: count($0.element)) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.index < $1.index }
            .map(\.emote)
    }

    private func reloadCounts(_ source: (Emote) -> Int) {
        counts = Dictionary(emotes.map { ($0.id, source($0)) }, uniquingKeysWith: { first, _ in first })
        for index in emotes.indices { showCount(at: index) }
    }

    /// Compact (12, 340, 1.2K, 12K, the app's `CountFormatter`), none at 0.
    private func showCount(at index: Int) {
        guard countLabels.indices.contains(index) else { return }
        let value = counts[emotes[index].id] ?? 0
        countLabels[index].text = value > 0 ? CountFormatter.compactString(for: value) : nil
        countLabels[index].isHidden = value <= 0
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side = Self.iconSide
        let y = ((bounds.height - Self.blockHeight) / 2).rounded()
        for (index, icon) in icons.enumerated() {
            let x = leadingInset + CGFloat(index) * (side + Self.iconGap)
            // The slot: the pitch wide, centred on the emote, the strip tall.
            icon.frame = CGRect(x: x - Self.iconGap / 2, y: 0, width: side + Self.iconGap, height: bounds.height)
            if tiles.indices.contains(index) {
                tiles[index].frame = CGRect(x: Self.iconGap / 2, y: y, width: side, height: side)
            }
            if countLabels.indices.contains(index) {
                countLabels[index].frame = CGRect(
                    x: x - Self.iconGap / 2, y: y + side + Self.countGap,
                    width: side + Self.iconGap, height: Self.countHeight
                )
            }
        }
        let pitch = side + Self.iconGap
        let width = icons.isEmpty ? 0 : leadingInset + CGFloat(icons.count) * pitch - Self.iconGap + Spacing.lg
        let size = CGSize(width: max(width, bounds.width), height: bounds.height)
        if contentSize != size { contentSize = size }
        applyLeadingFade()
    }

    /// Every tile wears its emote: the list is short (the wheel's 19).
    private func dress() {
        for (emote, tile) in zip(emotes, tiles) {
            tile.configure(emote, engine: engine, prefersAnimation: true, playing: playback.isScrolling)
        }
    }

    /// The reaction: the emote's tile pops (the tile, not its slot, so it
    /// pops in place), a tick, then the screen sends it.
    private func tapped(_ emote: Emote, button: UIButton) {
        Haptics.play(.tick)
        let pop = CAKeyframeAnimation(keyPath: "transform.scale")
        pop.values = [1, 1.35, 0.92, 1]
        pop.keyTimes = [0, 0.35, 0.7, 1]
        pop.duration = 0.32
        let tile = icons.firstIndex(of: button).flatMap { tiles.indices.contains($0) ? tiles[$0] : nil }
        (tile ?? button).layer.add(pop, forKey: "react")
        // The tap counts at once, here, for the page's life.
        counts[emote.id, default: 0] += 1
        if let index = emotes.firstIndex(of: emote) { showCount(at: index) }
        if emote.id == Self.heartID, let onLike {
            onLike()
        } else {
            onEmote?(emote)
        }
    }

    // MARK: - Gestures

    /// Horizontal drags only: a vertical swipe pages the feed.
    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === panGestureRecognizer else {
            return super.gestureRecognizerShouldBegin(gestureRecognizer)
        }
        // ⚠️ A CATCH (#2651): a pan landing on a moving scroll view begins
        // at once, before any travel or speed. The direction test read zeros
        // there and failed it, so the catch stopped the strip and the drag
        // after it went nowhere — and the tap fell through to an emote.
        guard Self.panBegins(caughtMoving: caughtMoving, velocity: panGestureRecognizer.velocity(in: self)) else {
            return false
        }
        return super.gestureRecognizerShouldBegin(gestureRecognizer)
    }

    /// The pan's rule: a catch begins whatever its direction (a stock scroll
    /// view's); otherwise horizontal drags only, a vertical one paging the
    /// feed.
    static func panBegins(caughtMoving: Bool, velocity: CGPoint) -> Bool {
        caughtMoving || abs(velocity.x) > abs(velocity.y)
    }

    /// Who takes a touch that hit `hit`: the strip itself while it `moving`
    /// (the touch stops it, no emote reacts), else whatever was hit.
    static func touchTarget(hit: UIView?, strip: UIView, moving: Bool) -> UIView? {
        guard hit != nil else { return nil }
        return moving ? strip : hit
    }

    /// A touch landing while the strip moves is the strip's alone: it stops
    /// it (and its next drag carries it), an emote under it never reacts.
    /// Read here, before the touch begins, because the catch itself ends the
    /// deceleration; nil events (another view's probe) leave it alone.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        guard let event, event.type == .touches else { return hit }
        caughtMoving = hit != nil && (isDecelerating || isGliding)
        return Self.touchTarget(hit: hit, strip: self, moving: caughtMoving)
    }

    /// Touches start clear of the screen's left edge (the back swipe's).
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        let inBand = point.y >= bounds.minY && point.y <= bounds.maxY
        guard inBand else { return false }
        return convert(point, to: nil).x >= SnapFooterEmoteStrip.backSwipeEdge
    }

    /// A finger on an emote can still scroll the strip.
    override func touchesShouldCancel(in view: UIView) -> Bool { true }

    // MARK: - Playback while it moves

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        onScroll?()
        tickOnNotch()
    }

    /// A light tick at each of the icons' notches crossed, as in a picker.
    private func tickOnNotch() {
        guard let restNotches else { return }
        let passed = restNotches.filter { contentOffset.x >= $0 - 0.5 }.count
        defer { notchesPassed = passed }
        guard passed != notchesPassed, isTracking || isDecelerating || isGliding else { return }
        Haptics.play(.tick)
    }
    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        pendingSnap = nil
        // A drag caught mid-glide takes over from it.
        if isGliding {
            isGliding = false
            setContentOffset(contentOffset, animated: false)
        }
        playback.willBeginDragging()
    }

    /// The field never rests half open: a drag that would come to rest inside
    /// the collapse goes on to open or closed. A fling decides by its
    /// direction (the system's deceleration carries it there); a slow release
    /// goes to the nearer state (`pendingSnap`). Past the collapse, free.
    func scrollViewWillEndDragging(
        _ scrollView: UIScrollView, withVelocity velocity: CGPoint,
        targetContentOffset: UnsafeMutablePointer<CGPoint>
    ) {
        guard let snap = Self.snapTarget(
            target: targetContentOffset.pointee.x, velocity: velocity.x, notches: notches
        ) else { return }
        if abs(velocity.x) >= Self.flingVelocity {
            targetContentOffset.pointee.x = snap
        } else {
            // Turning a slow release around is the system's weak spot: stop
            // where the finger left it and glide there instead.
            targetContentOffset.pointee.x = scrollView.contentOffset.x
            pendingSnap = snap
        }
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if let snap = pendingSnap {
            pendingSnap = nil
            playback.didEndDragging(willDecelerate: true)
            isGliding = true
            setContentOffset(CGPoint(x: snap, y: contentOffset.y), animated: true)
            return
        }
        playback.didEndDragging(willDecelerate: decelerate)
    }
    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { playback.didEndScrolling() }
    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        isGliding = false
        playback.didEndScrolling()
    }

    /// A release faster than this (points per millisecond) is a fling.
    static let flingVelocity: CGFloat = 0.4

    /// Where a drag aimed at `target` comes to rest instead, nil when it
    /// may rest there (at or before the start, at or past `collapse`): open
    /// (0) or closed (`collapse`), by a fling's direction, else the nearer.
    static func snapTarget(target: CGFloat, velocity: CGFloat, collapse: CGFloat) -> CGFloat? {
        snapTarget(target: target, velocity: velocity, notches: [0, collapse])
    }

    /// Where a drag aimed at `target` comes to rest instead, nil when it may
    /// rest there (at or before the first notch, at or past the last): a
    /// fling goes on to the next notch its way, a slow release to the nearest
    /// (#2779). A fling whose target is past the last notch crosses them all.
    static func snapTarget(target: CGFloat, velocity: CGFloat, notches: [CGFloat]) -> CGFloat? {
        guard let first = notches.first, let last = notches.last, last > first,
              target > first, target < last else { return nil }
        if abs(velocity) >= flingVelocity {
            return velocity > 0 ? notches.first { $0 >= target } ?? last : notches.last { $0 <= target } ?? first
        }
        return notches.min { abs($0 - target) < abs($1 - target) }
    }

    #if DEBUG
    /// The count drawn under the emote `id`, nil when none shows. Tests.
    func debugCountText(for id: String) -> String? {
        guard let index = emotes.firstIndex(where: { $0.id == id }), !countLabels[index].isHidden else { return nil }
        return countLabels[index].text
    }

    /// The `index`th emote's drawing, in this view's coordinates. Tests.
    func debugEmoteFrame(_ index: Int) -> CGRect? {
        guard tiles.indices.contains(index) else { return nil }
        return tiles[index].convert(tiles[index].bounds, to: self)
    }

    /// A tap on the `index`th emote, as the button delivers it. Tests.
    func debugTap(_ index: Int) {
        guard icons.indices.contains(index) else { return }
        tapped(emotes[index], button: icons[index])
    }
    #endif
}
