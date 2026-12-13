import DesignSystem
import Symbols
import Testing
import UIKit
@testable import Feed
@testable import ThreadKit

/// The composer's FIELD, asked 2026-10-02: the send arrow one blue on every
/// host, the trailing glyphs never shaved by their containers at any text
/// size, a 44pt target around the field's send, and a field that grows and
/// shrinks with its lines in an animation rather than a jump. Since #2913
/// the send is the field's (iMessage's) and the own bubble the emote button
/// in every state, on every host.
@MainActor
struct CommentsInputBarFieldTests {
    /// A bar on a real window's root view — the field's growth animates only
    /// in a window, and runs its layout in the nearest controller's view.
    private func hostedBar(
        category: UIContentSizeCategory = .large,
        hostTint: UIColor? = nil
    ) -> (CommentsInputBar, UIViewController, UIWindow) {
        let screen = UIViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.traitOverrides.preferredContentSizeCategory = category
        window.rootViewController = screen
        window.isHidden = false
        if let hostTint { screen.view.tintColor = hostTint }
        let bar = CommentsInputBar()
        bar.translatesAutoresizingMaskIntoConstraints = false
        screen.view.addSubview(bar)
        NSLayoutConstraint.activate([
            bar.leadingAnchor.constraint(equalTo: screen.view.leadingAnchor, constant: 16),
            bar.trailingAnchor.constraint(equalTo: screen.view.trailingAnchor, constant: -12),
            bar.bottomAnchor.constraint(equalTo: screen.view.bottomAnchor, constant: -40),
        ])
        screen.view.layoutIfNeeded()
        return (bar, screen, window)
    }

    private static func descendants(of view: UIView) -> [UIView] {
        view.subviews + view.subviews.flatMap { descendants(of: $0) }
    }

    private static func removeAllAnimations(in view: UIView) {
        view.layer.removeAllAnimations()
        for subview in view.subviews { removeAllAnimations(in: subview) }
    }

    private static func isAnimated(_ view: UIView) -> Bool {
        !(view.layer.animationKeys() ?? []).isEmpty
    }

    private static func resolved(_ color: UIColor?, _ style: UIUserInterfaceStyle) -> UIColor? {
        color?.resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
    }

    // MARK: - Send tint

