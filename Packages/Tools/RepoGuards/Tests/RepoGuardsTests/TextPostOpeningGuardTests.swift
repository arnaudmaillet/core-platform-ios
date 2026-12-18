import Foundation
import RepoGuards
import Testing

/// ⚠️ A REPO-WIDE GUARD (#3019, the owner 2026-12-18): a text-only post opens
/// with UIKit's own push, from every surface, and closes with the pop. No
/// "hero" for words — no window growing out of a row or a tile, no picture of
/// a tile's words flown through the zoom.
///
/// - The two opening rules say so in code: the feed's seam flies a post only
///   when it is not text (`SnapFeedOpening.flies`), and the map flies only a
///   media face (`MapMarkerPresentation`).
/// - No source under `App/` or `Packages/` (tests excluded) brings back the
///   text window (`RevealTransition` and its origin, geometry, animators,
///   stand-ins and landings), the map's text flight (#2952's
///   `zoomLandingTakesTextPage`), or their switch (`-no-text-reveal`).
///
/// A repository guard (`RepoGuards`, #2371): every pull request runs it.
struct TextPostOpeningGuardTests {
    /// What #3019 deleted: the text window, the map's text flight, and the
    /// switch that turned the window off.
    static let retired = [
        "TextRevealOrigin", "TextRevealInstaller", "RevealTransition", "RevealGeometry",
        "RevealPresentAnimator", "RevealPopAnimator", "RevealGrabAnimator", "RevealDismissInteractionController",
        "RevealStandInShaping", "RevealDismissCardView", "RevealLanding", "CardCloseLanding",
        "revealSnapFeed", "textRevealGeometry", "makeRevealGeometry", "MapPinRevealSource",
        "zoomLandingTakesTextPage", "landingTakesTextPage", "-no-text-reveal",
    ]

    /// The rule each opening seam must state, by file.
    static let rules: [(path: String, rule: String, says: String)] = [
        (
            "Packages/Features/Feed/Sources/Feed/Snap/SnapFeedAssembly+HeroOpening.swift",
            "origin.post.kind != .text",
            "the feed's seam flies a text post (`SnapFeedOpening.flies`)"
        ),
        (
            "Packages/Features/Maps/Sources/Maps/Transition/MapMarkerPresentation.swift",
            "face == .media ? .hero : .plainPush",
            "the map flies a face that is not media (`MapMarkerPresentation`)"
        ),
    ]

    /// `text` without its comment lines: a comment may name what it retired.
    static func code(_ text: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
    }

    @Test func theOpeningRulesNeverFlyWords() throws {
        var problems: [String] = []
        for (path, rule, says) in Self.rules {
            let text = try String(contentsOf: RepoRoot.url.appendingPathComponent(path), encoding: .utf8)
            if !Self.code(text).contains(rule) {
                problems.append("\(path): lost `\(rule)` — \(says)")
            }
        }
        #expect(problems.isEmpty, "a text post opens with the push (#3019):\n\(problems.joined(separator: "\n"))")
    }

    @Test func noSourceBringsTheTextWindowOrTheTextFlightBack() {
        var offenders: [String] = []
        var read = 0
        for folder in ["App", "Packages"] {
            let enumerator = FileManager.default.enumerator(
                at: RepoRoot.url.appendingPathComponent(folder), includingPropertiesForKeys: nil
            )
            while let url = enumerator?.nextObject() as? URL {
                let path = url.path
                guard url.pathExtension == "swift", !path.contains("/Tests/"), !path.contains("/.build/"),
                      let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
                read += 1
                let code = Self.code(text)
                for shape in Self.retired where code.contains(shape) {
                    offenders.append("\(url.lastPathComponent): \(shape)")
                }
            }
        }
        #expect(read > 100, "the guard reads no source")
        #expect(
            offenders.isEmpty,
            "a text post opens with the push, never a window or a flight (#3019): \(offenders.sorted())"
        )
    }

    @Test func theScanSkipsComments() {
        #expect(!Self.code("// `TextRevealOrigin` was the window's origin").contains("TextRevealOrigin"))
        #expect(Self.code("let origin: TextRevealOrigin? = nil").contains("TextRevealOrigin"))
    }
}
