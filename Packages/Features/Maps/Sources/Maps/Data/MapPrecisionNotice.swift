import CoreStorage
import Foundation

/// "Your posts show at neighbourhood level" (#2930): said once per account,
/// the first time the map opens — a post on the map stands around its
/// neighbourhood, never at the exact spot (`PostPlacePrecision`). On the
/// device, the account's key (`StorageScope`); a guest posts nothing and is
/// told nothing.
final class MapPrecisionNotice: @unchecked Sendable {
    static let message = "Your posts show at neighbourhood level"
    static let baseKey = "maps.precisionNoticeShown"

    private let defaults: UserDefaults
    private let scope: StorageScope
    private let lock = NSLock()

    init(defaults: UserDefaults = .standard, scope: StorageScope) {
        self.defaults = defaults
        self.scope = scope
    }

    /// Whether the line is due now: true once per account, and it counts as
    /// said from then on.
    func takeIfDue() -> Bool {
        guard case .member = scope.owner else { return false }
        let key = scope.accountKey(Self.baseKey)
        return lock.withLock {
            guard !defaults.bool(forKey: key) else { return false }
            defaults.set(true, forKey: key)
            return true
        }
    }
}
