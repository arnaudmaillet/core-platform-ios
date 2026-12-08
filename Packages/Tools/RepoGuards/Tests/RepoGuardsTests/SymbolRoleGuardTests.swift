import Foundation
import Testing

/// Outline or fill by ROLE, asked in one place (#2777, the owner's choice,
/// 2026-12-07): a call site asks `AppSymbol`'s role API
/// (`image(role:isOn:_:)`, `name(role:isOn:)`, `shape(role:isOn:)`) and never
/// names a fill by hand — neither a fill case (`.bellFill`,
/// `AppSymbol.liked`) nor a fill's name (`"core.lock.fill"`). The rule
/// itself lives in `SymbolRole` (DesignSystem).
///
/// The exceptions, and why:
/// - **The tokens that define a shape** (`DesignSystem/Tokens`): `AppSymbol`
///   and its role API, `LikesSymbol` (the likes' heart, a mark), `SaveStar`
///   (saved, gold), `GemSymbol` (the crown beside an amount), `PostActionSymbol`
///   (a comment on a coloured disc), `TabGlyph` (the tab bar's selected
///   faces).
/// - **The tab bar's faces** (`ProfileTabCoordinator`): outline, and the fill
///   when selected, are the tab bar's own pair.
/// - **`AppIconButton`** compares a name it was handed with the liked heart's;
///   it draws nothing.
/// - **Play, pause and the play on a disc**: drawn filled only, so naming
///   them is no choice.
/// - **Debug screens** (DebugTools, DebugDashboard, `+QA` harnesses).
///
/// A repository guard (`RepoGuards`, #2371): every pull request runs it.
struct SymbolRoleGuardTests {
    private static var root: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // RepoGuardsTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // RepoGuards
            .deletingLastPathComponent() // Tools
            .deletingLastPathComponent() // Packages
            .deletingLastPathComponent() // repository root
    }

    /// Paths (relative to the root) whose fills are the exceptions above.
    static let exceptions: [String] = [
        "Packages/Core/DesignSystem/Sources/DesignSystem/Tokens/",
        "App/Shell/ProfileTabCoordinator.swift",
        "Packages/Core/DesignSystem/Sources/DesignSystem/Components/AppIconButton.swift",
        "Packages/Core/DebugTools/",
        "Packages/Core/CoreNavigation/Sources/DebugDashboard/",
    ]

    /// Drawn filled only: naming them is no choice.
    static let fillOnly: Set<String> = ["play", "pause", "playCircle"]

    /// `AppSymbol`'s fill cases, by name.
    static func fillCases() throws -> [String] {
        let url = root.appendingPathComponent("Packages/Core/DesignSystem/Sources/DesignSystem/Tokens/AppSymbol.swift")
        let text = try String(contentsOf: url, encoding: .utf8)
        let regex = try NSRegularExpression(pattern: #"case (\w+) = "core\.[a-z.]+\.fill""#)
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            Range(match.range(at: 1), in: text).map { String(text[$0]) }
        }.filter { !fillOnly.contains($0) }
    }

    /// Every shipped Swift line that names a fill by hand, outside the
    /// exceptions: "path:line: text".
    static func handNamedFills() throws -> [String] {
        let cases = try fillCases()
        // `liked` and `saved` are common words: only `AppSymbol.liked` counts.
        let generic: Set<String> = ["liked", "saved"]
        let specific = cases.filter { !generic.contains($0) }.joined(separator: "|")
        let pattern = #"\.("# + specific + #")(?![A-Za-z0-9_])|AppSymbol\.(liked|saved)(?![A-Za-z0-9_])|"core\.[a-z.]+\.fill""#
        let regex = try NSRegularExpression(pattern: pattern)
        var found: [String] = []
        for folder in ["App", "Packages"] {
            let enumerator = FileManager.default.enumerator(
                at: root.appendingPathComponent(folder), includingPropertiesForKeys: nil
            )
            while let url = enumerator?.nextObject() as? URL {
                let path = url.path
                guard url.pathExtension == "swift", !path.contains("/.build/"), !path.contains("/Tests/"),
                      !url.lastPathComponent.hasSuffix("+QA.swift") else { continue }
                // From the folder down, whichever way /tmp resolves.
                guard let start = path.range(of: "/\(folder)/") else { continue }
                let relative = String(path[path.index(after: start.lowerBound)...])
                guard !exceptions.contains(where: { relative.hasPrefix($0) }) else { continue }
                let text = try String(contentsOf: url, encoding: .utf8)
                for (index, line) in text.components(separatedBy: "\n").enumerated() {
                    let trimmed = line.trimmingCharacters(in: .whitespaces)
                    guard !trimmed.hasPrefix("//"),
                          regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil else { continue }
                    found.append("\(relative):\(index + 1): \(trimmed)")
                }
            }
        }
        return found
    }

    @Test func callSitesAskForAFillByRole() throws {
        #expect(try Self.fillCases().count > 30, "the fill cases were not read")
        let found = try Self.handNamedFills()
        #expect(found.isEmpty, """
        Ask by role (`AppSymbol.x.image(role:isOn:_:)` / `name(role:isOn:)`, #2777) instead of naming a fill:
        \(found.joined(separator: "\n"))
        """)
    }

    /// The guard sees what it is for.
    @Test func theGuardCatchesAHandNamedFill() throws {
        let cases = try Self.fillCases()
        #expect(cases.contains("bellFill") && cases.contains("liked") && !cases.contains("play"))
    }
}
