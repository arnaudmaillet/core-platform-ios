#if DEBUG
import DebugDashboard
import Foundation
import UIKit

/// The debug dashboard's "Map usage" (#2935): the current session's numbers
/// live, for the hallway test (epic #2920) and the owner's own tries; every
/// session's with the flag on vs off, with the review's targets; and an
/// export as a file, through the share sheet. Debug builds only, like the
/// measure itself until arnaudmaillet/core-platform-backend#1008.
@MainActor
public enum MapUsagePanel {
    /// How often the open panel reads the numbers again.
    static let refresh: TimeInterval = 1

    public static func entry(for recorder: MapUsageRecorder) -> DebugDashboard.Entry {
        DebugDashboard.Entry(title: "Map usage", symbol: "chart.bar.xaxis") {
            let shown = Shown()
            let list = DebugListViewController(title: "Map usage") {
                sections(recorder, export: { if let list = shown.list { share(recorder, from: list) } })
            }
            shown.list = list
            // Live: read again every second while it is on screen.
            Task { @MainActor [weak list] in
                while true {
                    try? await Task.sleep(for: .seconds(refresh))
                    guard let list else { return }
                    if list.view.window != nil, !list.tableView.isTracking { list.reload() }
                }
            }
            return list
        }
    }

    /// The list the export presents from, once built.
    private final class Shown {
        weak var list: DebugListViewController?
    }

    static func sections(_ recorder: MapUsageRecorder, export: @escaping @MainActor () -> Void) -> [DebugSection] {
        let consent: String = switch recorder.consentState {
        case .given: "given: recording"
        case .refused: "not given: nothing kept"
        case .unknown: "being read"
        }
        var sections = [
            DebugSection(
                title: "This session",
                footer: "Live. A session runs while the map's tab is in front; a reader opened from it is part of it.",
                rows: [.info("Analytics consent", consent)] + rows(recorder.currentSession.lines)
            ),
        ]
        for mvp in [true, false] {
            let returns: [DebugRow] = [
                .info("Back on day 1", MapUsageRecorder.word(recorder.returned(mvp: mvp, after: 1))),
                .info("Back on day 7", MapUsageRecorder.word(recorder.returned(mvp: mvp, after: 7))),
            ]
            sections.append(DebugSection(
                title: mvp ? "All sessions, -map-mvp on" : "All sessions, -map-mvp off",
                rows: rows(recorder.numbers(mvp: mvp).lines) + returns
            ))
        }
        sections.append(DebugSection(
            title: nil,
            footer: "A full watch is 10 s in front (no clip reports its end yet). A session's end is read from the "
                + "viewer's last gesture or reader event; a clean end: after a reader's full watch, at a seam or at "
                + "a person's last post. 13–17: counts only, no events, no post ids.",
            rows: [
                .action("Export as a File", detail: "JSON: the numbers, the tallies, an adult's events", run: export),
            ]
        ))
        return sections
    }

    /// A line as a row: its figure, then its target and whether it is met.
    static func rows(_ lines: [MapUsageNumbers.Line]) -> [DebugRow] {
        lines.map { line in
            guard let target = line.target else { return .info(line.title, line.value) }
            let verdict = line.met.map { $0 ? " ✓" : " ✗" } ?? ""
            return .info(line.title, "\(line.value) · target \(target)\(verdict)")
        }
    }

    /// The export, written to a file and handed to the share sheet.
    static func share(_ recorder: MapUsageRecorder, from controller: UIViewController) {
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("map-usage-\(stamp).json")
        do {
            try recorder.export().write(to: file, options: .atomic)
        } catch {
            print("[map-usage] export not written: \(error)")
            return
        }
        let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = controller.view
        controller.present(sheet, animated: true)
    }
}
#endif
