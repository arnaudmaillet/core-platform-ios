import Foundation

/// "Tap Home to go back to where you are" (#3241): said once per phone, when
/// the location button has left the bar. Someone who already taps Home for
/// it is never told.
@MainActor
final class MapHomeTapNotice {
    static let message = "Tap Home to go back to where you are"
    static let key = "maps.homeTapKnown"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Whether the line is due: true once, and it counts as said from then on.
    func takeIfDue() -> Bool {
        guard !defaults.bool(forKey: Self.key) else { return false }
        known()
        return true
    }

    /// The person used the tap.
    func known() { defaults.set(true, forKey: Self.key) }
}
