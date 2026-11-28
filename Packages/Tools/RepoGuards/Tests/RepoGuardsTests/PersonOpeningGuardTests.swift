import Foundation
import RepoGuards
import Testing

/// ⚠️ A REPO-WIDE GUARD (#2145, #2594): a person shown beside content opens
/// through ONE contract (`PersonOpening`, MediaUI), and its tap pushes the
/// profile (`.profile(id, stub:)`, routed by the screen's view model). There
/// is no profile card and no hold any more (the owner, 2026-11-28).
///
/// - Every host of a person beside content, named below, opens through the
///   contract and wires no long press of its own: a person takes a tap only.
/// - No source under `App/` or `Packages/` (tests excluded) brings back the
///   card's route, its sheet, its builder, or the hold and its VoiceOver
///   stand-in.
///
/// A repository guard (`RepoGuards`, #2371): every pull request runs it.
struct PersonOpeningGuardTests {
    /// The hosts of a person beside content → who they show.
    static let hosts: [String: String] = [
        "Packages/Core/PostGrid/Sources/PostGrid/Cells/PostAuthorBandView.swift":
            "a post's author band in the lists and shelves",
        "Packages/Core/PostGrid/Sources/PostGrid/Cells/PostHistoryRowCell.swift":
            "a History row's author",
        "Packages/Core/PostSurfaces/Sources/PostSurfaces/SnapAuthorIdentityView.swift":
            "the full-screen post's author pill, a conversation's correspondent",
        "Packages/Core/ThreadKit/Sources/ThreadKit/CommentRowView.swift":
            "a text page's caption face",
    ]

    /// Shapes the removal retired (#2594): the card's route and sheet, its
    /// builder, and the hold with its VoiceOver action.
    static let retired = [
        ".profileCard(", "ProfileCardViewController", "makeProfileCardViewController",
        "PersonHold", "openProfileActionName",
    ]

    /// `text` without its comment lines: a comment may name what it retired.
    static func code(_ text: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
    }

    @Test func everyHostOpensThroughTheContractAndTakesNoHold() throws {
        var problems: [String] = []
        for (path, who) in Self.hosts.sorted(by: { $0.key < $1.key }) {
            let text = try String(contentsOf: RepoRoot.url.appendingPathComponent(path), encoding: .utf8)
            let code = Self.code(text)
            if !code.contains("PersonOpening(on:") {
                problems.append("\(path) (\(who)): opens a person without `PersonOpening`")
            }
            if code.contains("UILongPressGestureRecognizer") {
                problems.append("\(path) (\(who)): a person takes a hold again — a tap pushes the profile, nothing else")
            }
        }
        #expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
    }

    @Test func noSourceBringsTheCardOrTheHoldBack() {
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
        #expect(offenders.isEmpty, "the profile card and the hold on a person are gone (#2594): \(offenders.sorted())")
    }

    @Test func theScanSkipsComments() {
        #expect(!Self.code("// .profileCard( was the card's route").contains(".profileCard("))
        #expect(Self.code("router.route(to: .profileCard(id, stub: nil))").contains(".profileCard("))
    }
}
