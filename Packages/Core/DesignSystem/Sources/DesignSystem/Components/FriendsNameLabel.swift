import UIKit

/// A PERSON'S NAME, AND THE FRIENDS MARK AFTER IT (#2603, the owner
/// 2026-11-29): the owner's two people (`AppSymbol.friendsFill`) right after
/// a friend's name, on the same line. The one name label of every host that
/// says where the viewer stands with someone: the person pill, a post's
/// author band, a text post's caption row, the inbox rows, the message
/// requests and the profile header. No face wears a mark any more.
///
/// A drop-in `UILabel`: a host keeps its constraints, priorities and fonts,
/// and says only `setMark(_:animated:)`.
///
/// - **After the name**, 4 pt past its last glyph (scaled with Dynamic
///   Type), on its baseline and a little below it (`opticalDrop`), drawn
///   from the name's own font (`SymbolConfiguration(font:)`): its ink about
///   the name's cap height. It never makes the line taller.
/// - **In the name's own ink** (#2656): the label's `textColor`, followed
///   through every change of it.
/// - **Never cut**: the glyph's room is taken from the label's own width
///   (`textRect`), so the name gives way first and truncates at its tail
///   ("Alexandra Mart… 👥"); the label's intrinsic width includes it, so a
///   host's compression priorities still decide who shrinks.
/// - **A suffix** (`setName(_:suffix:)`) is text drawn after the glyph and
///   never truncated: the caption row's " · 2h". The name is the one that
///   shrinks.
/// - **Animated, never a cut** (#2419's rule): a mark that changes on screen
///   fades the glyph in or out over 0.2 s; the name re-truncates at once
///   when it arrives, and takes its room back when it has gone. Off screen,
///   or `animated: false` (a reused cell filled afresh), the final state is
///   drawn at once. While the relation loads, nothing is drawn and no room is
///   held.
/// - **VoiceOver** reads "Alexandra Martin, friend" (`spokenName`); the glyph
///   is not an element of its own.
///
/// ⚠️ ONE LINE, OR A WRAPPED NAME: a single line draws the glyph after the
/// text's end (shrunk or truncated); several lines draw it after the last
/// one. A suffix is for one line only.
public final class FriendsNameLabel: UILabel {
    /// The gap between the name's last glyph and the mark, at the default
    /// text size.
    public static let gap: CGFloat = 4
    /// The fade of a mark arriving or leaving on screen.
    public static let fadeDuration: TimeInterval = 0.2
    /// The glyph's scale against the name's font: its ink about the name's
    /// cap height (`FriendsNameLabelTests`).
    public static let symbolScale: UIImage.SymbolScale = .small
    /// ⚠️ **THE GLYPH SITS A LITTLE BELOW THE BASELINE (the owner's device,
    /// 2026-12-01).** Standing on the baseline, its ink up to the cap
    /// height, it looked raised beside the name: its weight is in its two
    /// heads, at the top, while a name's is in its lowercase, lower down.
    /// It drops by this share of the name's point size (1.4 pt at 17 pt),
    /// like the system's own symbols, which reach below the baseline. The
    /// owner chose it on the device.
    public static let opticalDrop: CGFloat = 0.08
    /// ⚠️ **THE MARK IS SECONDARY (the owner's device check, 2026-12-02,
    /// #2656)**: information within the name, never pulling the eye from
    /// it. The glyph is the name's own ink at this opacity — about the
    /// inbox preview's grey under a name (`secondaryLabel` is roughly
    /// `label` at 60 %), a dimmed white over media, and it follows the hero
    /// header's blend, which a fixed grey would not. Baked into the bitmap's
    /// ink (`resolvedInk`), never the glyph view's alpha: the glyph's host
    /// mirrors the label's own alpha and hiding.
    public static let markOpacity: CGFloat = 0.55

