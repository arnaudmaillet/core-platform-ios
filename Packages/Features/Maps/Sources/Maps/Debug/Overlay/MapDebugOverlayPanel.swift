// ⚠️ THE WHOLE FILE: DEBUG only — the map's debug overlay (#2981).
#if DEBUG
import DebugDashboard
import Foundation
import LaunchArguments
import UIKit

/// The debug dashboard's "Map: debug overlay" (#2981): each layer on or off,
/// live and remembered; the freeze; the log's export as a file, through the
/// share sheet, to send with a screen recording.
@MainActor
public enum MapDebugOverlayPanel {
    public static var entry: DebugDashboard.Entry { entry(hub: .shared) }

    static func entry(hub: MapDebugOverlayHub) -> DebugDashboard.Entry {
        DebugDashboard.Entry(title: "Map: debug overlay", symbol: "square.3.layers.3d.down.right") {
            let shown = Shown()
            let list = DebugListViewController(title: "Map: debug overlay") {
                sections(hub: hub, export: { if let list = shown.list { share(hub, from: list) } })
            }
            shown.list = list
            return list
        }
    }

    /// The list the export presents from, once built.
    private final class Shown {
        weak var list: DebugListViewController?
    }

    static func sections(
        hub: MapDebugOverlayHub, arguments: [String] = ProcessInfo.processInfo.arguments,
        export: @escaping @MainActor () -> Void
    ) -> [DebugSection] {
        var layers: [DebugRow] = MapDebugLayer.allCases.map { layer in
            .toggle(DebugToggle(
                title: layer.title, detail: layer.detail, isOn: { hub.isOn(layer) },
                set: { hub.set(layer, on: $0) }
            ))
        }
        if let asked = LaunchArgument.mapDebugOverlay.value(in: arguments) {
            layers.append(.info("Launched with -map-debug-overlay", asked))
        }
        let freeze = DebugToggle(
            title: "Freeze the faces", detail: "No placement pass runs: the faces stay as they are laid",
            isOn: { hub.switches.freeze }, set: { hub.setFreeze($0) }
        )
        let count = hub.log.events.count
        return [
            DebugSection(
                title: "Layers",
                footer: "Drawn over the map's faces, never touched; the map behaves the same with every layer on. "
                    + "Each draws when the map changes and while it moves, nothing at rest (#2981).",
                rows: layers
            ),
            DebugSection(title: "Inspect", footer: "Held passes run again when the freeze lifts.", rows: [.toggle(freeze)]),
            DebugSection(
                title: "Event log",
                footer: "Recorded while the Event log layer is on: the map freed, a post heard, passes and their churn, "
                    + "picks, the latch, camera moves. The file's times are the device's clock, to match a recording.",
                rows: [
                    .info("Events kept", "\(count) of \(hub.log.capacity)"),
                    .action("Export as a File", detail: "Text: one event a line", run: export),
                    .action("Clear the Log", detail: nil, run: { hub.log.clear() }),
                ]
            ),
        ]
    }

    /// The log, written to a file and handed to the share sheet.
    static func share(_ hub: MapDebugOverlayHub, from controller: UIViewController) {
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("map-debug-log-\(stamp).txt")
        do {
            try Data(hub.log.export().utf8).write(to: file, options: .atomic)
        } catch {
            print("[map-debug] log not written: \(error)")
            return
        }
        let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = controller.view
        controller.present(sheet, animated: true)
    }
}
#endif
