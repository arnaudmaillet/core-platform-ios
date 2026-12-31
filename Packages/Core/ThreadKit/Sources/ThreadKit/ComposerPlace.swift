import DesignSystem
import UIKit

/// THE COMPOSER'S SIZE AND PLACE, for every host (#3160, the owner 2026-12-26:
/// « Oui prend la B »), as iMessage's and Telegram's on the same iPhone:
///
///     at rest    40 pt high, 28 pt from the screen's bottom and sides
///     writing    the block, at its own margin (`ComposerBlock.margin`)
///
/// Nobody else writes these numbers: a host hands the bar its view
/// (`CommentsInputBar.stand(in:)`). They were the action column's until then,
/// whose bubbles are the comment band's height.
@MainActor
public enum ComposerPlace {
    /// The field's least height, and its bubbles' side. A larger text or a
    /// second line grows the field alone.
    public static let height: CGFloat = 40
    /// From the screen's (a sheet's) bottom and sides, at rest.
    public static let restingMargin: CGFloat = 28

    /// "+", the microphone and the send.
    static let glyphPointSize: CGFloat = 17
    /// A take's bin, drawn heavier.
    static let binPointSize: CGFloat = 15
    /// The avatar in its bubble, a ring of glass round it.
    static let faceDiameter: CGFloat = 32
    /// What a finger may touch round a control drawn smaller.
    static let touchSide: CGFloat = 44

    /// Where a finger still means the control drawn in `frame`.
    static func reach(of frame: CGRect) -> CGRect {
        let past = (touchSide - height) / 2
        return frame.insetBy(dx: -past, dy: -past)
    }

    /// `point` at the nearest place inside `frame`.
    static func pull(_ point: CGPoint, into frame: CGRect) -> CGPoint {
        let edge = frame.insetBy(dx: 1, dy: 1)
        return CGPoint(x: min(max(point.x, edge.minX), edge.maxX), y: min(max(point.y, edge.minY), edge.maxY))
    }

    /// The sides. A phone with no home indicator has square corners: the
    /// narrower row would only cost it words.
    static func restingSide(hasIndicator: Bool) -> CGFloat { hasIndicator ? restingMargin : Spacing.lg }

    /// The row's foot over the screen's bottom. No home indicator: the feed's
    /// toolbar's, centred in its zone.
    static func restingBottom(hasIndicator: Bool) -> CGFloat {
        hasIndicator ? restingMargin : SnapToolbarZone.composerRestingLift
    }
}

/// The bar's own constraints in its host (`CommentsInputBar.stand(in:)`).
@MainActor
struct ComposerSeat {
    var leading: NSLayoutConstraint?
    var trailing: NSLayoutConstraint?
    var foot: NSLayoutConstraint?
}

extension CommentsInputBar {
    /// The own bubble's resting side: the row's control size.
    public static var ownBubbleSide: CGFloat { ComposerPlace.height }

    /// The bar in `view`, at the composer's place: its margins, its foot.
    public func stand(in view: UIView) {
        standSides(in: view)
        let foot = bottomAnchor.constraint(equalTo: view.bottomAnchor)
        foot.isActive = true
        seat.foot = foot
        applySeat()
    }

    /// The sides alone, for a host that holds the foot itself.
    public func standSides(in view: UIView) {
        let leading = leadingAnchor.constraint(equalTo: view.leadingAnchor)
        let trailing = trailingAnchor.constraint(equalTo: view.trailingAnchor)
        (seat.leading, seat.trailing) = (leading, trailing)
        applySeat()
        NSLayoutConstraint.activate([leading, trailing])
    }

    /// The margins and the foot, for the phone and the column as they are. A
    /// post's column keeps the media page's insets, on whose bubbles it stands.
    func applySeat() {
        // Off any window, as on the phones that have one.
        let hasIndicator = window.map { $0.safeAreaInsets.bottom > 0 } ?? true
        let side = ComposerPlace.restingSide(hasIndicator: hasIndicator)
        seat.leading?.constant = hasColumn ? Spacing.lg : side
        seat.trailing?.constant = -(hasColumn ? SnapActionColumn.trailingInset : side)
        seat.foot?.constant = -ComposerPlace.restingBottom(hasIndicator: hasIndicator)
    }

    /// Whether a post's action column stands at the row's end.
    public var hasColumn: Bool { configuration.column != .none }

    // MARK: - Touches

    /// ⚠️ 40 PT IS UNDER A FINGER'S 44: a touch just outside a bubble or the
    /// field is taken as one at its edge.
    public override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        super.hitTest(touched(point), with: event)
    }

    func touched(_ point: CGPoint) -> CGPoint {
        guard !field.isHidden, !emotes.suggestionsContain(point, in: self) else { return point }
        // The block's tools first: they stand in the field.
        let row = [leadingBubble, bubbleBar, field].filter { !$0.isHidden }.map(\.frame)
        for controls in [blockTools, row] {
            if controls.contains(where: { $0.contains(point) }) { return point }
            if let near = controls.first(where: { ComposerPlace.reach(of: $0).contains(point) }) {
                return ComposerPlace.pull(point, into: near)
            }
        }
        return point
    }
}
