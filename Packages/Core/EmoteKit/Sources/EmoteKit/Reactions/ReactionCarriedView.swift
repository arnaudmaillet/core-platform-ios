import DesignSystem
import UIKit

/// The post's ♥ and its count under a library that grows down over their row
/// (#3215): they leave their place with the library's foot, as one piece, and
/// stay right under it, on the card's trailing edge, in a capsule on the
/// rail's own platter. At home it is the page's button, bare; the capsule
/// comes in as it leaves.
///
/// **`control` is the page's**, a second one of the button in its row, which
/// the page keeps at the same content: what it draws, its count and its motions
/// are never this view's. `content` may stand in its symbol's place: the emote
/// the viewer gave.
///
/// It takes no touch: a tap on it is a tap outside the rail. VoiceOver reads
/// `control`, one element, as in the row.
@MainActor
final class ReactionCarriedView: UIView {
    /// The share of the way over which the capsule and `content` come in.
    static let containerSpan: CGFloat = 0.25
    static let height: CGFloat = 42
    /// The capsule's, past the button's own insets.
    static let inset: CGFloat = 6
    static let contentSide: CGFloat = 22

    private let platter = UIView()
    /// The control's content the size was worked out for.
    private var measured: AppIconButton.Content?

    /// The capsule's size around `control`, whatever its frame.
    private(set) var size = CGSize(width: height, height: height)
    /// The size followed the control's content.
    var onResize: (() -> Void)?

    var control: AppIconButton? {
        didSet {
            oldValue?.removeFromSuperview()
            measured = nil
            guard let control else { return }
            control.translatesAutoresizingMaskIntoConstraints = false
            insertSubview(control, aboveSubview: platter)
            NSLayoutConstraint.activate([
                control.centerXAnchor.constraint(equalTo: centerXAnchor),
                control.centerYAnchor.constraint(equalTo: centerYAnchor)
            ])
            measure()
        }
    }

    /// What stands in the place of the control's symbol; nil for the symbol.
    var content: UIView? {
        didSet {
            guard content !== oldValue else { return }
            oldValue?.removeFromSuperview()
            content.map(addSubview)
            pose(dressed)
            setNeedsLayout()
        }
    }

    /// How much of the capsule shows.
    private var dressed: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        accessibilityIdentifier = "reaction-rail.carried"
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowRadius = ReactionRailView.shadowRadius
        layer.shadowOffset = ReactionRailView.shadowOffset
        platter.backgroundColor = ReactionRailView.platterFill
        addSubview(platter)
        pose(0)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// `share` of the way from its row: bare at 0, in its capsule past
    /// `containerSpan`.
    func pose(_ share: CGFloat) {
        dressed = ReactionPresence.ramp(share / Self.containerSpan)
        platter.alpha = dressed
        layer.shadowOpacity = ReactionRailView.shadowOpacity * Float(dressed)
        content?.alpha = dressed
        control?.glyphOpacity = content == nil ? 1 : 1 - dressed
    }

    /// Where the capsule stands for the control's symbol to be on `glyph`, the
    /// page's own.
    func home(over glyph: CGRect) -> CGRect {
        bounds.size = size
        layoutIfNeeded()
        let centre = symbolCentre
        return CGRect(x: glyph.midX - centre.x, y: glyph.midY - centre.y, width: size.width, height: size.height)
    }

    private var symbolCentre: CGPoint {
        guard let control, let symbol = control.imageView else { return CGPoint(x: bounds.midX, y: bounds.midY) }
        return symbol.convert(CGPoint(x: symbol.bounds.midX, y: symbol.bounds.midY), to: self)
    }

    private func measure() {
        guard let control, control.content != measured else { return }
        measured = control.content
        let width = max(Self.height, control.fittingSize(for: control.content).width + 2 * Self.inset)
        guard width != size.width else { return }
        size.width = width
        onResize?()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        measure()
        platter.frame = bounds
        platter.layer.cornerRadius = bounds.height / 2
        layer.shadowPath = CGPath(
            roundedRect: bounds, cornerWidth: bounds.height / 2, cornerHeight: bounds.height / 2, transform: nil
        )
        control?.layoutIfNeeded()
        content?.bounds = CGRect(x: 0, y: 0, width: Self.contentSide, height: Self.contentSide)
        content?.center = symbolCentre
    }

    #if DEBUG
    /// How much of the capsule shows. Tests.
    var debugContainer: CGFloat { platter.alpha }
    #endif
}
