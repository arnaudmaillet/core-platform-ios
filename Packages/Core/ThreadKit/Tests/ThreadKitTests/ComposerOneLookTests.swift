import DesignSystem
import EmoteKit
import Testing
import UIKit
@testable import ThreadKit

/// #2913 (the owner, 2026-12-13): ONE LOOK, the conversation's, on every
/// host — a conversation, the comments sheet, the media page and the text
/// page — and a row that holds still from rest to focus to a draft to
/// several lines: the placeholder at the text's start, both bubbles and the
/// emote button in place (#3160). A quick comment over a post is written in
/// the block at once: its own tests are `ComposerBlockTests`.
@MainActor
struct ComposerOneLookTests {
    enum Host: String, CaseIterable, CustomTestStringConvertible {
        case conversation, commentsSheet, mediaPage, textPage
        /// Those with a row at rest: a quick comment has none.
        static let rows: [Host] = [.conversation, .commentsSheet]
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

    static let library = ComposerAttachmentSource(id: "test.library", symbol: "photo", title: "Photo Library") {}
    static let camera = ComposerAttachmentSource(id: "test.camera", symbol: "camera", title: "Camera") {}

    static func stage(_ host: Host, width: CGFloat = 402) -> Stage {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: width, height: 874))
        let screen = UIViewController()
        window.rootViewController = screen
        window.makeKeyAndVisible()
        switch host {
        case .conversation, .commentsSheet:
            let bar = CommentsInputBar()
            if host == .conversation {
                bar.configuration = .conversation(voice: .message, attachments: [library, camera])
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
                composer.standsOverMedia = false
            }
            composer.bar.configuration.voice = .comment
            composer.bar.onVoiceHold = { _ in }
            composer.setEmotes(["noto:1f525", "noto:1f44f", "noto:1f60a"].compactMap { EmoteCatalog.shared.emote(id: $0) })
            composer.present(for: "p1", in: window)
            composer.debugKeys(up: true)
            let stage = Stage(window: window, bar: composer.bar, composer: composer)
            stage.layout()
            return stage
        }
    }

    /// What must not move, in the window's space: the two bubbles, the emote
    /// button, the field's ends and its foot.
    @MainActor private struct Still {
        let leading: CGRect
        let ownBubble: CGRect
        let emote: CGRect
        let fieldStart: CGFloat
        let fieldEnd: CGFloat
        let fieldFoot: CGFloat

        @MainActor init(_ bar: CommentsInputBar, in window: UIWindow) {
            leading = bar.convert(bar.debugLeadingFrame, to: window)
            emote = bar.emoteButton.convert(bar.emoteButton.bounds, to: window)
            ownBubble = bar.convert(bar.debugOwnBubbleFrame, to: window)
            let field = bar.convert(bar.field.frame, to: window)
            fieldStart = field.minX
            fieldEnd = field.maxX
            fieldFoot = field.maxY
        }

        func matches(_ other: Still) -> Bool {
            func near(_ lhs: CGRect, _ rhs: CGRect) -> Bool {
                abs(lhs.minX - rhs.minX) < 0.5 && abs(lhs.minY - rhs.minY) < 0.5 && abs(lhs.width - rhs.width) < 0.5
                    && abs(lhs.height - rhs.height) < 0.5
            }
            return near(leading, other.leading) && near(ownBubble, other.ownBubble) && near(emote, other.emote)
                && abs(fieldStart - other.fieldStart) < 0.5 && abs(fieldEnd - other.fieldEnd) < 0.5
                && abs(fieldFoot - other.fieldFoot) < 0.5
        }
    }

    // MARK: - One look

    /// Every host wears the one look (`Material.tray` and the tray are gone):
    /// the field interactive glass with no fill of its own, a glass bubble
    /// leading the row, the look its ground asks (#3008: dark over media, the
    /// device's on a page), the same metrics — the field's line, its bubbles.
    @Test(arguments: Host.rows)
    func everyHostWearsTheOneLook(host: Host) {
        let stage = Self.stage(host)
        defer { stage.tearDown() }
        let bar = stage.bar
        #expect(bar.debugLook == CommentsInputBar.debugOneLook(on: host.ground), "\(host): \(bar.debugLook)")
        let side = CommentsInputBar.Metrics.controlSize
        #expect(bar.debugShowsInputRow && bar.leadingBubble.alpha == 1, "\(host): no leading bubble")
        #expect(abs(bar.debugLeadingFrame.width - side) < 0.5 && abs(bar.debugLeadingFrame.minX) < 0.5,
                "\(host): the bubble does not lead the row: \(bar.debugLeadingFrame)")
        #expect(abs(bar.field.frame.width - (bar.bounds.width - 2 * (side + Spacing.sm))) < 0.5, "\(host): \(bar.field.frame)")
        #expect(abs(bar.field.frame.height - side) < 0.5, "\(host): the field's line is \(bar.field.frame.height)")
        #expect(abs(bar.debugOwnBubbleFrame.width - side) < 0.5)
        #expect(abs(bar.debugOwnBubbleFrame.maxX - bar.bounds.maxX) < 0.5, "\(host): the own bubble does not end the row")
        #expect(bar.trailingFace == .microphone)
        #expect(bar.textView.keyboardAppearance == (host == .mediaPage ? .dark : .default))
    }

    /// The ground is the host's declaration (`ComposerConfiguration.Ground`).
    /// It turns the look and the ink, never the glass: UIKit's own on the
    /// field, its bubbles and the reaction rail,
    /// on every ground (#3170, the owner 2026-12-25).
    @Test(arguments: Host.allCases)
    func theGroundIsDeclaredAndNeverTintsTheGlass(host: Host) throws {
        let stage = Self.stage(host)
        defer { stage.tearDown() }
        let bar = stage.bar
        let ground = host.ground
        #expect(bar.configuration.ground == ground, "\(host) declares \(bar.configuration.ground)")
        let field = try #require(bar.field.effect as? UIGlassEffect)
        #expect(field.tintColor == nil, "\(host): \(String(describing: field.tintColor))")
        let look = stage.composer == nil ? CommentsInputBar.debugOneLook(on: ground) : CommentsInputBar.debugBlockLook(on: ground)
        #expect(bar.debugLook == look, "\(host): \(bar.debugLook)")
        // The words' ink is the app's one contract, by that ground (#3136).
        let words = bar.placeholderLabel.attributedText
        let ink = words?.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor
        #expect(ink == PlaceholderInk.color(on: ground), "\(host): the placeholder's ink")
        guard ground == .media else { return }
        let rail = try #require(stage.composer).debugAccessoryRow.rail
        let glass = try #require(rail.effect as? UIGlassEffect, "the rail has no glass")
        #expect(glass.tintColor == nil, "the rail's glass is not the field's")
    }

    /// ⚠️ OVER MEDIA, THE DARK LOOK WHATEVER THE DEVICE'S THEME (#3008, the
    /// owner's iPhone in Light Mode: light bubbles between a dark photo and
    /// dark keys). The media page's whole composer — the row's glass, its
    /// placeholder, the keys, the reaction rail —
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
            guard let composer = stage.composer else { continue }
            let row = composer.debugAccessoryRow
            let parts: [(UIView, String)] = [
                (row, "the accessory row"), (row.rail, "the rail"),
            ]
            for (part, what) in parts {
                #expect(part.traitCollection.userInterfaceStyle == wanted, "\(tag): \(what) is \(part.traitCollection.userInterfaceStyle.rawValue)")
            }
        }
    }

    // MARK: - The row per state

    /// Rest → focus → a one-line draft → several lines, on every host:
    ///
    /// - the placeholder at the text's start, where it stays on focus;
    /// - the bubbles, the field's ends and the emote button inside it never
    ///   move; as the text wraps the button stays on the last line;
    /// - the text and the placeholder stop before it.
    @Test(arguments: Host.rows)
    func theRowHoldsStillFromRestToSeveralLines(host: Host) throws {
        let stage = Self.stage(host)
        defer { stage.tearDown() }
        let bar = stage.bar, window = stage.window, emote = bar.emoteButton

        // Rest.
        let rest = Still(bar, in: window)
        let words = bar.debugPlaceholderFrame
        #expect(bar.debugPlaceholderAlignment == .natural)
        let inset = CommentsInputBar.placeholderInset(padding: bar.textView.textContainer.lineFragmentPadding)
        #expect(abs(words.minX - inset) < 0.5, "\(host): the placeholder is not at the text's start: \(words)")
        #expect(words.maxX <= emote.frame.minX + 0.5, "\(host): the placeholder runs under the emotes")
        func expectEmoteInItsCorner(_ when: String) {
            let content = bar.field.contentView.bounds
            #expect(emote.superview === bar.field.contentView && !emote.isHidden && emote.alpha == 1, "\(host), \(when)")
            #expect(abs(emote.frame.maxX - content.maxX) < 0.5 && abs(emote.frame.maxY - content.maxY) < 0.5,
                    "\(host), \(when): the emotes are not at the field's end: \(emote.frame) in \(content)")
            #expect(emote.frame.width >= ComposerPlace.touchSide && emote.frame.height >= ComposerPlace.height,
                    "\(host), \(when): \(emote.frame.size) to touch")
            #expect(bar.textView.frame.maxX <= emote.frame.minX + 0.5, "\(host), \(when): the text runs under the emotes")
            let middle = emote.convert(CGPoint(x: emote.bounds.midX, y: emote.bounds.midY), to: bar)
            #expect(bar.hitTest(middle, with: nil) === emote, "\(host), \(when): the emotes lost their touch")
        }
        expectEmoteInItsCorner("at rest")

        // Focus.
        bar.textView.inputView = UIView(frame: .zero)
        try #require(bar.textView.becomeFirstResponder(), "\(host): the field took no focus")
        stage.layout()
        #expect(bar.debugPlaceholderFrame == words, "\(host): the placeholder moved on focus")
        #expect(Still(bar, in: window).matches(rest), "\(host): the row moved on focus")

        // One line, then none, then one again.
        for draft in ["S", "So good", "", "So good"] {
            bar.draftText = draft
            stage.layout()
            #expect(Still(bar, in: window).matches(rest), "\(host): the row moved with \(draft.debugDescription)")
            expectEmoteInItsCorner(draft.debugDescription)
        }

        // Several lines: the field grows upward.
        bar.draftText = "So good, the light\nat the end is unreal\nand I watched it twice"
        stage.layout()
        #expect(bar.field.frame.height > CommentsInputBar.Metrics.controlSize + 20, "\(host): the field did not grow")
        expectEmoteInItsCorner("several lines")
        #expect(Still(bar, in: window).matches(rest), "\(host): the row moved with the lines")
    }

    /// The placeholder's words, per axis: a guest's and a reply's over the
    /// host's, the host's over the viewer's name.
    @Test func thePlaceholderResolvesItsWords() {
        let resolve = CommentsInputBar.placeholder
        #expect(resolve(false, nil, "Message…", nil) == "Message…")
        #expect(resolve(false, nil, nil, "Ava") == "Comment as Ava")
        #expect(resolve(false, nil, nil, nil) == "Add a comment…")
        #expect(resolve(false, "Kenji", nil, nil) == "Reply to Kenji…")
        #expect(resolve(true, nil, nil, nil) == "Sign up to comment")
    }

    // MARK: - The row's touches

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

    /// The row's last bubble is a bar's item drawn at the row's size (#3160), and
    /// nothing clips it (a clip shaved the glass and cut its press: "un container
    /// dans un container"). Both looks.
    @Test(arguments: Host.rows, [UIUserInterfaceStyle.light, .dark])
    func theOwnBubbleIsAnItemOfTheRowsSize(host: Host, look: UIUserInterfaceStyle) {
        let stage = Self.stage(host)
        defer { stage.tearDown() }
        stage.window.overrideUserInterfaceStyle = look
        stage.layout()
        let bar = stage.bar
        let side = CommentsInputBar.Metrics.controlSize
        let frame = bar.bubbleBar.frame
        #expect(bar.debugTrailingItem != nil && bar.ownBubbleGlass.effect == nil, "\(host)")
        #expect(abs(frame.width - side) < 0.5 && abs(frame.height - side) < 0.5, "\(host): \(frame)")
        #expect(!bar.bubbleBar.clipsToBounds, "\(host): it is clipped")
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
            (bar.bubbleBar, bar, "the own bubble"), (bar.leadingBubble, bar, "the leading bubble"),
        ]
        #expect(!bar.bubbleBar.clipsToBounds && !bar.leadingBubble.clipsToBounds)
        if let composer = stage.composer, let surface = composer.debugHost {
            let row = composer.debugAccessoryRow
            glasses.append((row.rail, surface, "the rail"))
            glasses.append((bar, surface, "the bar"))
        }
        for (glass, top, what) in glasses {
            #expect(clippers(from: glass, upTo: top).isEmpty, "\(host): \(what) is clipped by \(clippers(from: glass, upTo: top))")
        }
    }
}
