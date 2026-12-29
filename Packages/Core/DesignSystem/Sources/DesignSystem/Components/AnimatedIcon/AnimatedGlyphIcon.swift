import UIKit

/// An animated icon on a glyph a view draws itself (#3179): a bar item's label
/// (`StretchedBarLabel`), a selector's tab (`UnderlineTabRow`, `PagedTabBar`).
/// Its images take the glyph's place in the same image view, one after the
/// other, in the view's own tint; at rest the view puts today's symbol back.
///
/// **A selector's tab has two faces**, an outline that fades into its fill
/// (#2777): both move alike, so whatever the fade shows is one icon.
@MainActor
public final class AnimatedGlyphIcon {
    private let icon: AnimatedIcon
    private weak var glyph: UIImageView?
    private weak var outline: UIImageView?
    /// What the view draws its symbol with, asked at each image: the text
    /// size may change.
    private let configuration: () -> UIImage.SymbolConfiguration
    /// The colour of "on", for an on/off icon; its ink at rest is the glyph's.
    private let onInk: UIColor?
    /// The glyph shows another image: a lens that copies it draws it again.
    var onImage: (() -> Void)?

    /// `rest` puts today's symbol back.
    public convenience init(
        _ symbol: AnimatedIcon.Symbol, on glyph: UIImageView, outline: UIImageView? = nil,
        onInk: UIColor? = nil, configuration: @escaping () -> UIImage.SymbolConfiguration, rest: @escaping () -> Void
    ) {
        self.init(
            icon: AnimatedIcon(symbol, role: .control), on: glyph, outline: outline, onInk: onInk, configuration: configuration, rest: rest
        )
    }

    init(
        icon: AnimatedIcon, on glyph: UIImageView, outline: UIImageView? = nil, onInk: UIColor? = nil,
        configuration: @escaping () -> UIImage.SymbolConfiguration, rest: @escaping () -> Void
    ) {
        self.icon = icon
        self.onInk = onInk
        self.glyph = glyph
        self.outline = outline
        self.configuration = configuration
        icon.onFrame = { [weak self] in self?.draw() }
        icon.onRest = { [weak self] in
            rest()
            self?.onImage?()
        }
    }

    /// The viewer touched it, or let a swipe go on it.
    public func tapped() {
        guard let glyph, glyph.window != nil else { return }
        icon.tapped()
    }
    /// Shows a state (`AnimatedIcon.show`).
    @discardableResult
    public func show(isOn: Bool, of subject: AnyHashable? = nil) -> Bool { icon.show(isOn: isOn, of: subject) }
    public func stop() { icon.stop() }
    public var isMoving: Bool { icon.isMoving }
    public var answersTap: Bool { icon.answersTap }
    #if DEBUG
    /// For tests: how many times it has started.
    var debugStarts: Int { icon.debugStarts }
    #endif

    private func draw() {
        guard let glyph, glyph.window != nil else { return icon.stop() }
        let configuration = configuration()
        let inks = AnimatedIcon.Inks(rest: glyph.tintColor, on: onInk)
        glyph.image = icon.image(configuration, inks: inks, traits: glyph.traitCollection)
        if let outline {
            outline.image = icon.image(configuration, inks: inks, traits: glyph.traitCollection, outline: true)
        }
        onImage?()
    }
}
