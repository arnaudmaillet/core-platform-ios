import CoreModels
import DesignSystem
import UIKit

/// THE LINE UNDER AN AUTHOR'S NAME (#3035, #3036): who they are to the
/// viewer — the friends glyph and "Friends", "Follows you" or "@handle"
/// (`AuthorContextLine`, the one mapping) — and, in a list row's band, the
/// post's age after it.
///
/// ```
///   👥 Friends            Follows you · 3d          @rita.moreno · 5h
/// ```
///
/// One view for every host — the media page's author line, the lists'
/// author band and the app's person pill (`PersonPill`, #3041) — so the
/// line is drawn one way:
/// - **The glyph** is the friends mark (`AppSymbol.friends` as a mark),
///   drawn from the line's own font, in its ink, before the words.
/// - **The age is never cut**: the words give way first and truncate at
///   their tail ("@a.very.long.han… · 2h") — or, for a host that hands the
///   width it has (`wholeWordsWidth`, the media page, #3157), they are drawn
///   whole or not at all: the age alone.
/// - **A change is a cross-fade, never a cut** (#2419's rule, 0.2 s): the
///   line on show fades out where it stands while the new one fades in —
///   the relation landing late (@handle → "Follows you"), or a follow back
///   ("Follows you" → "Friends"). Off screen, or `animated: false`, the new
///   line is drawn at once.
/// - **Not an element of its own**: its host speaks the name and the line
///   as one (`AuthorContextLine.spokenIdentity`).
public final class AuthorContextLineView: UIView {
    /// The fade of a line changing on screen: the friends mark's (#2419).
    public static let fadeDuration: TimeInterval = FriendsNameLabel.fadeDuration
    /// The gap between the glyph and the words, at the default text size.
    public static let glyphGap: CGFloat = FriendsNameLabel.gap

    /// The relation's line drawn now.
    public private(set) var line: AuthorContextLine = .handle
    /// The author's handle, without its "@".
    public private(set) var handle = ""
    /// The age after the words, or nil for none (the media page's line).
    public private(set) var age: String?

    /// The words' and the age's font. Set a scaled font: the line follows
    /// Dynamic Type, its glyph with it.
    public var font: UIFont! {
        get { wordsLabel.font }
        set {
            wordsLabel.font = newValue
            ageLabel.font = newValue
            glyphFont = nil
            setNeedsLayout()
        }
    }

    /// The ink of the words, the glyph and the age.
    public var textColor: UIColor! {
        get { wordsLabel.textColor }
        set {
            wordsLabel.textColor = newValue
            ageLabel.textColor = newValue
            glyphView.tintColor = newValue
        }
    }

    /// The width the line has, for a host whose words are whole or absent
    /// (#3157): what does not fit in it leaves the age alone ("5h"), never
    /// "@tom.… · 5h". Nil, the words are cut at their tail. VoiceOver says
    /// them either way (`spokenIdentity`).
    public var wholeWordsWidth: CGFloat? {
        didSet {
            guard wholeWordsWidth != oldValue, drawnText != drawn(line) else { return }
            render()
        }
    }

    /// The largest text size the line follows (a host's ceiling).
    public var maximumTextSize: UIContentSizeCategory? {
        didSet {
            wordsLabel.maximumContentSizeCategory = maximumTextSize
            ageLabel.maximumContentSizeCategory = maximumTextSize
        }
    }

    private let stack = UIStackView()
    private let glyphView = UIImageView()
    private let wordsLabel = UILabel()
    private let ageLabel = UILabel()
    /// The font the glyph was drawn from.
    private var glyphFont: UIFont?
    /// Which fade a completion belongs to.
    private var generation = 0
    /// The lines fading out, each a still of the line it was.
    private var ghosts: [UIView] = []

    override public init(frame: CGRect) {
        super.init(frame: frame)
        isAccessibilityElement = false
        glyphView.isAccessibilityElement = false
        glyphView.contentMode = .center
        glyphView.setContentCompressionResistancePriority(.required, for: .horizontal)
        glyphView.setContentHuggingPriority(.required, for: .horizontal)
        for label in [wordsLabel, ageLabel] {
            label.adjustsFontForContentSizeCategory = true
            label.isAccessibilityElement = false
            label.numberOfLines = 1
        }
        wordsLabel.lineBreakMode = .byTruncatingTail
        // ⚠️ THE AGE OUTRANKS THE WORDS: a long handle gives way, the age
        // never does.
        wordsLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        ageLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        ageLabel.setContentHuggingPriority(.required, for: .horizontal)
        stack.axis = .horizontal
        stack.alignment = .firstBaseline
        stack.spacing = 0
        stack.isUserInteractionEnabled = false
        for view in [glyphView, wordsLabel, ageLabel] { stack.addArrangedSubview(view) }
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        font = .appFont(forTextStyle: .footnote)
        textColor = .secondaryLabel
        render()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The line has no size of its own, its words have: their horizontal
    /// resistance is the line's, so a host ranks the line against its
    /// neighbours (the person pill's name gives way first, #3041). The age
    /// and the glyph stay required.
    override public func setContentCompressionResistancePriority(
        _ priority: UILayoutPriority, for axis: NSLayoutConstraint.Axis
    ) {
        super.setContentCompressionResistancePriority(priority, for: axis)
        if axis == .horizontal { wordsLabel.setContentCompressionResistancePriority(priority, for: axis) }
    }

    /// Draws `line` for `handle`, with `age` after it, at once — a row
    /// filled afresh, a reuse.
    public func configure(line: AuthorContextLine, handle: String, age: String?) {
        generation += 1
        self.line = line
        self.handle = handle
        self.age = age
        removeGhosts()
        stack.alpha = 1
        render()
    }

    /// Draws `line`: cross-faded when `animated` and on screen (#2419's
    /// rule), at once otherwise.
    public func setLine(_ line: AuthorContextLine, animated: Bool) {
        guard line != self.line else { return }
        let changes = drawn(line) != drawnText
        guard animated, window != nil, changes, let ghost = stillOfLine() else {
            configure(line: line, handle: handle, age: age)
            return
        }
        generation += 1
        let generation = generation
        self.line = line
        ghost.frame = stack.frame
        ghost.isUserInteractionEnabled = false
        addSubview(ghost)
        ghosts.append(ghost)
        render()
        stack.alpha = 0
        UIView.animate(
            withDuration: Self.fadeDuration, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]
        ) {
            self.stack.alpha = 1
            ghost.alpha = 0
        } completion: { [weak self] _ in
            ghost.removeFromSuperview()
            self?.ghosts.removeAll { $0 === ghost }
            guard let self, self.generation == generation else { return }
            self.stack.alpha = 1
        }
    }

