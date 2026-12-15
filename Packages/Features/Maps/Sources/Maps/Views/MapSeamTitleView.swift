import DesignSystem
import UIKit

/// A seam's place title (#2927): one short glass line —
/// "Montmartre", "→ Lyon", "→ Montmartre · 600 m" — for about 1.2 s, then it
/// fades. It takes no touch (a tap goes through to the post or the map
/// under it), counts nothing, and VoiceOver hears it as an announcement.
/// Under Reduce Motion it only fades. The map's ghost thumb says its lesson
/// on it under Reduce Motion (#2940): "Slide to the next post", for longer,
/// unannounced.
final class MapSeamTitleView: UIView {
    /// How long a title stays.
    static let showing: TimeInterval = 1.2
    /// Its fades in and out.
    static let fade: TimeInterval = 0.25
    /// How far it drifts down as it comes, without Reduce Motion.
    static let drift: CGFloat = 6
    static let height: CGFloat = 32

    private let glass = UIVisualEffectView(effect: UIGlassEffect(style: .regular))
    private let label = UILabel()
    private var shown = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        alpha = 0
        glass.cornerConfiguration = .capsule()
        addSubview(glass)
        glass.translatesAutoresizingMaskIntoConstraints = false
        label.font = .scaledFont(forTextStyle: .subheadline, weight: .semibold, maximumPointSize: 20)
        label.adjustsFontForContentSizeCategory = false
        label.textColor = .label
        label.numberOfLines = 1
        label.lineBreakMode = .byTruncatingTail
        glass.contentView.addSubview(label)
        label.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            glass.leadingAnchor.constraint(equalTo: leadingAnchor),
            glass.trailingAnchor.constraint(equalTo: trailingAnchor),
            glass.topAnchor.constraint(equalTo: topAnchor),
            glass.bottomAnchor.constraint(equalTo: bottomAnchor),
            heightAnchor.constraint(equalToConstant: Self.height),
            label.leadingAnchor.constraint(equalTo: glass.contentView.leadingAnchor, constant: 14),
            label.trailingAnchor.constraint(equalTo: glass.contentView.trailingAnchor, constant: -14),
            label.centerYAnchor.constraint(equalTo: glass.contentView.centerYAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Lays it out at the top centre of `host`, `top` points under its safe
    /// area, `side` points clear of each edge at most.
    func pin(in host: UIView, top: CGFloat, side: CGFloat = Spacing.lg) {
        host.addSubview(self)
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            centerXAnchor.constraint(equalTo: host.centerXAnchor),
            topAnchor.constraint(equalTo: host.safeAreaLayoutGuide.topAnchor, constant: top),
            widthAnchor.constraint(lessThanOrEqualTo: host.widthAnchor, constant: -2 * side)
        ])
    }

    /// Shows `title` for `showing` seconds (nil: `Self.showing`), then fades
    /// it; a newer title replaces it. VoiceOver hears it if it `announces`.
    func show(_ title: String, for showing: TimeInterval? = nil, announces: Bool = true) {
        let showing = showing ?? Self.showing
        shown += 1
        let token = shown
        label.text = title
        superview?.bringSubviewToFront(self)
        let drifts = !UIAccessibility.isReduceMotionEnabled
        layer.removeAllAnimations()
        transform = drifts ? CGAffineTransform(translationX: 0, y: -Self.drift) : .identity
        UIView.animate(withDuration: Self.fade, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]) {
            self.alpha = 1
            self.transform = .identity
        } completion: { _ in
            // A newer title owns the view now.
            guard token == self.shown else { return }
            UIView.animate(withDuration: Self.fade, delay: showing, options: [.curveEaseIn]) {
                self.alpha = 0
            }
        }
        if announces { UIAccessibility.post(notification: .announcement, argument: Self.spoken(title)) }
        #if DEBUG
        print("MAPMVP seam \(title)")
        #endif
    }

    /// Hides it at once (the screen it rides on goes).
    func clear() {
        shown += 1
        layer.removeAllAnimations()
        alpha = 0
    }

    /// What VoiceOver announces: the place, without the arrow.
    nonisolated static func spoken(_ title: String) -> String {
        title.hasPrefix("→ ") ? String(title.dropFirst(2)) : title
    }
}
