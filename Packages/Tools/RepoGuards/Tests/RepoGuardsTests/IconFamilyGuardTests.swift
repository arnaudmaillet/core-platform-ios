import Foundation
import Testing

/// The owner's icon family, held in one place (#2693, the owner on the
/// device, 2026-12-03: "elles doivent toutes être utilisées au moins à un
/// endroit dans l'app … centraliser les icônes dans une logique commune").
///
/// - **One list**: `dev/symbols/family/manifest.json` names every file of
///   the owner's folder (`icones-famille`) and the symbol it is. The family's
///   recipe builds from it; this guard holds the set and the app to it.
/// - **Every icon is in the set**: each listed symbol is an asset of
///   `Symbols.xcassets` and a case of `AppSymbol`, its two drawings copied
///   beside its recipe.
/// - **Every icon is used**: each is drawn somewhere in the app (outline or
///   fill), by its name or its `AppSymbol` case, outside `AppSymbol` itself;
///   unless it waits for the owner to name its places (`awaitingPlaces`,
///   #2894: Log Out, which no site draws with a glyph yet, and the empty
///   frame, whose places the owner confirms first). Once drawn, it leaves
///   that list.
/// - **One way in**: no call site loads a symbol with `UIImage(systemName:)`;
///   every glyph comes through `AppSymbol` or `UIImage.symbol(named:)`, which
///   finds the app's own and the system's alike. A name handed to a component
///   then always draws, whichever set it is from.
/// - **The back button**: every bar appearance comes from
///   `BackIndicatorStyle.barAppearance()`, so a screen that sets its own keeps
///   the owner's chevron.
///
/// A repository guard (`RepoGuards`, #2371): every pull request runs it.
struct IconFamilyGuardTests {
    private static var root: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // RepoGuardsTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // RepoGuards
            .deletingLastPathComponent() // Tools
            .deletingLastPathComponent() // Packages
            .deletingLastPathComponent() // repository root
    }

    struct Entry {
        let file: String
        let folder: String
        let symbol: String
        let files: [String]
    }

    /// The built icons that wait for the owner to name their places.
    static func awaitingPlaces() throws -> [String] {
        let url = root.appendingPathComponent("dev/symbols/family/manifest.json")
        let json = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        return ((json["awaitingPlaces"] as? [[String: Any]]) ?? []).compactMap { $0["symbol"] as? String }
    }

    static func manifest() throws -> (entries: [Entry], pending: [String]) {
        let url = root.appendingPathComponent("dev/symbols/family/manifest.json")
        let json = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let lists = ((json["glyphs"] as? [[String: Any]]) ?? []) + ((json["builtElsewhere"] as? [[String: Any]]) ?? [])
        let entries = lists.compactMap { item -> Entry? in
            guard let file = item["file"] as? String, let folder = item["folder"] as? String,
                  let symbol = item["symbol"] as? String, let files = item["files"] as? [String] else { return nil }
            return Entry(file: file, folder: folder, symbol: symbol, files: files)
        }
        let pending = ((json["pending"] as? [[String: Any]]) ?? []).compactMap { $0["symbol"] as? String }
        return (entries, pending)
    }

    /// `AppSymbol`'s cases by raw value: `"core.lock"` → `lock`.
    static func cases() throws -> [String: String] {
        let url = root.appendingPathComponent("Packages/Core/DesignSystem/Sources/DesignSystem/Tokens/AppSymbol.swift")
        let text = try String(contentsOf: url, encoding: .utf8)
        let regex = try NSRegularExpression(pattern: #"case (\w+) = "(core\.[a-z.]+)""#)
        var cases: [String: String] = [:]
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let name = Range(match.range(at: 1), in: text), let raw = Range(match.range(at: 2), in: text) else { continue }
            cases[String(text[raw])] = String(text[name])
        }
        return cases
    }

    /// Every Swift file the app ships (no tests, no build products), by name
    /// and text.
    static func sources() throws -> [(name: String, text: String)] {
        var files: [(String, String)] = []
        for folder in ["App", "Packages"] {
            let enumerator = FileManager.default.enumerator(
                at: root.appendingPathComponent(folder), includingPropertiesForKeys: nil
            )
            while let url = enumerator?.nextObject() as? URL {
                let path = url.path
                guard url.pathExtension == "swift", !path.contains("/.build/"), !path.contains("/Tests/") else { continue }
                files.append((url.lastPathComponent, try String(contentsOf: url, encoding: .utf8)))
            }
        }
        return files
    }

    @Test func everyIconOfTheFamilyIsInTheSet() throws {
        let (entries, _) = try Self.manifest()
        #expect(entries.count >= 35, "the manifest lost glyphs: \(entries.count)")
        let cases = try Self.cases()
        let assets = Self.root.appendingPathComponent("Packages/Core/DesignSystem/Sources/DesignSystem/Resources/Symbols.xcassets")
        for entry in entries {
            for file in entry.files {
                let copy = Self.root.appendingPathComponent("dev/symbols/\(entry.folder)/source/\(file)")
                #expect(FileManager.default.fileExists(atPath: copy.path), "\(file) is not copied to dev/symbols/\(entry.folder)/source")
            }
            let asset = assets.appendingPathComponent("\(entry.symbol).symbolset")
            #expect(FileManager.default.fileExists(atPath: asset.path), "\(entry.symbol) is not in Symbols.xcassets")
            #expect(cases[entry.symbol] != nil, "\(entry.symbol) is not an AppSymbol case")
        }
    }

    /// Whether `entry` is drawn somewhere, by name or by case.
    static func isUsed(_ entry: Entry, cases: [String: String], all: String, typed: String) -> Bool {
        let names = [entry.symbol, entry.symbol + ".fill"]
        let caseNames = names.compactMap { cases[$0] }
        let byName = names.contains { all.contains("\"\($0)\"") }
        let byCase = caseNames.contains { name in
            all.range(of: #"AppSymbol\.\#(name)\b"#, options: .regularExpression) != nil
                || typed.range(of: #"[\s(\[,:]\.\#(name)\b"#, options: .regularExpression) != nil
        }
        return byName || byCase
    }

    @Test func everyIconOfTheFamilyIsUsed() throws {
        let (entries, _) = try Self.manifest()
        let awaiting = Set(try Self.awaitingPlaces())
        let cases = try Self.cases()
        // `AppSymbol` itself: its cases and its extensions (`AppSymbol+Lots`
        // names every lot glyph for its VoiceOver label, #2954).
        let files = try Self.sources().filter { $0.name != "AppSymbol.swift" && !$0.name.hasPrefix("AppSymbol+") }
        let all = files.map(\.text).joined(separator: "\n")
        /// The shorthand `.lock` counts only in a file that names `AppSymbol`.
        let typed = files.filter { $0.text.contains("AppSymbol") }.map(\.text).joined(separator: "\n")
        var unused: [String] = [], placed: [String] = []
        for entry in entries {
            let used = Self.isUsed(entry, cases: cases, all: all, typed: typed)
            if awaiting.contains(entry.symbol) {
                if used { placed.append(entry.symbol) }
            } else if !used {
                unused.append("\(entry.symbol) (\(entry.file))")
            }
        }
        #expect(unused.isEmpty, "these icons of the owner's family are drawn nowhere: \(unused)")
        #expect(placed.isEmpty, "these icons are drawn now: drop them from the manifest's awaitingPlaces \(placed)")
        let built = Set(entries.map(\.symbol))
        #expect(awaiting.isSubset(of: built), "awaitingPlaces names an icon that is not built: \(awaiting.subtracting(built))")
    }

    @Test func noCallSiteLoadsASymbolAroundTheSet() throws {
        let found = try Self.sources()
            // A call, not a mention: the notes that warn of it write
            // `UIImage(systemName:)`, with no argument.
            .filter { $0.name != "AppSymbol.swift" && $0.text.range(of: #"UIImage\(\s*systemName:\s*[^)\s]"#, options: .regularExpression) != nil }
            .map(\.name)
        #expect(found.isEmpty, "load it with AppSymbol or UIImage.symbol(named:): \(found.sorted())")
    }

    @Test func everyBarAppearanceCarriesTheOwnersBackChevron() throws {
        // A screen's own bar appearance replaces the bar's back indicator
        // with whatever it holds, and a bare one holds the system's chevron:
        // every one comes from `BackIndicatorStyle.barAppearance()` (#2693).
        let found = try Self.sources()
            .filter { $0.name != "BackIndicatorStyle.swift" }
            // A call, not a mention: notes write it in backticks.
            .filter { $0.text.range(of: #"(?<!`)UINavigationBarAppearance\(\s*\)"#, options: .regularExpression) != nil }
            .map(\.name)
        #expect(found.isEmpty, "make it with BackIndicatorStyle.barAppearance(): \(found.sorted())")
    }

    @Test func theFolderHasNoPendingIcon() throws {
        // The chevrons and the back button were the last (#2693's second
        // pull request): every file of the folder is a glyph, built
        // elsewhere, or set aside. A new file goes to one of those lists.
        let (entries, pending) = try Self.manifest()
        let built = Set(entries.map(\.symbol))
        #expect(pending.isEmpty, "pending icons: \(pending)")
        #expect(pending.allSatisfy { !built.contains($0) }, "a pending icon is built: move it to the glyphs")
    }
}
