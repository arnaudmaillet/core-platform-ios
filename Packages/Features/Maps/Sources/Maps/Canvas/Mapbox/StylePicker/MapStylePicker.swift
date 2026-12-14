import CoreModels
import DesignSystem
import LaunchArguments
@preconcurrency import MapboxMaps
import UIKit

// ⚠️ THE WHOLE FILE: DEBUG only — the map's style picker (#2932) is a tool to
// choose the base map by eye, never part of the shipped app.
#if DEBUG

/// The map's debug style picker (#2932): with the dashboard's "Map: style
/// picker" switch, a small button on the map opens a native menu of Mapbox
/// styles, Standard's themes and lights, and our palette's steps, applied
/// live; a label names what the map shows, for every capture.
///
/// - **Live.** Standard's keys change one at a time (`plan(from:to:)`):
///   the batch setter puts the rest of the import back to its defaults
///   (`MapboxCanvas+ZoomTilt`'s trap), so it runs only when a key must go
///   back to Mapbox's own value, with the whole configuration.
/// - **A style switch** reloads the style: our layers come back through the
///   map's own reload (`styleDidLoad`: the countries, the place labels; the
///   faces and their halo are a persistent layer), and the camera is put
///   back where it was.
/// - **Remembered** across launches (`savedKey`); `-map-style <token>`
///   starts on a choice for captures and shows the picker.
/// - **The switch off**: the shipped look again, live, and the map's own
///   path applies it from then on.
@MainActor
final class MapStylePicker {
    static let savedKey = "debugMapStylePick"

    private weak var canvas: MapboxCanvas?
    private let defaults: UserDefaults
    private let arguments: [String]
    /// The dashboard's switch, read again at every change of the defaults.
    private let switchIsOn: () -> Bool
    /// The map's look without the picker.
    let shipped: MapStylePick
    /// The chosen look, kept while the picker is off.
    private(set) var pick: MapStylePick
    /// The dashboard's switch, or `-map-style`.
    private(set) var isOn: Bool
    /// The configuration last set on the loaded style.
    private var applied: [String: MapboxBaseStyle.Value] = [:]
    private let button = UIButton(configuration: .glass())
    private let label = MapStylePickerLabel()
    private var tokens = NotificationTokens()

    /// What the map shows: the pick while on, else the shipped look.
    var shown: MapStylePick { isOn ? pick : shipped }

    init(
        base: MapboxBaseStyle, arguments: [String] = ProcessInfo.processInfo.arguments,
        defaults: UserDefaults = .standard,
        switchIsOn: @escaping () -> Bool = { DebugFlags.isOn("-map-style-picker") }
    ) {
        self.defaults = defaults
        self.arguments = arguments
        self.switchIsOn = switchIsOn
        shipped = .shipped(for: base)
        isOn = Self.isOn(switchOn: switchIsOn(), arguments: arguments)
        pick = Self.launchPick(shipped: shipped, arguments: arguments, defaults: defaults)
    }

    /// Whether the picker shows: the dashboard's switch, or a look asked
    /// for at launch.
    static func isOn(switchOn: Bool, arguments: [String]) -> Bool {
        switchOn || LaunchArgument.mapStyle.isPassed(in: arguments)
    }

    /// The look this launch starts on: `-map-style`'s, else the saved one,
    /// else the shipped look.
    static func launchPick(shipped: MapStylePick, arguments: [String], defaults: UserDefaults) -> MapStylePick {
        let token = LaunchArgument.mapStyle.value(in: arguments) ?? defaults.string(forKey: savedKey)
        return token.map { MapStylePick.parse($0, shipped: shipped) } ?? shipped
    }

    /// The style the map's view is made with.
    var launchStyleURI: StyleURI { StyleURI(rawValue: shown.style.uri) ?? .standard }

    /// On the map: the button and the label, and the dashboard's switch
    /// followed live.
    func attach(to canvas: MapboxCanvas) {
        self.canvas = canvas
        button.configuration?.cornerStyle = .capsule
        button.configuration?.image = UIImage.symbol(named: "paintpalette")
        button.accessibilityIdentifier = "map.stylePicker"
        button.accessibilityLabel = "Map style"
        button.showsMenuAsPrimaryAction = true
        canvas.container.addSubview(button)
        canvas.container.addSubview(label)
        observeSwitch()
        refreshViews()
    }

