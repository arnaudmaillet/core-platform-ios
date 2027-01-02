import UIKit

/// The page of a form (#3185): it ends at the keyboard, scrolls when the
/// screen is short or the text large, and never leaves the `FormField` being
/// typed in under the keyboard.
public final class FormScrollView: UIScrollView {
    private var laidOutSize = CGSize.zero
    /// Swappable for tests: a page glides in a window with a scene only.
    var reducesMotion: () -> Bool = { MotionPreference.reducesMotion }

    public override init(frame: CGRect) {
        super.init(frame: frame)
        alwaysBounceVertical = true
        keyboardDismissMode = .interactive
        prefersSoftTopEdge()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Fills `page`, down to the keyboard, or to the `line` standing on it.
    public func install(on page: UIView, above line: UIView? = nil) {
        translatesAutoresizingMaskIntoConstraints = false
        page.addSubview(self)
        NSLayoutConstraint.activate([
            topAnchor.constraint(equalTo: page.topAnchor),
            leadingAnchor.constraint(equalTo: page.leadingAnchor),
            trailingAnchor.constraint(equalTo: page.trailingAnchor),
            bottomAnchor.constraint(equalTo: line?.topAnchor ?? page.keyboardLayoutGuide.topAnchor),
        ])
    }

    /// The keyboard's guide moves the page's bottom in a layout pass: that is
    /// when the field comes back over it, however long the keyboard takes.
    public override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != laidOutSize else { return }
        laidOutSize = bounds.size
        // A finger drags the keyboard away: the page is the finger's.
        guard !isTracking, let field = editedField(in: self) else { return }
        let before = contentOffset
        reveal(field, animated: false)
        // ⚠️ A page moved inside a pass wears no blur under its bar's title
        // until the next one: asked for at once.
        if contentOffset != before { setNeedsLayout() }
    }

    func reveal(_ field: FormField, animated: Bool) {
        bringBack(field, animated: animated && !reducesMotion())
    }

    private func editedField(in view: UIView) -> FormField? {
        if let field = view as? FormField { return field.isEditing ? field : nil }
        return view.subviews.lazy.compactMap { self.editedField(in: $0) }.first
    }
}

extension UIScrollView {
    /// What must be seen of `field`, with a margin, in the room the keyboard
    /// leaves: a form's page, or a list its row is in.
    ///
    /// ⚠️ NOT `scrollRectToVisible`: it moves nothing in the pass where the
    /// keyboard has just shortened the page (iOS 27), the one that matters.
    func bringBack(_ field: FormField, animated: Bool) {
        // Dragged by a finger, the page is the finger's.
        guard !isDragging else { return }
        let rect = field.convert(field.essentialRect, to: self).insetBy(dx: 0, dy: -Spacing.lg)
        let insets = adjustedContentInset
        // Its end over the keyboard; its beginning, when the page is shorter than it.
        var top = contentOffset.y
        top = max(top, rect.maxY + insets.bottom - bounds.height)
        top = min(top, rect.minY - insets.top)
        top = min(top, contentSize.height + insets.bottom - bounds.height)
        top = max(top, -insets.top)
        guard abs(top - contentOffset.y) > 0.5 else { return }
        setContentOffset(CGPoint(x: contentOffset.x, y: top), animated: animated)
    }
}
