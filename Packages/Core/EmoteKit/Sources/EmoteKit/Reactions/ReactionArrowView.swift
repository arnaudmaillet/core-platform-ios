import DesignSystem
import UIKit

/// The arrow of the reaction rail and of its library (#3215): ONE frosted
/// bubble all along, over both, which are glass (#3216: glass on glass loses its
/// edge). On the rail it stands over the row's end and
/// points where the library opens; it rides the library's corner as it grows
/// and ends beside the categories, folded the other way.
///
/// - **Placed by its frame and its fold**, both read off the growth's share
///   (`ReactionPanelGrowth`): it follows a finger, stops and turns round with
///   it. Never a transform: a scaled glass renders wrong.
/// - **The fold** (`apex`): the app's own chevron (`core.chevron.up`), drawn
///   as a line so its point can come down through a flat line to the other
///   side. It never lies on its side, as a turn would show it.
/// - **The glyph is the glass's own content** (#3088, the owner: « part of
///   the glass, not laid on top of it »), with the button that hears the
///   touch, so both swell under the finger.
/// - **The glass is never faded in**: it materialises, its effect set inside
///   an animation, on the window only (a glass made off screen stalls a
///   headless simulator).
@MainActor
final class ReactionArrowView: UIView {
    let glass = UIVisualEffectView(effect: nil)
    let button = UIButton(type: .custom)
    private let glyph = ReactionArrowGlyph()
    /// Whether it wears its glass now.
    private(set) var wearsGlass = false
    /// The glass's materialising, waiting for the arrow's moment.
    private(set) var pendingGlassChange: DispatchWorkItem?

    var onTap: (() -> Void)?
    /// The point of the arrow: 1 up (∧), 0 a flat line, −1 down (∨).
    var apex: CGFloat {
        get { glyph.apex }
        set { glyph.apex = newValue }
    }
    /// How far past its circle a touch is still its own, on each side.
    var touchOutsets: UIEdgeInsets = .zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        glass.cornerConfiguration = .capsule()
        glass.clipsToBounds = true
        addSubview(glass)
        glyph.isUserInteractionEnabled = false
        glyph.alpha = 0
        glass.contentView.addSubview(glyph)
        glass.contentView.addSubview(button)
        button.accessibilityIdentifier = "reaction-rail.expand"
        button.accessibilityTraits = .button
        button.addAction(UIAction { [weak self] _ in self?.onTap?() }, for: .primaryActionTriggered)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layoutSubviews() {
        super.layoutSubviews()
        glass.frame = bounds
        button.frame = glass.contentView.bounds
        glyph.frame = glass.contentView.bounds
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        let reach = touchOutsets
        return CGRect(
            x: bounds.minX - reach.left, y: bounds.minY - reach.top,
            width: bounds.width + reach.left + reach.right, height: bounds.height + reach.top + reach.bottom
        ).contains(point)
    }

    /// Every touch in reach is its button's, inside the glass, so the glass
    /// hears it and swells.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hears = isUserInteractionEnabled && !isHidden && alpha > 0.01
        return hears && self.point(inside: point, with: event) ? button : nil
    }

    /// Off the window the glass goes, so the next opening materialises it.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { dematerialise() }
    }

    // MARK: - The glass

    /// The glass materialises `delay` s from now, its glyph with it.
    ///
    /// ⚠️ THE BLOCK RUNS AT THE MOMENT, WITH NO DELAY OF ITS OWN (filmed,
    /// PLATFORM_TRAPS): a glass effect set in a delayed animation — a
    /// `UIView.animate` delay, a property animator started after a delay —
    /// shows at once, a flat grey disc past the still-widening capsule, and
    /// only forms at the delay's end. So the main queue calls the block at
    /// the arrow's moment.
    func materialise(after delay: TimeInterval) {
        pendingGlassChange?.cancel()
        pendingGlassChange = nil
        guard delay > 0 else { return materialiseNow() }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                self?.pendingGlassChange = nil
                self?.materialiseNow()
            }
        }
        pendingGlassChange = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func materialiseNow() {
        guard window != nil, !isHidden, !wearsGlass else { return }
        wearsGlass = true
        layoutIfNeeded()
        let effect = UIBlurEffect(style: .systemThinMaterial)
        UIView.animate(
            withDuration: MotionPace.duration(of: .element, .arriving), delay: 0,
            options: [.curveEaseOut, .allowUserInteraction]
        ) {
            self.glass.effect = effect
            self.glyph.alpha = 1
        }
    }

    /// The glass gone, at once or as it came, and a materialising on its way
    /// called off.
    func dematerialise(animated: Bool = false) {
        pendingGlassChange?.cancel()
        pendingGlassChange = nil
        guard wearsGlass else { return }
        wearsGlass = false
        let change = {
            self.glass.effect = nil
            self.glyph.alpha = 0
        }
        guard animated, window != nil else { return change() }
        UIView.animate(
            withDuration: MotionPace.duration(of: .feedback, .leaving), delay: 0,
            options: [.curveEaseOut, .allowUserInteraction, .beginFromCurrentState], animations: change
        )
    }

    #if DEBUG
    var debugGlyph: UIView { glyph }
    #endif
}

/// The arrow's line: `core.chevron.up` at 15 pt semibold, as a button draws
/// it, with its point where `apex` says.
@MainActor
final class ReactionArrowGlyph: UIView {
    /// The outline's own numbers (`core.chevron.up.svg`, in its units): the
    /// line from (3.2, −15.6) up to (38.9, −50.4), 6.4 wide, round ends, on
    /// an 85.8 wide canvas.
    private enum Outline {
        static let canvas: CGFloat = 85.83
        static let halfWidth: CGFloat = 35.715
        static let rise: CGFloat = 34.8
        static let line: CGFloat = 6.4
    }

    static let symbol = AppSymbol.chevronUp.image(
        AppSymbol.fixed(15, weight: .semibold).applying(UIImage.SymbolConfiguration(scale: .large))
    )

    override static var layerClass: AnyClass { CAShapeLayer.self }
    private var shape: CAShapeLayer? { layer as? CAShapeLayer }

    var apex: CGFloat = 1 {
        didSet { if apex != oldValue { redraw() } }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        shape?.fillColor = nil
        shape?.lineCap = .round
        shape?.lineJoin = .round
        ink()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (glyph: ReactionArrowGlyph, _) in glyph.ink() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func ink() {
        shape?.strokeColor = UIColor.label.resolvedColor(with: traitCollection).cgColor
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        redraw()
    }

    /// The line at its fold, its outline centred, the pointed one moved to
    /// the eye's centre as the symbol would be (`OpticalCentre`).
    private func redraw() {
        guard let symbol = Self.symbol else { return }
        let unit = symbol.size.width / Outline.canvas
        let half = Outline.halfWidth * unit
        let rise = Outline.rise * unit * apex
        let centre = CGPoint(x: bounds.midX, y: bounds.midY + OpticalCentre.offset(for: symbol).vertical * apex)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: centre.x - half, y: centre.y + rise / 2))
        path.addLine(to: CGPoint(x: centre.x, y: centre.y - rise / 2))
        path.addLine(to: CGPoint(x: centre.x + half, y: centre.y + rise / 2))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shape?.lineWidth = Outline.line * unit
        shape?.path = path
        CATransaction.commit()
    }
}