    /// The dashboard's switches are user defaults: any change may be it.
    func observeSwitch(in center: NotificationCenter = .default) {
        // ⚠️ NEVER ON `queue: .main`: the defaults post this notification on
        // the writer's thread, and a queued observer makes the writer WAIT
        // for the main thread. `TeenProtections.record` writes its defaults
        // under its lock off the main thread while the main thread waits for
        // that lock (`WalletStore`): the app froze at launch, the map blank.
        // Observed on the writer's thread, the hop to the main actor waits
        // for nothing.
        tokens = NotificationTokens(center: center)
        tokens.add(center.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: nil) {
            [weak self] _ in
            Task { @MainActor in self?.switchMayHaveChanged() }
        })
    }

    // MARK: The map's hooks

    /// The style (re)loaded: its whole configuration, key by key.
    func styleDidLoad() {
        applied = [:]
        applyConfiguration()
        // The style's own 3D objects are off: the MVP's raised ones again.
        if let canvas, canvas.calmObjectsRaised { canvas.setTiltObjects(true) }
    }

    /// Light or dark: the configuration for the new appearance, what changed.
    func appearanceDidChange() {
        applyConfiguration()
        refreshViews()
    }

    /// The button top left, under the bell: clear of the bars, the row, the
    /// locate button and the heard face (the faces keep off the chrome);
    /// the label beside it.
    func layOut(in bounds: CGRect, safe: UIEdgeInsets) {
        let side: CGFloat = 40
        let y = safe.top + 56
        button.frame = CGRect(x: safe.left + 12, y: y, width: side, height: side)
        let maxWidth = max(0, bounds.width - button.frame.maxX - 20)
        let size = label.sizeThatFits(CGSize(width: maxWidth, height: side))
        label.frame = CGRect(
            x: button.frame.maxX + 8, y: button.frame.midY - size.height / 2,
            width: min(size.width, maxWidth), height: size.height
        )
    }

    // MARK: Choosing

    private func choose(_ change: (inout MapStylePick) -> Void) {
        let old = shown
        change(&pick)
        defaults.set(pick.token, forKey: Self.savedKey)
        show(from: old)
    }

    private func switchMayHaveChanged() {
        let on = Self.isOn(switchOn: switchIsOn(), arguments: arguments)
        guard on != isOn else { return }
        let old = shown
        isOn = on
        if !on { applied = [:] }
        show(from: old)
    }

    /// `shown` on the map, coming from `old`: a style reload when the style
    /// changed, else the configuration's changes.
    private func show(from old: MapStylePick) {
        refreshViews()
        guard let canvas else { return }
        guard old.style == shown.style else {
            reloadStyle(on: canvas)
            return
        }
        if isOn {
            applyConfiguration()
        } else {
            // Off: the shipped configuration once, the map's own path after.
            setWholeConfiguration(shipped.configuration(base: canvas.style, dark: isDark), on: canvas)
        }
    }

    private var isDark: Bool { canvas?.container.traitCollection.userInterfaceStyle == .dark }

    private func reloadStyle(on canvas: MapboxCanvas) {
        guard let uri = StyleURI(rawValue: shown.style.uri) else {
            print("[style-picker] not a style URL: \(MapStylePick.Style.shortName(shown.style.uri))")
            return
        }
        applied = [:]
        let camera = canvas.map.cameraState
        let title = shown.style.title
        canvas.map.loadStyle(uri) { [weak self] error in
            MainActor.assumeIsolated {
                if let error {
                    print("[style-picker] \(title) not loaded: \(error)")
                    return
                }
                self?.putBack(camera)
            }
        }
    }

    /// The camera where it was before the style changed: a style may bring
    /// its own.
    private func putBack(_ camera: CameraState) {
        guard let canvas else { return }
        let now = canvas.map.cameraState
        guard now.center.latitude != camera.center.latitude || now.center.longitude != camera.center.longitude
            || now.zoom != camera.zoom || now.bearing != camera.bearing || now.pitch != camera.pitch else { return }
        canvas.map.setCamera(to: CameraOptions(cameraState: camera))
    }

    // MARK: Applying

    private func applyConfiguration() {
        guard let canvas, canvas.isStyleLoaded else { return }
        let target = shown.configuration(base: canvas.style, dark: isDark)
        switch MapStylePick.plan(from: applied, to: target) {
        case .keys(let changed):
            var refused: [String] = []
            for (key, value) in changed.sorted(by: { $0.key < $1.key }) {
                do {
                    try canvas.map.setStyleImportConfigProperty(
                        for: MapboxBaseStyle.importID, config: key, value: value.any
                    )
                } catch {
                    refused.append(key)
                }
            }
            if !refused.isEmpty {
                print("[style-picker] \(shown.style.title) refused \(refused.joined(separator: ", "))")
            }
            applied = target
        case .whole:
            setWholeConfiguration(target, on: canvas)
            applied = target
        }
    }

    /// The whole configuration in one call: every other key back to the
    /// style's default — then the 3D objects as they were.
    private func setWholeConfiguration(_ configs: [String: MapboxBaseStyle.Value], on canvas: MapboxCanvas) {
        guard canvas.isStyleLoaded, !configs.isEmpty else { return }
        do {
            try canvas.map.setStyleImportConfigProperties(
                for: MapboxBaseStyle.importID, configs: configs.mapValues(\.any)
            )
        } catch {
            print("[style-picker] configuration not taken: \(error)")
        }
        canvas.zoomTilt?.styleReloaded()
        if canvas.calmObjectsRaised { canvas.setTiltObjects(true) }
    }

    // MARK: The views

    private func refreshViews() {
        button.isHidden = !isOn
        label.isHidden = !isOn
        guard isOn else { return }
        label.text = shown.label
        button.menu = menu()
        canvas?.container.setNeedsLayout()
    }

    private func menu() -> UIMenu {
        let current = pick
        let standard = current.style.isStandard
        let styles = MapStylePick.Style.listed.map { style in
            UIAction(title: style.title, state: current.style == style ? .on : .off) { [weak self] _ in
                self?.choose { $0.style = style }
            }
        }
        let studio = UIAction(
            title: "Style URL…", subtitle: current.style.isStudio ? current.style.title : nil,
            image: UIImage.symbol(named: "link"), state: current.style.isStudio ? .on : .off
        ) { [weak self] _ in self?.askForStyleURL() }
        let themes = MapboxBaseStyle.Theme.allCases.map { theme in
            UIAction(title: theme.rawValue, attributes: standard ? [] : .disabled,
                     state: current.theme == theme ? .on : .off) { [weak self] _ in self?.choose { $0.theme = theme } }
        }
        let lights = MapStylePick.Light.allCases.map { light in
            UIAction(title: light == .automatic ? "automatic" : light.rawValue,
                     attributes: current.style.isConfigurable ? [] : .disabled,
                     state: current.light == light ? .on : .off) { [weak self] _ in self?.choose { $0.light = light } }
        }
        let palettes = MapStylePick.Palette.allCases.map { palette in
            UIAction(title: palette.title, attributes: standard ? [] : .disabled,
                     state: current.palette == palette ? .on : .off) { [weak self] _ in
                self?.choose { $0.palette = palette }
            }
        }
        let resetImage = UIImage.symbol(named: "arrow.counterclockwise")
        let reset = UIAction(title: "Reset to the Shipped Look", image: resetImage) { [weak self] _ in
            guard let self else { return }
            choose { $0 = self.shipped }
        }
        return UIMenu(title: current.label, children: [
            Self.submenu("Style", current.style.title, styles + [studio]),
            Self.submenu("Theme", current.theme.rawValue, themes),
            Self.submenu("Light", current.light.rawValue, lights),
            Self.submenu("Palette", current.palette.title, palettes),
            UIMenu(options: .displayInline, children: [reset]),
        ])
    }

    private static func submenu(_ title: String, _ value: String, _ children: [UIAction]) -> UIMenu {
        let menu = UIMenu(title: title, options: .singleSelection, children: children)
        menu.subtitle = value
        return menu
    }

    /// A Studio style's URL, pasted: `mapbox://styles/<user>/<style>`.
    private func askForStyleURL() {
        guard let host = canvas?.container.nearestViewController else { return }
        let alert = UIAlertController(
            title: "Style URL", message: "A Mapbox Studio style: mapbox://styles/<user>/<style>", preferredStyle: .alert
        )
        alert.addTextField { [current = pick] field in
            field.text = current.style.isStudio ? current.style.uri : "mapbox://styles/"
            field.keyboardType = .URL
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
            field.clearButtonMode = .whileEditing
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Load", style: .default) { [weak self, weak alert] _ in
            MainActor.assumeIsolated {
                let text = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                guard StyleURI(rawValue: text) != nil, text.contains("://") else {
                    print("[style-picker] not a style URL")
                    return
                }
                self?.choose { $0.style = .url(text) }
            }
        })
        host.present(alert, animated: true)
    }
}

