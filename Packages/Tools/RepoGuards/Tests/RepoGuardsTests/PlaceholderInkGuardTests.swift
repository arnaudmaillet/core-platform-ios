import Foundation
import RepoGuards
import Testing

/// ONE INK FOR EVERY PLACEHOLDER (#3136, the owner 2026-12-23): an input asks
/// DesignSystem's `PlaceholderInk` for it by its ground. "Add a comment…"
/// was black at 70 % in the page's toolbar and the system's faint grey in the
/// composer a tap opened from it; each hand-drawn placeholder picked its own.
///
/// So production code outside `PlaceholderInk.swift` holds none of:
/// - the system's placeholder grey, `.placeholderText`;
/// - `attributedPlaceholder`, which carries an ink of its own;
/// - an ink of its own on something named a placeholder:
///   `placeholder.textColor = …`, `let placeholderInk = …`, unless it is
///   `PlaceholderInk`'s;
/// - `field.placeholder = …`, which UIKit draws in that same faint grey:
///   a text field takes its words through `setPlaceholder(_:on:)`.
///
/// Allowed: a SEARCH BAR's `placeholder`. The system draws it in the
/// secondary grey already. The receiver says it is one: `searchBar`,
/// `searchField`, or a name declared as one in the file
/// (`let bar = controller.searchBar`, `let field = UISearchTextField()`).
///
/// A repository guard (`RepoGuards`, #2371): every pull request runs it.
struct PlaceholderInkGuardTests {
    /// Where the contract lives.
    static let contract = "Packages/Core/DesignSystem/Sources/DesignSystem/Foundation/PlaceholderInk.swift"

    /// Whether `path` (repository-relative) is code this guard reads.
    static func isScanned(_ path: String) -> Bool {
        guard path.hasSuffix(".swift"), path != contract else { return false }
        return !["/Tests/", "/.build/", "/Generated/", "UITests/"].contains { path.contains($0) }
    }

    /// What `source` writes by hand, for the failure message.
    static func breaches(_ source: String) -> [String] {
        // Most files name no placeholder: nothing to strip nor to match.
        guard source.contains("laceholder") else { return [] }
        let code = EmptyActionGuardTests.strippingLineComments(source)
        var found: [String] = []
        for line in code.split(separator: "\n") where line.contains("laceholder") {
            let text = line.trimmingCharacters(in: .whitespaces)
            if writesAnInk(text) || givesAPlainPlaceholder(text, in: code) { found.append(text) }
        }
        return found
    }

    /// The inks that are not the contract's, whatever else the line says.
    static let foreignInks = [#"\.placeholderText\b(?!\()"#, #"\battributedPlaceholder\b"#]

    /// An ink of its own on something named a placeholder:
    /// `placeholderLabel.textColor =`, `static let placeholderInk`,
    /// `func mediaPlaceholderInk(`.
    static let ownInks = [
        #"[pP]laceholder\w*[?!]?\.textColor\s*=[^=]"#,
        #"\b(let|var|func)\s+\w*[pP]laceholder(Ink|Colou?r|Tint)\b"#,
    ]

    /// An ink that is not the contract's.
    static func writesAnInk(_ line: String) -> Bool {
        func matches(_ patterns: [String]) -> Bool {
            patterns.contains { line.range(of: $0, options: .regularExpression) != nil }
        }
        return matches(foreignInks) || (!line.contains("PlaceholderInk.") && matches(ownInks))
    }

    /// `x.placeholder = "…"` on something that is not a search bar.
    static func givesAPlainPlaceholder(_ line: String, in code: String) -> Bool {
        let assignment = #"\w+[?!]?\.placeholder\s*=[^=]"#
        guard let match = line.range(of: assignment, options: .regularExpression) else { return false }
        let receiver = String(line[match].prefix { $0.isLetter || $0.isNumber || $0 == "_" })
        // A value keeping its own words (`self.placeholder = placeholder`).
        if receiver == "self" || ["searchBar", "searchField"].contains(receiver) { return false }
        let declared = #"\b(let|var)\s+"# + receiver + #"\b[^\n]*(\.searchBar\b|UISearchBar\(|UISearchTextField\()"#
        return code.range(of: declared, options: .regularExpression) == nil
    }

    @Test func everyPlaceholderTakesTheContractsInk() throws {
        let root = RepoRoot.url
        var read = 0
        var problems: [String] = []
        for top in ["App", "Packages"] {
            guard let walker = FileManager.default.enumerator(atPath: root.appendingPathComponent(top).path) else {
                continue
            }
            for case let path as String in walker where Self.isScanned("\(top)/\(path)") {
                let text = try String(contentsOf: root.appendingPathComponent("\(top)/\(path)"), encoding: .utf8)
                read += 1
                problems += Self.breaches(text).map { "\(top)/\(path): \($0)" }
            }
        }
        #expect(read > 100, "the guard reads no source: \(root.path)")
        #expect(
            problems.isEmpty,
            """
            a placeholder's ink is `PlaceholderInk`'s, by its ground (`PlaceholderInk.color(on:)`), and a text \
            field's words go through `setPlaceholder(_:on:)`:
            \(problems.sorted().joined(separator: "\n"))
            """
        )
        let home = root.appendingPathComponent(Self.contract)
        #expect(FileManager.default.fileExists(atPath: home.path), "the contract moved: \(Self.contract)")
    }

    @Test func theScanFindsTheShapes() {
        for shape in [
            "placeholder.textColor = .placeholderText",
            "placeholder.textColor = .secondaryLabel",
            "placeholderLabel.textColor = UIColor.label.withAlphaComponent(0.7)",
            "static let placeholderInk = UIColor.label.withAlphaComponent(0.7)",
            "static func mediaPlaceholderInk(for ground: Ground) -> UIColor {",
            "attributes: [.font: font, .foregroundColor: UIColor.placeholderText]",
            "field.attributedPlaceholder = NSAttributedString(string: words)",
            "field.placeholder = \"Email\"",
            "phoneCell.textField.placeholder = selected.format(",
            "alert.textFields?.first?.placeholder = \"Code\"",
        ] {
            #expect(!Self.breaches(shape).isEmpty, "missed: \(shape)")
        }
    }

    @Test func theScanLeavesTheRestAlone() {
        for shape in [
            "placeholder.textColor = PlaceholderInk.color(on: .page)",
            "field.setPlaceholder(\"Email\")",
            "searchBar.placeholder = \"Search profiles\"",
            "searchController.searchBar.placeholder = \"\"",
            "let bar = controller.searchBar\nbar.placeholder = Self.searchPlaceholder",
            "private let field = UISearchTextField()\nfield.placeholder = \"Search for a place\"",
            "self.placeholder = placeholder",
            "if phase == .placeholder { return }",
            "placeholder.text = \"Add a message…\"",
            "// field.placeholder = in .placeholderText",
        ] {
            #expect(Self.breaches(shape).isEmpty, "refused: \(shape)")
        }
        #expect(!Self.isScanned(Self.contract))
        #expect(!Self.isScanned("Packages/Core/ThreadKit/Tests/ThreadKitTests/ComposerOneLookTests.swift"))
        #expect(Self.isScanned("Packages/Core/ShareSheet/Sources/ShareSheet/ShareSendSection.swift"))
    }
}
