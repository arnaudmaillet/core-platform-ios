import DesignSystem
import EmoteKit
import Testing
import UIKit
@testable import ThreadKit

/// #2913 (the owner, 2026-12-13): ONE LOOK, the conversation's, on every
/// host — a conversation, the comments sheet, the media page and the text
/// page — and a row that holds still from rest to focus to a draft to
/// several lines: the placeholder at the text's start, the gallery and emote
/// capsule in place, the send inside the field. And the quick composer's
/// accessory row folding into a bubble from the second line.
@MainActor
struct ComposerOneLookTests {
    enum Host: String, CaseIterable, CustomTestStringConvertible {
        case conversation, commentsSheet, mediaPage, textPage
        var testDescription: String { rawValue }
        /// The ground the host declares: only the media page stands over a
        /// moving picture.
        var ground: ComposerConfiguration.Ground { self == .mediaPage ? .media : .page }
    }

    /// A host's composer, on a window, the way the host builds it.
    @MainActor final class Stage {
        let window: UIWindow
        let bar: CommentsInputBar
        let composer: QuickComposer?

        init(window: UIWindow, bar: CommentsInputBar, composer: QuickComposer?) {
            self.window = window
            self.bar = bar
            self.composer = composer
        }

        func layout() {
            window.layoutIfNeeded()
            composer?.debugHost?.layoutIfNeeded()
            bar.layoutIfNeeded()
        }

        func tearDown() {
            bar.debugTextView.resignFirstResponder()
            composer?.dismiss()
            composer?.debugKeysDidHide()
            window.isHidden = true
        }
    }

    private static let library = ComposerAttachmentSource(
        id: "test.library", symbol: "photo", accessibilityLabel: "Photo Library"
    ) {}

