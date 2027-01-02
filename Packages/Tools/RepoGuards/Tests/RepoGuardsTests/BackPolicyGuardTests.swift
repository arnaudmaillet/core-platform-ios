import Foundation
import RepoGuards
import Testing

/// ⚠️ A REPO-WIDE GUARD (#2843): one back policy on every stack (the owner's
/// decision 3, `dev/engineering/GESTURES.md`).
///
/// A feature that builds a navigation stack of its own gives it
/// `adoptBackPolicy(rootPlace:)`, or the swipe back is UIKit's default there:
/// refused while a flight owns the stack, and deaf to the screen's table. A
/// stack that never pushes is named below, with what it holds.
///
/// A repository guard (`RepoGuards`, #2371): every pull request runs it.
struct BackPolicyGuardTests {
    /// File name → why its stack needs no way back.
    private static let pushesNothing: [String: String] = [
        "ChatFeatureBuilder.swift": "the Add Members sheet: one screen",
        "ConversationInfoPageViewController.swift": "the editing sheet: one screen",
        "CountryUnlockSheetViewController.swift": "the country offer: one screen",
        "SearchFilterSheetViewController.swift": "the filters: one screen",
        "DecisionDetailViewController.swift": "the appeal: one screen",
        "YourReportsViewController.swift": "the appeal: one screen",
        "CaptureSoundStartViewController.swift": "where the sound starts: one screen",
        "EditPostAssembly.swift": "a post's caption: one screen"
    ]

    private static func buildsAStack(_ line: Substring) -> Bool {
        line.contains("UINavigationController(rootViewController:") && !line.drop(while: \.isWhitespace).hasPrefix("//")
    }

    @Test func aFeaturesOwnStackAdoptsTheBackPolicy() throws {
        var owing: [String] = []
        var builders: Set<String> = []
        for folder in ["Packages/Features", "Packages/FeatureInterfaces"] {
            for url in RepoSources.swiftFiles(under: RepoRoot.url.appendingPathComponent(folder)) {
                guard !url.path.contains("/Tests/"), !url.path.contains("/.build/") else { continue }
                let text = try RepoSources.text(of: url)
                guard text.split(separator: "\n").contains(where: Self.buildsAStack) else { continue }
                let name = url.lastPathComponent
                builders.insert(name)
                if !text.contains("adoptBackPolicy("), Self.pushesNothing[name] == nil { owing.append(name) }
            }
        }
        #expect(owing.isEmpty, "a stack with no back policy: \(owing.sorted())")
        let gone = Set(Self.pushesNothing.keys).subtracting(builders)
        #expect(gone.isEmpty, "builds no stack any more, remove it: \(gone.sorted())")
        #expect(builders.count > Self.pushesNothing.count, "the scan found nothing")
    }

    @Test func thePatternSeesAStackAndNotAComment() {
        #expect(Self.buildsAStack("        let sheet = UINavigationController(rootViewController: picker)"))
        #expect(!Self.buildsAStack("        // UINavigationController(rootViewController: picker)"))
    }
}
