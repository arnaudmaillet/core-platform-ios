import Foundation
import RepoGuards
import Testing

/// ⚠️ ONE PLACE DECIDES A HERO'S LOOK (#3129): the destination's ground, read
/// and handed over by `HeroGround`. A participant that picks its own look is
/// right until its data or its host comes late, and then flies in the
/// presenter's for a moment.
///
/// A repository guard (`RepoGuards`, #2371): every pull request runs it.
struct HeroGroundGuardTests {
    /// The engine's files that may name an interface style, and why.
    static let engine: [String: String] = [
        "HeroGround.swift": "the one reader of the destination's ground",
        "ArrivalInvariants.swift": "reads the bars' style, to check that none is left lent",
    ]

    /// The files that may style a navigation bar or a toolbar, and why.
    static let bars: [String: String] = [
        "SnapChromeTheme.swift": "the reader's lender, told by the hero, by its settles and by late glass",
    ]

    /// `code` names an interface style, comments left out.
    static func namesAStyle(_ line: String) -> Bool {
        code(line).range(of: "serInterfaceStyle") != nil
    }

    /// `line` writes a bar's style.
    static func stylesABar(_ line: String) -> Bool {
        code(line).range(
            of: #"(navigationBar|toolbar)[?!]?\.overrideUserInterfaceStyle\s*=[^=]"#, options: .regularExpression
        ) != nil
    }

    private static func code(_ line: String) -> String {
        line.replacingOccurrences(of: #"//.*$"#, with: "", options: .regularExpression)
    }

    @Test func theGuardSeesAStyleAndNotAComment() {
        #expect(Self.namesAStyle("        card.overrideUserInterfaceStyle = .dark"))
        #expect(!Self.namesAStyle("        /// Not `overrideUserInterfaceStyle`."))
        #expect(Self.stylesABar("        nav?.toolbar.overrideUserInterfaceStyle = .dark"))
        #expect(!Self.stylesABar("        require(nav.toolbar.overrideUserInterfaceStyle == .unspecified)"))
    }

    @Test func noOtherFileOfTheEngineDecidesALook() throws {
        let found = try Self.offenders(
            in: ["Packages/Core/CoreNavigation/Sources/Transitions"], allowed: Self.engine, Self.namesAStyle
        )
        #expect(found.isEmpty, "a look decided inside the hero — read `zoomGround` through `HeroGround`: \(found)")
    }

    @Test func onlyTheLenderStylesTheBars() throws {
        let found = try Self.offenders(in: ["App", "Packages"], allowed: Self.bars, Self.stylesABar)
        #expect(found.isEmpty, "the stack's bars styled outside the lender, which hands them back: \(found)")
    }

    private static func offenders(
        in folders: [String], allowed: [String: String], _ offends: (String) -> Bool
    ) throws -> [String] {
        var found: [String] = []
        var read = 0
        for folder in folders {
            let enumerator = FileManager.default.enumerator(
                at: RepoRoot.url.appendingPathComponent(folder), includingPropertiesForKeys: nil
            )
            while let url = enumerator?.nextObject() as? URL {
                let path = url.path
                guard url.pathExtension == "swift", !path.contains("/Tests/"), !path.contains("/.build/"),
                      allowed[url.lastPathComponent] == nil else { continue }
                read += 1
                let lines = try String(contentsOf: url, encoding: .utf8).components(separatedBy: "\n")
                for (number, line) in lines.enumerated() where offends(line) {
                    found.append("\(url.lastPathComponent):\(number + 1)")
                }
            }
        }
        #expect(read > 0, "nothing scanned in \(folders)")
        return found
    }
}
