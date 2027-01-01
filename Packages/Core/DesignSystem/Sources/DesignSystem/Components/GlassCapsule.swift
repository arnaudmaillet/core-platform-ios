import UIKit

/// One glass capsule around one bare control: exactly ONE `UIGlassEffect`
/// host. Outside a bar nothing composites a material behind the control; inside
/// one, UIKit already does, and a second would read as a dark "double bubble".
public enum GlassCapsule {
    /// `isInteractive` is what gives the system's press response — the same
    /// reason `InboxCategoryBar` sets it rather than animating a highlight by
    /// hand.
    ///
    /// The corner shape is `cornerConfiguration`, NOT `clipsToBounds` plus a
    /// layer radius. Those are not equivalent under a context menu: a hosted
    /// menu button presents a `UIMenu`, and UIKit morphs a portal of this view
    /// out and back for that. A layer-masked radius is not part of what it
    /// interpolates, so the capsule dismissed as a hard SQUARE for a frame
    /// before snapping back to a bubble. `cornerConfiguration` is a property
    /// UIKit owns and animates with the view, so the shape survives the morph —
    /// the same reason `ToastView` and `CommentsInputBar` state it this way.
    @MainActor
    public static func wrap(_ content: UIView) -> UIVisualEffectView {
        let effect = UIGlassEffect()
        effect.isInteractive = true
        let host = UIVisualEffectView(effect: effect)
        host.translatesAutoresizingMaskIntoConstraints = false
        host.cornerConfiguration = .capsule()
        content.translatesAutoresizingMaskIntoConstraints = false
        host.contentView.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: host.contentView.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: host.contentView.trailingAnchor),
            content.centerYAnchor.constraint(equalTo: host.contentView.centerYAnchor)
        ])
        return host
    }
}
