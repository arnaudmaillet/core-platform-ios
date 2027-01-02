import Foundation
import RepoGuards
import Testing

/// ⚠️ NO SCREEN WRITES ITS OWN PAN (#2843, ADR 0018, `dev/engineering/GESTURES.md`).
/// A screen says what a swipe does in its swipe table (`SwipeDeclaring`), what
/// its content keeps in `SwipeContentClaiming`, and the contract's own
/// recognisers begin when the resolver says so. A pan added on a screen's side
/// is one more party that answers "who takes this drag" alone.
///
/// The guard counts, file by file, what makes a `UIPanGestureRecognizer` or a
/// `UIScreenEdgePanGestureRecognizer`, a subclass included, and compares it
/// with two lists:
///
/// - `allowed`: the contract's executors, the containers, the transitions, and
///   content that owns its own drag. Each entry says why. A new one needs a
///   reason the contract cannot serve, never "it was simpler".
/// - `notMigratedYet`: a screen's own pans that still wait for their table.
///   ⚠️ IT ONLY SHRINKS: migrating the screen takes its entry out; nothing is
///   ever added to it.
///
/// Out of its sight: `UISwipeGestureRecognizer` (the quick composer's), and a
/// recogniser built on `UIGestureRecognizer` itself (the tab switch's edge, the
/// map's zooms).
struct ScreenPanGuardTests {
    struct Entry {
        /// How many pans the file makes. Exact: one more is a new pan.
        let count: Int
        let reason: String
    }

    static let allowed: [String: Entry] = [
        // The contract's executors and containers.
        "Packages/Core/CoreNavigation/Sources/CoreNavigation/SwipeStageArbiter.swift":
            Entry(count: 1, reason: "the contract's one pan for a screen's stages"),
        "Packages/Core/CoreNavigation/Sources/CoreNavigation/SideDrawerContainerViewController.swift":
            Entry(count: 1, reason: "the drawer's drag back: a container, on the resolver"),
        // The transitions: the ways a full-screen page closes under a finger.
        "Packages/Core/CoreNavigation/Sources/Transitions/InteractiveSlideDismissal.swift":
            Entry(count: 1, reason: "the slide's close, one for every screen that slides"),
        "Packages/Core/CoreNavigation/Sources/Transitions/PagePullDismissal.swift":
            Entry(count: 1, reason: "the pull's close, one for every full-screen page that makes something new"),
        "Packages/Core/CoreNavigation/Sources/Transitions/ZoomDismissInteractionController.swift":
            Entry(count: 2, reason: "the hero's grab, and the grab of its card in flight"),
        "Packages/Core/CoreNavigation/Sources/Transitions/ZoomFlightInterruptor.swift":
            Entry(count: 1, reason: "catches a flying card: no screen is at rest under it"),
        // Content that owns its drag, or a part of one.
        "Packages/Core/ThreadKit/Sources/ThreadKit/CommentRowView+ReplySwipe.swift":
            Entry(count: 1, reason: "a row's reply swipe, claimed through SwipeContentClaiming"),
        "Packages/Core/VoiceKit/Sources/VoiceKitUI/VoiceView.swift":
            Entry(count: 3, reason: "a voice panel's waveform scrub, and the holds that keep its drag"),
        "Packages/Core/DesignSystem/Sources/DesignSystem/Components/ToastView.swift":
            Entry(count: 1, reason: "a toast's own flick away, over every screen"),
        "Packages/Core/EmoteKit/Sources/EmoteKit/Reactions/ReactionRailOverlayView.swift":
            Entry(count: 2, reason: "a modal overlay's own pulls: no screen's slot is live under it"),
        "Packages/Features/Feed/Sources/Feed/Snap/SnapCommentTickerView.swift":
            Entry(count: 1, reason: "the ticker's scrub"),
        "Packages/Features/Feed/Sources/Feed/Snap/SnapCommentsPreview.swift":
            Entry(count: 1, reason: "the floating preview, moved to a corner"),
        "Packages/Features/Feed/Sources/Feed/Snap/SnapFootSlide.swift":
            Entry(count: 1, reason: "a slide on the post's foot scrubs the clip or browses the photos"),
        "Packages/Features/Upload/Sources/Upload/Views/MediaOverlayItemView.swift":
            Entry(count: 1, reason: "an overlay moved on the canvas"),
        "Packages/Features/Upload/Sources/Upload/Views/MediaTimelineTrackView.swift":
            Entry(count: 1, reason: "the timeline's trim and reorder"),
        "Packages/Features/Upload/Sources/Upload/Views/MediaValueRulerView.swift":
            Entry(count: 1, reason: "a ruler's value"),
        "Packages/Features/Upload/Sources/Upload/Views/MediaCropSurfaceView.swift":
            Entry(count: 1, reason: "the crop surface"),
        "Packages/Features/Upload/Sources/Upload/Views/StraightenDialView.swift":
            Entry(count: 1, reason: "the straighten dial"),
        "Packages/Core/DebugTools/Sources/DebugTools/HapticPlaygroundViewController.swift":
            Entry(count: 1, reason: "DEBUG: the pull a haptic is felt on"),
        "Packages/Core/DebugTools/Sources/DebugTools/DebugTriggerButton.swift":
            Entry(count: 1, reason: "DEBUG: the floating button's own drag, in its own window"),
    ]