    /// ⚠️ NAMED, NOT INHERITED. The arrow was `.tintColor`, which resolves
    /// against the button's ancestors — grey in a conversation, coloured on
    /// the post. A host tinting its view grey leaves it the brand's tint now
    /// (#1124).
    @Test func theSendArrowIsTheBrandTintWhateverTheHostsTint() throws {
        for tint in [nil, UIColor.systemGray, UIColor.label] as [UIColor?] {
            let (bar, _, window) = hostedBar(hostTint: tint)
            defer { window.isHidden = true }
            bar.draftText = "Hello"
            #expect(bar.debugShowsFieldSend)
            #expect(bar.debugOwnBubbleSymbol == CommentsInputBar.emoteSymbol, "the bubble left the emote")
            let action = bar.debugFieldSend
            let color = action.configuration?.baseForegroundColor
            for style in [UIUserInterfaceStyle.light, .dark] {
                #expect(Self.resolved(color, style) == Self.resolved(Palette.tint, style),
                        "send is \(String(describing: color)) under a \(String(describing: tint)) host")
            }
            // What the glyph is DRAWN in — `.tintColor` as a configuration
            // colour resolves to the tint on its own and only turns grey here,
            // against the button's ancestors.
            action.layoutIfNeeded()
            let drawn = try #require(action.imageView)
            #expect(drawn.tintColor.resolvedColor(with: action.traitCollection)
                == Palette.tint.resolvedColor(with: action.traitCollection),
                    "drawn in \(String(describing: drawn.tintColor)) under a \(String(describing: tint)) host")
            // The emote face stays the row's quiet ink.
            bar.draftText = ""
            #expect(bar.debugRowActionButton.configuration?.baseForegroundColor == .secondaryLabel)
        }
        #expect(CommentsInputBar.sendTint === Palette.tint)
    }

    // MARK: - The emote ↔ send swap

    /// The painted pixels of `image` drawn under `style`: (r, g, b) of every
    /// pixel at least half opaque, un-premultiplied, 0…1.
    private static func ink(of image: UIImage, _ style: UIUserInterfaceStyle) throws -> [(CGFloat, CGFloat, CGFloat)] {
        let traits = UITraitCollection(traitsFrom: [
            UITraitCollection(userInterfaceStyle: style), UITraitCollection(displayScale: 2),
        ])
        let format = UIGraphicsImageRendererFormat(for: traits)
        format.opaque = false
        var drawn: UIImage?
        traits.performAsCurrent {
            drawn = UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
                image.draw(at: .zero)
            }
        }
        let cg = try #require(drawn?.cgImage)
        let width = cg.width, height = cg.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        try bytes.withUnsafeMutableBytes { buffer in
            let context = try #require(CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        var pixels: [(CGFloat, CGFloat, CGFloat)] = []
        for index in stride(from: 0, to: bytes.count, by: 4) where bytes[index + 3] > 127 {
            let alpha = CGFloat(bytes[index + 3])
            pixels.append((CGFloat(bytes[index]) / alpha, CGFloat(bytes[index + 1]) / alpha,
                           CGFloat(bytes[index + 2]) / alpha))
        }
        return pixels
    }

    /// The brand's tangerine (#1124), light #C76300 or dark #FFAD66: a
    /// strong red channel well above the blue.
    /// A pixel of the app's tint, in either appearance — measured against
    /// `Palette.tint` itself, so the test follows the palette (#1169).
    ///
    /// Compared by HUE (each colour over its brightest channel): the owner's
    /// send glyph (#2693) rasterises its edges in darker shades of the same
    /// ink, which a brightness-exact match read as another colour. The hue is
    /// what tells the tint from the grey, which is what this guards.
    private static func isTint(_ pixel: (CGFloat, CGFloat, CGFloat)) -> Bool {
        func hue(_ c: (CGFloat, CGFloat, CGFloat)) -> (CGFloat, CGFloat, CGFloat) {
            let top = max(c.0, c.1, c.2, 0.001)
            return (c.0 / top, c.1 / top, c.2 / top)
        }
        let drawn = hue(pixel)
        return [UIUserInterfaceStyle.light, .dark].contains { style in
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            Palette.tint.resolvedColor(with: UITraitCollection(userInterfaceStyle: style)).getRed(&r, green: &g, blue: &b, alpha: &a)
            let tint = hue((r, g, b))
            return abs(drawn.0 - tint.0) < 0.12 && abs(drawn.1 - tint.1) < 0.12 && abs(drawn.2 - tint.2) < 0.12
        }
    }

    private static func isGrey(_ pixel: (CGFloat, CGFloat, CGFloat)) -> Bool {
        abs(pixel.0 - pixel.2) < 0.1 && abs(pixel.1 - pixel.2) < 0.1
    }

    /// ⚠️ THE COLOUR IS IN THE GLYPH. The emote face is grey and the arrow
    /// blue whatever the image view's tint says, so the replace can never
    /// show one glyph in the other's colour: the tint was a channel of its
    /// own, applied apart from the image, and the swap flashed the wrong ink.
    /// The grey still follows the appearance (a conversation is light or
    /// dark; a media post's composer is dark).
    @Test func eachFaceCarriesItsOwnInk() throws {
        let send = try #require(CommentsInputBar.sendImage)
        let emote = try #require(CommentsInputBar.ownBubbleImage(panelUp: false))
        for image in [send, emote] {
            #expect(image.renderingMode == .alwaysOriginal)
            #expect(image.isSymbolImage, "a symbol, so the replace still runs")
        }
        var greys: [UIUserInterfaceStyle: CGFloat] = [:]
        for style in [UIUserInterfaceStyle.light, .dark] {
            let sendInk = try Self.ink(of: send, style)
            try #require(!sendInk.isEmpty)
            #expect(sendInk.allSatisfy(Self.isTint), "\(style.rawValue): send drawn \(sendInk.filter { !Self.isTint($0) }.prefix(5)) of \(sendInk.count)")
            let emoteInk = try Self.ink(of: emote, style)
            try #require(!emoteInk.isEmpty)
            #expect(emoteInk.allSatisfy(Self.isGrey), "\(style.rawValue): emote face drawn \(emoteInk.prefix(3))")
            greys[style] = emoteInk.map(\.0).reduce(0, +) / CGFloat(emoteInk.count)
        }
        #expect((greys[.dark] ?? 0) > (greys[.light] ?? 1) + 0.3,
                "the emote face's grey resolves per appearance: \(greys)")
    }

    /// FAST: a down-then-up replace at 2.5× the system's speed (about 0.3 s at
    /// 1×, about 0.13 s filmed at this one), whatever the draft — the bubble
    /// is the emote button in every state (#2913).
    @Test func theSwapIsAFastReplace() throws {
        let (bar, _, window) = hostedBar()
        defer { window.isHidden = true }
        #expect(CommentsInputBar.fieldActionTransitionSpeed >= 2)
        for draft in ["", "Hello", ""] {
            bar.draftText = draft
            let transition = try #require(bar.debugRowActionButton.configuration?.symbolContentTransition)
            #expect(transition.options == .speed(CommentsInputBar.fieldActionTransitionSpeed))
            let replace = try #require(transition.contentTransition as? ReplaceSymbolEffect)
            #expect(replace == .replace.downUp)
        }
    }

    /// Glyph and ink land in ONE update, at once: right after a keystroke the
    /// field's send already shows the arrow in the brand's colour, and the
    /// own bubble the emote face in grey whatever the draft (#2913) — no
    /// later layout pass (which a line break runs inside the growth spring)
    /// owes either.
    @Test func glyphAndInkChangeInTheSameUpdate() throws {
        let (bar, _, window) = hostedBar()
        defer { window.isHidden = true }
        let bubble = bar.debugRowActionButton
        let send = bar.debugFieldSend
        func drawnInk(_ button: UIButton) throws -> [(CGFloat, CGFloat, CGFloat)] {
            let drawn = try #require(button.imageView)
            return try Self.ink(of: #require(drawn.image), bar.traitCollection.userInterfaceStyle)
        }
        #expect(try drawnInk(bubble).allSatisfy(Self.isGrey))
        for draft in ["H", "Hello\nworld", "", "Hi"] {
            bar.draftText = draft
            let sends = !draft.isEmpty
            #expect(bar.debugOwnBubbleSymbol == CommentsInputBar.emoteSymbol, "\(draft.debugDescription): the bubble changed")
            let emote = try drawnInk(bubble)
            try #require(!emote.isEmpty)
            #expect(emote.allSatisfy(Self.isGrey), "\(draft.debugDescription): the bubble drawn \(emote.prefix(3))")
            #expect(bubble.configuration?.baseForegroundColor == CommentsInputBar.restingTint)
            #expect(bar.debugShowsFieldSend == sends)
            guard sends else { continue }
            let arrow = try drawnInk(send)
            try #require(!arrow.isEmpty)
            #expect(arrow.allSatisfy(Self.isTint), "\(draft.debugDescription): the send drawn \(arrow.prefix(3))")
            // The spinner's ink agrees with the face.
            #expect(send.configuration?.baseForegroundColor == CommentsInputBar.sendTint)
        }
    }

    // MARK: - Trailing glyphs

    /// Every face of the row's trailing buttons — the field's send and its
    /// spinner, the own bubble's emote and keyboard faces — drawn WHOLE
    /// inside its button, the send inside the field and the own bubble
    /// outside it, at every text size from the smallest to the largest
    /// accessibility size.
    @Test(arguments: [
        UIContentSizeCategory.extraSmall, .large, .extraExtraExtraLarge,
        .accessibilityMedium, .accessibilityExtraExtraExtraLarge,
    ])
    func everyTrailingGlyphFitsItsContainer(category: UIContentSizeCategory) throws {
        let (bar, screen, window) = hostedBar(category: category)
        defer { window.isHidden = true }
        let field = try #require(SnapActionColumnLayoutTests.fieldView(in: bar))
        let bubble = bar.debugRowActionButton
        let toggle = bar.debugFieldSend

        func expectWhole(_ button: UIButton, _ face: String) throws {
            screen.view.layoutIfNeeded()
            button.layoutIfNeeded()
            let inField = button.convert(button.bounds, to: field.contentView)
            if button === toggle {
                #expect(field.contentView.bounds.insetBy(dx: -0.5, dy: -0.5).contains(inField),
                        "\(face) @\(category.rawValue): the button \(inField) leaves the field \(field.bounds)")
            } else {
                #expect(inField.minX >= field.contentView.bounds.maxX - 0.5,
                        "\(face) @\(category.rawValue): the own bubble \(inField) overlaps the field \(field.bounds)")
            }
            let glyphs = Self.descendants(of: button).filter {
                !$0.isHidden && $0.alpha > 0.01 && ($0 is UIImageView || $0 is UIActivityIndicatorView)
            }
            try #require(!glyphs.isEmpty, "\(face) @\(category.rawValue): nothing drawn")
            for glyph in glyphs {
                let frame = glyph.convert(glyph.bounds, to: button)
                #expect(button.bounds.insetBy(dx: -0.5, dy: -0.5).contains(frame),
                        "\(face) @\(category.rawValue): \(frame) clipped by its \(button.bounds.size) button")
                if let image = (glyph as? UIImageView)?.image {
                    #expect(frame.width >= image.size.width - 0.5 && frame.height >= image.size.height - 0.5,
                            "\(face) @\(category.rawValue): \(image.size) squeezed into \(frame.size)")
                }
            }
        }

        try expectWhole(bubble, "emote face")
        // The field's send shows with a draft; the bubble stays the emote.
        bar.draftText = "Hello"
        try expectWhole(toggle, "send")
        try expectWhole(bubble, "emote face beside a draft")

        bar.isSending = true
        try expectWhole(toggle, "spinner")
        bar.isSending = false

        // The emote panel's face: the keyboard glyph, its widest.
        bubble.configuration?.image = CommentsInputBar.ownBubbleImage(panelUp: true)
        try expectWhole(bubble, "keyboard face")
    }

    /// The glyphs hold one size at every text size (a bar's rule), the large
    /// content viewer standing in for scaling.
    @Test func theTrailingGlyphsDoNotScaleWithTheText() throws {
        func widths(_ category: UIContentSizeCategory) throws -> [CGFloat] {
            let (bar, screen, window) = hostedBar(category: category)
            defer { window.isHidden = true }
            bar.draftText = "Hello"
            let action = bar.debugRowActionButton
            let toggle = bar.debugFieldSend
            screen.view.layoutIfNeeded()
            #expect(toggle.showsLargeContentViewer && action.showsLargeContentViewer)
            // The spinner too: it sizes itself by the button's text size
            // (63pt at XXXL on iOS 26), so the buttons read the default one.
            for button in [toggle, action] {
                #expect(button.traitCollection.preferredContentSizeCategory <= .large,
                        "\(category.rawValue): the button reads \(button.traitCollection.preferredContentSizeCategory.rawValue)")
            }
            return [toggle, action].compactMap { button in
                button.layoutIfNeeded()
                return Self.descendants(of: button).compactMap { $0 as? UIImageView }
                    .first { $0.image != nil }?.image?.size.width
            }
        }
        let small = try widths(.large)
        let huge = try widths(.accessibilityExtraExtraExtraLarge)
        #expect(small.count == 2)
        #expect(small == huge, "the glyphs scaled with the text: \(small) → \(huge)")
    }

    /// The field's send answers to a 44pt target around what it draws,
    /// however narrow the glyph's own frame — never over the own bubble
    /// beside the field.
    @Test func theSendAnswersToA44ptTarget() throws {
        let (bar, _, window) = hostedBar()
        defer { window.isHidden = true }
        let field = try #require(SnapActionColumnLayoutTests.fieldView(in: bar))
        bar.draftText = "Hello"
        bar.layoutIfNeeded()
        let toggle = bar.debugFieldSend
        let reach = CommentsInputBar.Metrics.minimumHitSide / 2 - 0.5
        let frame = toggle.convert(toggle.bounds, to: bar)
        let points = [
            CGPoint(x: frame.midX, y: frame.midY - reach),
            CGPoint(x: frame.midX, y: frame.midY + reach),
            CGPoint(x: frame.midX + max(frame.width / 2 - 0.5, reach), y: frame.midY),
        ]
        for point in points {
            #expect(bar.hitTest(point, with: nil) === toggle, "the send missed at \(point) (frame \(frame))")
        }
        // Well outside it, the field's own touches are untouched; the own
        // bubble keeps its own.
        let text = CGPoint(x: field.frame.minX + 40, y: field.frame.midY)
        #expect(bar.hitTest(text, with: nil) !== toggle)
        let bubble = bar.debugOwnBubbleFrame
        #expect(bar.hitTest(CGPoint(x: bubble.midX, y: bubble.midY), with: nil) !== toggle)
    }

    // MARK: - Growth

    /// ⚠️ A LINE BREAK ANIMATES. The field's new height lands in a spring
    /// with its host's layout — the bar growing, the column standing still
    /// in the window — and so does the way back down. Model frames are final
    /// at once (the hosts and their tests read them), the motion is the
    /// layers'.
    @Test func aLineBreakGrowsTheFieldInASpringAndShrinksItBack() throws {
        let (bar, screen, window) = hostedBar()
        defer { window.isHidden = true }
        // The conversation's column (the slot alone), which three lines
        // outgrow — so the bar's own height moves too.
        bar.showsStake = false
        screen.view.layoutIfNeeded()
        let field = try #require(SnapActionColumnLayoutTests.fieldView(in: bar))
        let rail = bar.debugRailButton
        bar.draftText = "One line"
        screen.view.layoutIfNeeded()
        Self.removeAllAnimations(in: window)
        let oneLine = field.bounds.height
        let railAtRest = rail.convert(rail.bounds, to: window)

        bar.draftText = "One line\nTwo\nThree"
        #expect(field.bounds.height > oneLine + 20, "guard: the draft grew the field")
        let grow = try #require(field.layer.animationKeys()?.compactMap { field.layer.animation(forKey: $0) }.first)
        #expect(grow is CASpringAnimation, "the growth is not a spring: \(grow)")
        #expect(Self.isAnimated(bar), "the bar's own height jumped")
        let railNow = rail.convert(rail.bounds, to: window)
        #expect(abs(railNow.minY - railAtRest.minY) < 0.5 && abs(railNow.minX - railAtRest.minX) < 0.5,
                "the column moved with the field: \(railNow) vs \(railAtRest)")

        Self.removeAllAnimations(in: window)
        bar.draftText = ""
        #expect(abs(field.bounds.height - oneLine) < 0.5)
        #expect(Self.isAnimated(field), "the field snapped back down")
    }

    /// ⚠️ A DRAFT SET BEFORE THE FIRST LAYOUT SIZES IN THAT LAYOUT — in no
    /// window at all. The height used to be measured off the text view, which
    /// has no width on the bar's first pass (it lays out inside the field's
    /// content view, after the bar), so it stayed one line until something
    /// else laid the bar out again — seen off a window on iOS 27 and in a
    /// window on the iOS 26.2 host (CI). Measured at the field's width now.
    @Test func aDraftSetBeforeTheFirstLayoutSizesInThatLayout() throws {
        let bar = CommentsInputBar()
        bar.draftText = "One\nTwo\nThree"
        let host = UIView(frame: CGRect(x: 0, y: 0, width: 390, height: 600))
        host.addSubview(bar)
        bar.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            bar.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            bar.bottomAnchor.constraint(equalTo: host.bottomAnchor),
        ])
        host.layoutIfNeeded()
        let field = try #require(SnapActionColumnLayoutTests.fieldView(in: bar))
        #expect(field.bounds.height > CommentsInputBar.Metrics.controlSize + 20,
                "three lines, one line tall: \(field.bounds.height)")
    }

    /// A draft set before the bar is on screen (a prefill, a restored draft)
    /// takes its height in the first layout on screen, at once: there is
    /// nothing to watch grow.
    @Test func aDraftSetOffscreenTakesItsHeightWithoutAnAnimation() throws {
        let bar = CommentsInputBar()
        bar.draftText = "One\nTwo\nThree"
        let screen = UIViewController()
        bar.translatesAutoresizingMaskIntoConstraints = false
        screen.view.addSubview(bar)
        NSLayoutConstraint.activate([
            bar.leadingAnchor.constraint(equalTo: screen.view.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: screen.view.trailingAnchor),
            bar.bottomAnchor.constraint(equalTo: screen.view.bottomAnchor),
        ])
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        defer { window.isHidden = true }
        window.rootViewController = screen
        window.isHidden = false
        screen.view.layoutIfNeeded()
        let field = try #require(SnapActionColumnLayoutTests.fieldView(in: bar))
        #expect(field.bounds.height > CommentsInputBar.Metrics.controlSize + 20)
        #expect(!Self.isAnimated(field))
    }
}
