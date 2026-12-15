import Foundation
import RepoGuards
import Testing

/// ⚠️ A REPO-WIDE GUARD (#2947, the owner 2026-12-15): a screen's bottom
/// edge — the blur at its foot — is declared through the contract
/// (`BottomEdgeDeclaring`, `ScreenBottomEdge`), `.standard` by default: the
/// status band's height, mirrored. A screen whose band reaches behind a
/// view instead (`.behind(view, margin:)`) is named below with its reason,
/// as the top edge's exceptions are (`TitledHeaderTopEdgeGuardTests`).
///
/// It scans every source file under `App/` and `Packages/` (tests and the
/// contract's own file excluded) for `.behind(…, margin: …)`. A file that
/// declares one and is not on the list fails, and so does a file on the
/// list that no longer declares one.
///
/// A repository guard (`RepoGuards`, #2371): every pull request runs it.
struct BottomEdgeGuardTests {
    /// File name → which screen reaches behind which view, and why.
    static let behindAView: [String: String] = [
        "MapsViewController+Row.swift":
            "the map's root screen: the blur rises behind the people row, 32 pt above it, so the first names under the faces read over the map without a stroke on the letters (#2947)",
    ]

    /// Whether `text`'s code lines declare a band behind a view:
    /// `.behind(` with a `margin:` before the call closes.
    static func declaresBehindAView(_ text: String) -> Bool {
        text.split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.hasPrefix("//") }
            .contains { line in
                guard let call = line.range(of: ".behind(") else { return false }
                let arguments = line[call.upperBound...].prefix { $0 != ")" }
                return arguments.contains("margin:")
            }
    }

    @Test func everyBottomEdgeOtherThanStandardIsArgued() {
        var found: Set<String> = []
        var scanned = 0
        for folder in ["App", "Packages"] {
            let enumerator = FileManager.default.enumerator(
                at: RepoRoot.url.appendingPathComponent(folder), includingPropertiesForKeys: nil
            )
            while let url = enumerator?.nextObject() as? URL {
                let path = url.path
                guard url.pathExtension == "swift", !path.contains("/.build/"), !path.contains("/Tests/"),
                      url.lastPathComponent != "ScreenBottomEdge.swift" else { continue }
                scanned += 1
                let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
                if Self.declaresBehindAView(text) { found.insert(url.lastPathComponent) }
            }
        }
        #expect(scanned > 100, "the scan found no source at all: \(RepoRoot.url.path)")
        let unexplained = found.subtracting(Self.behindAView.keys)
        #expect(unexplained.isEmpty, "a screen's bottom edge reaches behind a view — argue the case here, or keep .standard: \(unexplained.sorted())")
        let stale = Set(Self.behindAView.keys).subtracting(found)
        #expect(stale.isEmpty, "these no longer reach behind a view — drop them from the list: \(stale.sorted())")
    }

    /// The scan cannot pass by matching nothing.
    @Test func thePatternFindsTheShape() {
        #expect(Self.declaresBehindAView("return .behind(filterBar, margin: Self.rowEdgeMargin)"))
        #expect(Self.declaresBehindAView("var bottomEdge: ScreenBottomEdge { .behind(row, margin: 16) }"))
        #expect(!Self.declaresBehindAView("// return .behind(filterBar, margin: 16)"))
        #expect(!Self.declaresBehindAView("var bottomEdge: ScreenBottomEdge { .standard }"))
    }
}
