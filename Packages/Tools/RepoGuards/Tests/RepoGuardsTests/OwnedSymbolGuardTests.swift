import Foundation
import RepoGuards
import Testing

/// ⚠️ A REPO-WIDE GUARD (#1128), like `ScaledFontTests` for fonts: a verb or
/// currency the app draws as its OWN glyph (`AppSymbol`) is never spelled as
/// a system symbol name at a call site — the heart, the bookmark / save, the
/// gem, the comment and repost marks, and since #2693 every system glyph a
/// symbol of the owner's icon family replaces (lock, copy, link, edit,
/// compose, send, emote, create, QR code, select text, timer, clear history,
/// unfollow). Spelled, it draws the system's glyph beside the app's, or
/// nothing at all.
///
/// A repository guard (`RepoGuards`, #2371): every pull request runs it.
struct OwnedSymbolGuardTests {
    /// File name → why it may still spell one.
    static let allowed: [String: String] = [
        "CaptureViewController+Script.swift": "the capture script's command words (\"lock\", \"timer\"), not glyphs",
        "PushPayload.swift": "a push's kind as the server words it (\"message\", #2722), not a glyph",
        "DebugDashboardTools.swift": "the DEBUG local push's payload kind (\"message\", #2722), not a glyph",
        "MapboxCanvas+FacesQA.swift": "a QA sweep's phase (\"globe\", the widest zoom), not a glyph",
    ]

    static let names = [
        "\"heart\"", "\"heart.fill\"", "\"bookmark\"", "\"bookmark.fill\"", "\"star\"", "\"star.fill\"",
        // The owner's gear, magnifier and bell (#2433, #2456, #2457).
        "\"gearshape\"", "\"gearshape.fill\"", "\"gear\"",
        "\"magnifyingglass\"",
        "\"bell\"", "\"bell.fill\"", "\"bell.slash\"", "\"bell.slash.fill\"", "\"bell.badge\"",
        // The owner's send glyph, every share and forward (#2416).
        "\"arrowshape.turn.up.forward\"", "\"arrowshape.turn.up.right\"", "\"square.and.arrow.up\"",
        // The owner's camera and gallery (#2458).
        "\"camera\"", "\"camera.fill\"", "\"photo.on.rectangle\"", "\"photo.on.rectangle.angled\"", "\"photo.badge.plus\"",
        // The owner's bin and microphone (#2459). The pin is not banned: the
        // map's pins keep it; a conversation's pin is core.bookmark.
        "\"trash\"", "\"trash.fill\"", "\"mic\"", "\"mic.fill\"",
        "\"diamond\"", "\"diamond.fill\"", "\"ellipsis.message\"", "\"ellipsis.message.fill\"",
        // The owner's megaphone, a channel's mark (#2415).
        "\"megaphone\"", "\"megaphone.fill\"",
        // The owner's speech bubble, every glyph that means messages (#2643).
        "\"message\"", "\"message.fill\"", "\"bubble.left.and.bubble.right\"", "\"bubble.left.and.bubble.right.fill\"",
        // The owner's lined bubble, every glyph that means comments (#2674):
        // "Who Can Comment" was the last `bubble.left`. `text.bubble` is not
        // banned: a conversation's "No posts yet" means posts.
        "\"bubble.left\"", "\"bubble.left.fill\"",
        "\"arrow.trianglehead.2.clockwise.rotate.90\"",
        // The owner's icon family, part 2 (#2693): each system glyph its
        // symbol replaces. Report's `flag` and the system's edit menu are not
        // the family's and stay (`globe` became the owner's in #2894).
        // `person.crop.circle.badge.minus` stays for Restrict and Muted
        // Accounts; Unfollow and Remove Follower are `core.unfollow`.
        "\"lock\"", "\"lock.fill\"", "\"lock.open\"", "\"lock.open.fill\"",
        "\"doc.on.doc\"", "\"doc.on.doc.fill\"", "\"doc.on.clipboard\"", "\"doc.on.clipboard.fill\"",
        "\"link\"", "\"pencil\"", "\"square.and.pencil\"", "\"arrow.up.circle.fill\"", "\"face.smiling\"",
        "\"plus\"", "\"qrcode\"", "\"selection.pin.in.out\"", "\"text.magnifyingglass\"", "\"timer\"",
        "\"clock.badge.xmark\"", "\"person.badge.minus\"",
        // The owner's chevrons (#2693, second pull request). The pickers'
        // `chevron.up.chevron.down` is not the family's and stays.
        "\"chevron.right\"", "\"chevron.left\"", "\"chevron.up\"", "\"chevron.down\"",
        "\"chevron.forward\"", "\"chevron.backward\"",
        // Settings' glyphs (#2894): the system names each replaced everywhere.
        // The ones kept for another meaning are not banned (`eye`,
        // `internaldrive` in the debug dashboard, `clock.arrow.circlepath` for
        // a wallet claim, `questionmark.circle` for an unknown device).
        "\"creditcard\"", "\"figure.2.and.child.holdinghands\"", "\"battery.50\"",
        "\"checkmark.shield\"", "\"exclamationmark.shield\"",
        // The owner's choices of 2026-12-13 (#2894): the audience's Public is
        // the globe, two-step sign-in the shield and tick, a passkey the key,
        // a help button the lifebuoy.
        "\"globe\"", "\"lock.shield\"", "\"person.badge.key\"", "\"questionmark\"",
    ]

    private static var root: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // DesignSystemTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // DesignSystem
            .deletingLastPathComponent() // Core
            .deletingLastPathComponent() // Packages
            .deletingLastPathComponent() // repository root
    }

    private static let owned = Set(names)

    /// The quoted words of `text`, read once and looked up: searching the text
    /// again for each of the names took 37 s a run (#3152).
    // A fixed pattern: it compiles, or every run says so.
    // swiftlint:disable:next force_try
    private static let quoted = try! NSRegularExpression(pattern: #""(?=([A-Za-z0-9.]+)")"#)

    static func spellsAnOwnedSymbol(_ text: String) -> Bool {
        quoted.matches(in: text, range: NSRange(text.startIndex..., in: text)).contains { match in
            Range(match.range(at: 1), in: text).map { owned.contains("\"\(text[$0])\"") } ?? false
        }
    }

    @Test func noCallSiteSpellsAnOwnedSymbol() {
        var found: Set<String> = []
        for folder in ["App", "Packages"] {
            for url in RepoSources.swiftFiles(under: Self.root.appendingPathComponent(folder)) {
                let path = url.path
                guard url.pathExtension == "swift", !path.contains("/.build/"), !path.contains("/Tests/") else { continue }
                let text = (try? RepoSources.text(of: url)) ?? ""
                if Self.spellsAnOwnedSymbol(text) { found.insert(url.lastPathComponent) }
            }
        }
        let unexplained = found.subtracting(Self.allowed.keys)
        #expect(unexplained.isEmpty, "draw it through AppSymbol / UIImage.symbol(named:): \(unexplained.sorted())")
        let stale = Set(Self.allowed.keys).subtracting(found)
        #expect(stale.isEmpty, "these no longer spell one — drop them from the list: \(stale.sorted())")
    }

    @Test func thePatternFindsTheShape() {
        #expect(Self.spellsAnOwnedSymbol(#"UIImage(systemName: "heart.fill")"#))
        #expect(!Self.spellsAnOwnedSymbol(#"UIImage(systemName: "heart.circle.fill")"#))
        #expect(!Self.spellsAnOwnedSymbol("AppSymbol.liked.rawValue"))
    }
}
