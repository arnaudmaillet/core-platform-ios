import Foundation
import RepoGuards
import Testing

/// ONE FIELD FOR EVERY FORM (#3185, the owner 2026-12-28): a screen that asks
/// for words declares a `FormField` (DesignSystem) and styles nothing. A dozen
/// screens each built their own: three looks, two heights, a placeholder, a
/// clear button and an error redone, or missing, on each.
///
/// So production code builds no `UITextField` and no text view outside the
/// shared inputs: not by its initializer, not by a subclass, nor SwiftUI's.
///
/// - `exceptions` are not forms: each says why.
/// - `toMigrate` are the forms still on their own. Its numbers only go down.
/// - Apple's search fields (`UISearchTextField`) and an alert's field
///   (`addTextField`) are the system's look: not read.
///
/// A repository guard (`RepoGuards`, #2371): every pull request runs it.
struct FormFieldGuardTests {
    /// Path → how many inputs it may build, and why they are not a form's.
    static let exceptions: [String: (count: Int, reason: String)] = [
        "Packages/Core/DesignSystem/Sources/DesignSystem/Components/FormField/FormInputs.swift":
            (2, "the shared field's own inputs"),
        "Packages/Core/DesignSystem/Sources/DesignSystem/Components/SelectableTextOverlay.swift":
            (1, "text to read and select, never written"),
        "Packages/Core/EmoteKit/Sources/EmoteKit/EmoteTextView.swift":
            (1, "the write bar's text view, with its emotes"),
        "Packages/Core/ThreadKit/Sources/ThreadKit/CommentsInputBar.swift":
            (3, "the write bar: its field, and two that only measure a line"),
        "Packages/Core/CoreNavigation/Sources/DebugDashboard/FrameRateOverlay.swift":
            (1, "a debug tool"),
        "Packages/Features/Auth/Sources/Auth/MethodSelectionViewController.swift":
            (1, "the legal line, to read: its links are tapped"),
        "Packages/Features/Settings/Sources/Settings/Views/Settings/AcknowledgementsViewController.swift":
            (1, "a licence, to read"),
        "Packages/Features/Upload/Sources/Upload/Views/MediaTextComposerView.swift":
            (1, "text drawn on a photo"),
    ]

    /// Path → how many inputs its form still builds itself.
    static let toMigrate: [String: Int] = [
        // The profile, the groups and the channels.
        "Packages/FeatureInterfaces/ProfileData/Sources/ProfileData/Views/EditFieldViewController.swift": 2,
        "Packages/Features/Profile/Sources/Profile/Views/EditLinksViewController.swift": 2,
        "Packages/Features/Chat/Sources/Chat/Channels/ChannelCreationViewController.swift": 2,
        "Packages/Features/Chat/Sources/Chat/Groups/GroupNameViewController.swift": 1,
        "Packages/Features/Chat/Sources/Chat/Info/ConversationEditViewController.swift": 2,
        // Sign-in, a new post's title and caption, the share sheet's note: last.
        "Packages/Features/Auth/Sources/Auth/Views/CredentialTextField.swift": 1,
        "Packages/Features/Upload/Sources/Upload/Views/NewPostCells.swift": 2,
        "Packages/Core/ShareSheet/Sources/ShareSheet/ShareSendSection.swift": 1,
    ]

    /// An input built, or a class made from one.
    private static let shapes = [
        #"\b(UITextField|UITextView|EmoteTextView)(\.init)?\("#,
        #":\s*(UITextField|UITextView|EmoteTextView)[?!]?\s*=\s*\.init\("#,
        #"\bclass\s+\w+\s*:\s*(UITextField|UITextView|EmoteTextView)\b"#,
        #"(?<![\w.])(TextField|SecureField|TextEditor)\("#,
    ].map { shape in
        guard let expression = try? NSRegularExpression(pattern: shape) else { fatalError("not a pattern: \(shape)") }
        return expression
    }

    /// The lines of `source` that build an input.
    static func inputs(in source: String) -> [String] {
        // Most files hold none: nothing to strip nor to match.
        guard source.contains("TextField") || source.contains("TextView") || source.contains("TextEditor")
            || source.contains("SecureField") else { return [] }
        return EmptyActionGuardTests.strippingLineComments(source).split(separator: "\n").compactMap { line in
            let text = String(line)
            let whole = NSRange(text.startIndex..., in: text)
            let built = shapes.contains { $0.firstMatch(in: text, range: whole) != nil }
            return built ? text.trimmingCharacters(in: .whitespaces) : nil
        }
    }

    private static func found() throws -> [String: [String]] {
        let root = RepoRoot.url
        var result: [String: [String]] = [:]
        for folder in ["App", "Packages"] {
            for file in RepoSources.swiftFiles(under: root.appendingPathComponent(folder)) {
                let path = String(file.resolvingSymlinksInPath().path.dropFirst(root.path.count + 1))
                guard !["/Tests/", "/.build/", "/Generated/"].contains(where: { path.contains($0) }) else { continue }
                let lines = inputs(in: try RepoSources.text(of: file))
                if !lines.isEmpty { result[path] = lines }
            }
        }
        return result
    }

    @Test func aFormUsesTheSharedField() throws {
        let found = try Self.found()
        #expect(!found.isEmpty, "the guard reads no source")
        var problems: [String] = []
        for (path, lines) in found {
            let allowed = Self.exceptions[path]?.count ?? Self.toMigrate[path] ?? 0
            if lines.count > allowed {
                problems.append("\(path): \(lines.count) built, \(allowed) allowed — declare a `FormField`: \(lines)")
            }
        }
        for (path, count) in Self.toMigrate.merging(Self.exceptions.mapValues(\.count), uniquingKeysWith: { first, _ in first }) {
            let left = found[path]?.count ?? 0
            if left < count { problems.append("\(path): \(left) built, \(count) on the list — lower it, or remove it at 0") }
        }
        #expect(
            problems.isEmpty,
            """
            a form asks for its words with DesignSystem's `FormField`; a message with `CommentsInputBar`; a search \
            with `UISearchTextField`:
            \(problems.sorted().joined(separator: "\n"))
            """
        )
    }

    @Test func theScanFindsTheShapes() {
        for shape in [
            "private let field = UITextField()",
            "let view = UITextView(frame: view.bounds)",
            "let view = UITextView.init(frame: .zero)",
            "private let field: UITextField = .init()",
            "final class CodeField: UITextField {",
            "open class Editor : UITextView, Growing {",
            "let field = EmoteTextView()",
            "TextField(\"Name\", text: $name)",
            "    SecureField(\"Password\", text: $password)",
        ] {
            #expect(Self.inputs(in: shape).count == 1, "missed: \(shape)")
        }
    }

    @Test func theScanLeavesTheRestAlone() {
        for shape in [
            "private let search = UISearchTextField()",
            "alert.addTextField { field in",
            "alert.textFields?.first?.text",
            "weak var textField: UITextField?",
            "func configure(_ field: UITextField) {",
            "if let field = view as? UITextField { return field }",
            "let cell = TextFieldCell()",
            "let field = FormField(.init(name: \"Email\"))",
            "// let field = UITextField()",
            "extension UITextField {",
        ] {
            #expect(Self.inputs(in: shape).isEmpty, "refused: \(shape)")
        }
    }
}
