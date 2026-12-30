import DesignSystem
import UIKit

/// Says once that an emote can be held (#3216): a long press is not seen on
/// the screen. A small capsule over the first emote given, for `duration`, and
/// never again once it was shown or a long press used. On the rail's own grey, a
/// hairline round it since it may stand on that very surface. It grows out of the
/// emote; Reduce Motion: it fades.
@MainActor
final class ReactionHoldHint: UIView {
    static let duration: TimeInterval = 3
    /// Whether the viewer was told, kept on the phone.
    static let toldKey = "reactions.hold-hint.told"
    let label = UILabel()

    init(_ repeats: [Int]) {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        accessibilityIdentifier = "reaction-rail.hold-hint"
        backgroundColor = ReactionRailView.platterFill
        layer.borderWidth = 1 / max(1, traitCollection.displayScale)
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 2 * ReactionRailView.shadowOpacity
        layer.shadowRadius = ReactionRailView.shadowRadius
        layer.shadowOffset = ReactionRailView.shadowOffset
        label.text = "Hold to give " + repeats.map(String.init).joined(separator: " or ")
        label.font = ReactionRailView.hintFont()
        label.textColor = .label
        addSubview(label)
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (hint: ReactionHoldHint, _) in
            hint.resolveBorder()
        }
        resolveBorder()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func resolveBorder() {
        layer.borderColor = UIColor.separator.resolvedColor(with: traitCollection).cgColor
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = bounds.insetBy(dx: Spacing.md, dy: Spacing.sm)
        layer.cornerRadius = bounds.height / 2
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: bounds.height / 2).cgPath
    }

    /// Into `host`, at `frame`, out of `emote`.
    func arrive(in host: UIView, at frame: CGRect, from emote: CGRect, reducesMotion: Bool) {
        self.frame = frame
        host.addSubview(self)
        resolveBorder()
        layoutIfNeeded()
        alpha = 0
        if !reducesMotion {
            transform = CGAffineTransform(
                translationX: (emote.midX - frame.midX) * 0.5, y: (emote.midY - frame.midY) * 0.5
            ).scaledBy(x: 0.5, y: 0.5)
        }
        UIView.animate(
            springDuration: MotionPace.springDuration(of: .element, .arriving), bounce: 0,
            options: [.allowUserInteraction, .beginFromCurrentState]
        ) {
            self.alpha = 1
            self.transform = .identity
        }
    }

    func leave(animated: Bool, reducesMotion: Bool) {
        guard animated, window != nil else { return removeFromSuperview() }
        UIView.animate(
            withDuration: MotionPace.duration(of: .element, .leaving), delay: 0,
            options: [.allowUserInteraction, .beginFromCurrentState]
        ) {
            self.alpha = 0
            if !reducesMotion { self.transform = CGAffineTransform(scaleX: 0.8, y: 0.8) }
        } completion: { _ in
            self.removeFromSuperview()
        }
    }

    override var intrinsicContentSize: CGSize {
        let words = label.intrinsicContentSize
        return CGSize(width: ceil(words.width) + 2 * Spacing.md, height: ceil(words.height) + 2 * Spacing.sm)
    }

    /// Where it stands over `emote`, inside `room`.
    func frame(over emote: CGRect, in room: CGRect) -> CGRect {
        let size = intrinsicContentSize
        let above = emote.minY - ReactionRepeatLayout.gap - size.height
        return CGRect(
            x: max(room.minX, min(emote.midX - size.width / 2, room.maxX - size.width)),
            y: above < room.minY ? emote.maxY + ReactionRepeatLayout.gap : above, width: size.width, height: size.height
        )
    }
}
