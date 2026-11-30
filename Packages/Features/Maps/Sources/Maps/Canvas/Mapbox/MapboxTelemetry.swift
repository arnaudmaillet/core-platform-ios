#if DEBUG
import Foundation

/// Mapbox's telemetry, tied to the viewer's analytics consent (#2614).
///
/// The SDK sends usage and location events unless `MGLMapboxMetricsEnabled`
/// (in the standard defaults) is false: its events service watches that key,
/// and the (i) sheet's "Mapbox Telemetry" switch writes it. The app's setting
/// for usage data is the account's analytics consent (Settings → Consents,
/// "Usage data that helps us improve the app"; off until given at sign-up).
///
/// - **Off before any Mapbox object** (`prepare`): nothing is sent while the
///   consent is unknown — a guest, no network, the first launch.
/// - **On only with the consent** (`apply`), once it is read.
/// - **The (i) switch is the viewer's too**: switched off there after the app
///   turned it on, it stays off whatever the consent says, until switched on
///   there again. The app only ever turns it on from its own last write.
///
/// ⚠️ **THE OPT-OUT DOES NOT STOP MAPBOXCOMMON'S OWN LOCATION MANAGER**
/// (mapbox-maps-ios#2460, open): see the note in `MapboxCanvas`.
enum MapboxTelemetry {
    /// The SDK's key.
    static let metricsKey = "MGLMapboxMetricsEnabled"
    /// What the app last wrote to it.
    static let appliedKey = "maps.mapbox-telemetry.applied"
    /// The viewer switched it off in the (i) sheet.
    static let viewerOffKey = "maps.mapbox-telemetry.viewer-off"

    /// Whether Mapbox may send its events: the consent, unless the viewer
    /// switched them off in the (i) sheet.
    static func isEnabled(consent: Bool, viewerSwitchedOff: Bool) -> Bool {
        consent && !viewerSwitchedOff
    }

    /// Whether the viewer has the (i) switch off, from what the key holds now
    /// (`current`) against the app's last write (`applied`): a key that
    /// differs from it was the viewer's.
    static func viewerSwitchedOff(current: Bool?, applied: Bool?, before: Bool) -> Bool {
        guard let current, let applied, current != applied else { return before }
        return !current
    }

    /// Before the map view: telemetry off until the consent is read.
    static func prepare(defaults: UserDefaults = .standard) {
        noteViewerChoice(defaults)
        write(false, to: defaults)
    }

    /// The consent is read: telemetry follows it, and the viewer's own
    /// switch.
    static func apply(consent: Bool, defaults: UserDefaults = .standard) {
        noteViewerChoice(defaults)
        let viewerOff = defaults.bool(forKey: viewerOffKey)
        let enabled = isEnabled(consent: consent, viewerSwitchedOff: viewerOff)
        write(enabled, to: defaults)
        let state: String = enabled ? "on" : "off"
        let given: String = consent ? "given" : "not given"
        let sheet: String = viewerOff ? ", switched off in the (i) sheet" : ""
        print("[mapbox] telemetry \(state) (analytics consent \(given)\(sheet))")
    }

    private static func noteViewerChoice(_ defaults: UserDefaults) {
        let off = viewerSwitchedOff(
            current: defaults.object(forKey: metricsKey) as? Bool,
            applied: defaults.object(forKey: appliedKey) as? Bool,
            before: defaults.bool(forKey: viewerOffKey)
        )
        defaults.set(off, forKey: viewerOffKey)
    }

    private static func write(_ enabled: Bool, to defaults: UserDefaults) {
        defaults.set(enabled, forKey: metricsKey)
        defaults.set(enabled, forKey: appliedKey)
    }
}
#endif
