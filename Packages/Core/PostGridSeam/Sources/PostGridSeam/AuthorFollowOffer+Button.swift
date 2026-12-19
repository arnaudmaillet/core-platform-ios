import Foundation

/// What every Follow button draws for an offer, and when it confirms: one
/// rule for a list row's button (`AuthorFollowButton`, #2419) and the
/// full-screen page's bar item (#2409), so the two never word or time it
/// differently.
extension AuthorFollowOffer {
    /// How long "✓ Following" stays before the button folds away.
    public static let confirmationDuration: TimeInterval = 1

    /// The words on the button; nil when the offer draws none.
    public var buttonTitle: String? { buttonTitle(.offer) }

    /// HOW A HOST WORDS ITS FOLLOW (#3035, #3036): chosen per host, never for
    /// everyone. A host whose line under the name says "Follows you"
    /// (`AuthorContextLine`) says "Follow" on its button; one with no such
    /// line (a text page's caption row) keeps "Follow back".
    public enum Wording: Equatable, Sendable {
        /// The offer's own words: "Follow back" for someone who follows the
        /// viewer.
        case offer
        /// "Follow" for Follow back too: the line under the name says it.
        case follow
    }

    /// The words on the button as `wording` says them; nil when the offer
    /// draws none.
    public func buttonTitle(_ wording: Wording) -> String? {
        switch self {
        case .follow: "Follow"
        case .followBack: wording == .offer ? "Follow back" : "Follow"
        case .requested: "Requested"
        case .following, .none: nil
        }
    }

    /// Whether a change from `old` to this offer, seen on screen, says
    /// "✓ Following" before the button folds: a follow made from the
    /// button's own invitation. A private account's Requested replaces it.
    public func confirmsFollow(from old: AuthorFollowOffer) -> Bool {
        self == .following && (old == .follow || old == .followBack)
    }
}
