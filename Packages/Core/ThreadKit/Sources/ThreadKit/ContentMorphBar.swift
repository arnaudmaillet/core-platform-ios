import DesignSystem
import UIKit

/// A GLASS'S CONTENT CHANGES AS A BAR'S ITEM DOES (#3160, the owner,
/// 2026-12-26: the "+" into the bin, the field's words into a take, by UIKit's
/// own transition): what was there blurs into what comes, in the same glass.
///
/// ⚠️ ONLY A BAR PLAYS IT (`TrailingBubbleBar`), and the field's text view, its
/// menu or an avatar are no bar's items. So the content stays where it is, and
/// for the time of the change a bar whose item has no glass of its own stands
/// over it: a copy of the content before, then of the content after. The
/// content under it hears every touch meanwhile.
final class ContentMorphBar: UIToolbar {
    /// UIKit's change, over (filmed on iOS 27.2: 0.35 s, and a tail).
    private static let duration: TimeInterval = 0.45
    /// Counts the changes: only the last one gives the content back.
    private var changes = 0
    private var isPlaying: Bool { superview != nil }

    init() {
        super.init(frame: .zero)
        showNoBackground()
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        maximumContentSizeCategory = .large
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Makes `change` to what `content` holds, played as a bar's item changes.
    /// One asked for while another plays goes on from what shows.
    func play(in content: UIView, _ change: () -> Void, then done: (() -> Void)? = nil) {
        guard content.window != nil, content.bounds.width > 0, !MotionPreference.reducesMotion else {
            finish()
            change()
            done?()
            return
        }
        changes += 1
        let mine = changes
        UIView.performWithoutAnimation {
            if !isPlaying { stand(over: content) }
            unveil(content)
            change()
            content.layoutIfNeeded()
        }
        let after = item(Self.copy(of: content, except: self))
        veil(content)
        content.bringSubviewToFront(self)
        setItems([after], animated: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.duration) { [weak self] in
            guard let self, mine == changes else { return }
            finish()
            done?()
        }
    }

    /// Ends the change under way at once: the content itself shows.
    func finish() {
        changes += 1
        removeFromSuperview()
        items = nil
        for view in veiled { (view.layer.mask as? Veil)?.lift(from: view, by: self) }
        veiled = []
    }

    /// Over the content, showing it as it is.
    private func stand(over content: UIView) {
        let copy = Self.copy(of: content, except: self)
        transform = .identity
        // Wider than the copy by a bar's own margins.
        frame = CGRect(x: 0, y: 0, width: content.bounds.width + 64, height: TrailingBubbleBar.itemSide)
        content.addSubview(self)
        let before = item(copy)
        setItems([before], animated: false)
        layoutIfNeeded()
        guard let shown = before.customView else { return }
        let place = shown.convert(shown.bounds, to: content)
        transform = CGAffineTransform(
            translationX: content.bounds.midX - place.midX, y: content.bounds.midY - place.midY
        )
    }

    private func item(_ copy: UIView) -> UIBarButtonItem {
        copy.widthAnchor.constraint(equalToConstant: copy.bounds.width).isActive = true
        copy.heightAnchor.constraint(equalToConstant: copy.bounds.height).isActive = true
        return BarItems.container(id: "composer.content", view: copy, ownBackground: true)
    }

    // MARK: The copies

    /// What `content` shows, laid out as it is.
    ///
    /// ⚠️ LIVE WORDS AND GLYPHS, NEVER A PICTURE OF THEM: UIKit gives a label and
    /// a symbol their ink as they are composited, and `layer.render` draws them
    /// white (filmed, 2026-12-26). A picture taken "after screen updates" has the
    /// ink, and shows the change for a frame. The rest is a picture.
    private static func copy(of content: UIView, except bar: UIView) -> UIView {
        let copy = UIView(frame: content.bounds)
        for view in content.subviews where view !== bar { add(view, to: copy) }
        return copy
    }

    private static func add(_ view: UIView, to parent: UIView) {
        guard !view.isHidden, view.alpha > 0.01, view.bounds.width > 0, view.bounds.height > 0 else { return }
        let copy: UIView
        if let label = view as? UILabel {
            let words = UILabel()
            words.font = label.font
            words.textColor = label.textColor
            words.attributedText = label.attributedText
            words.lineBreakMode = label.lineBreakMode
            words.textAlignment = label.textAlignment
            copy = words
        } else if let glyph = view as? UIImageView {
            let image = UIImageView(image: glyph.image)
            image.preferredSymbolConfiguration = glyph.preferredSymbolConfiguration
            image.tintColor = glyph.tintColor
            image.contentMode = glyph.contentMode
            copy = image
        } else if holdsInk(view) || (view.backgroundColor != nil && view.layer.cornerRadius > 0) {
            copy = UIView()
            copy.backgroundColor = view.backgroundColor
            for inner in view.subviews { add(inner, to: copy) }
        } else {
            copy = UIImageView(image: picture(of: view))
        }
        copy.layer.cornerRadius = view.layer.cornerRadius
        copy.layer.cornerCurve = view.layer.cornerCurve
        copy.clipsToBounds = view.clipsToBounds
        copy.bounds = view.bounds
        copy.center = view.center
        copy.transform = view.transform
        copy.alpha = view.alpha
        parent.addSubview(copy)
    }

    private static func holdsInk(_ view: UIView) -> Bool {
        view.subviews.contains { $0 is UILabel || $0 is UIImageView || holdsInk($0) }
    }

    private static func picture(of view: UIView) -> UIImage {
        let format = UIGraphicsImageRendererFormat(for: view.traitCollection)
        format.opaque = false
        return UIGraphicsImageRenderer(bounds: view.bounds, format: format).image { view.layer.render(in: $0.cgContext) }
    }

    // MARK: The veil

    /// Hides the content under an empty mask: neither hidden nor transparent,
    /// it still hears the touches, and whoever sets its alpha meanwhile is right.
    private func veil(_ content: UIView) {
        veiled = content.subviews.filter { $0 !== self }
        for view in veiled { view.layer.mask = Veil(over: view.layer.mask, by: self) }
    }

    /// Whoever veiled it: a take's strip goes from one bar to another.
    private func unveil(_ content: UIView) {
        for view in content.subviews + veiled { (view.layer.mask as? Veil)?.lift(from: view) }
        veiled = []
    }

    /// Kept by the views, not by their place: one that left the content
    /// meanwhile, for another bar, is shown again too.
    private var veiled: [UIView] = []

    private final class Veil: CALayer {
        /// The view's own mask, given back.
        private var worn: CALayer?
        private weak var owner: ContentMorphBar?

        init(over worn: CALayer?, by owner: ContentMorphBar) {
            (self.worn, self.owner) = (worn, owner)
            super.init()
        }

        override init(layer: Any) { super.init(layer: layer) }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        /// `owner`: only if it is still that bar's.
        func lift(from view: UIView, by owner: ContentMorphBar? = nil) {
            if let owner, owner !== self.owner { return }
            view.layer.mask = worn
        }
    }

    #if DEBUG
    var debugIsPlaying: Bool { isPlaying }
    /// The words of the content coming, as copied.
    var debugWords: [String] {
        func words(_ view: UIView) -> [String] {
            ((view as? UILabel)?.text.map { [$0] } ?? []) + view.subviews.flatMap(words)
        }
        return items?.first?.customView.map(words) ?? []
    }
    static func debugVeils(_ view: UIView) -> Bool { view.layer.mask is Veil }
    #endif
}

extension UIToolbar {
    /// No background: only its items show.
    func showNoBackground() {
        let clear = UIToolbarAppearance()
        clear.configureWithTransparentBackground()
        standardAppearance = clear
        scrollEdgeAppearance = clear
    }
}
