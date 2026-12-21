import Foundation

/// A channel opened from one of its showcases (#3053): the channel's own
/// thread, not the post about it — from a showcase's pin on the map, or a
/// tap on a showcase's card outside its button, in any list.
///
/// It carries what the opener already holds, so the thread is drawn as the
/// channel from the push's first frame — and, for a viewer whose reading
/// waits for an admin, never fetches a history it may not show:
///
/// - `channel`: the card's channel, hydrated for the viewer with the post
///   (core-platform-backend#995) — its identity, visibility and the viewer's
///   standing;
/// - `pitch`: the showcase's author and their words ("Ask to join and I'll
///   let you in"), which the thread's card keeps under the description, so
///   the pitch is not lost on the way. Nil when the opener doesn't know them
///   yet (a map pin whose post hasn't been read).
public struct ChannelOpening: Sendable, Equatable, Hashable {
    public let channel: ChannelEmbed
    public let pitch: ChannelPitch?

    public init(channel: ChannelEmbed, pitch: ChannelPitch? = nil) {
        self.channel = channel
        self.pitch = pitch
    }
}

/// The showcase's author and their words, as the thread's card shows them
/// (#3053): their face, then "Leo: Ask to join and I'll let you in."
public struct ChannelPitch: Sendable, Equatable, Hashable {
    /// The author's display name; the card writes its first word.
    public let authorName: String
    public let authorAvatarURL: URL?
    /// The showcase post's words.
    public let text: String

    public init(authorName: String, authorAvatarURL: URL?, text: String) {
        self.authorName = authorName
        self.authorAvatarURL = authorAvatarURL
        self.text = text
    }

    /// A pitch from a post's author and words, or nil when the words are
    /// empty: a card with nothing to say keeps no line for it.
    public static func of(authorName: String?, avatarURL: URL?, text: String?) -> ChannelPitch? {
        let words = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !words.isEmpty else { return nil }
        return ChannelPitch(authorName: authorName ?? "", authorAvatarURL: avatarURL, text: words)
    }

    /// "Leo: Ask to join and I'll let you in." — the first word of the
    /// author's name, then the words; the words alone with no name.
    public var line: String {
        guard let first = authorName.split(whereSeparator: \.isWhitespace).first else { return text }
        return "\(first): \(text)"
    }
}
