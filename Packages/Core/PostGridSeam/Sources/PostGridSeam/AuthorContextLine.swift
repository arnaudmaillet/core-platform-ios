import CoreModels

/// WHO THE AUTHOR IS TO THE VIEWER, IN ONE LINE UNDER THEIR NAME (#3035, the
/// owner 2026-12-19): the single most useful fact, in this order.
///
/// | Relation | Line |
/// |---|---|
/// | `.mutual` (friends) | the two people + "Friends" |
/// | `.followedBy` (they follow the viewer, not back) | "Follows you" |
/// | `.requested` (the viewer asked a private account) | "Requested" |
/// | anything else, or not known yet | "@handle" |
///
/// ```
///   (◉) Noah Brandt         ( Follow )
///       Follows you                       the media page's author line
///   (◯) Noah Brandt         (Follow) •••
///       Follows you · 3d                  a list row's band (#3036)
/// ```
///
/// ⚠️ THE ONE MAPPING: the media page's author line and the lists' author
/// band both read it, so a relation never reads two ways. Beside
/// `AuthorFollowOffer`, whose Follow says "Follow" where this line says
/// "Follows you" (`AuthorFollowOffer.Wording.follow`).
///
/// A value, so a row and the reveal's stand-in that copies it draw the same
/// line (`PostAuthorBandModel.contextLine`).
public enum AuthorContextLine: Equatable, Sendable {
    /// A mutual follow: the friends glyph and "Friends".
    case friends
    /// They follow the viewer, who doesn't follow back.
    case followsYou
    /// The viewer asked to follow a private account: the request pending.
    /// Said here, under the name, where the Follow has gone (the owner,
    /// 2026-12-19); withdrawn from the profile.
    case requested
    /// Everyone else, and a relation not known yet: the author's handle.
    case handle

    /// The line for where the viewer stands with the author. Nil (not known
    /// yet) says the handle: the relation cross-fades in once it lands.
    public init(relation: FollowRelation?) {
        self = switch relation {
        case .mutual: .friends
        case .followedBy: .followsYou
        case .requested: .requested
        case .notFollowing, .following, .viewer, .blocked, nil: .handle
        }
    }

    /// Whether the friends glyph (`AppSymbol.friends`, as a mark) stands
    /// before the words.
    public var showsFriendsGlyph: Bool { self == .friends }

    /// The words drawn: "Friends", "Follows you", "@handle" — nil for a
    /// handle line with no handle, which draws nothing.
    public func words(handle: String) -> String? {
        switch self {
        case .friends: "Friends"
        case .followsYou: "Follows you"
        case .requested: "Requested"
        case .handle: handle.isEmpty ? nil : "@" + handle
        }
    }

    /// What VoiceOver adds after the name: "friend", "follows you",
    /// "@handle" — the glyph is not read on its own.
    public func spoken(handle: String) -> String? {
        switch self {
        case .friends: "friend"
        case .followsYou: "follows you"
        case .requested: "follow requested"
        case .handle: words(handle: handle)
        }
    }

    /// Between the words and an age after them: "Follows you · 2h".
    public static let ageSeparator = " · "

    /// The whole line as text, `age` after the words: "Follows you · 2h",
    /// "@rita.moreno · 5h", or the age alone when there are no words. The
    /// glyph is drawn by the line's view, not spelled here.
    public func text(handle: String, age: String?) -> String? {
        let age = age.flatMap { $0.isEmpty ? nil : $0 }
        guard let words = words(handle: handle) else { return age }
        return age.map { words + Self.ageSeparator + $0 } ?? words
    }

    /// The name and this line, as VoiceOver reads the identity in one
    /// element: "Noah Brandt, follows you", then `spokenAge` if any ("3 days
    /// ago").
    public func spokenIdentity(name: String, handle: String, spokenAge: String? = nil) -> String {
        [name.isEmpty ? nil : name, spoken(handle: handle), spokenAge].compactMap { $0 }.joined(separator: ", ")
    }
}
