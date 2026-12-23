import Foundation
import RepoGuards
import Testing

/// ⚠️ ONE PACE FOR EVERY SHEET (#3018): a sheet the app sets up goes through
/// DesignSystem's `SheetPace` — `adoptSheet()` makes it a sheet, and
/// `animateOnPace(_:)` changes its detent — so no site sets its own timing,
/// and `-sheet-pace-off` reaches every sheet at once.
///
/// It scans every source file under `App/` and `Packages/` (tests and
/// comments excluded) for:
/// - **a sheet's style set by hand** (`modalPresentationStyle = .pageSheet`
///   or `.formSheet`): call `adoptSheet()` instead;
/// - **UIKit's own detent animation** (`.animateChanges`): call
///   `animateOnPace(_:)` instead;
/// - **a sheet set up without adopting the contract**: a file giving a
///   sheet its detents or its grabber calls `adoptSheet(`, or names below
///   where its sheet is adopted.
///
/// A repository guard (`RepoGuards`, #2371): every pull request runs it.
struct SheetPaceGuardTests {
    /// The contract itself.
    static let contract = "SheetPace.swift"

    /// File name → where its sheet is adopted, or why it need not be.
    static let configuresWithoutAdopting: [String: String] = [
        "ContentFittingNavigationController.swift":
            "fits the sign-in sheet's detents; the stack is adopted where it is presented (AppCoordinator, LoginFlowCoordinator)",
        "DebugDashboard.swift": "the DEBUG dashboard's own sheet, in its own window: a debug tool",
        "LatencyBench.swift": "the DEBUG latency bench measures UIKit's own sheet on purpose",
    ]

    /// Whether `line` sets a sheet's style by hand, or animates a sheet's
    /// change on UIKit's spring (a comment does not).
    static func setsOwnTiming(_ line: Substring) -> Bool {
        let code = line.drop { $0 == " " || $0 == "\t" }
        guard !code.hasPrefix("//") else { return false }
        return code.contains("modalPresentationStyle = .pageSheet")
            || code.contains("modalPresentationStyle = .formSheet")
            || code.contains(".animateChanges")
    }

    /// Whether `line` gives a sheet its detents or its grabber.
    static func configuresSheet(_ line: Substring) -> Bool {
        let code = line.drop { $0 == " " || $0 == "\t" }
        guard !code.hasPrefix("//") else { return false }
        return code.contains(".detents = [") || code.contains("prefersGrabberVisible = ")
    }

    @Test func theGuardSeesASheetsOwnTimingAndNotAComment() {
        #expect(Self.setsOwnTiming("        navigation.modalPresentationStyle = .pageSheet"))
        #expect(Self.setsOwnTiming("        sheet.animateChanges { sheet.invalidateDetents() }"))
        #expect(!Self.setsOwnTiming("    /// `animateChanges(_:)` with the flag off."))
        #expect(!Self.setsOwnTiming("        sheet.animateOnPace { sheet.invalidateDetents() }"))
        #expect(!Self.setsOwnTiming("        navigation.modalPresentationStyle = .fullScreen"))
        #expect(Self.configuresSheet("            sheet.detents = [.medium(), .large()]"))
        #expect(!Self.configuresSheet("        motion.detents = { [weak self] in self?.itemCentres ?? [] }"))
    }

    /// Every Swift source file under `App/` and `Packages/`, tests excluded:
    /// its name and its lines.
    private static func sources() -> [(name: String, lines: [Substring])] {
        var found: [(name: String, lines: [Substring])] = []
        for folder in ["App", "Packages"] {
            let enumerator = FileManager.default.enumerator(
                at: RepoRoot.url.appendingPathComponent(folder), includingPropertiesForKeys: nil
            )
            while let url = enumerator?.nextObject() as? URL {
                let path = url.path
                guard url.pathExtension == "swift", !path.contains("/Tests/"), !path.contains("/.build/"),
                      url.lastPathComponent != contract,
                      let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
                found.append((url.lastPathComponent, text.split(separator: "\n", omittingEmptySubsequences: false)))
            }
        }
        return found
    }

    @Test func noSheetSetsItsOwnTiming() {
        var found: [String] = []
        for file in Self.sources() where Self.configuresWithoutAdopting[file.name] == nil {
            for (number, line) in file.lines.enumerated() where Self.setsOwnTiming(line) {
                found.append("\(file.name):\(number + 1)")
            }
        }
        #expect(found.isEmpty, "a sheet's own style or detent animation — use adoptSheet() / animateOnPace(_:): \(found)")
    }

    @Test func everySheetSetUpAdoptsTheContract() {
        var found: [String] = []
        for file in Self.sources() where Self.configuresWithoutAdopting[file.name] == nil {
            guard file.lines.contains(where: Self.configuresSheet) else { continue }
            let adopts = file.lines.contains { line in
                let code = line.drop { $0 == " " || $0 == "\t" }
                return !code.hasPrefix("//") && code.contains("adoptSheet(")
            }
            if !adopts { found.append(file.name) }
        }
        #expect(found.isEmpty, "sheets set up without SheetPace — call adoptSheet(), or say where it is adopted: \(found)")
    }
}
