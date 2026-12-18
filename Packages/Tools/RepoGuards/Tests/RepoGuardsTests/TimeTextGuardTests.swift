import Foundation
import RepoGuards
import Testing

/// ONE TIME CONTRACT (#3028): a screen declares a time's ROLE (`TimeRole`:
/// `age`, `spokenAge`, `clock`, `day`, `date`, `dateTime`…) and DesignSystem's
/// `TimeText` turns it into words. About 40 sites formatted time on their
/// own, in at least 8 registers: the same instant read "52d" on one tab,
/// "52w" on the next and "Jun 7" on a grid tile, "Today" was written five
/// times, and "ago" was glued to a time by hand where nothing can translate
/// it.
///
/// So production code outside `DesignSystem/Formatting` holds none of:
/// - a formatter of its own: `DateFormatter(`, `RelativeDateTimeFormatter(`,
///   `.formatted(date:`, `.formatted(.dateTime`, `DateFormatter.localizedString`;
/// - a day word or an age phrase: the literal `"Today"` or `"Yesterday"`
///   (`TimeText.today`, `TimeText.yesterday`, or the `day` role), or a
///   string with ` ago` in it (the `spokenAge` role, a `TimePhrase`).
///
/// Allowed: debug code (`DebugTools`, `DebugDashboard`, a `Debug` folder or
/// file), tests, the mocks, the generated contracts, and durations — a
/// `DateComponentsFormatter`, which none of the shapes matches. A string
/// that only names a span in a sentence argues its case in `sentences`.
///
/// A repository guard (`RepoGuards`, #2371): every pull request runs it.
struct TimeTextGuardTests {
    /// Where the contract lives: the only production code that formats time.
    static let contract = "Packages/Core/DesignSystem/Sources/DesignSystem/Formatting/"

    /// The formatter calls a site may not make.
    static let formatterShapes = [
        #"\bDateFormatter\("#,
        #"\bRelativeDateTimeFormatter\("#,
        #"\.formatted\(date:"#,
        #"\.formatted\(\.dateTime"#,
        #"\bDateFormatter\.localizedString"#,
    ]

    /// File name → why a string of its says "ago" without formatting a time.
    static let sentences: [String: String] = [
        "RecentlyDeletedViewController.swift":
            "a fixed span of the deletion policy (\"more than 30 days ago\"), a duration in a sentence, no instant to format",
    ]

    /// Whether `path` (repository-relative) is production code this guard reads.
    static func isScanned(_ path: String) -> Bool {
        guard path.hasSuffix(".swift"), !path.hasPrefix(contract) else { return false }
        let exempt = ["/Tests/", "UITests/", "/.build/", "/Generated/", "Mock", "/Debug", "Fixtures"]
        return !exempt.contains { path.contains($0) }
    }

    /// `source` without its `//` comments: a comment may quote a shape.
    static func code(_ source: String) -> String {
        EmptyActionGuardTests.strippingLineComments(source)
    }

