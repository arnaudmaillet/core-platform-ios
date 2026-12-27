import ObjectiveC
import UIKit

/// An animated icon on a button that draws one symbol (#3179): its images are
/// drawn over the button's own glyph, which is hidden meanwhile and still lays
/// the button out. Nothing else of the button is touched: its press, its
/// target, its count and what VoiceOver reads are its own.
@MainActor
public final class AnimatedButtonIcon {
    private let icon: AnimatedIcon
    private weak var button: UIButton?
    /// Made with the first image: a button nobody taps has none.
    private lazy var drawn = makeDrawn()
    /// Hides the glyph and nothing else. ⚠️ Not `isHidden` nor `alpha`: a
    /// configured button writes both when it updates.
    private lazy var cover = CALayer()
    private weak var covered: UIImageView?

    /// What the button is given to draw its symbol with.
    public var configuration: UIImage.SymbolConfiguration
    /// ⚠️ A configured button draws a symbol that names no scale at `.large`
    /// (the author line's, the like pill's): so are the images, or the icon
    /// shrinks by a quarter as it starts to move.
    private var drawnConfiguration: UIImage.SymbolConfiguration {
        UIImage.SymbolConfiguration(scale: .large).applying(configuration)
    }
    /// The glyph's ink at rest, and its colour once on.
    public var restInk: UIColor
    public var onInk: UIColor?

    /// Where the glyph is drawn, which a page's media can change (#2777).
    public var role: SymbolRole {
        get { icon.role }
        set { icon.role = newValue }
    }

    /// The icon starts off.
    public convenience init(
        _ symbol: AnimatedIcon.Symbol, role: SymbolRole, on button: UIButton,
        configuration: UIImage.SymbolConfiguration, restInk: UIColor, onInk: UIColor? = nil
    ) {
        self.init(
            icon: AnimatedIcon(symbol, role: role), on: button, configuration: configuration, restInk: restInk, onInk: onInk
        )
    }

    init(
        icon: AnimatedIcon, on button: UIButton,
        configuration: UIImage.SymbolConfiguration, restInk: UIColor, onInk: UIColor? = nil
    ) {
        self.icon = icon
        self.button = button
        self.configuration = configuration
        self.restInk = restInk
        self.onInk = onInk
        icon.onFrame = { [weak self] in self?.draw() }
        icon.onRest = { [weak self] in self?.uncover() }
        icon.show(isOn: false)
    }

    private func makeDrawn() -> OverGlyphView {
        let drawn = OverGlyphView()
        drawn.isUserInteractionEnabled = false
        drawn.isAccessibilityElement = false
        return drawn
    }

    /// The viewer touched the button (`AnimatedIcon.tapped`).
    public func tapped() {
        guard let button, button.window != nil, !button.isHidden else { return }
        icon.tapped()
    }
    /// Shows a state (`AnimatedIcon.show`): true while the icon moves, and the
    /// host sets its glyph without a transition of its own.
    @discardableResult
    public func show(isOn: Bool, of subject: AnyHashable? = nil) -> Bool { icon.show(isOn: isOn, of: subject) }
    public var isMoving: Bool { icon.isMoving }
    public var answersTap: Bool { icon.answersTap }
    public func stop() { icon.stop() }

    private func draw() {
        guard let button, button.window != nil, let glyph = button.imageView, let home = glyph.superview,
              let image = icon.image(drawnConfiguration, inks: .init(rest: restInk, on: onInk), traits: button.traitCollection)
        else { return icon.stop() }
        if covered !== glyph {
            covered?.layer.mask = nil
            glyph.layer.mask = cover
            covered = glyph
        }
        // A list that shows the tap's result animates its layout: not this.
        UIView.performWithoutAnimation {
            drawn.follow(glyph)
            if drawn.superview !== home { home.addSubview(drawn) }
            drawn.image = image
            drawn.place()
        }
        // The glyph's own tint, which a sheet over the page dims (a place's QR
        // opens one): in full ink, the icon stood out of its dimmed button and
        // jumped to grey as it came to rest (filmed 2026-12-27).
        drawn.follow(ink: glyph.tintColor ?? restInk)
    }

    private func uncover() {
        covered?.layer.mask = nil
        covered = nil
        drawn.follow(nil)
        drawn.removeFromSuperview()
        drawn.image = nil
    }
}

/// The images over a button's glyph. ⚠️ IT GOES WHERE THE GLYPH GOES, AS IT
/// GOES: a tap can add or drop the count beside the glyph, and the button then
/// lays itself out later, twice. Placed at each image only, the icon stood a few
/// points off for one image (a comment's heart, filmed 2026-12-27).
private final class OverGlyphView: UIImageView {
    private weak var glyph: UIImageView?
    private var moves: NSKeyValueObservation?

    func follow(_ glyph: UIImageView?) {
        guard glyph !== self.glyph || glyph == nil else { return }
        self.glyph = glyph
        ink = nil
        tintAdjustmentMode = .normal
        moves = glyph?.layer.observe(\.position) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.place() }
        }
    }

    /// ⚠️ The glyph's ink is dimmed already: this view must not dim it again
    /// (`tintAdjustmentMode`, `.normal`).
    private var ink: UIColor?

    /// Faded once shown, as the button fades its own.
    func follow(ink: UIColor) {
        guard ink != self.ink else { return }
        let fades = self.ink != nil
        self.ink = ink
        guard fades else { return UIView.performWithoutAnimation { tintColor = ink } }
        MotionPace.animate(.element, .leaving, today: .ease(0.25)) { self.tintColor = ink }
    }

    func place() {
        guard let glyph, let image else { return }
        bounds = CGRect(origin: .zero, size: image.size)
        center = glyph.center
        transform = glyph.transform
    }
}

