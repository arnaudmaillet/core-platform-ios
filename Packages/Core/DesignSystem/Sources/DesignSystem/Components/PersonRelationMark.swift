/// What a person's name says about the viewer and the person (#2603, the
/// owner 2026-11-29): a friend (a mutual follow) wears the owner's two
/// people right after their name (`FriendsNameLabel`); everyone else wears
/// nothing.
///
/// INFORMATION, NEVER A CONTROL: a one-way follow, a follower, a request
/// still pending, the viewer themself, someone blocked and a relation not
/// known yet all read `.none`, and no face wears a mark any more. Following
/// is done with a Follow button, never on the name.
///
/// In DesignSystem so a model can carry it without MediaCore (the author
/// band's `PostAuthorBandModel`, PostGridSeam, #2380).
public enum PersonRelationMark: Equatable, Sendable {
    /// Nothing drawn after the name.
    case none
    /// Both follow each other: the two people after the name.
    case friends

    /// Whether the name carries the two people.
    public var isFriends: Bool { self == .friends }

    /// What VoiceOver adds after a friend's name: "Alexandra Martin, friend".
    /// Nil for everyone else, who adds nothing.
    public var spokenSuffix: String? { isFriends ? "friend" : nil }

    /// `name` as VoiceOver reads it: ", friend" after a friend's name.
    public func spoken(_ name: String) -> String {
        guard let spokenSuffix, !name.isEmpty else { return name }
        return "\(name), \(spokenSuffix)"
    }
}
