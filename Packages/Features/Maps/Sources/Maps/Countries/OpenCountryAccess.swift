import Foundation

/// Every country open, to everyone (#3097; the owner, 2026-12-22: « Tous les
/// pays sont débloqués », guests included): the map's `CountryAccess` while
/// the economy is paused (#3094). Crowns opened the countries, and nothing
/// earns them any more.
///
/// - **Nothing is locked**, from the first frame: no answer to wait for, so
///   no country flashes as locked. The shade, the markers' lock, the taps
///   and VoiceOver all read `isUnlocked`.
/// - **Nothing is sold**: no gems, no price, no standing; `unlock` has
///   nothing to do.
/// - **What the account bought is not touched**: this never reads nor writes
///   the unlocks. `CountryAccessService` finds them back with `-economy`.
/// - **The device's country** is still known when location is allowed, for
///   the location arrow; it opens nothing.
@MainActor
public final class OpenCountryAccess: CountryAccess {
    private let locator: (any CurrentCountryLocating)?

    public init(locator: (any CurrentCountryLocating)?) {
        self.locator = locator
    }

    public var opensEveryCountry: Bool { true }
    public var homeCountry: String? { nil }
    public var currentCountry: String? { locator?.currentCountry }
    public var gems: Int { 0 }
    public func isUnlocked(_ code: String) -> Bool { true }
    public func standing(of code: String) -> CountryStanding? { nil }
    public func standings() -> [CountryStanding] { [] }
    public func unlock(_ code: String) async -> CountryUnlockOutcome { .alreadyUnlocked }
}