    /// The mark asked for.
    public private(set) var mark: PersonRelationMark = .none
    /// Whether the glyph's room is held: from a friend's mark until its fade
    /// out has ended.
    private var holdsGlyph = false
    /// The glyph, as a plain view's layer contents — see `glyph` — in
    /// `glyphHost`, in the label's own coordinates.
    private let glyphView = UIView()
    /// The glyph's host: the label's SIBLING, laid over it at its frame,
    /// following its alpha and its hiding.
    ///
    /// ⚠️ NEVER INSIDE THE LABEL: on a bar's glass the label's layer is drawn
    /// vibrant, and every sublayer with it — the simulator showed the pill's
    /// cyan mark white over media and black on the conversation's light bar,
    /// as an image view, a palette, an original image or a bitmap alike
    /// (memory `sheet-glass-vibrancy-ink`). The avatar beside it, outside the
    /// label, kept its colours.
    private let glyphHost = UIView()
    /// The UTF-16 length of the suffix at the end of `text`, 0 for none.
    private var suffixLength = 0
    /// Which fade a completion belongs to.
    private var generation = 0
    private var glyphFont: UIFont?
    private var glyphInk: UIColor?
    private var cachedGlyph: UIImage?
    private var explicitAccessibilityLabel: String?

    /// ⚠️ **THE GLYPH WEARS THE NAME'S OWN INK (#2656, the owner
    /// 2026-12-02)**: the label's `textColor`, whatever it is — black on a
    /// light page, white on a dark one and over media, the hero header's
    /// blend from the page to the picture. Its shape says "friend"; its
    /// colour does not have to (#1169). A host never inks the mark: it sets
    /// the name's colour, and the mark follows, at `markOpacity`.
    override public var textColor: UIColor! {
        get { super.textColor }
        set {
            super.textColor = newValue
            setNeedsLayout()
        }
    }