    /// The string literals of `code`, quotes included.
    static func literals(_ code: String) -> [Substring] {
        code.matches(of: #/"(?:[^"\\\n]|\\.)*"/#).map { code[$0.range] }
    }

    /// The shapes `source` breaks the contract with, for the failure message.
    static func breaches(_ source: String) -> [String] {
        let code = Self.code(source)
        var found: [String] = formatterShapes.filter { code.range(of: $0, options: .regularExpression) != nil }
        for literal in literals(code) {
            if literal == #""Today""# || literal == #""Yesterday""# { found.append(String(literal)) }
            if literal.range(of: #" ago\b"#, options: .regularExpression) != nil { found.append(String(literal)) }
        }
        return found
    }

    /// Every production source under `App/` and `Packages/`, by repository-relative path.
    static func sources() -> [String] {
        let root = RepoRoot.url
        var found: [String] = []
        for top in ["App", "Packages"] {
            guard let walker = FileManager.default.enumerator(atPath: root.appendingPathComponent(top).path) else {
                continue
            }
            for case let path as String in walker where isScanned("\(top)/\(path)") {
                found.append("\(top)/\(path)")
            }
        }
        return found
    }

    @Test func timeIsFormattedByTheContractAlone() throws {
        let root = RepoRoot.url
        let sources = Self.sources()
        #expect(sources.count > 100, "the guard reads no source: \(root.path)")
        var problems: [String] = []
        var arguedFound: Set<String> = []
        for file in sources {
            let text = try String(contentsOf: root.appendingPathComponent(file), encoding: .utf8)
            var breaches = Self.breaches(text)
            let name = (file as NSString).lastPathComponent
            if Self.sentences[name] != nil {
                let before = breaches.count
                breaches.removeAll { $0.range(of: #" ago\b"#, options: .regularExpression) != nil }
                if breaches.count < before { arguedFound.insert(name) }
            }
            if !breaches.isEmpty { problems.append("\(file): \(breaches.joined(separator: ", "))") }
        }
        #expect(
            problems.isEmpty,
            "format a time through its role (`TimeText.string(_:as:)`, `TimeText.phrase`), never a formatter or a day word of a site's own:\n\(problems.joined(separator: "\n"))"
        )
        let stale = Set(Self.sentences.keys).subtracting(arguedFound)
        #expect(stale.isEmpty, "these no longer say \"ago\" — drop them from `sentences`: \(stale.sorted())")
    }

    @Test func theScanFindsTheShapes() {
        #expect(!Self.breaches(#"let formatter = DateFormatter()"#).isEmpty)
        #expect(!Self.breaches(#"let relative = RelativeDateTimeFormatter()"#).isEmpty)
        #expect(!Self.breaches(#"date.formatted(date: .abbreviated, time: .omitted)"#).isEmpty)
        #expect(!Self.breaches(#"until.formatted(.dateTime.weekday())"#).isEmpty)
        #expect(!Self.breaches(#"DateFormatter.localizedString(from: date, dateStyle: .long, timeStyle: .none)"#).isEmpty)
        #expect(!Self.breaches(#"if same { return "Today" }"#).isEmpty)
        #expect(!Self.breaches(#"case .yesterday: "Yesterday""#).isEmpty)
        #expect(!Self.breaches(#"return "\(age) ago""#).isEmpty)
        #expect(!Self.breaches(#"let when = "Last used \(age) ago""#).isEmpty)
    }

    @Test func theScanLeavesTheRestAlone() {
        #expect(Self.breaches(#"let stamp = ISO8601DateFormatter().string(from: Date())"#).isEmpty)
        #expect(Self.breaches(#"let length = DateComponentsFormatter()"#).isEmpty)
        #expect(Self.breaches(#"// "Today", 3 days ago, via DateFormatter()"#).isEmpty)
        #expect(Self.breaches(#"let title = "Today's picks""#).isEmpty)
        #expect(Self.breaches(#"let words = "agony""#).isEmpty)
        #expect(Self.breaches(#"label.text = TimeText.string(date, as: .age)"#).isEmpty)
        #expect(!Self.isScanned("Packages/Core/DesignSystem/Sources/DesignSystem/Formatting/TimeText.swift"))
        #expect(!Self.isScanned("Packages/Core/DebugTools/Sources/DebugTools/DebugDashboardTools.swift"))
        #expect(!Self.isScanned("Packages/Features/Maps/Sources/Maps/Debug/Overlay/MapDebugEventLog.swift"))
        #expect(!Self.isScanned("Packages/Core/CoreNetworking/Sources/CoreNetworkingMocks/MockChatService.swift"))
        #expect(!Self.isScanned("Packages/Features/Chat/Tests/ChatTests/ChatTests.swift"))
        #expect(Self.isScanned("Packages/Features/Chat/Sources/Chat/Views/ConversationRowView.swift"))
    }
}
