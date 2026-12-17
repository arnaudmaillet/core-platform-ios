import Foundation
import RepoGuards
import Testing

/// ⚠️ A REPO-WIDE GUARD (#2988, epic #2983): a post opens and closes through
/// ONE hero — `HeroPushSession` with a `ZoomTransitionSource` — or, under
/// Reduce Motion, through the stack's native push and its slide back. The
/// owner (2026-12-14, 2026-12-16): one hero API, no variants, no copies.
///
/// The text window (`RevealTransition`, its interaction controller and its
/// card-shaped close) was such a variant: a second transition, parallel to
/// the hero, for posts made of words. It is gone. This guard keeps a third
/// from growing: no source under `App/` or `Packages/` (tests excluded) may
/// declare its own `UIViewControllerAnimatedTransitioning`,
/// `UIViewControllerInteractiveTransitioning` or
/// `UIPercentDrivenInteractiveTransition` unless the allow-list below names
/// it, with the reason it is not a way for a post to open or close.
///
/// A repository guard (`RepoGuards`, #2371): every pull request runs it.
struct OneHeroGuardTests {
    /// Every transition type the app may declare → why it is allowed. Keyed
    /// `<file name>:<type>`, so a type moved to another file is asked about
    /// again.
    static let allowed: [String: String] = [
        "ZoomAnimator.swift:ZoomAnimator":
            "the hero's own animator: every post's opening and close (`HeroPushSession`)",
        "ZoomDismissInteractionController.swift:ZoomDismissInteractionController":
            "the hero's own grab: the close that follows the finger",
        "ZoomFlightInterruptor.swift:ZoomFlightInterruptor":
            "the hero's own mid-air catch of a flight still landing",
        "InteractiveSlideDismissal.swift:TimelineSlidePopAnimator":
            "the native push's slide back — Reduce Motion's close, and screens that are not posts",
        "InteractivePushDriver.swift:PushInteraction":
            "a finger-driven push of a screen that is not a post (#1525)",
        "InteractivePushDriver.swift:SystemPushAnimator":
            "the system push redrawn for that finger-driven push (#1525)",
    ]

    /// The protocols and the class that make a type a transition of its own.
    static let transitionShapes = [
        "UIViewControllerAnimatedTransitioning",
        "UIViewControllerInteractiveTransitioning",
        "UIPercentDrivenInteractiveTransition",
    ]

    /// `text` without its comment lines and trailing comments: a comment may
    /// name what it retired.
    static func code(_ text: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .map { line in line.range(of: " // ").map { String(line[..<$0.lowerBound]) } ?? String(line) }
            .joined(separator: "\n")
    }

    /// The types `code` declares as transitions of their own: a class, a
    /// struct or an extension whose inheritance clause names one of the
    /// shapes. Each `<type>` once.
    static func transitionTypes(in code: String) -> [String] {
        let shapes = transitionShapes.joined(separator: "|")
        let pattern = #"(?:class|struct|extension)\s+(\w+)\s*:[^{]*\b(?:"# + shapes + #")\b[^{]*\{"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(code.startIndex..., in: code)
        var names: [String] = []
        for match in regex.matches(in: code, range: range) {
            guard let name = Range(match.range(at: 1), in: code).map({ String(code[$0]) }),
                  !names.contains(name) else { continue }
            names.append(name)
        }
        return names
    }

    @Test func noSourceVendsATransitionOfItsOwn() {
        var found: [String] = []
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
                for type in Self.transitionTypes(in: Self.code(text)) {
                    found.append("\(url.lastPathComponent):\(type)")
                }
            }
        }
        #expect(read > 100, "the guard reads no source")
        let unexplained = found.filter { Self.allowed[$0] == nil }.sorted()
        #expect(unexplained.isEmpty, """
            A post opens and closes through ONE hero (`HeroPushSession` + `ZoomTransitionSource`), \
            or the native push under Reduce Motion (#2988). These declare a transition of their own: \
            \(unexplained). Fly the post through the hero; a transition that is not a post's goes in \
            `OneHeroGuardTests.allowed` with its reason.
            """)
        // An entry whose type is gone is a door left open for its return.
        let stale = Set(Self.allowed.keys).subtracting(found).sorted()
        #expect(stale.isEmpty, "allow-list entries with no type behind them any more — remove them: \(stale)")
    }

    @Test func everyEntrySaysWhy() {
        for (entry, reason) in Self.allowed {
            #expect(reason.count > 20, "\(entry) is allowed without a reason")
        }
    }

    @Test func theScanFindsTheShapesAndSkipsComments() {
        let source = """
        // final class Old: NSObject, UIViewControllerAnimatedTransitioning {
        final class Window: NSObject, UIViewControllerAnimatedTransitioning {
        }
        extension Grab: UIViewControllerInteractiveTransitioning {}
        final class Scrub: UIPercentDrivenInteractiveTransition { }
        final class Plain: UIView {}
        """
        #expect(Self.transitionTypes(in: Self.code(source)) == ["Window", "Grab", "Scrub"])
    }
}
