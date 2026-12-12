import UIKit

/// The action on a pinning section header's trailing edge — Search's
/// "Clear all" beside "Recent" — dressed the way the header's pill is: plain
/// tinted text while the header sits in the flow, and the pill's own Liquid
/// Glass capsule once the header pins (owner, on PR #2865, 2026-12-12: the
/// action in "a glass bubble, like the Recent indicator when scrolling").
///
/// **It follows the pill, it never decides.** The pill watches the scroll and
/// picks its shape (`SectionHeaderPillButton.updatePresentation`); this takes
/// the same shape in the same dissolve (`attach(beside:in:)` wires it), so the
/// two capsules form and leave together. Pinned, the text floats over rows
/// passing under the header, which is what the glass is for; in the flow it
/// sits on the page beside a title that has no capsule either.
///
/// **The same glass as the pill**: a real `UIButton` on
/// `UIButton.Configuration.glass()`, capsule-cornered, at the pill's height,
/// so the native press behaviour and the material are UIKit's. Its trailing
/// edge stays on the surface's title line in both shapes and the text steps
/// in by the pill's padding as the capsule forms, mirroring the pill's
/// leading edge. One colour, the tint, so the configuration's own title is
/// safe on glass (vibrancy flattens two-colour titles, which is why the
/// pill's title is a subview).
public final class SectionHeaderActionButton: UIButton {
    /// Which shape the action is wearing — always the pill's.
    public private(set) var presentation: SectionHeaderPillButton.Presentation = .inline

    /// Fires when the action is tapped, in either shape. Re-assigned on every
    /// configure, since the hosting view is reused across sections.
    public var onTap: (() -> Void)?

    /// What the action says. Nil hides it, so a section without an action is
    /// just a header.
    public private(set) var actionTitle: String?

    private var trailingConstraint: NSLayoutConstraint?

    public init() {
        super.init(frame: .zero)
        applyConfiguration()
        addAction(UIAction { [weak self] _ in self?.onTap?() }, for: .primaryActionTriggered)
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    public func setActionTitle(_ title: String?) {
        actionTitle = title
        isHidden = title == nil
        // The configuration's title is what VoiceOver reads too; stated
        // outright so it never depends on how the shape draws it.
        accessibilityLabel = title
        applyConfiguration()
    }

    /// Lays the action out on `host`'s trailing edge beside `pill` — centred
    /// on the pill and as tall as it, so the two capsules stand on one line
    /// at one height — and makes it take every shape the pill takes.
    public func attach(beside pill: SectionHeaderPillButton, in host: UIView) {
        translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(self)
        // Centred on the PILL, not on the host: the pill floats from the
        // header's top, and the header's bottom carries the title-to-rows
        // gap — centring on the container would leave the action riding low.
        let trailing = host.trailingAnchor.constraint(
            equalTo: trailingAnchor, constant: SectionTitleView.Metrics.surfaceInset
        )
        trailingConstraint = trailing
        NSLayoutConstraint.activate([
            trailing,
            centerYAnchor.constraint(equalTo: pill.centerYAnchor),
            heightAnchor.constraint(equalTo: pill.heightAnchor),
            leadingAnchor.constraint(greaterThanOrEqualTo: pill.trailingAnchor, constant: Spacing.sm)
        ])
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
        pill.onPresentationChange = { [weak self] presentation, animated in
            self?.setPresentation(presentation, animated: animated)
        }
        setPresentation(pill.presentation, animated: false)
    }

    /// Restates the trailing edge from where the host sits on its surface,
    /// like the pill's `alignToSurface()`. Hosts call it from their
    /// `layoutSubviews`, before `super`.
    public func alignToSurface() {
        guard let host = superview else { return }
        let inset = SectionTitleView.surfaceInsets(of: host).trailing
        if trailingConstraint?.constant != inset { trailingConstraint?.constant = inset }
    }

    /// Takes a shape in the pill's dissolve. Hosts rarely call it: the pill
    /// drives it once attached.
    public func setPresentation(_ presentation: SectionHeaderPillButton.Presentation, animated: Bool = true) {
        guard presentation != self.presentation else { return }
        self.presentation = presentation
        SectionHeaderPillButton.dissolve(self, animated: animated) {
            applyConfiguration()
        }
    }

    override public func tintColorDidChange() {
        super.tintColorDidChange()
        applyConfiguration()
    }

    /// The title is at least a finger wide and tall, whatever the capsule
    /// draws (`AppControl.Metrics.minimumHitSide`).
    override public func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        let side = AppControl.Metrics.minimumHitSide
        let dx = max(0, (side - bounds.width) / 2)
        let dy = max(0, (side - bounds.height) / 2)
        return bounds.insetBy(dx: -dx, dy: -dy).contains(point)
    }

    /// The title's run plus the shape's padding — what the capsule wraps.
    ///
    /// ⚠️ Measured here, not left to the configuration: a button re-reads its
    /// configuration's size only at its own next layout, so the host's pass
    /// that forms the capsule still sized it to the bare text, and the glass
    /// formed with no padding around the words.
    override public var intrinsicContentSize: CGSize {
        let insets = Self.contentInsets(for: presentation)
        let text = (actionTitle ?? "").size(withAttributes: [.font: Self.font])
        return CGSize(
            width: ceil(text.width + insets.leading + insets.trailing),
            height: UIView.noIntrinsicMetric
        )
    }

    private static var font: UIFont { .appFont(forTextStyle: .subheadline) }

    /// None in the flow — the text ends on the surface's title line — and the
    /// pill's horizontal padding pinned; the height is the pill's.
    private static func contentInsets(
        for presentation: SectionHeaderPillButton.Presentation
    ) -> NSDirectionalEdgeInsets {
        switch presentation {
        case .inline:
            return .zero
        case .pinned:
            let insets = SectionHeaderPillButton.Metrics.textInsets
            return NSDirectionalEdgeInsets(top: 0, leading: insets.leading, bottom: 0, trailing: insets.trailing)
        }
    }

    private func applyConfiguration() {
        var configuration: UIButton.Configuration
        switch presentation {
        case .pinned:
            configuration = .glass()
            configuration.cornerStyle = .capsule
        case .inline:
            configuration = .plain()
        }
        configuration.contentInsets = Self.contentInsets(for: presentation)
        // The tint in both shapes, RESOLVED: the dynamic `.tintColor`
        // resolves against the glass's own content, which drew "Clear all"
        // in the capsule's label ink (filmed, light and dark).
        configuration.baseForegroundColor = tintColor
        if let actionTitle {
            var attributes = AttributeContainer()
            attributes.font = Self.font
            configuration.attributedTitle = AttributedString(actionTitle, attributes: attributes)
        }
        self.configuration = configuration
        invalidateIntrinsicContentSize()
        setNeedsLayout()
        // The host lays the new width out in the dissolve's own pass.
        superview?.setNeedsLayout()
    }
}
