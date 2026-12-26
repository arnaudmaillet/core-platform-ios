import DesignSystem
import UIKit

/// One photo of the library grid: the thumbnail, the number it was chosen in,
/// and — for a video — how long it runs.
///
/// A plain view, because two things show it: a cell of the album's grid at
/// rest, and the two grids of a pinch (`MediaGridZoomStage`, #3163), which are
/// scaled with the photos in them. Laid out by hand for the same reason: a
/// pinch makes tens of these in a frame.
final class MediaPickerTileView: UIView {
    /// Shared with `MediaAlbumSkeletonView`, which draws a bone with the same
    /// corner where this tile's thumbnail will be.
    enum Metrics {
        static let badgeInset: CGFloat = 6
        /// ⚠️ **NO LONGER THE TRAY'S RADIUS, AND THAT IS DELIBERATE.** This was
        /// 10 to match `SelectedMediaTrayView`, so a tile and the thumbnail it
        /// becomes when chosen read as one object. The grid's gutter has since
        /// gone to 2pt, and at 10pt the four radii meeting at a junction opened a
        /// light rosette several times wider than the 2pt gap that is supposed to
        /// be the only space there — the grid measured tight and read loose. The
        /// tray's geometry did not change, so it keeps its 10 and the two are now
        /// allowed to differ.
        static let corner: CGFloat = 4
        /// How far the thumbnail shrinks once it is chosen. The tile keeps its
        /// place in the grid and the gap that opens around it is the whole
        /// signal — the same move Photos makes, and the reason a chosen tile is
        /// never DIMMED here: dimming reads as "unavailable" on a surface where
        /// the unavailable tiles are the ones past the cap.
        static let chosenScale: CGFloat = 0.94
        static let durationInset: CGFloat = 6
        /// The ring a chosen tile wears. Thick enough to read over a busy
        /// photograph at a third of the screen's width.
        static let chosenBorder: CGFloat = 3
    }

    /// The item this tile currently stands for.
    ///
    /// ⚠️ A THUMBNAIL ARRIVES LATE AND A CELL IS REUSED EARLY. The slot checks
    /// this before it takes an image, so a photo fetched for a tile that has
    /// since scrolled away never lands on whatever took its place.
    var representedID: String? { thumbnailSlot.id }
    /// The picture on screen, whatever its sharpness.
    var picture: UIImage? { thumbnail.image }

    /// The tile's own ground, out to the middle of the gaps round it. Hidden at
    /// rest. In a pinch the grid on top fades over the one beneath, and a tile
    /// with holes in it (the gaps, the ring's margin, a tile past the limit)
    /// would let the other grid's photos show through at full strength.
    private let ground = UIView()
    private let content = UIView()
    private let thumbnail = UIImageView()
    private lazy var thumbnailSlot = LocalThumbnailSlot(view: thumbnail)
    private let badge = SelectionBadgeView()
    private let duration = UILabel()

    private var level = MediaGridLevel.initial
    private var isChosen = false
    /// Which picture was last asked for (`showThumbnail`).
    private var wantedSize = CGSize.zero

    /// What the circle, the duration, the ring and the corner are scaled by, so
    /// they keep their size while the tile round them is stretched: one over
    /// the grid's own scale. 1 at rest.
    var chromeScale: CGFloat = 1 {
        didSet { if chromeScale != oldValue { applyChromeScale() } }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)

        ground.backgroundColor = .systemBackground
        ground.isHidden = true
        addSubview(ground)
        addSubview(content)

        thumbnail.contentMode = .scaleAspectFill
        thumbnail.clipsToBounds = true
        // The media ground while it decodes (#1772): `LocalThumbnailSlot`.
        _ = thumbnailSlot
        thumbnail.layer.cornerRadius = Metrics.corner
        thumbnail.layer.cornerCurve = .continuous
        content.addSubview(thumbnail)

        // A video's duration sits over the photo's own colours, so it carries a
        // shadow rather than a plate: a plate on every video tile turns a grid
        // of pictures into a grid of labels.
        duration.font = .appFont(forTextStyle: .caption2)
        duration.adjustsFontForContentSizeCategory = true
        duration.textColor = .white
        duration.layer.shadowColor = UIColor.black.cgColor
        duration.layer.shadowOpacity = 0.6
        duration.layer.shadowRadius = 2
        duration.layer.shadowOffset = .zero
        content.addSubview(duration)
        content.addSubview(badge)

        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (tile: Self, _) in
            tile.setNeedsLayout()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Back to no item (a recycled host).
    func reset() {
        thumbnailSlot.reset()
        thumbnail.transform = .identity
        thumbnail.layer.borderWidth = 0
        content.alpha = 1
        isChosen = false
        wantedSize = .zero
    }

