import DesignSystem
import Foundation
import LaunchArguments
@preconcurrency import MapboxMaps
import UIKit

// ⚠️ THE WHOLE FILE: DEBUG only — the map's style picker (#2932) is a tool to
// choose the base map by eye, never part of the shipped app.
#if DEBUG

/// The look chosen in the debug dashboard's "Map: style" (`MapStylePanel`,
/// #3267), for every map of the process: remembered across launches;
/// `-map-style <token>` starts on another one for captures.
@MainActor
final class MapStyleChoice {
    static let shared = MapStyleChoice()

    /// ⚠️ Not the key from before #3267: a look saved then, its switch off
    /// since, would have come back with nothing on the map to say so.
    static let savedKey = "debug.map.style"

    private let defaults: UserDefaults
    let shipped = MapStylePick.shipped(for: MapboxBaseStyle())
    private(set) var pick: MapStylePick
    private let maps = NSHashTable<MapStylePicker>.weakObjects()

    init(arguments: [String] = ProcessInfo.processInfo.arguments, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let token = LaunchArgument.mapStyle.value(in: arguments) ?? defaults.string(forKey: Self.savedKey)
        pick = token.map { [shipped] in MapStylePick.parse($0, shipped: shipped) } ?? shipped
    }

    func choose(_ change: (inout MapStylePick) -> Void) {
        let old = pick
        change(&pick)
        if pick == shipped {
            defaults.removeObject(forKey: Self.savedKey)
        } else {
            defaults.set(pick.token, forKey: Self.savedKey)
        }
        for map in maps.allObjects { map.show(from: old) }
    }

    fileprivate func follow(_ map: MapStylePicker) { maps.add(map) }
}

/// Puts the chosen look (`MapStyleChoice`) on one map, live (#2932).
///
/// - **The shipped look** goes through the map's own path, as in Release.
/// - **Another theme or light** changes Standard's keys one at a time
///   (`changes(from:to:)`).
/// - **Another style** reloads the style: our layers come back through the
///   map's own reload (`styleDidLoad`: the countries, the place labels; the
///   faces and their halo are a persistent layer), and the camera is put back
///   where it was.
@MainActor
final class MapStylePicker {
    private weak var canvas: MapboxCanvas?
    private let choice: MapStyleChoice
    /// The configuration last set on the loaded style.
    private var applied: [String: MapboxBaseStyle.Value] = [:]

    init(choice: MapStyleChoice = .shared) {
        self.choice = choice
    }

    /// Whether the map shows another look than the shipped one.
    var isCustom: Bool { choice.pick != choice.shipped }

    /// The style the map's view is made with.
    var launchStyleURI: StyleURI { StyleURI(rawValue: choice.pick.style.uri) ?? .standard }

    func attach(to canvas: MapboxCanvas) {
        self.canvas = canvas
        choice.follow(self)
    }

    /// The style (re)loaded: its whole configuration, key by key.
    func styleDidLoad() {
        applied = [:]
        applyConfiguration()
    }

    /// The configuration for light or dark: what changed.
    func applyConfiguration() {
        guard let canvas, canvas.isStyleLoaded else { return }
        let dark = canvas.container.traitCollection.userInterfaceStyle == .dark
        let target = choice.pick.configuration(base: canvas.style, dark: dark)
        var refused: [String] = []
        for (key, value) in MapStylePick.changes(from: applied, to: target).sorted(by: { $0.key < $1.key }) {
            do {
                try canvas.map.setStyleImportConfigProperty(
                    for: MapboxBaseStyle.importID, config: key, value: value.any
                )
            } catch {
                refused.append(key)
            }
        }
        if !refused.isEmpty {
            print("[style-picker] \(choice.pick.style.title) refused \(refused.joined(separator: ", "))")
        }
        applied = target
    }

    /// The choice on the map, coming from `old`.
    fileprivate func show(from old: MapStylePick) {
        guard let canvas else { return }
        if old.style != choice.pick.style {
            reloadStyle(on: canvas)
        } else {
            if !isCustom { applied = [:] }
            canvas.applyLight()
        }
    }

    private func reloadStyle(on canvas: MapboxCanvas) {
        let style = choice.pick.style
        guard let uri = StyleURI(rawValue: style.uri) else {
            print("[style-picker] not a style URL: \(MapStylePick.Style.shortName(style.uri))")
            return
        }
        applied = [:]
        let camera = canvas.map.cameraState
        canvas.map.loadStyle(uri) { [weak self] error in
            MainActor.assumeIsolated {
                if let error {
                    print("[style-picker] \(style.title) not loaded: \(error)")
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
}

#endif
