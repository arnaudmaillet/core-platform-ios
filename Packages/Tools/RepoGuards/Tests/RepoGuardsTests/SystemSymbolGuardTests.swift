import Foundation
import RepoGuards
import Testing

/// No SF Symbol in what the app ships (#2959): every glyph is the owner's
/// (`AppSymbol`, #2954), apart from the ones listed below.
///
/// `IconFamilyGuardTests` keeps `UIImage(systemName:)` out of call sites, but
/// a system name can still reach `UIImage.symbol(named:)` through a constant
/// or a helper: some 200 of them lived that way until the inventory of
/// 2026-12-13. So the guard reads **every string literal** and compares it
/// with the system's names (`dev/symbols/sf-symbol-names.txt`), as the
/// inventory did.
///
/// - **A dotted name** (`"eye.slash"`) is a symbol wherever it is written.
/// - **A single word** (`"flag"`) is often something else, a media kind or a
///   query key. It counts when its line hands it to a symbol
///   (`symbol(named:`, `symbol:`, `systemName:`…), or when it is a word only
///   a symbol has (`"xmark"`).
///
/// Left out, as in the inventory: comments, tests, `#if DEBUG` code, the
/// debug packages. What UIKit draws by itself (a menu's checkmark, a row's
/// disclosure arrow) names nothing here, so it never comes up.
///
/// ⚠️ A name built at run time (`"\(kind).fill"`) is not seen. The app builds
/// none today.
///
/// A repository guard (`RepoGuards`, #2371): every pull request runs it, on
/// Linux, where the system's own list does not exist: hence the file, written
/// by `dev/symbols/list-sf-symbols.py`.
struct SystemSymbolGuardTests {
    /// The system symbols the app keeps, each with its reason.
    static let allowed: [String: String] = [
        "apple.logo": "Sign in with Apple: Apple's guidelines ask for their mark",
        "g.circle": "Google's mark on its sign-in button",
        "circle": "never drawn: AppButton measures an image icon against it",
    ]

    /// Single words that name a symbol and nothing else in this code.
    static let symbolOnlyWords: Set<String> = [
        "xmark", "checkmark", "ellipsis", "waveform", "gearshape", "magnifyingglass", "paperplane", "questionmark",
        "exclamationmark", "mappin",
    ]

    static let folders = ["Packages/Core/DebugTools/", "Packages/Core/CoreNavigation/Sources/DebugDashboard/", "Packages/Tools/"]

    struct Use: Equatable {
        let name: String
        let line: Int
    }

    static func systemNames() throws -> Set<String> {
        let url = RepoRoot.url.appendingPathComponent("dev/symbols/sf-symbol-names.txt")
        return Set(try String(contentsOf: url, encoding: .utf8).split(separator: "\n").map(String.init))
    }

    /// `url` from the repository's root. ⚠️ Both sides resolved: under
    /// `/tmp` the walk answers `/private/tmp`, the root does not.
    static func relativePath(of url: URL) -> String {
        let root = RepoRoot.url.resolvingSymlinksInPath().path + "/"
        let path = url.resolvingSymlinksInPath().path
        return path.hasPrefix(root) ? String(path.dropFirst(root.count)) : path
    }

    /// The system symbols `text` names in the code it ships.
    static func uses(in text: String, names: Set<String>) throws -> [Use] {
        let literal = try NSRegularExpression(pattern: #""([a-z0-9]+(?:\.[a-z0-9]+)*)""#)
        var found: [Use] = []
        // One entry per open `#if`: whether its current branch is debug only.
        var branches: [Bool] = []
        for (index, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            let code = line.drop { $0 == " " }
            if code.hasPrefix("#if") {
                branches.append(code.contains("DEBUG") && !code.contains("!DEBUG"))
            } else if code.hasPrefix("#else") {
                if branches.popLast() != nil { branches.append(false) }
            } else if code.hasPrefix("#endif") {
                _ = branches.popLast()
            }
            guard code.contains("\""), !code.hasPrefix("//"), !branches.contains(true) else { continue }
            let shipped = String(code.components(separatedBy: " // ").first ?? "")
            for match in literal.matches(in: shipped, range: NSRange(shipped.startIndex..., in: shipped)) {
                guard let range = Range(match.range(at: 1), in: shipped) else { continue }
                let name = String(shipped[range])
                guard names.contains(name) else { continue }
                if name.contains(".") || symbolOnlyWords.contains(name) || handsASymbol(shipped, before: range.lowerBound) {
                    found.append(Use(name: name, line: index + 1))
                }
            }
        }
        return found
    }

    /// Whether the last argument opened before `index` takes a symbol's name.
    private static func handsASymbol(_ line: String, before index: String.Index) -> Bool {
        let head = line[..<index].lowercased()
        return ["symbol(named:", "symbol:", "symbolname:", "systemname:", "systemimage:", "glyph:", "symbol ="]
            .contains { head.contains($0) }
    }

    @Test func theAppNamesNoSystemSymbol() throws {
        let names = try Self.systemNames()
        #expect(names.count > 9_000, "the list of system names is cut short: \(names.count)")
        var found: [String] = []
        var seen: Set<String> = []
        for folder in ["App", "Packages"] {
            for url in RepoSources.swiftFiles(under: RepoRoot.url.appendingPathComponent(folder)) {
                let path = Self.relativePath(of: url)
                guard !path.contains("/Tests/"), !Self.folders.contains(where: path.hasPrefix) else { continue }
                for use in try Self.uses(in: RepoSources.text(of: url), names: names) {
                    seen.insert(use.name)
                    if Self.allowed[use.name] == nil { found.append("\(path):\(use.line) \"\(use.name)\"") }
                }
            }
        }
        #expect(found.isEmpty, "draw the owner's glyph (AppSymbol; the name table is in dev/symbols/family/README.md): \(found.sorted())")
        let unused = Set(Self.allowed.keys).subtracting(seen)
        #expect(unused.isEmpty, "the app no longer names these: drop them from the list \(unused.sorted())")
    }

    @Test func theGuardReadsNamesNotWords() throws {
        let names: Set<String> = ["eye.slash", "flag", "photo", "xmark", "ladybug.fill"]
        let source = """
        static let hidden = "eye.slash"
        let kind = "photo"
        show(UIImage.symbol(named: "flag"))
        let close = "xmark"
        // "eye.slash" was here
        #if DEBUG
        let bug = "ladybug.fill"
        #else
        let shipped = "eye.slash"
        #endif
        #if !DEBUG
        let release = "eye.slash"
        #endif
        let own = "core.eye.slash"
        """
        #expect(try Self.uses(in: source, names: names) == [
            Use(name: "eye.slash", line: 1), Use(name: "flag", line: 3), Use(name: "xmark", line: 4),
            Use(name: "eye.slash", line: 9), Use(name: "eye.slash", line: 12),
        ])
    }
}
