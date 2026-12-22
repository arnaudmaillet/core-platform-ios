import CoreModels
import Foundation

/// The map level the active profile's next post starts at (#3102): its
/// author's last choice, on this device.
///
/// ⚠️ **NEVER PRECISE.** An exact place is chosen for one post; the next one
/// starts again where the author was before it. Settings → Location Sharing's
/// "Add your location to new posts by default" is the same value, seen as a
/// switch: off is a default of "Not on the map".
public final class PostPlaceDefaultStore: @unchecked Sendable {
    private static let levelKey = "posts.mapLevel"
    private static let explainedKey = "posts.mapLevelExplained"

    private let defaults: UserDefaults
    private let scope: StorageScope

    public init(defaults: UserDefaults = .standard, scope: StorageScope) {
        self.defaults = defaults
        self.scope = scope
    }

    /// What the next post starts at: a neighbourhood until its author chose.
    public var level: PostPlacePrecision {
        defaults.string(forKey: scope.profileKey(Self.levelKey))
            .flatMap(PostPlacePrecision.init(rawValue:)) ?? .standard
    }

    /// The author chose `level` for a post.
    public func remember(_ level: PostPlacePrecision) {
        guard level != .precise else { return }
        defaults.set(level.rawValue, forKey: scope.profileKey(Self.levelKey))
    }

    /// Whether new posts start on the map: Settings' switch. On again, they
    /// start around the neighbourhood.
    public var startsOnMap: Bool {
        get { level != .offMap }
        set {
            guard newValue != startsOnMap else { return }
            remember(newValue ? .standard : .offMap)
        }
    }

    /// Whether the default is still to be explained to this profile: true
    /// once, and it counts as said.
    public func takeExplanationIfDue() -> Bool {
        let key = scope.profileKey(Self.explainedKey)
        guard !defaults.bool(forKey: key) else { return false }
        defaults.set(true, forKey: key)
        return true
    }
}
