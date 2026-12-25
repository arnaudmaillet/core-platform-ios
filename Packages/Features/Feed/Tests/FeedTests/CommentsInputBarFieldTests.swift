import DesignSystem
import Symbols
import Testing
import UIKit
@testable import Feed
@testable import ThreadKit

/// The composer's FIELD, asked 2026-10-02: the send one colour on every host,
/// the row's glyphs never shaved by their containers at any text size, and a
/// field that grows and shrinks with its lines in an animation rather than a
/// jump. Since #3160 the emote button is the field's and the send the own
/// bubble's, on every host.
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

    /// ⚠️ NAMED, NOT INHERITED. The send was `.tintColor`, which resolves
    /// against the button's ancestors — grey in a conversation, coloured on
    /// the post. A host tinting its view grey leaves it the brand's tint now
    /// (#1124): a white arrow on it, filling the bubble (#3160).
    @Test func theSendIsAWhiteArrowOnTheBrandTintWhateverTheHostsTint() throws {
        for tint in [nil, UIColor.systemGray, UIColor.label] as [UIColor?] {
            let (bar, screen, window) = hostedBar(hostTint: tint)
            defer { window.isHidden = true }
            bar.draftText = "Hello"
            screen.view.layoutIfNeeded()
            #expect(bar.debugShowsSend)
            let send = try #require(bar.debugTrailingItem)
            #expect(send.style == .prominent, "the send does not fill the bubble")
            for style in [UIUserInterfaceStyle.light, .dark] {
                #expect(Self.resolved(send.tintColor, style) == Self.resolved(Palette.tint, style),
                        "send is \(String(describing: send.tintColor)) under a \(String(describing: tint)) host")
            }
            #expect(send.image == TrailingBubbleBar.arrow && send.image?.renderingMode == .alwaysOriginal)
        }
        #expect(CommentsInputBar.sendTint === Palette.tint)
    }

    // MARK: - The glyphs' ink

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

    private static func isGrey(_ pixel: (CGFloat, CGFloat, CGFloat)) -> Bool {
        abs(pixel.0 - pixel.2) < 0.1 && abs(pixel.1 - pixel.2) < 0.1
    }

    /// ⚠️ THE COLOUR IS IN THE GLYPH, whatever the image view's tint says: a
    /// tint is a channel of its own, applied apart from the image, and a swap
    /// flashed the wrong ink. The emotes and the keyboard in the field's quiet
    /// grey, the microphone in the label's ink, each following the appearance
    /// (a conversation is light or dark; a media post's composer is dark).
    @Test func eachFaceCarriesItsOwnInk() throws {
        let faces = [CommentsInputBar.emoteImage, CommentsInputBar.keyboardImage, CommentsInputBar.microphoneImage]
        for face in faces {
            let image = try #require(face)
            #expect(image.renderingMode == .alwaysOriginal)
            #expect(image.isSymbolImage, "a symbol, so the replace still runs")
            var greys: [UIUserInterfaceStyle: CGFloat] = [:]
            for style in [UIUserInterfaceStyle.light, .dark] {
                let ink = try Self.ink(of: image, style)
                try #require(!ink.isEmpty)
                #expect(ink.allSatisfy(Self.isGrey), "\(style.rawValue): drawn \(ink.prefix(3))")
                greys[style] = ink.map(\.0).reduce(0, +) / CGFloat(ink.count)
            }
            #expect((greys[.dark] ?? 0) > (greys[.light] ?? 1) + 0.3, "the ink does not follow the appearance: \(greys)")
        }
        let microphone = try Self.ink(of: #require(CommentsInputBar.microphoneImage), .light)
        let emote = try Self.ink(of: #require(CommentsInputBar.emoteImage), .light)
        #expect(microphone[0].0 + 0.2 < emote[0].0, "the microphone is as quiet as the emotes")
    }

    /// FAST: a down-then-up replace at 2.5× the system's speed (about 0.3 s at
    /// 1×, about 0.13 s filmed at this one), both ways.
    @Test func theEmoteSwapIsAFastReplace() throws {
        let (bar, _, window) = hostedBar()
        defer { window.isHidden = true }
        #expect(CommentsInputBar.fieldActionTransitionSpeed >= 2)
        for image in [CommentsInputBar.keyboardImage, CommentsInputBar.emoteImage] {
            let transition = try #require(bar.emoteButton.configuration?.symbolContentTransition)
            #expect(transition.options == .speed(CommentsInputBar.fieldActionTransitionSpeed))
            let replace = try #require(transition.contentTransition as? ReplaceSymbolEffect)
            #expect(replace == .replace.downUp)
            bar.emoteButton.sendActions(for: .primaryActionTriggered)
            #expect(bar.emoteButton.configuration?.image == image)
        }
    }

    // MARK: - The row's glyphs

    /// Every glyph of the row — the emotes and the keyboard in the field, the
    /// microphone, the send's arrow and its spinner in the own bubble, "+" —
    /// drawn WHOLE inside its container, at every text size from the smallest
    /// to the largest accessibility size. One size at all of them (a bar's
    /// rule), the large content viewer standing in for scaling.
    @Test(arguments: [
        UIContentSizeCategory.extraSmall, .large, .extraExtraExtraLarge,
        .accessibilityMedium, .accessibilityExtraExtraExtraLarge,
    ])
    func everyGlyphOfTheRowFitsItsContainer(category: UIContentSizeCategory) throws {
        let (bar, screen, window) = hostedBar(category: category)
        defer { window.isHidden = true }
        bar.configuration = .conversation(voice: .message, attachments: [
            ComposerAttachmentSource(id: "a", symbol: "photo", title: "A") {},
        ])
        // At rest: UIKit draws a changing item's glyphs smaller on their way.
        UIView.performWithoutAnimation { bar.onVoiceHold = { _ in } }
        let side = CommentsInputBar.Metrics.controlSize

        func expectWhole(_ view: UIView, in frame: CGRect, _ face: String) throws {
            screen.view.layoutIfNeeded()
            view.layoutIfNeeded()
            let tag = "\(face) @\(category.rawValue)"
            let place = view.convert(view.bounds, to: bar)
            #expect(frame.insetBy(dx: -0.5, dy: -0.5).contains(place), "\(tag): \(place) leaves \(frame)")
            #expect(abs(place.width - side) < 0.5 && abs(place.height - side) < 0.5, "\(tag): \(place.size)")
            let glyphs = Self.descendants(of: view).filter {
                !$0.isHidden && $0.alpha > 0.01 && ($0 is UIImageView || $0 is UIActivityIndicatorView)
            }
            try #require(!glyphs.isEmpty, "\(tag): nothing drawn")
            for glyph in glyphs {
                let drawn = glyph.convert(glyph.bounds, to: view)
                #expect(view.bounds.insetBy(dx: -0.5, dy: -0.5).contains(drawn), "\(tag): \(drawn) clipped")
                if let image = (glyph as? UIImageView)?.image {
                    #expect(drawn.width >= image.size.width - 0.5 && drawn.height >= image.size.height - 0.5,
                            "\(tag): \(image.size) squeezed into \(drawn.size)")
                }
            }
        }

        screen.view.layoutIfNeeded()
        let field = bar.field.frame
        for button in [bar.emoteButton, bar.attachButton] {
            #expect(button.showsLargeContentViewer)
            // The buttons read the default size: a spinner sizes itself by it
            // (63pt at XXXL on iOS 26).
            #expect(button.traitCollection.preferredContentSizeCategory <= .large)
        }
        try expectWhole(bar.emoteButton, in: field, "emotes")
        try expectWhole(bar.attachButton, in: bar.leadingBubble.frame, "plus")
        #expect(bar.leadingBubble.frame.maxX < field.minX && bar.debugOwnBubbleFrame.minX > field.maxX)
        try expectWhole(bar.bubbleBar, in: bar.debugOwnBubbleFrame, "microphone")
        UIView.performWithoutAnimation { bar.draftText = "Hello" }
        try expectWhole(bar.bubbleBar, in: bar.debugOwnBubbleFrame, "send")
        UIView.performWithoutAnimation { bar.isSending = true }
        #expect(bar.debugTrailingItem?.customView != nil, "no spinner")
        try expectWhole(bar.bubbleBar, in: bar.debugOwnBubbleFrame, "spinner")
        bar.isSending = false
        bar.emoteButton.configuration?.image = CommentsInputBar.keyboardImage
        try expectWhole(bar.emoteButton, in: bar.field.frame, "keyboard")
    }

    /// The narrowest screens and the largest text (#3160's table): the field is
    /// what the two bubbles leave, its text what the emote button leaves, and
    /// the placeholder is cut at its end, never over the button.
    @Test(arguments: [(440, 249), (375, 184), (320, 129)], [UIContentSizeCategory.large, .accessibilityExtraExtraExtraLarge])
    func theTextHasTheRoomTheRowLeavesIt(width: (screen: CGFloat, text: CGFloat), category: UIContentSizeCategory) {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: width.screen, height: 844))
        window.traitOverrides.preferredContentSizeCategory = category
        window.isHidden = false
        defer { window.isHidden = true }
        let bar = CommentsInputBar()
        bar.defaultPlaceholder = "Comment as somebody with a very long name"
        bar.railFace = .noSlot // on the keys, or in a conversation: no column beside it
        bar.frame = CGRect(x: 16, y: 600, width: width.screen - 32, height: 120)
        window.addSubview(bar)
        window.layoutIfNeeded()
        let text = bar.debugTextView
        #expect(abs(text.frame.width - text.textContainerInset.left - text.textContainerInset.right - width.text) < 1,
                "\(width.screen): \(text.frame.width)")
        let words = bar.debugPlaceholderFrame
        #expect(words.maxX <= bar.emoteButton.frame.minX + 0.5 && words.width < bar.placeholderLabel.intrinsicContentSize.width)
        #expect(bar.placeholderLabel.lineBreakMode == .byTruncatingTail)
        let row = [bar.debugLeadingFrame, bar.field.frame, bar.debugOwnBubbleFrame]
        #expect(row[0].maxX < row[1].minX && row[1].maxX < row[2].minX && row[2].maxX <= bar.bounds.maxX + 0.5, "\(row)")
    }

    /// What VoiceOver reads, in the row's order: who speaks or what to attach,
    /// the field, the emotes, then the microphone or the send.
    @Test func voiceOverReadsTheRowInOrder() {
        for conversation in [true, false] {
            let (bar, _, window) = hostedBar()
            defer { window.isHidden = true }
            if conversation {
                bar.configuration = .conversation(voice: .message, attachments: [
                    ComposerAttachmentSource(id: "a", symbol: "photo", title: "A") {},
                ])
                bar.defaultPlaceholder = "Message…"
            }
            bar.onVoiceHold = { _ in }
            bar.layoutIfNeeded()
            func read() -> [String] {
                let parts: [UIView] = [
                    conversation ? bar.attachButton : bar.avatarButton, bar.debugTextView, bar.emoteButton, bar.bubbleBar,
                ]
                #expect(parts.map { $0.convert($0.bounds, to: bar).minX } == parts.map { $0.convert($0.bounds, to: bar).minX }.sorted())
                #expect(parts.allSatisfy { !$0.isHidden })
                return parts.compactMap(\.accessibilityLabel) + [bar.debugTrailingLabel ?? "nothing"]
            }
            let start = conversation ? ["Add attachment", "Message…", "Emotes"] : ["Switch profile", "Add a comment…", "Emotes"]
            #expect(read() == start + [conversation ? "Record voice message" : "Record voice comment"])
            bar.draftText = "Hi"
            #expect(read() == start + [conversation ? "Send message" : "Send comment"])
        }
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
