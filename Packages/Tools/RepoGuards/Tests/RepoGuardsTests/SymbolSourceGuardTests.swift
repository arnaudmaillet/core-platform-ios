import Foundation
import RepoGuards
import Testing

/// Every custom glyph has its drawing and its preview, and every drawing a
/// glyph (#2877, the owner 2026-12-12: "does it match its source file?").
///
/// - A **glyph folder** is a folder of `dev/symbols` with a `source/` (the
///   drawings and the recipe) and a `previews/` (one `<symbol>.png` per
///   symbol the recipe writes, the recipe's own render of the path it put in
///   the template).
/// - **Every symbolset** of `Symbols.xcassets` has exactly one preview, in a
///   glyph folder whose `source/` holds a drawing (an `.svg` or a `.png`).
///   DesignSystem's `SymbolSourceTests` compares each glyph as the app draws
///   it with that preview.
/// - **Every glyph folder** is the source of at least one symbolset, and
///   every `core.*` preview names one, unless listed below with its reason.
///
/// A new glyph passes with no extra line: its recipe writes its symbolset
/// and its preview, and its drawing sits in `source/`.
/// A repository guard (`RepoGuards`, #2371): every pull request runs it.
struct SymbolSourceGuardTests {
    private static var root: URL { RepoRoot.url }

    static let catalog = "Packages/Core/DesignSystem/Sources/DesignSystem/Resources/Symbols.xcassets"

    /// Folders with a `source/` that writes no symbolset of their own.
    static let foldersWithoutSymbols: [String: String] = [
        "animated": "the owner's animations, drawn by DesignSystem itself (#3179): made from the other folders' outlines",
        "family": "the icon family's shared recipe; each glyph's drawings and previews are in its own folder",
        "tabs/square-play": "superseded by tabs/play-squircle (#2070) under the same names, kept for #1191's history",
    ]

    /// `core.*` previews that name no symbolset.
    static let previewsWithoutSymbols: [String: String] = [
        "core.pause.fill.wide": "the widened pause the owner may pick, previews only (play-pause/README.md)",
    ]

    static func symbolsets() throws -> Set<String> {
        let names = try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent(catalog).path)
        return Set(names.filter { $0.hasSuffix(".symbolset") }.map { String($0.dropLast(".symbolset".count)) })
    }

    /// Every glyph folder of `dev/symbols`, by its path from there: its
    /// drawings and its previews' symbol names.
    static func glyphFolders() throws -> [String: (drawings: [String], previews: [String])] {
        let symbols = root.appendingPathComponent("dev/symbols")
        let files = FileManager.default
        var folders: [String: (drawings: [String], previews: [String])] = [:]
        let enumerator = files.enumerator(at: symbols, includingPropertiesForKeys: nil)
        while let url = enumerator?.nextObject() as? URL {
            guard url.lastPathComponent == "source" else { continue }
            enumerator?.skipDescendants()
            let folder = url.deletingLastPathComponent()
            // Both resolved: the enumerator may hand back the unresolved /tmp form.
            let path = String(folder.resolvingSymlinksInPath().path.dropFirst(symbols.resolvingSymlinksInPath().path.count + 1))
            let drawings = try files.contentsOfDirectory(atPath: url.path).filter { $0.hasSuffix(".svg") || $0.hasSuffix(".png") }
            let previewFolder = folder.appendingPathComponent("previews").path
            let previews = ((try? files.contentsOfDirectory(atPath: previewFolder)) ?? [])
                .filter { $0.hasPrefix("core.") && $0.hasSuffix(".png") }
                .map { String($0.dropLast(".png".count)) }
            folders[path] = (drawings, previews)
        }
        return folders
    }

    @Test func everySymbolsetHasItsDrawingAndOnePreview() throws {
        let folders = try Self.glyphFolders()
        var missing: [String] = []
        for symbol in try Self.symbolsets().sorted() {
            let holders = folders.filter { $0.value.previews.contains(symbol) }
            if holders.count != 1 {
                missing.append("\(symbol): \(holders.isEmpty ? "no preview" : "previews in \(holders.keys.sorted())")")
            } else if let folder = holders.first, folder.value.drawings.isEmpty {
                missing.append("\(symbol): \(folder.key)/source holds no drawing")
            }
        }
        #expect(missing.isEmpty, """
            every symbolset has one preview, dev/symbols/<folder>/previews/<symbol>.png, beside the drawing it \
            came from in <folder>/source (the recipe writes both): \(missing)
            """)
    }

    @Test func everyDrawingIsASymbolset() throws {
        let symbolsets = try Self.symbolsets()
        var orphans: [String] = []
        for (folder, content) in try Self.glyphFolders() {
            let shipped = content.previews.filter { symbolsets.contains($0) }
            if shipped.isEmpty, Self.foldersWithoutSymbols[folder] == nil {
                orphans.append("\(folder) writes no symbolset")
            }
            for preview in content.previews where !symbolsets.contains(preview) && Self.previewsWithoutSymbols[preview] == nil {
                orphans.append("\(folder)/previews/\(preview).png names no symbolset")
            }
        }
        #expect(orphans.isEmpty, "a drawing is in the set, or its folder is listed in foldersWithoutSymbols with a reason: \(orphans.sorted())")
    }

    /// The lists above stay true: a folder or a preview listed there exists.
    @Test func theExceptionsStillExist() throws {
        let folders = try Self.glyphFolders()
        let previews = Set(folders.values.flatMap(\.previews))
        let stale = Self.foldersWithoutSymbols.keys.filter { folders[$0] == nil }
            + Self.previewsWithoutSymbols.keys.filter { !previews.contains($0) }
        #expect(stale.isEmpty, "drop these from the guard's lists: \(stale)")
    }
}