extension MapStylePick.Style {
    var isStudio: Bool {
        if case .url = self { return true }
        return false
    }
}

/// The picker's label: what the map shows, small, on a frosted plate.
@MainActor
final class MapStylePickerLabel: UILabel {
    private static let inset = UIEdgeInsets(top: 4, left: 8, bottom: 4, right: 8)

    override init(frame: CGRect) {
        super.init(frame: frame)
        font = .monospacedSystemFont(ofSize: 11, weight: .medium)
        textColor = .label
        backgroundColor = UIColor.systemBackground.withAlphaComponent(0.85)
        numberOfLines = 2
        layer.cornerRadius = 8
        layer.cornerCurve = .continuous
        clipsToBounds = true
        accessibilityIdentifier = "map.stylePicker.label"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func drawText(in rect: CGRect) {
        super.drawText(in: rect.inset(by: Self.inset))
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let inner = CGSize(width: max(0, size.width - Self.inset.left - Self.inset.right), height: size.height)
        let fitted = super.sizeThatFits(inner)
        return CGSize(
            width: ceil(fitted.width) + Self.inset.left + Self.inset.right,
            height: ceil(fitted.height) + Self.inset.top + Self.inset.bottom
        )
    }
}

private extension UIView {
    /// The view controller this view is shown by: the first in its responder
    /// chain.
    var nearestViewController: UIViewController? {
        var responder: UIResponder? = self
        while let next = responder?.next {
            if let controller = next as? UIViewController { return controller }
            responder = next
        }
        return nil
    }
}

#endif
