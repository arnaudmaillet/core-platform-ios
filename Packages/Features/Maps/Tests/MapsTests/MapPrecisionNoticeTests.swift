import CoreStorage
import Foundation
import Testing
@testable import Maps

/// "Your posts show at neighbourhood level" (#2930): said once per account,
/// the first time the map opens; a guest, who posts nothing, never hears it.
struct MapPrecisionNoticeTests {
    private static func defaults() -> UserDefaults {
        UserDefaults(suiteName: "MapPrecisionNoticeTests-\(UUID().uuidString)")!
    }

    @Test func itIsSaidOncePerAccount() {
        let defaults = Self.defaults()
        let scope = StorageScope(owner: .member(account: "acc-1", profile: nil))
        let notice = MapPrecisionNotice(defaults: defaults, scope: scope)
        #expect(notice.takeIfDue())
        #expect(!notice.takeIfDue())
        // A relaunch remembers it.
        #expect(!MapPrecisionNotice(defaults: defaults, scope: scope).takeIfDue())
        // Another account hears it once too.
        scope.owner = .member(account: "acc-2", profile: nil)
        #expect(notice.takeIfDue())
    }

    @Test func aGuestIsNeverTold() {
        let notice = MapPrecisionNotice(defaults: Self.defaults(), scope: StorageScope(owner: .guest))
        #expect(!notice.takeIfDue())
    }
}
