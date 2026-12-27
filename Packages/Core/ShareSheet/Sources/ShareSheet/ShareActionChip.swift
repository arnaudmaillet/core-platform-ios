import DesignSystem
import UIKit

/// One action in the share sheet's tray, in the system share sheet's own
/// shape: a filled circle carrying the glyph, with a plain caption beneath it.
///
/// The circle is around the ICON only, not around icon-and-label together —
/// that is what makes the row read as the system's, and it is why this isn't
/// simply a `UIButton.Configuration` with `imagePlacement = .top` (which would
/// wrap both in one capsule and drift wider with every label).
///
/// ⚠️ **Opaque, not glass — because the SHEET is glass.** These were built on
/// `.glass()` first and the non-prominent one came out invisible in-sim: a
/// glass button on a glass surface has nothing distinct to refract and simply
/// dissolves into it. Same double-material trap `GlassSegmentRow` documents
/// for bar items, arriving from the other direction. The system's own share
/// sheet does exactly this too — its activity circles are opaque tiles on the
/// sheet's material, never glass-on-glass.
///
/// The visible column is inert and a button sits over the whole thing, so the
/// caption is as tappable as the circle — a 56pt target with a label under it
/// that does nothing is a small trap.
final class ShareActionChip: UIView {
    private enum Metrics {
        static let diameter: CGFloat = 58
        /// Caption width cap. Wide enough for two short words, narrow enough
        /// that the tray's rhythm survives a long label.
        static let width: CGFloat = 76
    }

    /// The chip's own words and glyph, back once a progress has ended.
    private let title: String
    private let restingImage: UIImage?
    private let icon: UIButton
    private let label = UILabel()
    private let button = UIButton(type: .system)
    /// The glyph's animation on a tap (#3179), for a chip whose action leaves
    /// the sheet up. Made by the first tap.
    private lazy var animatedIcon = motion.map {
        AnimatedButtonIcon($0, role: .control, on: icon, configuration: Self.glyphConfiguration, restInk: .label)
    }
    private let motion: AnimatedIcon.Symbol?
    /// Made when an action first has a progress to show.
    private lazy var ring = ShareActionRing(around: icon)

    /// - Parameter progress: how far the action is, for one that takes a while:
    ///   the chip draws a ring and becomes its stop button (#3111).
    /// - Parameter motion: the glyph's animation when it is tapped (#3179).
    init(
        title: String, symbol: String, prominent: Bool, progress: ShareActionProgress? = nil,
        motion: AnimatedIcon.Symbol? = nil, action: @escaping () -> Void
    ) {
        self.title = title
        self.motion = motion
        let image = Self.glyph(symbol)

        var configuration = UIButton.Configuration.filled()
        // Through the app's symbol lookup: an SF Symbol, or one of the app's
        // own (Repost's, #1710).
        configuration.setGlyphAlone(image)
        configuration.cornerStyle = .capsule
        // `.withAlphaComponent(1)` on the neutral fill for the reason the whole
        // sheet documents: semantic colours resolve TRANSLUCENT inside an iOS
        // 26 sheet, and a translucent circle over glass is no circle at all.
        configuration.baseBackgroundColor = prominent
            ? .tintColor
            : UIColor.secondarySystemBackground.withAlphaComponent(1)
        configuration.baseForegroundColor = prominent ? .white : .label
        restingImage = image
        icon = UIButton(configuration: configuration)
        super.init(frame: .zero)
        icon.isUserInteractionEnabled = false

        label.text = title
        label.font = .appFont(forTextStyle: .caption1)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .label
        label.textAlignment = .center
        // Two lines so a longer verb wraps instead of truncating to nonsense;
        // the tray's items stay top-aligned so one wrapped label can't shove
        // its neighbours' circles down.
        label.numberOfLines = 2

        let column = UIStackView(arrangedSubviews: [icon, label])
        column.axis = .vertical
        column.alignment = .center
        column.spacing = Spacing.sm
        column.isUserInteractionEnabled = false

        button.accessibilityLabel = title
        button.addAction(UIAction { [weak self] _ in
            self?.animatedIcon?.tapped()
            action()
        }, for: .primaryActionTriggered)
        // A press dips the whole chip, glyph and caption together.
        button.configurationUpdateHandler = { [weak column] button in
            column?.alpha = button.isHighlighted ? 0.55 : 1
        }
        column.pin(to: button)
        button.pin(to: self)

        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: Metrics.diameter),
            icon.heightAnchor.constraint(equalToConstant: Metrics.diameter),
            widthAnchor.constraint(equalToConstant: Metrics.width)
        ])
        if let progress {
            progress.onChange = { [weak self] in self?.show($0) }
            show(progress.state)
        }
    }

    private static let glyphConfiguration = UIImage.SymbolConfiguration(pointSize: 22, weight: .regular)

    /// Through the app's symbol lookup, as every chip's glyph.
    private static func glyph(_ symbol: String) -> UIImage? {
        UIImage.symbol(named: symbol, configuration: glyphConfiguration)
    }

    /// Idle: its own glyph. Running: a ring that fills round a ✕. Done: a tick.
    ///
    /// The caption never changes: a line more or less under one chip would
    /// move the tray's height, which the sheet is sized by. VoiceOver says it.
    private func show(_ state: ShareActionProgress.State) {
        switch state {
        case .idle:
            icon.configuration?.setGlyphAlone(restingImage)
            button.accessibilityLabel = title
            button.accessibilityValue = nil
            ring.setFraction(nil)
        case .running(let fraction):
            icon.configuration?.setGlyphAlone(Self.glyph(AppSymbol.closeMark.rawValue))
            button.accessibilityLabel = "Cancel, \(title)"
            button.accessibilityValue = fraction.formatted(.percent.precision(.fractionLength(0)))
            ring.setFraction(fraction)
        case .done:
            icon.configuration?.setGlyphAlone(Self.glyph(AppSymbol.check.rawValue))
            button.accessibilityLabel = "Saved, \(title)"
            button.accessibilityValue = nil
            ring.setFraction(nil)
        }
    }

    #if DEBUG
    /// What the chip says, and whether its ring is up. Tests.
    var debugCaption: String? { label.text }
    var debugSpokenLabel: String? { button.accessibilityLabel }
    var debugRingFraction: CGFloat? { ring.fraction }
    var debugIconMoves: Bool { animatedIcon?.isMoving == true }
    func debugTap() { button.sendActions(for: .primaryActionTriggered) }
    #endif

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}