    override public init(frame: CGRect) {
        super.init(frame: frame)
        glyphView.isUserInteractionEnabled = false
        glyphView.isAccessibilityElement = false
        glyphView.layer.contentsGravity = .resize
        glyphView.alpha = 0
        glyphView.isHidden = true
        glyphHost.isUserInteractionEnabled = false
        glyphHost.isAccessibilityElement = false
        glyphHost.addSubview(glyphView)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (label: FriendsNameLabel, _: UITraitCollection) in
            label.textDidChange()
        }
        // The ink is baked into the glyph: a new appearance or contrast
        // draws it again.
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self]) {
            (label: FriendsNameLabel, _: UITraitCollection) in
            label.setNeedsLayout()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: - The text

    override public var text: String? {
        get { super.text }
        set {
            suffixLength = 0
            super.text = newValue
            textDidChange()
        }
    }

    override public var attributedText: NSAttributedString? {
        get { super.attributedText }
        set {
            suffixLength = 0
            super.attributedText = newValue
            textDidChange()
        }
    }

    override public var font: UIFont! {
        get { super.font }
        set {
            super.font = newValue
            textDidChange()
        }
    }

    /// `name`, then `suffix` drawn after the mark and never truncated: the
    /// name is the part that gives way.
    public func setName(_ name: String, suffix: String?) {
        let suffix = suffix ?? ""
        super.text = name + suffix
        suffixLength = (suffix as NSString).length
        textDidChange()
    }

    /// The name alone, without its suffix.
    public var name: String {
        let whole = (text ?? "") as NSString
        return whole.substring(to: max(0, whole.length - suffixLength))
    }

    private var suffix: String {
        let whole = (text ?? "") as NSString
        return whole.substring(from: max(0, whole.length - suffixLength))
    }

    /// The name as VoiceOver reads it: "Alexandra Martin, friend" for a
    /// friend, the name alone for anyone else. For a host that speaks for
    /// the label (one element for a row, a pill).
    public var spokenName: String { mark.spoken(name) }

    override public var accessibilityLabel: String? {
        get {
            if let explicitAccessibilityLabel { return explicitAccessibilityLabel }
            return text == nil ? nil : spokenName + suffix
        }
        set { explicitAccessibilityLabel = newValue }
    }

    private func textDidChange() {
        invalidateIntrinsicContentSize()
        setNeedsDisplay()
        setNeedsLayout()
    }

    // MARK: - The mark

    /// Draws `mark` after the name: faded in or out when `animated` and on
    /// screen, at once otherwise.
    public func setMark(_ mark: PersonRelationMark, animated: Bool) {
        guard mark != self.mark else { return }
        self.mark = mark
        generation += 1
        let seen = animated && window != nil
        if mark.isFriends {
            if !holdsGlyph {
                holdsGlyph = true
                glyphDidMove()
            }
            glyphView.isHidden = name.isEmpty
            guard seen else {
                glyphView.layer.removeAllAnimations()
                glyphView.alpha = 1
                return
            }
            UIView.animate(
                withDuration: Self.fadeDuration, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]
            ) { self.glyphView.alpha = 1 }
        } else {
            guard holdsGlyph else { return }
            guard seen else {
                glyphView.layer.removeAllAnimations()
                releaseGlyph()
                return
            }
            let generation = generation
            UIView.animate(
                withDuration: Self.fadeDuration, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]
            ) {
                self.glyphView.alpha = 0
            } completion: { [weak self] _ in
                guard let self, self.generation == generation else { return }
                self.releaseGlyph()
            }
        }
    }

    private func releaseGlyph() {
        glyphView.alpha = 0
        glyphView.isHidden = true
        holdsGlyph = false
        glyphDidMove()
    }

    /// The name's room changed: the host lays the label out again.
    private func glyphDidMove() {
        textDidChange()
        superview?.setNeedsLayout()
    }

    /// The glyph at the name's font in the name's ink, made once per font
    /// and ink, with the symbol's baseline offset kept apart.
    ///
    /// A bitmap in the resolved ink, set as a plain layer's contents in the
    /// label's sibling (`glyphHost`), so nothing re-inks it: no tint, no
    /// vibrancy. The ink is resolved for the label's appearance and
    /// contrast; a new `textColor` or trait draws it again.
    private var glyph: UIImage? {
        guard let font else { return nil }
        let ink = resolvedInk
        if font != glyphFont || ink != glyphInk {
            glyphFont = font
            glyphInk = ink
            let symbol = AppSymbol.friends.image(role: .mark, UIImage.SymbolConfiguration(font: font, scale: Self.symbolScale))
            glyphBaselineOffset = symbol?.baselineOffsetFromBottom
            cachedGlyph = symbol.map { symbol in
                let format = UIGraphicsImageRendererFormat.preferred()
                format.scale = max(traitCollection.displayScale, 1)
                format.opaque = false
                return UIGraphicsImageRenderer(size: symbol.size, format: format).image { _ in
                    symbol.withTintColor(ink, renderingMode: .alwaysOriginal).draw(at: .zero)
                }
            }
        }
        return cachedGlyph
    }

    /// The glyph's ink: the name's, resolved for the label's traits, at
    /// `markOpacity` of its own alpha.
    private var resolvedInk: UIColor {
        let name = (textColor ?? .label).resolvedColor(with: traitCollection)
        return name.withAlphaComponent(name.cgColor.alpha * Self.markOpacity)
    }

    /// The symbol's baseline offset, which its bitmap does not carry.
    private var glyphBaselineOffset: CGFloat?

    /// The gap after the name, at this text size.
    private var scaledGap: CGFloat {
        UIFontMetrics.default.scaledValue(for: Self.gap, compatibleWith: traitCollection)
    }

    /// What the glyph and its gap take from the line while it is held.
    private var reserve: CGFloat {
        guard holdsGlyph, let glyph else { return 0 }
        return ceil(scaledGap + glyph.size.width)
    }

    // MARK: - Layout

    override public func textRect(forBounds bounds: CGRect, limitedToNumberOfLines numberOfLines: Int) -> CGRect {
        let reserve = reserve
        guard reserve > 0 else { return super.textRect(forBounds: bounds, limitedToNumberOfLines: numberOfLines) }
        var inner = bounds
        inner.size.width = max(0, bounds.width - reserve)
        var rect = super.textRect(forBounds: inner, limitedToNumberOfLines: numberOfLines)
        rect.size.width += reserve
        return rect
    }

    override public func drawText(in rect: CGRect) {
        guard reserve > 0, let layout = markLayout(in: rect) else {
            super.drawText(in: rect)
            return
        }
        guard suffixLength > 0, let drawn = attributedText else {
            super.drawText(in: layout.text)
            return
        }
        // The name truncated in its own room, then the suffix whole after
        // the glyph.
        let whole = drawn.length
        let name = NSMutableAttributedString(attributedString: drawn.attributedSubstring(from: NSRange(location: 0, length: whole - suffixLength)))
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        name.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: name.length))
        name.draw(with: layout.text, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
        if let suffixRect = layout.suffix {
            drawn.attributedSubstring(from: NSRange(location: whole - suffixLength, length: suffixLength))
                .draw(with: suffixRect, options: [.usesLineFragmentOrigin], context: nil)
        }
    }

    // MARK: - The glyph's host, beside the label

    override public func willMove(toSuperview newSuperview: UIView?) {
        super.willMove(toSuperview: newSuperview)
        if newSuperview == nil { glyphHost.removeFromSuperview() }
    }

    override public func didMoveToSuperview() {
        super.didMoveToSuperview()
        guard let superview else { return }
        superview.insertSubview(glyphHost, aboveSubview: self)
        placeHost()
    }

    override public var center: CGPoint {
        didSet { placeHost() }
    }

    override public var bounds: CGRect {
        didSet { placeHost() }
    }

    override public var frame: CGRect {
        didSet { placeHost() }
    }

    override public var alpha: CGFloat {
        didSet { glyphHost.alpha = alpha }
    }

    override public var isHidden: Bool {
        didSet { glyphHost.isHidden = isHidden }
    }

    /// Lays the host over the label, in the superview's space.
    private func placeHost() {
        guard glyphHost.superview != nil, glyphHost.superview === superview else { return }
        glyphHost.bounds = CGRect(origin: .zero, size: bounds.size)
        glyphHost.center = center
        glyphHost.transform = transform
    }

    override public func layoutSubviews() {
        super.layoutSubviews()
        placeHost()
        guard holdsGlyph, let layout = markLayout(in: bounds) else {
            glyphView.isHidden = true
            return
        }
        if let glyph, glyphView.layer.contents as AnyObject? !== glyph.cgImage {
            glyphView.layer.contents = glyph.cgImage
            glyphView.layer.contentsScale = glyph.scale
        }
        glyphView.isHidden = name.isEmpty
        glyphView.frame = layout.glyph
    }

    /// Where the name, the glyph and a suffix are drawn in `rect`.
    private struct MarkLayout {
        var text: CGRect
        var glyph: CGRect
        var suffix: CGRect?
    }

    private func markLayout(in rect: CGRect) -> MarkLayout? {
        guard let glyph, let font, rect.width > 0 else { return nil }
        let gap = scaledGap
        let available = max(0, rect.width - reserve)
        let rightToLeft = effectiveUserInterfaceLayoutDirection == .rightToLeft
        if numberOfLines != 1 { return wrappedLayout(in: rect, glyph: glyph, gap: gap, available: available, rightToLeft: rightToLeft) }

        let line = super.textRect(forBounds: CGRect(x: 0, y: 0, width: CGFloat.greatestFiniteMagnitude, height: rect.height), limitedToNumberOfLines: 1)
        let suffixWidth = suffixLength > 0 ? ceil((suffix as NSString).size(withAttributes: [.font: font]).width) : 0
        let nameNatural = suffixLength > 0 ? ceil((name as NSString).size(withAttributes: [.font: font]).width) : ceil(line.width)
        let nameWidth = min(nameNatural, max(0, available - suffixWidth))
        let block = nameWidth + reserve + suffixWidth
        let originX: CGFloat = switch resolvedAlignment(rightToLeft: rightToLeft) {
        case .right: rect.maxX - block
        case .center: rect.minX + (rect.width - block) / 2
        default: rect.minX
        }
        let lineHeight = ceil(line.height)
        let top = rect.minY + ((rect.height - lineHeight) / 2).rounded(.down)
        let glyphFrame = glyphRect(glyph, baseline: top + font.ascender, font: font)
        var layout: MarkLayout
        if rightToLeft {
            let glyphX = originX + suffixWidth
            layout = MarkLayout(
                text: CGRect(x: glyphX + reserve, y: top, width: nameWidth, height: lineHeight),
                glyph: glyphFrame.offsetBy(dx: glyphX, dy: 0),
                suffix: suffixWidth > 0 ? CGRect(x: originX, y: top, width: suffixWidth, height: lineHeight) : nil
            )
        } else {
            let glyphX = originX + nameWidth + gap
            layout = MarkLayout(
                text: CGRect(x: originX, y: top, width: nameWidth, height: lineHeight),
                glyph: glyphFrame.offsetBy(dx: glyphX, dy: 0),
                suffix: suffixWidth > 0 ? CGRect(x: originX + nameWidth + reserve, y: top, width: suffixWidth, height: lineHeight) : nil
            )
        }
        if suffixLength == 0 { layout.text.size.height = rect.height; layout.text.origin.y = rect.minY }
        return layout
    }

    /// Several lines: the text wraps short of the glyph's room, and the
    /// glyph follows the last line's end.
    private func wrappedLayout(in rect: CGRect, glyph: UIImage, gap: CGFloat, available: CGFloat, rightToLeft: Bool) -> MarkLayout? {
        guard let font else { return nil }
        let storage = NSTextStorage(attributedString: attributedText ?? NSAttributedString())
        // ⚠️ A TRUNCATING PARAGRAPH IS ONE LINE in TextKit: the label's own
        // style (`.byTruncatingTail`) would lay the name out on a single
        // line. It wraps; the container truncates its last line.
        let wrapping = NSMutableParagraphStyle()
        wrapping.lineBreakMode = .byWordWrapping
        storage.addAttribute(.paragraphStyle, value: wrapping, range: NSRange(location: 0, length: storage.length))
        let manager = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: available, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        container.maximumNumberOfLines = numberOfLines
        container.lineBreakMode = lineBreakMode
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        manager.ensureLayout(for: container)
        var last = CGRect.zero
        manager.enumerateLineFragments(forGlyphRange: manager.glyphRange(for: container)) { _, used, _, _, _ in
            last = used
        }
        let total = ceil(manager.usedRect(for: container).height)
        let top = rect.minY + ((rect.height - total) / 2).rounded(.down)
        let textX = rightToLeft ? rect.minX + reserve : rect.minX
        let text = CGRect(x: textX, y: rect.minY, width: available, height: rect.height)
        let frame = glyphRect(glyph, baseline: top + last.minY + font.ascender, font: font)
        let glyphX = rightToLeft
            ? textX + available - last.width - gap - glyph.size.width
            : textX + last.maxX + gap
        return MarkLayout(text: text, glyph: frame.offsetBy(dx: glyphX, dy: 0), suffix: nil)
    }

    /// The glyph's frame at x 0, standing on `baseline`, dropped by
    /// `opticalDrop`.
    private func glyphRect(_ glyph: UIImage, baseline: CGFloat, font: UIFont) -> CGRect {
        let size = glyph.size
        let y: CGFloat = if let below = glyphBaselineOffset {
            baseline - (size.height - below)
        } else {
            baseline - font.capHeight / 2 - size.height / 2
        }
        let scale = max(traitCollection.displayScale, 1)
        let drop = (font.pointSize * Self.opticalDrop * scale).rounded() / scale
        return CGRect(x: 0, y: y + drop, width: size.width, height: size.height)
    }

    private func resolvedAlignment(rightToLeft: Bool) -> NSTextAlignment {
        switch textAlignment {
        case .natural, .justified: rightToLeft ? .right : .left
        default: textAlignment
        }
    }

    #if DEBUG
    /// Whether the glyph shows (or is fading). Tests.
    public var debugShowsGlyph: Bool { holdsGlyph && !glyphView.isHidden }
    /// The glyph's opacity now. Tests.
    public var debugGlyphAlpha: CGFloat { glyphView.alpha }
    /// Whether the glyph is fading in or out. Tests.
    public var debugIsFading: Bool { !(glyphView.layer.animationKeys() ?? []).isEmpty }
    /// The glyph's frame in the label, `.null` when none. Tests.
    public var debugGlyphFrame: CGRect {
        layoutIfNeeded()
        return holdsGlyph && !glyphView.isHidden ? glyphView.frame : .null
    }
    /// The glyph's image. Tests.
    public var debugGlyphImage: UIImage? { glyph }
    /// The glyph's baseline offset from its bottom. Tests.
    public var debugGlyphBaselineOffset: CGFloat? {
        _ = glyph
        return glyphBaselineOffset
    }
    /// The glyph's ink, resolved for the label's traits. Tests.
    public var debugGlyphInk: UIColor { resolvedInk }
    /// The bitmap the glyph shows now, as the last layout set it. Tests.
    public var debugShownGlyph: CGImage? {
        guard let contents = glyphView.layer.contents else { return nil }
        guard CFGetTypeID(contents as CFTypeRef) == CGImage.typeID else { return nil }
        // swiftlint:disable:next force_cast — the type id was checked just above
        return (contents as! CGImage)
    }
    /// The rect the name is drawn in. Tests.
    public var debugNameRect: CGRect {
        guard reserve > 0, let layout = markLayout(in: bounds) else {
            return super.textRect(forBounds: bounds, limitedToNumberOfLines: numberOfLines)
        }
        return layout.text
    }
    /// Whether the name is cut short by its ellipsis. Tests.
    public var debugNameIsTruncated: Bool {
        guard let font else { return false }
        let natural = (name as NSString).size(withAttributes: [.font: font]).width
        let room = reserve > 0 ? (markLayout(in: bounds)?.text.width ?? bounds.width) : bounds.width
        return natural > room + 0.5
    }
    #endif
}