    private static func stage(_ host: Host, width: CGFloat = 402) -> Stage {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: width, height: 874))
        let screen = UIViewController()
        window.rootViewController = screen
        window.makeKeyAndVisible()
        switch host {
        case .conversation, .commentsSheet:
            let bar = CommentsInputBar()
            if host == .conversation {
                bar.configuration = .conversation(voice: .message, attachments: [library])
                bar.defaultPlaceholder = "Message…"
            } else {
                bar.configuration = .commentsSheet
            }
            bar.onVoiceHold = { _ in }
            bar.translatesAutoresizingMaskIntoConstraints = false
            screen.view.addSubview(bar)
            NSLayoutConstraint.activate([
                bar.leadingAnchor.constraint(equalTo: screen.view.leadingAnchor, constant: Spacing.lg),
                bar.trailingAnchor.constraint(equalTo: screen.view.trailingAnchor, constant: -Spacing.lg),
                bar.bottomAnchor.constraint(equalTo: screen.view.bottomAnchor, constant: -40),
            ])
            let stage = Stage(window: window, bar: bar, composer: nil)
            stage.layout()
            return stage
        case .mediaPage, .textPage:
            let composer = QuickComposer(followsSystemKeyboard: false)
            if host == .textPage {
                composer.accessory = .rail
                composer.standsOverMedia = false
            }
            composer.bar.configuration.voice = .comment
            composer.bar.onVoiceHold = { _ in }
            composer.setEmotes(["noto:1f525", "noto:1f44f", "noto:1f60a"].compactMap { EmoteCatalog.shared.emote(id: $0) })
            composer.present(for: "p1", commentCount: 2, in: window)
            composer.debugKeys(up: true)
            let stage = Stage(window: window, bar: composer.bar, composer: composer)
            stage.layout()
            return stage
        }
    }

    /// What must not move, in the window's space: the avatar, the own
    /// bubble, the field's trailing end and its foot.
    @MainActor private struct Still {
        let avatar: CGRect
        let ownBubble: CGRect
        let fieldEnd: CGFloat
        let fieldFoot: CGFloat
        let attachments: [CGRect]

        @MainActor init(_ bar: CommentsInputBar, in window: UIWindow) {
            avatar = bar.convert(bar.debugAvatarFrame, to: window)
            ownBubble = bar.convert(bar.debugOwnBubbleFrame, to: window)
            let field = bar.convert(bar.field.frame, to: window)
            fieldEnd = field.maxX
            fieldFoot = field.maxY
            attachments = bar.debugAttachmentButtons.map { $0.convert($0.bounds, to: window) }
        }

        func matches(_ other: Still) -> Bool {
            func near(_ lhs: CGRect, _ rhs: CGRect) -> Bool {
                abs(lhs.minX - rhs.minX) < 0.5 && abs(lhs.minY - rhs.minY) < 0.5 && abs(lhs.width - rhs.width) < 0.5
                    && abs(lhs.height - rhs.height) < 0.5
            }
            return near(avatar, other.avatar) && near(ownBubble, other.ownBubble)
                && abs(fieldEnd - other.fieldEnd) < 0.5 && abs(fieldFoot - other.fieldFoot) < 0.5
                && attachments.count == other.attachments.count && zip(attachments, other.attachments).allSatisfy(near)
        }
    }

    // MARK: - One look

    /// Every host wears the one look (`Material.tray` and the tray are gone):
    /// the field interactive glass with no fill of its own, the avatar in
    /// its glass bubble and leading the row, the look its ground asks
    /// (#3008: dark over media, the device's on a page), the same metrics —
    /// the field's line, the avatar, the own bubble.
    @Test(arguments: Host.allCases)
    func everyHostWearsTheOneLook(host: Host) {
        let stage = Self.stage(host)
        defer { stage.tearDown() }
        let bar = stage.bar
        #expect(bar.debugLook == CommentsInputBar.debugOneLook(on: host.ground), "\(host): \(bar.debugLook)")
        let side = CommentsInputBar.Metrics.controlSize
        #expect(bar.debugShowsInputRow && bar.showsAvatar && bar.avatarBubble.alpha == 1, "\(host): no avatar")
        #expect(abs(bar.debugAvatarFrame.width - side) < 0.5 && abs(bar.debugAvatarFrame.minX) < 0.5,
                "\(host): the avatar does not lead the row: \(bar.debugAvatarFrame)")
        #expect(abs(bar.field.frame.height - side) < 0.5, "\(host): the field's line is \(bar.field.frame.height)")
        #expect(abs(bar.debugOwnBubbleFrame.width - side) < 0.5)
        #expect(abs(bar.debugOwnBubbleFrame.maxX - bar.bounds.maxX) < 0.5, "\(host): the emote capsule does not end the row")
        #expect(bar.debugOwnBubbleSymbol == CommentsInputBar.emoteSymbol)
        #expect(bar.textView.keyboardAppearance == (host == .mediaPage ? .dark : .default))
    }

    /// Over media the one look is tinted: the ground is the host's
    /// declaration (`ComposerConfiguration.Ground`), the tint the composer's
    /// (`glassTint(for:)`) — black in the dark look the composer wears there
    /// (#3008) — on the field, the avatar, the emote capsule and the
    /// accessory row's capsules alike. On a page, no tint.
    @Test(arguments: Host.allCases)
    func theGroundIsDeclaredAndOnlyTintsTheGlass(host: Host) throws {
        let stage = Self.stage(host)
        defer { stage.tearDown() }
        let bar = stage.bar
        let ground = host.ground
        #expect(bar.configuration.ground == ground, "\(host) declares \(bar.configuration.ground)")
        let field = try #require(bar.field.effect as? UIGlassEffect)
        #expect((field.tintColor == nil) == (ground == .page), "\(host): \(String(describing: field.tintColor))")
        #expect(bar.debugLook == CommentsInputBar.debugOneLook(on: ground), "\(host): \(bar.debugLook)")
        // The words' ink is the app's one contract, by that ground (#3136).
        let words = bar.placeholderLabel.attributedText
        let ink = words?.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor
        #expect(ink == PlaceholderInk.color(on: ground), "\(host): the placeholder's ink")
        // The hint wears the same one, fainter by its view's opacity: glass
        // drops a fainter ink's alpha.
        let hint = bar.voiceHintView
        let worn = ink?.resolvedColor(with: bar.traitCollection)
        #expect(hint.words.textColor?.resolvedColor(with: bar.traitCollection) == worn, "\(host): the hint's words")
        #expect(hint.glyph.tintColor?.resolvedColor(with: bar.traitCollection) == worn, "\(host): the hint's microphone")
        #expect(abs(hint.alpha - PlaceholderInk.hintOpacity) < 0.001, "\(host): the hint is not a step fainter")
        guard ground == .media, let tint = CommentsInputBar.glassTint(for: .media) else {
            #expect(CommentsInputBar.glassTint(for: .page) == nil)
            return
        }
        var white: CGFloat = 0, alpha: CGFloat = 0
        tint.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark)).getWhite(&white, alpha: &alpha)
        #expect(white < 0.01 && abs(alpha - CommentsInputBar.mediaGlassTintAlpha) < 0.001, "dark look: \(white) \(alpha)")
        tint.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light)).getWhite(&white, alpha: &alpha)
        #expect(white > 0.99 && abs(alpha - CommentsInputBar.mediaGlassTintAlpha) < 0.001, "light look: \(white) \(alpha)")
        let composer = try #require(stage.composer)
        let rail = composer.debugAccessoryRow.rail
        let traits = bar.traitCollection
        #expect((rail.effect as? UIGlassEffect)?.tintColor?.resolvedColor(with: traits) == tint.resolvedColor(with: traits),
                "the rail's glass is not the field's")
        func effectTint(_ view: UIVisualEffectView) -> UIColor? {
            (view.effect as? UIGlassEffect)?.tintColor?.resolvedColor(with: traits)
        }
        #expect(effectTint(composer.debugAccessoryRow.viewCommentsGlass) == tint.resolvedColor(with: traits),
                "View comments' glass is not the field's")
        #expect(effectTint(bar.ownBubbleGlass) == tint.resolvedColor(with: traits),
                "the emote capsule's glass is not the field's")
        // The send's arrow white: with the words' stronger ink, one of the two
        // that the tint alone left under 3:1 over a white frame.
        let face = try #require(CommentsInputBar.sendImage(on: .media)?.cgImage)
        #expect(Self.isWhite(face, atFraction: 0.5, 0.5), "the media send's arrow is not white")
        #expect(!Self.isWhite(try #require(CommentsInputBar.sendImage(on: .page)?.cgImage), atFraction: 0.5, 0.5),
                "the page's send lost its cut-out arrow")
    }

    /// ⚠️ OVER MEDIA, THE DARK LOOK WHATEVER THE DEVICE'S THEME (#3008, the
    /// owner's iPhone in Light Mode: light bubbles between a dark photo and
    /// dark keys). The media page's whole composer — the row's glass, its
    /// placeholder, the keys, the accessory row and its folded bubble —
    /// resolves dark on a light device and on a dark one alike, and a theme
    /// switched while it is up changes nothing. The other hosts follow the
    /// device, both ways.
    @Test(arguments: Host.allCases, [UIUserInterfaceStyle.light, .dark])
    func overMediaTheComposerIsDarkWhateverTheDevicesTheme(host: Host, device: UIUserInterfaceStyle) throws {
        let stage = Self.stage(host)
        defer { stage.tearDown() }
        let bar = stage.bar
        for theme in [device, device == .light ? .dark : .light] {
            stage.window.overrideUserInterfaceStyle = theme
            stage.layout()
            let wanted: UIUserInterfaceStyle = host == .mediaPage ? .dark : theme
            let tag = "\(host) on a \(theme == .light ? "light" : "dark") device"
            #expect(bar.traitCollection.userInterfaceStyle == wanted, "\(tag): the row is \(bar.traitCollection.userInterfaceStyle.rawValue)")
            #expect(bar.textView.keyboardAppearance == (host == .mediaPage ? .dark : .default), "\(tag): the keys")
            var white: CGFloat = 0, alpha: CGFloat = 0
            PlaceholderInk.color(on: host.ground).resolvedColor(with: bar.traitCollection).getWhite(&white, alpha: &alpha)
            #expect((white > 0.5) == (wanted == .dark), "\(tag): the placeholder's ink is \(white)")
            if let tint = (bar.field.effect as? UIGlassEffect)?.tintColor {
                tint.resolvedColor(with: bar.traitCollection).getWhite(&white, alpha: &alpha)
                #expect(white < 0.01, "\(tag): the glass's tint is not black: \(white)")
            }
            guard let composer = stage.composer else { continue }
            let row = composer.debugAccessoryRow
            let parts: [(UIView, String)] = [
                (row, "the accessory row"), (row.rail, "the rail and its folded bubble"), (row.viewCommentsGlass, "View comments"),
            ]
            for (part, what) in parts {
                #expect(part.traitCollection.userInterfaceStyle == wanted, "\(tag): \(what) is \(part.traitCollection.userInterfaceStyle.rawValue)")
            }
        }
    }

    /// Whether `image`'s pixel at a fraction of its size is near white.
    private static func isWhite(_ image: CGImage, atFraction fx: CGFloat, _ fy: CGFloat) -> Bool {
        var pixel = [UInt8](repeating: 0, count: 4)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let context = CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return false }
        let width = CGFloat(image.width), height = CGFloat(image.height)
        context.draw(image, in: CGRect(x: -width * fx + 0.5, y: -height * (1 - fy) + 0.5, width: width, height: height))
        return pixel[0] > 230 && pixel[1] > 230 && pixel[2] > 230 && pixel[3] > 230
    }

    // MARK: - The row per state

    /// Rest → focus → a one-line draft → several lines, on every host:
    ///
    /// - the placeholder at the text's start, where it stays on focus; "🎙
    ///   hold for voice" at the field's end at rest only (#3014);
    /// - the gallery and emote capsule, the avatar and the field's end never
    ///   move, and the own bubble stays the emote button;
    /// - the send shows inside the field from the first character, at its
    ///   trailing end, and stays bottom-trailing as the text wraps.
    @Test(arguments: Host.allCases)
    func theRowHoldsStillFromRestToSeveralLines(host: Host) throws {
        let stage = Self.stage(host)
        defer { stage.tearDown() }
        let bar = stage.bar
        let window = stage.window

        // Rest.
        let rest = Still(bar, in: window)
        let words = bar.debugPlaceholderFrame
        #expect(bar.debugPlaceholderHint == CommentsInputBar.voiceHint, "\(host): no hint at rest where the field records")
        #expect(bar.debugPlaceholderAlignment == .natural)
        let inset = CommentsInputBar.placeholderInset(padding: bar.textView.textContainer.lineFragmentPadding)
        #expect(abs(words.minX - inset) < 0.5, "\(host): the placeholder is not at the text's start: \(words)")
        #expect(!bar.debugShowsFieldSend)
        #expect(bar.debugShowsAttachments == (host == .conversation))

        // Focus: the words stay where they were, the hint goes.
        bar.textView.inputView = UIView(frame: .zero)
        try #require(bar.textView.becomeFirstResponder(), "\(host): the field took no focus")
        stage.layout()
        #expect(bar.debugPlaceholderHint == nil, "\(host): the hint stayed on focus")
        #expect(abs(bar.debugPlaceholderFrame.minX - words.minX) < 0.5, "\(host): the placeholder moved on focus")
        #expect(abs(bar.debugPlaceholderFrame.midY - words.midY) < 0.5)
        #expect(Still(bar, in: window).matches(rest), "\(host): the row moved on focus")
        #expect(bar.debugShowsAttachments == (host == .conversation), "\(host): the gallery folded on focus")

        // One line: the send, inside the field at its end; nothing outside moves.
        bar.draftText = "So good"
        stage.layout()
        #expect(bar.debugShowsFieldSend, "\(host): no send in the field")
        let send = bar.debugFieldSend
        let content = bar.field.contentView.bounds
        #expect(send.superview === bar.field.contentView)
        #expect(abs(send.frame.maxX - content.maxX) < 0.5 && abs(send.frame.maxY - content.maxY) < 0.5,
                "\(host): the send is not at the field's trailing end: \(send.frame) in \(content)")
        #expect(bar.textView.frame.maxX <= send.frame.minX + 0.5, "\(host): the text runs under the send")
        // The disc fills the field's cap (the owner, 2026-12-13): concentric
        // with it, `sendInset` from its trailing, bottom and top edges.
        func expectDiscInTheCap(_ when: String, oneLine: Bool) throws {
            send.layoutIfNeeded()
            let drawn = try #require(send.imageView)
            let disc = drawn.convert(drawn.bounds, to: bar.field.contentView)
            let cap = bar.field.contentView.bounds
            let side = CommentsInputBar.Metrics.controlSize
            let inset = CommentsInputBar.sendInset
            let tag = "\(host), \(when): disc \(disc) in \(cap)"
            #expect(abs(disc.width - CommentsInputBar.sendDiameter) < 1.5 && abs(disc.height - disc.width) < 1, "\(tag)")
            #expect(abs(disc.midX - (cap.maxX - side / 2)) < 0.5 && abs(disc.midY - (cap.maxY - side / 2)) < 0.5,
                    "\(tag): not concentric with the cap")
            #expect(abs(cap.maxX - disc.maxX - inset) < 1 && abs(cap.maxY - disc.maxY - inset) < 1, "\(tag): not 4 pt in")
            if oneLine { #expect(abs(disc.minY - cap.minY - inset) < 1, "\(tag): not 4 pt under the top") }
            #expect(bar.textView.frame.maxX <= disc.minX + 0.5, "\(tag): the text runs under the disc")
        }
        try expectDiscInTheCap("one line", oneLine: true)
        #expect(Still(bar, in: window).matches(rest), "\(host): the row moved with a draft")
        #expect(bar.debugOwnBubbleSymbol == CommentsInputBar.emoteSymbol, "\(host): the emote entered the field or left the bubble")
        #expect(bar.debugShowsAttachments == (host == .conversation), "\(host): the gallery folded with a draft")

        // Several lines: the field grows upward, the send stays bottom-trailing.
        bar.draftText = "So good, the light\nat the end is unreal\nand I watched it twice"
        stage.layout()
        #expect(bar.field.frame.height > CommentsInputBar.Metrics.controlSize + 20, "\(host): the field did not grow")
        let grown = bar.field.contentView.bounds
        #expect(abs(send.frame.maxX - grown.maxX) < 0.5 && abs(send.frame.maxY - grown.maxY) < 0.5,
                "\(host): the send left the bottom-trailing corner: \(send.frame) in \(grown)")
        try expectDiscInTheCap("several lines", oneLine: false)
        #expect(Still(bar, in: window).matches(rest), "\(host): the row moved with the lines")
    }

    /// "🎙 hold for voice" stands at the field's TRAILING edge (#3014, the
    /// owner 2026-12-18), the words staying at its start: the owner's
    /// microphone in outline, then the hint's words, as far in from the
    /// field's end as the words are from its start, on their line. A draft
    /// brings the send into that same place and the hint goes; focus takes
    /// it away. On every host whose field records.
    @Test(arguments: Host.allCases)
    func theHintStandsAtTheFieldsTrailingEdgeBehindTheMicrophone(host: Host) throws {
        let stage = Self.stage(host)
        defer { stage.tearDown() }
        let bar = stage.bar
        #expect(ComposerVoiceHintView.symbol == .mic, "not the microphone's outline: \(ComposerVoiceHintView.symbol)")
        let content = bar.field.contentView.bounds
        let inset = CommentsInputBar.placeholderInset(padding: bar.textView.textContainer.lineFragmentPadding)
        let words = bar.debugPlaceholderFrame
        let shown = bar.debugVoiceHintShown
        try #require(shown != .none, "\(host): no hint at rest")
        #expect(bar.debugPlaceholder == bar.debugPlaceholderWords, "\(host): the hint is still in the words' line")
        let (glyph, hintWords) = bar.debugVoiceHintFrames
        let end = shown == .glyphAndWords ? hintWords.maxX : glyph.maxX
        #expect(abs(end - (content.maxX - inset)) < 1, "\(host): the hint does not end at the field's end: \(end) in \(content)")
        #expect(abs(glyph.midY - words.midY) < 1, "\(host): the microphone is off the words' line: \(glyph) vs \(words)")
        #expect(glyph.minX >= words.maxX + CommentsInputBar.voiceHintGap - 0.5, "\(host): the hint runs into the words")
        if shown == .glyphAndWords {
            #expect(abs(hintWords.minX - glyph.maxX - ComposerVoiceHintView.glyphGap) < 1, "\(host): the microphone is not 4 pt from its words")
        }
        // A draft: the send in the hint's place, the hint gone.
        bar.draftText = "Hi"
        stage.layout()
        let send = bar.debugFieldSend.frame
        #expect(bar.debugShowsFieldSend && send.maxX > end - 1 && send.minX < end, "\(host): the send is not where the hint stood: \(send) vs \(end)")
        #expect(bar.placeholderLabel.isHidden, "\(host): the hint stayed beside a draft")
        bar.draftText = ""
        stage.layout()
        #expect(!bar.placeholderLabel.isHidden && bar.debugVoiceHintShown == shown, "\(host): the hint did not come back")
        // Focus: the hint, microphone included, goes.
        bar.textView.inputView = UIView(frame: .zero)
        try #require(bar.textView.becomeFirstResponder(), "\(host): the field took no focus")
        stage.layout()
        #expect(bar.debugVoiceHintShown == .none, "\(host): the hint stayed on focus")
    }

    /// An empty field let go shows the WHOLE hint again, its words with its
    /// microphone, whatever happened while it was focused (the owner's device,
    /// 2026-12-18: after the keyboard closed only the microphone came back,
    /// for good). The keyboard lays the bar out inside its animation, over
    /// and over: the hint has to come back from as many hidden passes.
    @Test(arguments: Host.allCases)
    func anEmptyFieldLetGoShowsTheWholeHintAgain(host: Host) throws {
        // The widest iPhone: the whole hint fits every host's field at rest.
        let stage = Self.stage(host, width: 440)
        defer { stage.tearDown() }
        let bar = stage.bar
        let rest = bar.debugVoiceHintShown
        try #require(rest == .glyphAndWords, "\(host): the hint is not whole at rest: \(rest)")
        let words = bar.voiceHintView.words
        let restWidth = words.bounds.width

        bar.textView.inputView = UIView(frame: .zero)
        try #require(bar.textView.becomeFirstResponder(), "\(host): the field took no focus")
        for _ in 0..<3 {
            UIView.animate(withDuration: 0.25) {
                bar.setNeedsLayout()
                bar.layoutIfNeeded()
            }
        }
        #expect(bar.debugVoiceHintShown == .none, "\(host): the hint stayed on focus")

        UIView.animate(withDuration: 0.25) {
            _ = bar.textView.resignFirstResponder()
            bar.setNeedsLayout()
            bar.layoutIfNeeded()
        }
        stage.layout()
        #expect(bar.debugVoiceHintShown == .glyphAndWords, "\(host): the hint came back as \(bar.debugVoiceHintShown)")
        #expect(!bar.voiceHintView.isHidden && !words.isHidden, "\(host): the hint's words stayed hidden after focus")
        #expect(abs(words.bounds.width - restWidth) < 0.5, "\(host): the hint's words came back \(words.bounds.width) pt wide, not \(restWidth)")
        let inset = CommentsInputBar.placeholderInset(padding: bar.textView.textContainer.lineFragmentPadding)
        let (glyph, hintWords) = bar.debugVoiceHintFrames
        #expect(abs(hintWords.maxX - (bar.field.contentView.bounds.maxX - inset)) < 1, "\(host): the hint does not end at the field's end: \(hintWords)")
        #expect(abs(hintWords.minX - glyph.maxX - ComposerVoiceHintView.glyphGap) < 1, "\(host): the microphone is not 4 pt from its words")
    }

    /// Where room runs out the hint's words drop first, then its microphone;
    /// the placeholder's words are never cut for it. Pure, then drawn: a
    /// field shrinking from a wide host to a narrow one goes whole → the
    /// microphone alone → nothing, never back, and the microphone stays on
    /// the narrowest supported width.
    @Test func theHintsWordsDropFirstThenItsMicrophone() {
        let fit = CommentsInputBar.voiceHintFit
        let gap = CommentsInputBar.voiceHintGap
        #expect(fit(100, 110, 18, 100 + gap + 110) == .glyphAndWords)
        #expect(fit(100, 110, 18, 100 + gap + 109) == .glyph)
        #expect(fit(100, 110, 18, 100 + gap + 18) == .glyph)
        #expect(fit(100, 110, 18, 100 + gap + 17) == .none)
        #expect(fit(100, 110, 18, 0) == .none)

        func bar(width: CGFloat, conversation: Bool) -> CommentsInputBar {
            let bar = CommentsInputBar()
            if conversation {
                bar.configuration = .conversation(voice: .message, attachments: [Self.library])
                bar.defaultPlaceholder = "Message…"
            } else {
                bar.configuration = .commentsSheet
            }
            bar.onVoiceHold = { _ in }
            bar.frame = CGRect(x: 0, y: 0, width: width, height: 120)
            bar.layoutIfNeeded()
            return bar
        }
        let order: [ComposerVoiceHintView.Shown] = [.glyphAndWords, .glyph, .none]
        var seen: [ComposerVoiceHintView.Shown] = []
        for width in stride(from: CGFloat(440), through: 140, by: -10) {
            let bar = bar(width: width, conversation: false)
            let shown = bar.debugVoiceHintShown
            if let last = seen.last {
                #expect(order.firstIndex(of: shown)! >= order.firstIndex(of: last)!, "\(width) pt: \(shown) after \(last)")
            }
            seen.append(shown)
            #expect(bar.debugPlaceholderWords == "Add a comment…", "the words dropped before the hint")
            if shown != .none {
                let label = bar.placeholderLabel
                #expect(label.frame.width >= label.intrinsicContentSize.width - 0.5, "\(width) pt: the words were cut for the hint")
            }
        }
        #expect(seen.first == .glyphAndWords && seen.contains(.glyph) && seen.last == ComposerVoiceHintView.Shown.none, "\(seen)")
        // The narrowest supported iPhone (375 pt), a conversation's field
        // beside its gallery and emote capsule: the microphone at least.
        #expect(bar(width: 375 - 2 * Spacing.lg, conversation: true).debugVoiceHintShown != .none)
    }

    /// The placeholder's words and hint, per axis: the hint follows the
    /// host's words where the field records at rest, never a guest's or a
    /// reply's.
    @Test func thePlaceholderResolvesItsWordsAndHint() {
        let resolve = CommentsInputBar.placeholder
        #expect(resolve(false, nil, "Message…", nil, true) == ("Message…", CommentsInputBar.voiceHint))
        #expect(resolve(false, nil, "Message…", nil, false) == ("Message…", nil))
        #expect(resolve(false, nil, nil, "Ava", true) == ("Comment as Ava", CommentsInputBar.voiceHint))
        #expect(resolve(false, nil, nil, nil, true) == ("Add a comment…", CommentsInputBar.voiceHint))
        #expect(resolve(false, "Kenji", nil, nil, true) == ("Reply to Kenji…", nil))
        #expect(resolve(true, nil, nil, nil, true) == ("Sign up to comment", nil))
    }

    // MARK: - The fold rule

    /// Folds on the draft's second line and stays folded for that draft —
    /// deleting back to one line, even back and forth at the break, never
    /// unfolds it — until the field is emptied (a send empties it).
    @Test func theRowFoldsOnLineTwoAndStaysFoldedUntilEmpty() {
        var fold = ComposerAccessoryFold()
        #expect(fold.shape == .row)
        fold.draftChanged(lines: 1)
        #expect(fold.shape == .row, "one line folded the row")
        fold.draftChanged(lines: 2)
        #expect(fold.shape == .bubble, "the second line did not fold it")
        var shapes: [ComposerAccessoryFold.Shape] = []
        for lines in [1, 2, 1, 2, 1, 3, 1] {
            fold.draftChanged(lines: lines)
            shapes.append(fold.shape)
        }
        #expect(shapes.allSatisfy { $0 == .bubble }, "it blinked at the line break: \(shapes)")
        fold.draftChanged(lines: 0)
        #expect(fold.shape == .row && !fold.isFolded, "an emptied field kept it folded")
        fold.draftChanged(lines: 1)
        #expect(fold.shape == .row)
        fold.draftChanged(lines: 4)
        fold.reset()
        #expect(fold.shape == .row && !fold.isFolded, "a send kept it folded")
    }

    /// A tap on the bubble brings the row back while the field holds one
    /// line; a reaction, a tap elsewhere or a typed character folds it back
    /// and the field grows back. No bubble, no peek.
    @Test func theBubblePeeksUntilAReactionATapOrACharacter() {
        var fold = ComposerAccessoryFold()
        fold.tapBubble()
        #expect(fold.shape == .row && !fold.holdsFieldOnOneLine, "a peek with nothing folded")
        fold.draftChanged(lines: 3)
        fold.tapBubble()
        #expect(fold.shape == .row && fold.holdsFieldOnOneLine)
        fold.foldBack()
        #expect(fold.shape == .bubble && !fold.holdsFieldOnOneLine, "a reaction or a tap elsewhere left it out")
        fold.tapBubble()
        fold.draftChanged(lines: 3)
        #expect(fold.shape == .bubble && !fold.holdsFieldOnOneLine, "a typed character left it out")
        fold.tapBubble()
        fold.draftChanged(lines: 0)
        #expect(fold.shape == .row && !fold.isFolded && !fold.holdsFieldOnOneLine)
    }

    /// The fold drawn (the media page): from the second line the rail
    /// shrinks into ONE bubble at the row's end — over the emote capsule —
    /// and "View comments" folds with it; deleting back to one line keeps
    /// it; emptied, the row is back.
    @Test func theRailFoldsIntoABubbleOverTheEmoteCapsule() throws {
        let stage = Self.stage(.mediaPage)
        defer { stage.tearDown() }
        let composer = try #require(stage.composer)
        let host = try #require(composer.debugHost)
        let row = composer.debugAccessoryRow
        let bar = stage.bar
        let open = row.rail.frame
        let side = CommentsInputBar.Metrics.controlSize

        bar.draftText = "One line"
        stage.layout()
        #expect(composer.debugFold.shape == .row)
        #expect(row.rail.frame == open)

        bar.draftText = "One line\nand a second"
        stage.layout()
        #expect(composer.debugFold.shape == .bubble)
        let bubble = row.convert(row.rail.frame, to: host)
        let own = bar.convert(bar.debugOwnBubbleFrame, to: host)
        #expect(abs(bubble.width - side) < 0.5 && abs(bubble.height - side) < 0.5, "not one bubble: \(bubble)")
        #expect(abs(bubble.midX - own.midX) < 0.5 && bubble.maxY < own.minY, "the bubble is not over the emote capsule: \(bubble) vs \(own)")
        #expect(row.viewComments.alpha < 0.01 && !row.viewComments.isUserInteractionEnabled, "View comments stayed")
        #expect(row.rail.face.alpha == 1 && row.rail.strip.alpha == 0 && !row.rail.bubbleButton.isHidden)

        // The bubble stays put while the field grows, and a deletion back
        // to one line keeps it folded.
        bar.draftText = "One line\nand a second\nand a third"
        stage.layout()
        #expect(row.convert(row.rail.frame, to: host) == bubble, "the bubble moved with the lines")
        bar.draftText = "One line"
        stage.layout()
        #expect(composer.debugFold.shape == .bubble, "a deletion to one line unfolded it")

        bar.draftText = ""
        stage.layout()
        #expect(composer.debugFold.shape == .row && row.rail.frame == open && row.viewComments.alpha == 1)
    }

    /// A tap on the bubble: the rail back in its one-line place — the same
    /// frame — and the field down to one line, its last line in view; a
    /// reaction, a touch on the row or a typed character folds it back, the
    /// field grown back.
    @Test func aTapOnTheBubbleBringsTheRailBackOverAOneLineField() throws {
        let stage = Self.stage(.textPage)
        defer { stage.tearDown() }
        let composer = try #require(stage.composer)
        let row = composer.debugAccessoryRow
        let bar = stage.bar
        let open = row.rail.frame
        let side = CommentsInputBar.Metrics.controlSize
        var reactions = 0
        composer.onReact = { _, _ in reactions += 1 }
        let long = "So good, the light\nat the end is unreal\nand I watched it\ntwice"

        func fold(_ draft: String) {
            bar.draftText = draft
            stage.layout()
        }
        fold(long)
        let grown = bar.field.frame.height
        try #require(composer.debugFold.shape == .bubble && grown > side + 20)

        for way in ["reaction", "touch", "character"] {
            composer.debugTapBubble()
            stage.layout()
            #expect(composer.debugFold.isPeeking, "\(way): no peek")
            #expect(row.rail.frame == open, "\(way): the rail is not in its one-line place: \(row.rail.frame)")
            #expect(bar.holdsOneLine && abs(bar.field.frame.height - side) < 0.5, "\(way): the field kept its lines")
            let text = bar.textView
            #expect(text.isScrollEnabled && text.contentOffset.y > 0, "\(way): the field does not show its last line")
            #expect(text.layer.mask is HeldLineMask, "\(way): the line above the last shows in the held field")
            #expect(bar.draftText == long, "\(way): the draft lost words")
            switch way {
            case "reaction": row.rail.strip.debugTap(0)
            case "touch": composer.debugTouchInBar()
            default: fold(long + "!")
            }
            stage.layout()
            #expect(composer.debugFold.shape == .bubble, "\(way): it did not fold back")
            #expect(!bar.holdsOneLine && bar.field.frame.height > side + 20, "\(way): the field did not grow back")
            #expect(bar.textView.layer.mask == nil, "\(way): the held fade stayed on the grown field")
        }
        #expect(reactions == 1)
    }

    // MARK: - The row's touches (the owner on the device, 2026-12-13)

    /// ⚠️ A TAP ON THE FOLDED BUBBLE CLOSED THE COMPOSER (the owner's
    /// recording, the text page, a draft of four lines): a field of several
    /// lines makes the bar claim its whole band — the room over the emote
    /// capsule, where the bubble stands, included — and the bar lay over the
    /// row, so the bubble's touch went to the bar and rose to the host, which
    /// closes. Every part of the row answers its own touch in every state, on
    /// both hosts, and nothing the composer holds closes it.
    @Test(arguments: [Host.mediaPage, .textPage])
    func theRowsPartsKeepTheirTouchesInEveryState(host: Host) throws {
        let stage = Self.stage(host)
        defer { stage.tearDown() }
        let composer = try #require(stage.composer)
        let surface = try #require(composer.debugHost)
        let row = composer.debugAccessoryRow
        let bar = stage.bar
        func centre(_ view: UIView) -> CGPoint {
            let frame = view.convert(view.bounds, to: surface)
            return CGPoint(x: frame.midX, y: frame.midY)
        }
        func expectTheRowAnswers(at point: CGPoint, _ what: String) {
            let hit = composer.debugHitTest(point)
            #expect(hit?.isDescendant(of: row) == true, "\(host): \(what) went to \(String(describing: hit))")
        }

        // One line: View comments and the rail.
        bar.draftText = "So good"
        stage.layout()
        if host == .mediaPage { expectTheRowAnswers(at: centre(row.viewComments), "View comments") }
        expectTheRowAnswers(at: centre(row.rail), "the rail")

        // Folded over a long draft: the bubble — over the bar's band.
        bar.draftText = "So good, the light\nat the end is unreal\nand I watched it\ntwice, three times"
        stage.layout()
        try #require(composer.debugFold.shape == .bubble)
        let bubble = centre(row.rail.bubbleButton)
        #expect(bar.point(inside: bar.convert(bubble, from: surface), with: nil),
                "guard: the bar no longer claims the bubble's place, the case the owner filmed")
        #expect(composer.debugHitTest(bubble) === row.rail.bubbleButton, "\(host): the bubble lost its touch")

        // Peeking: the rail and View comments again, the field on one line.
        composer.debugTapBubble()
        stage.layout()
        try #require(composer.debugFold.isPeeking)
        if host == .mediaPage { expectTheRowAnswers(at: centre(row.viewComments), "View comments, peeking") }
        expectTheRowAnswers(at: centre(row.rail), "the rail, peeking")
        #expect(composer.isPresented)
    }

    /// Only a touch on the host itself closes: one on the bar or the row
    /// that no control kept rises to the host and must not.
    @Test func onlyATouchOutsideTheComposerCloses() {
        let host = QuickComposerHost()
        let bar = CommentsInputBar()
        host.addSubview(bar)
        #expect(QuickComposerHost.closes(touchedView: host, host: host))
        #expect(!QuickComposerHost.closes(touchedView: bar, host: host))
        #expect(!QuickComposerHost.closes(touchedView: bar.field, host: host))
    }

    // MARK: - True circles (the owner on the device, 2026-12-13)

    /// Every one-item glass of the row is built as the folded ⚡ bubble the
    /// owner approved: a glass effect view (`CapsuleGlassView`, capsule
    /// corners) on a SQUARE frame, its control inside, interactive — never a
    /// glass button configuration with an effect of its own (its background
    /// kept a 5.95 pt corner) nor a clip (it shaved the glass and cut its
    /// press: "un container dans un container"). View comments the same, a
    /// capsule. The conversation's two items: one capsule two sides wide. On
    /// every host, both looks, over media (tinted) and on pages.
    @Test(arguments: Host.allCases, [UIUserInterfaceStyle.light, .dark])
    func everyGlassItemIsBuiltAsTheApprovedBubble(host: Host, look: UIUserInterfaceStyle) throws {
        let stage = Self.stage(host)
        defer { stage.tearDown() }
        stage.window.overrideUserInterfaceStyle = look
        stage.layout()
        let bar = stage.bar
        let side = CommentsInputBar.Metrics.controlSize
        func expectGlass(_ glass: UIVisualEffectView, square: Bool, _ what: String) {
            let tag = "\(host) \(look.rawValue): \(what)"
            #expect(glass is CapsuleGlassView, "\(tag) is not the bubble's capsule glass")
            #expect((glass.effect as? UIGlassEffect)?.isInteractive == true, "\(tag) wears no interactive glass")
            #expect(abs(glass.bounds.height - side) < 0.5, "\(tag): \(glass.bounds)")
            if square { #expect(abs(glass.bounds.width - glass.bounds.height) < 0.5, "\(tag) is not square: \(glass.bounds)") }
            #expect(!glass.clipsToBounds, "\(tag) is clipped: its press would be cut")
        }
        func expectControlInside(_ control: UIButton, _ glass: UIView, _ what: String) {
            #expect(control.isDescendant(of: glass), "\(host): \(what) is not inside its glass")
            #expect(control.configuration?.background.visualEffect == nil, "\(host): \(what) draws a glass of its own")
            #expect(abs(control.bounds.width - glass.bounds.width) < 0.5 && abs(control.bounds.height - glass.bounds.height) < 0.5)
        }
        if host == .conversation {
            // Two items, one capsule two sides wide (`SnapGlassColumn`); the
            // own bubble's glass gives way to it.
            let column = try #require(bar.debugAttachmentColumn)
            #expect(column.debugShapes.map(\.size) == [CGSize(width: 2 * side, height: side)], "\(column.debugShapes)")
            #expect(bar.ownBubbleGlass.effect == nil, "two glasses under the own bubble")
        } else {
            expectGlass(bar.ownBubbleGlass, square: true, "the emote capsule")
            expectControlInside(bar.debugRowActionButton, bar.ownBubbleGlass, "the emote button")
        }
        guard let composer = stage.composer else { return }
        let row = composer.debugAccessoryRow
        if host == .mediaPage {
            expectGlass(row.viewCommentsGlass, square: false, "View comments")
            expectControlInside(row.viewComments, row.viewCommentsGlass, "View comments")
        }
        #expect(row.rail is CapsuleGlassView)
        bar.draftText = "So good, the light\nat the end is unreal\nand I watched it twice"
        stage.layout()
        try #require(composer.debugFold.shape == .bubble)
        #expect(abs(row.rail.bounds.width - row.rail.bounds.height) < 0.5, "the folded bubble is not square")
        expectGlass(bar.ownBubbleGlass, square: true, "the emote capsule under the bubble")
    }

    /// The press swells the glass past its bounds: nothing between a glass
    /// of the row and the bar — or the composer's host — clips it.
    @Test(arguments: Host.allCases)
    func noAncestorClipsTheGlassPress(host: Host) throws {
        let stage = Self.stage(host)
        defer { stage.tearDown() }
        let bar = stage.bar
        func clippers(from view: UIView, upTo top: UIView) -> [String] {
            var found: [String] = []
            var current = view.superview
            while let ancestor = current, ancestor !== top.superview {
                if ancestor.clipsToBounds { found.append(String(describing: type(of: ancestor))) }
                current = ancestor.superview
            }
            return found
        }
        var glasses: [(UIView, UIView, String)] = [
            (bar.ownBubbleGlass, bar, "the emote capsule"), (bar.avatarBubble, bar, "the avatar"),
        ]
        #expect(!bar.ownBubbleGlass.clipsToBounds && !bar.avatarBubble.clipsToBounds)
        if let composer = stage.composer, let surface = composer.debugHost {
            let row = composer.debugAccessoryRow
            glasses.append((row.viewCommentsGlass, surface, "View comments"))
            glasses.append((bar, surface, "the bar"))
        }
        for (glass, top, what) in glasses {
            #expect(clippers(from: glass, upTo: top).isEmpty, "\(host): \(what) is clipped by \(clippers(from: glass, upTo: top))")
        }
    }
}