    /// Swaps the age, and nothing else: the minute clock's tick, a stand-in
    /// re-dated to its row's reading.
    public func setAge(_ age: String?) {
        guard age != self.age else { return }
        self.age = age
        render()
    }

    /// The line as text, the glyph aside: "Follows you · 3d". Tests and
    /// hosts that speak it.
    public var text: String? { line.text(handle: handle, age: age) }

    /// What is drawn of it: `text`, or the age alone when the words do not
    /// fit whole (`wholeWordsWidth`).
    public private(set) var drawnText: String?

    /// `line` as it would be drawn in the width there is.
    private func drawn(_ line: AuthorContextLine) -> String? {
        fits(line) ? line.text(handle: handle, age: age) : age
    }

    /// Whether `line`'s words stand whole before the age. With no age there
    /// is nothing else to draw, so they always stand.
    private func fits(_ line: AuthorContextLine) -> Bool {
        guard let wholeWordsWidth, let font = wordsLabel.font, age?.isEmpty == false,
              let text = line.text(handle: handle, age: age)
        else { return true }
        var width = ceil((text as NSString).size(withAttributes: [.font: font]).width)
        if line.showsFriendsGlyph { width += ceil((glyph(for: font)?.size.width ?? 0) + scaledGlyphGap) }
        return width <= wholeWordsWidth
    }

    /// The name and the line as VoiceOver reads them, in one element.
    public func spokenIdentity(name: String, spokenAge: String?) -> String {
        line.spokenIdentity(name: name, handle: handle, spokenAge: spokenAge ?? age)
    }

    override public func layoutSubviews() {
        // The glyph follows the words' font: a text size changed it.
        if glyphFont != wordsLabel.font { render() }
        super.layoutSubviews()
    }

    private func render() {
        let whole = fits(line)
        let words = whole ? line.words(handle: handle) : nil
        drawnText = drawn(line)
        wordsLabel.text = words
        wordsLabel.isHidden = words == nil
        let age = age.flatMap { $0.isEmpty ? nil : $0 }
        ageLabel.text = age.map { words == nil ? $0 : AuthorContextLine.ageSeparator + $0 }
        ageLabel.isHidden = age == nil
        glyphView.isHidden = !line.showsFriendsGlyph || !whole
        renderGlyph()
        invalidateIntrinsicContentSize()
        setNeedsLayout()
    }

    /// The friends glyph at the words' font, a little smaller than its
    /// type, as after a friend's name (`FriendsNameLabel.symbolScale`).
    private func renderGlyph() {
        guard let font = wordsLabel.font else { return }
        glyphFont = font
        glyphView.image = glyph(for: font)
        stack.setCustomSpacing(scaledGlyphGap, after: glyphView)
    }

    private func glyph(for font: UIFont) -> UIImage? {
        AppSymbol.friends.image(role: .mark, UIImage.SymbolConfiguration(font: font, scale: FriendsNameLabel.symbolScale))
    }

    private var scaledGlyphGap: CGFloat {
        UIFontMetrics.default.scaledValue(for: Self.glyphGap, compatibleWith: traitCollection)
    }

    /// The line on show as a still, to fade out where it stands. Drawn from
    /// its layer: a snapshot view of a line not yet composited is blank.
    private func stillOfLine() -> UIView? {
        let bounds = stack.bounds
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        let format = UIGraphicsImageRendererFormat.preferred()
        format.opaque = false
        let image = UIGraphicsImageRenderer(bounds: bounds, format: format).image { context in
            stack.layer.render(in: context.cgContext)
        }
        return UIImageView(image: image)
    }

    private func removeGhosts() {
        for ghost in ghosts {
            ghost.layer.removeAllAnimations()
            ghost.removeFromSuperview()
        }
        ghosts = []
        stack.layer.removeAllAnimations()
    }

    #if DEBUG
    /// Whether the friends glyph is drawn. Tests.
    public var debugShowsGlyph: Bool { !glyphView.isHidden && glyphView.image != nil }
    /// Whether the words are cut by their ellipsis. Tests.
    public var debugWordsAreTruncated: Bool {
        !wordsLabel.isHidden && wordsLabel.intrinsicContentSize.width > wordsLabel.bounds.width + 0.5
    }
    /// Whether the age is cut. Tests.
    public var debugAgeIsTruncated: Bool {
        !ageLabel.isHidden && ageLabel.intrinsicContentSize.width > ageLabel.bounds.width + 0.5
    }
    /// The age as drawn (" · 2h"). Tests.
    public var debugAgeText: String? { ageLabel.isHidden ? nil : ageLabel.text }
    /// Whether a cross-fade is under way. Tests.
    public var debugIsCrossFading: Bool { !ghosts.isEmpty }
    #endif
}