    /// `isSelectable` is false only for an unchosen tile once the cap is
    /// reached: the tap is still answered, with a word about the limit, but the
    /// tile says beforehand that it is not on offer.
    ///
    /// - Parameter standIn: a picture of this item already on hand, shown until
    ///   a sharper one is ready; nil leaves what the tile already shows.
    func configure(
        _ tile: MediaAlbumPageView.Tile, level: MediaGridLevel, standIn: UIImage? = nil, animated: Bool = false
    ) {
        thumbnailSlot.begin(tile.item.id, standIn: standIn)
        if self.level != level {
            self.level = level
            setNeedsLayout()
        }

        if case .video(let seconds) = tile.item.kind {
            duration.text = Self.durationText(seconds)
            duration.isHidden = false
        } else {
            duration.text = nil
            duration.isHidden = true
        }
        setNeedsLayout()

        isChosen = tile.order != nil
        badge.setOrder(tile.order, animated: animated)
        // ⚠️ A `CGColor` does not follow a trait change the way a `UIColor`
        // does, so it is re-stated on every configure rather than set once.
        thumbnail.layer.borderWidth = isChosen ? Metrics.chosenBorder * chromeScale : 0
        thumbnail.layer.borderColor = tintColor.cgColor
        content.alpha = isChosen || tile.isSelectable ? 1 : 0.4
        let transform = isChosen
            ? CGAffineTransform(scaleX: Metrics.chosenScale, y: Metrics.chosenScale)
            : .identity
        let apply = { self.thumbnail.transform = transform }
        if animated {
            UIView.animate(withDuration: 0.18, delay: 0, options: [.beginFromCurrentState], animations: apply)
        } else {
            apply()
        }
    }

    /// Names the picture now wanted: one asked for at another size, for a level
    /// the tile has left, is not taken when it comes.
    func want(_ size: CGSize) { wantedSize = size }

    /// Hands over an image that was fetched for `id` at `size`, and ignores one
    /// whose tile has moved on.
    func showThumbnail(_ image: UIImage?, for id: String, size: CGSize) {
        guard size == wantedSize else { return }
        thumbnailSlot.show(image, for: id)
    }

    /// Whether the tile hides what lies under it, gaps included.
    var isOpaqueTile: Bool {
        get { !ground.isHidden }
        set { ground.isHidden = !newValue }
    }

    // MARK: - Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        let gap = MediaGridGeometry.gutter / 2
        ground.frame = bounds.insetBy(dx: -gap, dy: -gap)
        content.frame = bounds
        // `bounds` and `center`: a chosen thumbnail is scaled, and a `frame`
        // set on a transformed view resizes it.
        thumbnail.bounds = bounds
        thumbnail.center = CGPoint(x: bounds.midX, y: bounds.midY)

        let isMirrored = effectiveUserInterfaceLayoutDirection == .rightToLeft
        func place(_ view: UIView, size: CGSize, inset: CGFloat, y: CGFloat) {
            view.bounds = CGRect(origin: .zero, size: size)
            let fromEdge = inset + size.width / 2
            view.center = CGPoint(x: isMirrored ? fromEdge : bounds.width - fromEdge, y: y)
        }
        let badgeSide = level.badgeSize
        place(
            badge, size: CGSize(width: badgeSide, height: badgeSide),
            inset: Metrics.badgeInset, y: Metrics.badgeInset + badgeSide / 2
        )
        if !duration.isHidden {
            let size = duration.intrinsicContentSize
            place(
                duration, size: size,
                inset: Metrics.durationInset, y: bounds.height - Metrics.durationInset - size.height / 2
            )
        }
        applyChromeScale()
    }

    /// Scales the circle and the duration about the tile's own corners, so on
    /// the screen they keep both their size and their distance to the edge.
    private func applyChromeScale() {
        let scale = chromeScale
        thumbnail.layer.cornerRadius = Metrics.corner * scale
        thumbnail.layer.borderWidth = isChosen ? Metrics.chosenBorder * scale : 0
        guard scale != 1 else {
            badge.transform = .identity
            duration.transform = .identity
            return
        }
        let marks: [(view: UIView, edge: CGFloat)] = [(badge, 0), (duration, bounds.height)]
        for (view, edge) in marks {
            let corner = CGPoint(x: view.center.x < bounds.midX ? 0 : bounds.width, y: edge)
            view.transform = CGAffineTransform(
                a: scale, b: 0, c: 0, d: scale,
                tx: (view.center.x - corner.x) * (scale - 1), ty: (view.center.y - corner.y) * (scale - 1)
            )
        }
    }

    /// "0:07", "1:04", "12:30" — a stamp, not a sentence, so it is built here
    /// rather than through a `DateComponentsFormatter` whose shortest style is
    /// still "12 min".
    private static func durationText(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    #if DEBUG
    /// Internal for tests: where the circle and the duration stand, in the tile.
    var debugBadgeFrame: CGRect { badge.frame }
    var debugDurationFrame: CGRect { duration.frame }
    var debugOrder: Int? { badge.debugOrder }
    var debugIsDimmed: Bool { content.alpha < 1 }
    #endif
}

