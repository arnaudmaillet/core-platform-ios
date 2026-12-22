import Foundation
import Testing

/// ⚠️ A REPO-WIDE GUARD (#1144), like `RawHueGuardTests` for colours: a
/// screen closes through `closeScreen()` (its stack's `StackArbiter`) or
/// `closePresentation()` / `dismiss(presented:)` (DesignSystem), never
/// through a raw `popViewController(` or `dismiss(animated:`.
///
/// A raw pop closes whatever is on top, and a raw dismiss on a controller
/// presenting nothing closes the screen under it: both used to close a
/// screen the viewer had opened since, or a second one on a double tap.
///
/// It scans every source file under `App/` and `Packages/` (tests and
/// comments excluded). A file may keep a raw call only with a reason below.
///
/// A repository guard (`RepoGuards`, #2371): every pull request runs it.
struct StackCloseGuardTests {
    /// File name → why its raw call stays.
    static let allowed: [String: String] = [
        // The rule's own implementation.
        "StackArbiter.swift": "the arbiter's pop",
        // The two stacks that hand UIKit's pop (the back button's) to the
        // arbiter: the override, and its `super` call.
        "ArbitratedNavigationController.swift": "routes popViewController through the arbiter",
        "UploadNavigationController.swift": "routes popViewController through the arbiter",
        // The sign-in form's stack (#2022): the override, and its `super`
        // call — it only refuses UIKit's pop while a call runs.
        "ContentFittingNavigationController.swift": "holds UIKit's pop while a sign-in call runs",
        // The chevron stack (#2827): the override, and its `super` call — it
        // only hands the status band the screen a pop reveals.
        "ChevronBackNavigationController.swift": "follows the status band after UIKit's pop",
        "PresentationClose.swift": "the guarded presentation close",
        "LatencyBench.swift": "the DEBUG latency bench (#2116): UIKit's own pop and dismiss, unarbitrated on purpose",
        "DebugDashboard.swift": "the DEBUG dashboard (#2131) closes its own sheet in its own window, off the app's stacks",
        // Not UIKit's `dismiss(animated:)`: a toast's own, on a view.
        "ToastView.swift": "the toast's own dismiss",
        "PendingFeedback.swift": "the loading toast's own dismiss",
        "StakeMenu.swift": "the toast's own dismiss",
        // The reaction rail (#3077): an overlay view's own close, and the
        // feed's call to it; no controller is presented.
        "ReactionRailOverlay.swift": "the reaction rail overlay's own dismiss",
        "SnapReactionRail.swift": "calls the reaction rail overlay's own dismiss",
    ]

    static let patterns = ["popViewController(", "dismiss(animated:"]

    private static var root: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // CoreNavigationTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // CoreNavigation
            .deletingLastPathComponent() // Core
            .deletingLastPathComponent() // Packages
            .deletingLastPathComponent() // repository root
    }

    /// Whether `line` closes a screen raw (a comment does not).
    static func closesRaw(_ line: Substring) -> Bool {
        let code = line.drop { $0 == " " || $0 == "\t" }
        guard !code.hasPrefix("//") else { return false }
        return patterns.contains { code.contains($0) }
    }

    @Test func theGuardSeesARawCloseAndNotAComment() {
        #expect(Self.closesRaw("        navigationController?.popViewController(animated: true)"))
        #expect(Self.closesRaw("    self?.dismiss(animated: true) { done() }"))
        #expect(!Self.closesRaw("    /// Kicks off `dismiss(animated:)` when a grab begins."))
        #expect(!Self.closesRaw("        closeScreen()"))
    }

    @Test func everyCloseGoesThroughTheArbiter() {
        var found: [String] = []
        for folder in ["App", "Packages"] {
            let enumerator = FileManager.default.enumerator(
                at: Self.root.appendingPathComponent(folder), includingPropertiesForKeys: nil
            )
            while let url = enumerator?.nextObject() as? URL {
                let path = url.path
                guard url.pathExtension == "swift", !path.contains("/Tests/"), !path.contains("/.build/"),
                      Self.allowed[url.lastPathComponent] == nil,
                      let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
                for (number, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated()
                where Self.closesRaw(line) {
                    found.append("\(url.lastPathComponent):\(number + 1)")
                }
            }
        }
        #expect(found.isEmpty, "raw closes — use closeScreen() / closePresentation() / dismiss(presented:): \(found)")
    }
}
