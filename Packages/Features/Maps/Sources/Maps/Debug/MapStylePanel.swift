// ⚠️ THE WHOLE FILE: DEBUG only — see `MapStylePicker`.
#if DEBUG
import DebugDashboard
import UIKit

/// The debug dashboard's "Map: style" (#3267): Mapbox's styles, Standard's
/// themes and lights, a Studio style by its URL. A choice applies at once to
/// the map behind the dashboard.
@MainActor
public enum MapStylePanel {
    public static var entry: DebugDashboard.Entry {
        DebugDashboard.Entry(title: "Map: style", symbol: "paintpalette") { makeScreen(choice: .shared) }
    }

    /// For the bug report: the look when it is not the shipped one.
    public static var customLook: String? { customLook(of: .shared) }

    static func customLook(of choice: MapStyleChoice) -> String? {
        choice.pick == choice.shipped ? nil : choice.pick.label
    }

    static func makeScreen(choice: MapStyleChoice) -> DebugListViewController {
        weak var screen: DebugListViewController?
        let list = DebugListViewController(title: "Map: style") {
            sections(
                choice: choice, changed: { screen?.reload() },
                askForURL: { if let screen { askForStyleURL(choice: choice, over: screen) } }
            )
        }
        screen = list
        return list
    }

    static func sections(
        choice: MapStyleChoice, changed: @escaping () -> Void, askForURL: @escaping () -> Void
    ) -> [DebugSection] {
        let pick = choice.pick
        func row(
            _ title: String, on: Bool, isTaken: Bool = true, change: @escaping (inout MapStylePick) -> Void
        ) -> DebugRow {
            guard isTaken else { return .info(title, "not for this style") }
            return .action(title, detail: on ? "✓" : nil) {
                choice.choose(change)
                changed()
            }
        }
        let styles = MapStylePick.Style.listed.map { style in
            row(style.title, on: pick.style == style) { $0.style = style }
        }
        let studio = DebugRow.action("Style URL…", detail: pick.isStudio ? "✓ \(pick.style.title)" : nil) { askForURL() }
        return [
            DebugSection(
                title: nil, footer: "Applied at once to the map behind, and kept at the next launch.",
                rows: [
                    .info("On the map", pick.label),
                    .action("Reset to the Shipped Look", detail: nil) {
                        choice.choose { $0 = choice.shipped }
                        changed()
                    }
                ]
            ),
            DebugSection(title: "Theme", rows: MapboxBaseStyle.Theme.allCases.map { theme in
                row(theme.rawValue, on: pick.theme == theme, isTaken: pick.style.isStandard) { $0.theme = theme }
            }),
            DebugSection(title: "Light", rows: MapStylePick.Light.allCases.map { light in
                row(
                    light == .automatic ? "automatic" : light.rawValue, on: pick.light == light,
                    isTaken: pick.style.isConfigurable
                ) { $0.light = light }
            }),
            DebugSection(title: "Style", rows: styles + [studio])
        ]
    }

    /// A Studio style's URL, pasted: `mapbox://styles/<user>/<style>`.
    private static func askForStyleURL(choice: MapStyleChoice, over screen: DebugListViewController) {
        let alert = UIAlertController(
            title: "Style URL", message: "A Mapbox Studio style: mapbox://styles/<user>/<style>", preferredStyle: .alert
        )
        alert.addTextField { field in
            field.text = choice.pick.isStudio ? choice.pick.style.uri : "mapbox://styles/"
            field.keyboardType = .URL
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
            field.clearButtonMode = .whileEditing
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Load", style: .default) { [weak alert, weak screen] _ in
            MainActor.assumeIsolated {
                let text = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                guard URL(string: text)?.scheme != nil, text.contains("://") else {
                    print("[style-picker] not a style URL")
                    return
                }
                choice.choose { $0.style = .url(text) }
                screen?.reload()
            }
        })
        screen.present(alert, animated: true)
    }
}
#endif
