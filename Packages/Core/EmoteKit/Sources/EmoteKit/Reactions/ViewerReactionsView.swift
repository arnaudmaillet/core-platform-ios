import DesignSystem
import UIKit

/// The viewer's reactions to a post, in the place of its ♥ (#3216): THE ONE
/// VIEW of them, on the media page, on a card, in the capsule under the
/// reaction library.
///
/// - **It stands in only for emotes** (`standsIn(for:)`): nothing given is the
///   button's own outline ♥, ❤️ once its filled one with its animation (#3179).
/// - **Two and three in a line, the first given at the back**
///   (`ViewerReactionsLayout`), each cut round the one in front along its outline
///   (`EmoteCut`), the page showing between them.
/// - **They stand still**: one just given plays once, then holds its still
///   (`EmoteTileView`: a skeleton while its art is on its way, never an empty
///   square). Reduce Motion: the still at once, and changes fade.
///
/// It takes no touch and says nothing: the button it is on does both.
@MainActor
public final class ViewerReactionsView: UIView {
    public let layout: ViewerReactionsLayout
    private let engine: EmoteEngine
    public var reducesMotion: () -> Bool = { MotionPreference.reducesMotion }
    public private(set) var reactions = ViewerReactions.none
    /// How wide a line may be, centred on the ♥, clear of what is beside it.
    public var room: CGFloat = .infinity {
        didSet {
            guard room != oldValue else { return }
            fitBounds()
            setNeedsLayout()
        }
    }
    /// One tile per reaction, back to front, keyed by emote and by which of its
    /// repeats it is: a change moves the ones that stay.
    private var tiles: [(key: String, tile: EmoteTileView)] = []

    /// Whether `reactions` are drawn here rather than by the button's own ♥.
    public static func standsIn(for reactions: ViewerReactions) -> Bool {
        !reactions.isEmpty && !reactions.isHeartAlone
    }

    public init(layout: ViewerReactionsLayout, engine: EmoteEngine = .shared) {
        self.layout = layout
        self.engine = engine
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        accessibilityElementsHidden = true
        accessibilityIdentifier = "viewer-reactions"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override public var intrinsicContentSize: CGSize {
        layout.size(count: reactions.count, room: room)
    }

    /// About its centre: the group grows round the ♥'s place.
    private func fitBounds() {
        invalidateIntrinsicContentSize()
        superview?.setNeedsLayout()
        bounds = CGRect(origin: .zero, size: intrinsicContentSize)
    }

    /// Shows `reactions`. `animated`: the viewer's own change, so what is new
    /// comes in and plays once, and what stays moves to its place.
    public func show(_ reactions: ViewerReactions, animated: Bool) {
        guard reactions != self.reactions else { return }
        self.reactions = reactions
        fitBounds()
        let moves = animated && window != nil
        var kept = Dictionary(uniqueKeysWithValues: tiles.map { ($0.key, $0.tile) })
        var seen: [String: Int] = [:]
        var arriving: [EmoteTileView] = []
        tiles = reactions.given.compactMap { id in
            seen[id, default: 0] += 1
            let key = "\(id)#\(seen[id, default: 0])"
            if let tile = kept.removeValue(forKey: key) { return (key, tile) }
            guard let emote = engine.catalog.emote(id: id) else { return nil }
            let tile = makeTile(emote, plays: moves)
            arriving.append(tile)
            return (key, tile)
        }
        let leaving = Array(kept.values)
        let frames = frames
        for (index, entry) in tiles.enumerated() {
            if arriving.contains(entry.tile) { place(entry.tile, at: frames[index]) }
            addSubview(entry.tile)
        }
        cutTiles()
        guard moves else {
            leaving.forEach { $0.removeFromSuperview() }
            return placeTiles()
        }
        change(arriving: arriving, leaving: leaving)
    }

    /// The new ones grow in, the others go to their places, the old ones fade.
    private func change(arriving: [EmoteTileView], leaving: [EmoteTileView]) {
        let reduced = reducesMotion()
        for tile in arriving {
            tile.alpha = 0
            if !reduced { tile.transform = CGAffineTransform(scaleX: 0.5, y: 0.5) }
        }
        if reduced { placeTiles() }
        UIView.animate(
            springDuration: AppControl.Metrics.resizeDuration, bounce: AppControl.Metrics.resizeBounce,
            options: [.allowUserInteraction, .beginFromCurrentState]
        ) {
            for tile in arriving {
                tile.alpha = 1
                tile.transform = .identity
            }
            self.placeTiles()
        }
        UIView.animate(
            withDuration: MotionPace.duration(of: .element, .leaving), delay: 0,
            options: [.allowUserInteraction, .beginFromCurrentState]
        ) {
            leaving.forEach { $0.alpha = 0 }
        } completion: { _ in
            leaving.forEach { $0.removeFromSuperview() }
        }
    }

    private func makeTile(_ emote: Emote, plays: Bool) -> EmoteTileView {
        let tile = EmoteTileView()
        // Once and whole, however long its loop.
        tile.finishWait = nil
        tile.onArt = { [weak self] in self?.cutTiles() }
        let playsOnce = plays && !reducesMotion()
        tile.configure(emote, engine: engine, prefersAnimation: true, playing: playsOnce)
        if playsOnce { tile.setPlaying(false, finishingLoop: true) }
        return tile
    }

    private var frames: [CGRect] {
        layout.frames(
            count: tiles.count, room: room, rightToLeft: effectiveUserInterfaceLayoutDirection == .rightToLeft
        )
    }

    /// Each one cut round those in front of it.
    private func cutTiles() {
        let frames = frames
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, entry) in tiles.enumerated() {
            let own = frames[index]
            let fronts = tiles.indices.dropFirst(index + 1).map { front in
                (art: tiles[front].tile.still, frame: frames[front].offsetBy(dx: -own.minX, dy: -own.minY))
            }
            let cut = EmoteCut.mask(
                size: own.size, fronts: fronts, gap: ViewerReactionsLayout.gap, scale: traitCollection.displayScale
            )
            guard let cut else {
                entry.tile.layer.mask = nil
                continue
            }
            let mask = entry.tile.layer.mask ?? CALayer()
            mask.frame = CGRect(origin: .zero, size: own.size)
            mask.contents = cut
            entry.tile.layer.mask = mask
        }
        CATransaction.commit()
        cutFrames = frames
    }

    /// What the cuts were made for.
    private var cutFrames: [CGRect] = []

    private func place(_ tile: UIView, at frame: CGRect) {
        tile.bounds = CGRect(origin: .zero, size: frame.size)
        tile.center = CGPoint(x: frame.midX, y: frame.midY)
        tile.layoutIfNeeded()
    }

    private func placeTiles() {
        let frames = frames
        if frames != cutFrames { cutTiles() }
        for (entry, frame) in zip(tiles, frames) { place(entry.tile, at: frame) }
    }

    override public func layoutSubviews() {
        super.layoutSubviews()
        placeTiles()
    }

    #if DEBUG
    /// The emotes drawn, back to front, and where. Tests.
    public var debugTiles: [EmoteTileView] { tiles.map(\.tile) }
    #endif
}