/// The ring a tile wears, and the number it wears once it is chosen.
private final class SelectionBadgeView: UIView {
    private let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        // The shape is `cornerConfiguration` rather than a layer radius, for the
        // reason `GlassCapsule` states: it is a property UIKit animates with the
        // view, and this badge is scaled and re-drawn under one.
        cornerConfiguration = .capsule()
        layer.borderWidth = 1.5
        // The ring has to read over a white sky and a black jacket alike, so it
        // is white with a shadow rather than a semantic colour.
        layer.borderColor = UIColor.white.cgColor
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.35
        layer.shadowRadius = 2
        layer.shadowOffset = .zero

        label.font = .appFont(forTextStyle: .caption1)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .white
        label.textAlignment = .center
        // Two digits in the smaller circle, or at a large text size.
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.5
        label.pin(to: self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// ⚠️ **A SHADOW WITH NO PATH IS DERIVED FROM THE LAYER'S ALPHA CHANNEL
    /// EVERY TIME IT COMPOSITES**, and this badge is on EVERY tile — it is never
    /// hidden, only re-coloured, so eighteen of them sit on screen while the
    /// grid's arrival fades and scales each cell. The shape is a capsule and it
    /// is known, so hand it over rather than making Core Animation infer it.
    /// Pixel-identical by construction: same rect, same radius.
    ///
    /// Honest label: this is a PRINCIPLED win, not a measured one. Three
    /// instruments — app CPU, render-server CPU, and frame times under both a
    /// programmatic walk and a simulated drag — all came back inside their own
    /// noise, with p95 pinned at exactly 16.67ms. A simulator renders on the
    /// Mac's GPU and cannot price this; that is a limit of the instrument, not
    /// evidence that the work is free on a phone.
    override func layoutSubviews() {
        super.layoutSubviews()
        layer.shadowPath = UIBezierPath(
            roundedRect: bounds,
            cornerRadius: bounds.height / 2
        ).cgPath
    }

    /// ⚠️ THE BOUNCE FIRES ON A CHANGE OF STATE, NOT ON EVERY CONFIGURE. A
    /// reconfigure runs for renumbering and for the cap crossing too, and a
    /// badge that sprang every time those happened would have the whole grid
    /// twitching at each tap.
    func setOrder(_ order: Int?, animated: Bool = false) {
        let wasChosen = label.text != nil
        label.text = order.map(String.init)
        backgroundColor = order == nil ? UIColor.black.withAlphaComponent(0.15) : tintColor
        guard animated, wasChosen != (order != nil) else { return }
        bounce()
    }

    /// Grows from small and settles — the ring answers the finger rather than
    /// simply appearing where it was already.
    ///
    /// ⚠️ DAMPING CARRIES THE "SMOOTH", DURATION CARRIES THE "SLOW", and they
    /// are not the same dial. The first cut sprang at 0.5 damping over 0.42s:
    /// fast AND springy, which reads as a twitch on a badge this small. Higher
    /// damping takes the wobble out; the longer duration is what makes the
    /// settle legible.
    private func bounce() {
        transform = CGAffineTransform(scaleX: 0.7, y: 0.7)
        UIView.animate(
            withDuration: 0.7,
            delay: 0,
            usingSpringWithDamping: 0.72,
            initialSpringVelocity: 0.25,
            options: [.beginFromCurrentState, .allowUserInteraction]
        ) {
            self.transform = .identity
        }
    }

    override func tintColorDidChange() {
        super.tintColorDidChange()
        guard label.text != nil else { return }
        backgroundColor = tintColor
    }

    #if DEBUG
    var debugOrder: Int? { label.text.flatMap(Int.init) }
    #endif
}
