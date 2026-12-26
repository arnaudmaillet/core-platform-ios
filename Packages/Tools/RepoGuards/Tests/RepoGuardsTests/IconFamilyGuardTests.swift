import Foundation
import RepoGuards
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
        let text = try RepoSources.text(of: url)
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
            for url in RepoSources.swiftFiles(under: root.appendingPathComponent(folder)) {
                let path = url.path
                guard url.pathExtension == "swift", !path.contains("/.build/"), !path.contains("/Tests/") else { continue }
                files.append((url.lastPathComponent, try RepoSources.text(of: url)))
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

    /// The icons a set of sources draws, by quoted name and by `AppSymbol` case.
    ///
    /// ⚠️ Read ONCE, then looked up (#3152). Searching the whole source again
    /// for each of the 220 icons took 11 minutes of a hosted Mac on every run.
    struct Drawn {
        private(set) var names: Set<String> = []
        private(set) var cases: Set<String> = []

        init(_ texts: [String]) throws {
            let quoted = try NSRegularExpression(pattern: #""(core\.[A-Za-z0-9.]+)""#)
            let full = try NSRegularExpression(pattern: #"AppSymbol\.(\w+)"#)
            let short = try NSRegularExpression(pattern: #"[\s(\[,:]\.(\w+)"#)
            for text in texts {
                names.formUnion(Self.captures(quoted, in: text))
                // The shorthand `.lock` counts only in a file that names `AppSymbol`.
                guard text.contains("AppSymbol") else { continue }
                cases.formUnion(Self.captures(full, in: text))
                cases.formUnion(Self.captures(short, in: text))
            }
        }

        /// Whether `symbol` is drawn, outline or fill.
        func has(_ symbol: String, cases known: [String: String]) -> Bool {
            [symbol, symbol + ".fill"].contains { name in
                names.contains(name) || known[name].map(cases.contains) == true
            }
        }

        private static func captures(_ regex: NSRegularExpression, in text: String) -> [String] {
            regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
                Range(match.range(at: 1), in: text).map { String(text[$0]) }
            }
        }
    }

    @Test func theGuardReadsNamesCasesAndShorthands() throws {
        let known = ["core.lock": "lock", "core.bell": "bell", "core.bell.fill": "bellFill", "core.map": "map"]
        let drawn = try Drawn([
            #"UIImage.symbol(named: "core.search")"#,
            "let icon: AppSymbol = .lock\nshow(AppSymbol.bellFill)",
            // No `AppSymbol` here: `.map` is a method.
            "let names = people\n    .map(\\.name)",
        ])
        #expect(drawn.has("core.search", cases: known), "by name")
        #expect(drawn.has("core.lock", cases: known), "by shorthand")
        #expect(drawn.has("core.bell", cases: known), "by its fill")
        #expect(!drawn.has("core.map", cases: known), "a method is not an icon")
        #expect(!drawn.has("core.sea", cases: known), "part of a name is not the name")
    }

    @Test func everyIconOfTheFamilyIsUsed() throws {
        let (entries, _) = try Self.manifest()
        let awaiting = Set(try Self.awaitingPlaces())
        let cases = try Self.cases()
        // `AppSymbol` itself: its cases and its extensions (`AppSymbol+Lots`
        // names every lot glyph for its VoiceOver label, #2954). Nor is a line
        // of the table that centres them (`OpticalCentre`, #3165) a place.
        let files = try Self.sources().filter {
            !["AppSymbol.swift", "OpticalCentre.swift"].contains($0.name) && !$0.name.hasPrefix("AppSymbol+")
        }
        let drawn = try Drawn(files.map(\.text))
        var unused: [String] = [], placed: [String] = []
        for entry in entries {
            let used = drawn.has(entry.symbol, cases: cases)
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