/// An animated icon on a native bar item (#3179): its images are put on the
/// item, in place, one after the other. No view goes in the bar
/// (`dev/BAR_CONTRACT.md`).
@MainActor
public final class AnimatedBarIcon {
    private let icon: AnimatedIcon
    private weak var item: UIBarButtonItem?
    /// Where the bar's appearance is read.
    private let traits: () -> UITraitCollection
    private let onInk: UIColor?

    /// `rest` puts today's glyph back on the item. No `onInk`: a plain icon,
    /// one ink, the bar's own.
    public convenience init(
        _ symbol: AnimatedIcon.Symbol, on item: UIBarButtonItem, onInk: UIColor? = nil,
        traits: @escaping () -> UITraitCollection, rest: @escaping () -> Void
    ) {
        self.init(icon: AnimatedIcon(symbol, role: .control), on: item, onInk: onInk, traits: traits, rest: rest)
    }

    init(
        icon: AnimatedIcon, on item: UIBarButtonItem, onInk: UIColor? = nil,
        traits: @escaping () -> UITraitCollection, rest: @escaping () -> Void
    ) {
        self.icon = icon
        self.item = item
        self.onInk = onInk
        self.traits = traits
        icon.onFrame = { [weak self] in self?.draw() }
        icon.onRest = rest
    }

    public func tapped() { icon.tapped() }
    @discardableResult
    public func show(isOn: Bool, of subject: AnyHashable? = nil) -> Bool { icon.show(isOn: isOn, of: subject) }
    public var isMoving: Bool { icon.isMoving }
    /// Today's glyph, now: a loader takes its place.
    public func stop() { icon.stop() }

    private func draw() {
        // Centred for the eye as the still glyph is (`BarItems.glyph`).
        guard let item, let image = icon.image(
            BarItems.symbolConfiguration, inks: .init(rest: .label, on: onInk), traits: traits(),
            insets: BarItems.glyph(icon.symbol.still.image())?.alignmentRectInsets
        ) else { return icon.stop() }
        item.image = BarItems.glyph(image)
    }
}

public extension UIBarButtonItem {
    /// The item's animated icon, kept with it: for an item its screen holds in
    /// a `BarItemStore`, not in a property.
    var animatedIcon: AnimatedBarIcon? {
        get { objc_getAssociatedObject(self, &animatedIconKey) as? AnimatedBarIcon }
        set { objc_setAssociatedObject(self, &animatedIconKey, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    }

    /// The item's plain icon plays `symbol`'s animation when its action tells
    /// it (`animatedIcon?.tapped()`).
    func animate(_ symbol: AnimatedIcon.Symbol, traits: @escaping () -> UITraitCollection) {
        animatedIcon = AnimatedBarIcon(symbol, on: self, traits: traits, rest: { [weak self] in
            self?.image = BarItems.glyph(symbol.still.image())
        })
    }
}

private nonisolated(unsafe) var animatedIconKey: UInt8 = 0

/// An animated icon on a tab of the native tab bar (#3179): the selected
/// face's images, one after the other. The face itself changes at once, as the
/// bar's own; only its plain motion is played, never a passage.
@MainActor
public final class AnimatedTabIcon {
    private let icon: AnimatedIcon

    /// `draw` puts `face(…)` on the tab; `rest`, today's selected face.
    public convenience init(_ glyph: TabGlyph, draw: @escaping () -> Void, rest: @escaping () -> Void) {
        self.init(icon: AnimatedIcon(glyph == .home ? .home : .messages, role: .control), draw: draw, rest: rest)
    }

    /// A guest's Settings tab, whose gear is not a `TabGlyph`.
    public static func guestSettings(draw: @escaping () -> Void, rest: @escaping () -> Void) -> AnimatedTabIcon {
        AnimatedTabIcon(icon: AnimatedIcon(.settings, role: .control), draw: draw, rest: rest)
    }

    init(icon: AnimatedIcon, draw: @escaping () -> Void, rest: @escaping () -> Void) {
        self.icon = icon
        icon.onFrame = draw
        icon.onRest = rest
    }

    public func tapped() { icon.tapped() }
    public func stop() { icon.stop() }
    public var isMoving: Bool { icon.isMoving }

    /// The selected face now, in the tab's box (`TabFaces.template`), nil at
    /// rest. With a dot, in its own colours: the bubble moves under the dot,
    /// which stays put.
    public func face(badged: Bool, inBox box: UIImage, traits: UITraitCollection) -> UIImage? {
        let inks = AnimatedIcon.Inks(rest: badged ? .label : .black, badge: badged ? TabGlyph.badgeTint : nil)
        guard let image = icon.image(TabGlyph.symbolConfiguration, inks: inks, traits: traits) else { return nil }
        // Room for what leaves the box (Home's roof), kept out of what the bar
        // lays out: the tab stands where it did.
        let air = icon.air(TabGlyph.symbolConfiguration, traits: traits)
        let laid = TabFaces.template(
            image, inBox: CGSize(width: box.size.width + 2 * air, height: box.size.height + 2 * air),
            baseline: (box.baselineOffsetFromBottom ?? 0) + air
        ).withAlignmentRectInsets(UIEdgeInsets(top: air, left: air, bottom: air, right: air))
        return badged ? laid.withRenderingMode(.alwaysOriginal) : laid
    }
}