    /// Path → how many pans the screen still makes. ⚠️ Only shrinks.
    static let notMigratedYet: [String: Int] = [
        // The full-screen post: the side list's pull past its ends.
        "Packages/Features/Feed/Sources/Feed/Snap/SnapSideListEdgePull.swift": 1,
        // The full-screen post: the card's drag while its comments are open.
        "Packages/Features/Feed/Sources/Feed/Snap/SnapFeedCell.swift": 1,
        // The composer bar's vertical drag, which pages the text page and does
        // nothing in the thread and the comments sheet (decision 10).
        "Packages/Core/ThreadKit/Sources/ThreadKit/CommentsInputBar.swift": 1,
    ]

    static let pans: Set<String> = ["UIPanGestureRecognizer", "UIScreenEdgePanGestureRecognizer"]

    /// `text`'s code: its comments out, so a mention in one is not a pan.
    static func code(_ text: String) -> String {
        EmptyActionGuardTests.strippingLineComments(text)
    }

    private static func matches(_ pattern: String, in code: String, group: Int = 0) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let whole = NSRange(code.startIndex..., in: code)
        return regex.matches(in: code, range: whole).compactMap { match in
            Range(match.range(at: group), in: code).map { String(code[$0]) }
        }
    }

    /// The classes `code` declares on one of `parents`.
    static func subclasses(of parents: Set<String>, in code: String) -> Set<String> {
        let names = parents.sorted().joined(separator: "|")
        return Set(matches(#"\bclass\s+(\w+)\s*:\s*(?:\w+\.)?(?:\#(names))\b"#, in: code, group: 1))
    }

    /// How many pans `code` makes, `kinds` being the two types and their
    /// subclasses: `Kind(…)`, `Kind.init(…)`, or `.init(…)` behind the type.
    static func pansMade(in code: String, kinds: Set<String>) -> Int {
        let names = kinds.sorted().joined(separator: "|")
        let called = matches(#"\b(?:\#(names))\s*(?:\.\s*init\s*)?\("#, in: code)
        let inferred = matches(#":\s*(?:\#(names))\s*[!?]?\s*=\s*\.init\s*\("#, in: code)
        return called.count + inferred.count
    }

    /// Every non-test source, relative to the root.
    private static func sources() -> [(path: String, text: String)] {
        let root = RepoRoot.url.path + "/"
        var found: [(path: String, text: String)] = []
        for folder in ["App", "Packages"] {
            for url in RepoSources.swiftFiles(under: RepoRoot.url.appendingPathComponent(folder)) {
                let path = url.resolvingSymlinksInPath().path.replacingOccurrences(of: root, with: "")
                guard !path.contains("/Tests/"), !path.contains("/.build/"),
                      let text = try? RepoSources.text(of: url) else { continue }
                found.append((path, text))
            }
        }
        return found
    }

    /// What is wrong with `made` against the two lists, empty when nothing is.
    static func complaints(
        made: [String: Int], allowed: [String: Entry], notMigratedYet: [String: Int]
    ) -> [String] {
        var found: [String] = []
        for (path, count) in made.sorted(by: { $0.key < $1.key }) {
            let expected = allowed[path]?.count ?? notMigratedYet[path] ?? 0
            if count > expected {
                found.append("\(path): \(count) pans, \(expected) known. Declare the swipe in the screen's table instead")
            }
        }
        let known = allowed.mapValues(\.count).merging(notMigratedYet) { first, _ in first }
        for (path, expected) in known.sorted(by: { $0.key < $1.key }) where (made[path] ?? 0) < expected {
            found.append("\(path): \(made[path] ?? 0) pans left of \(expected). Lower or remove its entry")
        }
        return found
    }

    @Test func noScreenMakesAPanOfItsOwn() {
        let sources = Self.sources()
        #expect(sources.count > 500, "the walk found almost nothing")
        /// The sources naming one of `kinds`, comments out.
        func naming(_ kinds: Set<String>) -> [(path: String, code: String)] {
            sources.filter { source in kinds.contains { source.text.contains($0) } }
                .map { ($0.path, Self.code($0.text)) }
        }
        var kinds = Self.pans
        var named = naming(kinds)
        // Until no new name comes: a subclass of a subclass is a pan too.
        while true {
            let more = named.reduce(into: kinds) { $0.formUnion(Self.subclasses(of: kinds, in: $1.code)) }
            if more == kinds { break }
            kinds = more
            named = naming(kinds)
        }
        var made: [String: Int] = [:]
        for source in named {
            let count = Self.pansMade(in: source.code, kinds: kinds)
            if count > 0 { made[source.path] = count }
        }
        let wrong = Self.complaints(made: made, allowed: Self.allowed, notMigratedYet: Self.notMigratedYet)
        #expect(wrong.isEmpty, "\(wrong.joined(separator: "\n"))")
    }

    @Test func aFileIsOnOneListOnly() {
        let both = Set(Self.allowed.keys).intersection(Self.notMigratedYet.keys)
        #expect(both.isEmpty, "on both lists: \(both)")
        #expect(Self.allowed.values.allSatisfy { !$0.reason.isEmpty })
    }

    // MARK: - The guard sees what it forbids

    @Test func thePatternSeesEveryWayToMakeAPan() {
        let kinds = Self.pans.union(["ClosePan"])
        func made(_ line: String) -> Int { Self.pansMade(in: Self.code(line), kinds: kinds) }
        #expect(made("view.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(panned)))") == 1)
        #expect(made("let edge = UIScreenEdgePanGestureRecognizer()") == 1)
        #expect(made("let pan = UIPanGestureRecognizer.init(target: self, action: nil)") == 1)
        #expect(made("private let pan: UIPanGestureRecognizer = .init()") == 1)
        #expect(made("let pan = ClosePan(target: self, action: nil)") == 1, "a subclass")
        #expect(made("/// See `UIPanGestureRecognizer(target:)`.") == 0, "a comment")
        #expect(made("@objc func panned(_ pan: UIPanGestureRecognizer) {}") == 0, "a parameter")
        #expect(made("var horizontalPan: UIPanGestureRecognizer { scrollView.panGestureRecognizer }") == 0)
        #expect(made("where gesture is UIPanGestureRecognizer {") == 0)
        #expect(Self.subclasses(of: Self.pans, in: "final class ClosePan: UIPanGestureRecognizer, Closing {") == ["ClosePan"])
        #expect(Self.subclasses(of: kinds, in: "class HeroPan: ClosePan {}") == ["HeroPan"])
        #expect(Self.subclasses(of: Self.pans, in: "extension UIPanGestureRecognizer {}").isEmpty)
    }

    /// The proof that a screen's new pan fails: in a file on no list, one more
    /// in a listed file, and a subclass's.
    @Test func aNewScreenPanFails() {
        let screen = """
        final class SomeScreen: UIViewController {
            override func viewDidLoad() {
                super.viewDidLoad()
                view.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(dragged)))
            }
        }
        """
        let count = Self.pansMade(in: Self.code(screen), kinds: Self.pans)
        #expect(count == 1)
        let allowed = ["Contract.swift": Entry(count: 1, reason: "the contract's")]
        let waiting = ["Waiting.swift": 1]
        func wrong(_ made: [String: Int]) -> [String] {
            Self.complaints(made: made, allowed: allowed, notMigratedYet: waiting)
        }
        #expect(wrong(["Contract.swift": 1, "Waiting.swift": 1]).isEmpty)
        #expect(wrong(["Contract.swift": 1, "Waiting.swift": 1, "SomeScreen.swift": count]).count == 1)
        #expect(wrong(["Contract.swift": 2, "Waiting.swift": 1]).count == 1, "a second pan in an allowed file")
        #expect(wrong(["Contract.swift": 1, "Waiting.swift": 2]).count == 1, "the waiting list never grows")
        #expect(wrong(["Contract.swift": 1]).count == 1, "a migrated screen leaves the list")
    }
}
