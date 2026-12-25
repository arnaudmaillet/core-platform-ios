import DesignSystem
import EmoteKit
import Testing
import UIKit
@testable import ThreadKit

/// #2913 (the owner, 2026-12-13): ONE LOOK, the conversation's, on every
/// host — a conversation, the comments sheet, the media page and the text
/// page — and a row that holds still from rest to focus to a draft to
/// several lines: the placeholder at the text's start, both bubbles and the
/// emote button in place (#3160). And the quick composer's accessory row
/// folding into a bubble from the second line.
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
    @Test(arguments: Host.allCases)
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
    /// field, its bubbles and the accessory row's capsules,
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
        #expect(bar.debugLook == CommentsInputBar.debugOneLook(on: ground), "\(host): \(bar.debugLook)")
        // The words' ink is the app's one contract, by that ground (#3136).
        let words = bar.placeholderLabel.attributedText
        let ink = words?.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor
        #expect(ink == PlaceholderInk.color(on: ground), "\(host): the placeholder's ink")
        guard ground == .media else { return }
        let composer = try #require(stage.composer), row = composer.debugAccessoryRow
        let others: [(UIVisualEffectView, String)] = [
            (bar.leadingBubble, "the avatar"),
            (row.rail, "the rail"), (row.viewCommentsGlass, "View comments"),
        ]
        for (view, what) in others {
            let glass = try #require(view.effect as? UIGlassEffect, "\(what) has no glass")
            #expect(glass.tintColor == nil, "\(what)'s glass is not the field's")
        }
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

    // MARK: - The row per state

    /// Rest → focus → a one-line draft → several lines, on every host:
    ///
    /// - the placeholder at the text's start, where it stays on focus;
    /// - the bubbles, the field's ends and the emote button inside it never
    ///   move; as the text wraps the button stays on the last line;
    /// - the text and the placeholder stop before it.
    @Test(arguments: Host.allCases)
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
            #expect(min(emote.frame.width, emote.frame.height) >= 44, "\(host), \(when): \(emote.frame.size) to touch")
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
    /// shrinks into ONE bubble at the row's end — over the own bubble —
    /// and "View comments" folds with it; deleting back to one line keeps
    /// it; emptied, the row is back.
    @Test func theRailFoldsIntoABubbleOverTheOwnBubble() throws {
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
        #expect(abs(bubble.midX - own.midX) < 0.5 && bubble.maxY < own.minY, "the bubble is not over the own bubble: \(bubble) vs \(own)")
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
    /// lines makes the bar claim its whole band — the room over the own
    /// bubble, where the folded one stands, included — and the bar lay over the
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
    /// capsule. On every host, both looks, over media and on pages.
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
        // A bar's item, drawn at the row's size (#3160).
        func expectItem(_ what: String) {
            let frame = bar.bubbleBar.frame
            #expect(bar.debugTrailingItem != nil && bar.ownBubbleGlass.effect == nil, "\(host): \(what)")
            #expect(abs(frame.width - side) < 0.5 && abs(frame.height - side) < 0.5, "\(host): \(what) \(frame)")
            #expect(!bar.bubbleBar.clipsToBounds, "\(host): \(what) is clipped")
        }
        func expectControlInside(_ control: UIButton, _ glass: UIView, _ what: String) {
            #expect(control.isDescendant(of: glass), "\(host): \(what) is not inside its glass")
            #expect(control.configuration?.background.visualEffect == nil, "\(host): \(what) draws a glass of its own")
            #expect(abs(control.bounds.width - glass.bounds.width) < 0.5 && abs(control.bounds.height - glass.bounds.height) < 0.5)
        }
        expectItem("the own bubble")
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
        expectItem("the own bubble under the folded one")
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
            glasses.append((row.viewCommentsGlass, surface, "View comments"))
            glasses.append((bar, surface, "the bar"))
        }
        for (glass, top, what) in glasses {
            #expect(clippers(from: glass, upTo: top).isEmpty, "\(host): \(what) is clipped by \(clippers(from: glass, upTo: top))")
        }
    }
}
