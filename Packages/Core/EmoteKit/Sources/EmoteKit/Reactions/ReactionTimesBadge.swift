import DesignSystem
import UIKit

/// How many times the viewer gave an emote, from two on (#3216): `×2`, `×3` in
/// a small pink capsule on the emote's lower trailing corner, clear of the
/// count under it. The rail's slots and the library's tiles wear the same one.
@MainActor
final class ReactionTimesBadge: UIView {
    static let height: CGFloat = 13
    /// Past the digits, each side.
    static let inset: CGFloat = 3.5
    /// How far the badge hangs past the emote's visible square: to the side,
    /// and under it.
    static let overhang = CGSize(width: 5, height: 0.5)

    private let label = UILabel()
    private(set) var times = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = Palette.tint
        layer.cornerRadius = Self.height / 2
        // A fixed mark on a fixed emote, as the rail's slot is.
        label.font = .monospacedDigitSystemFont(ofSize: 10, weight: .bold)
        label.textColor = .white
        label.textAlignment = .center
        addSubview(label)
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Shows `times`, nothing under two.
    func show(_ times: Int) {
        self.times = times
        isHidden = times < 2
        guard times >= 2 else { return }
        label.text = "×\(times)"
        superview?.setNeedsLayout()
    }

    /// On `emote`, its visible square, in the host's space.
    func place(on emote: CGRect, mirrored: Bool) {
        let width = ceil(label.intrinsicContentSize.width) + 2 * Self.inset
        let maxX = emote.maxX + Self.overhang.width
        frame = CGRect(
            x: mirrored ? emote.minX - Self.overhang.width : maxX - width,
            y: emote.maxY + Self.overhang.height - Self.height, width: width, height: Self.height
        )
        label.frame = bounds
    }
}
