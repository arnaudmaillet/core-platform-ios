import Foundation

/// Someone a caption mentions: their handle as it is written, and the profile
/// it names.
public struct MentionedPerson: Hashable, Sendable {
    /// Without the `@`.
    public let handle: String
    public let profileID: ProfileID

    public init(handle: String, profileID: ProfileID) {
        self.handle = handle
        self.profileID = profileID
    }

    /// The link that stands for them in a caption the server keeps.
    public var link: String { "[@\(handle)](profile:\(profileID.rawValue))" }
}

/// A caption as post.v1 keeps it, where a mention is a link:
/// `[@handle](profile:<uuid>)` (#3134).
///
/// ⚠️ **ONLY THE LINK IS A MENTION.** The server reads nothing else: a bare
/// `@handle` tells nobody, and "Who Can Mention" is not asked. So the link is
/// what goes out, and what a draft keeps.
///
/// ⚠️ **AND NOBODY EVER READS IT.** Every caption that comes from the server
/// goes through `shown(_:)` before it is held, drawn, searched or spoken.
public enum MentionText {
    /// `caption` as it is read: each link is its `@handle`.
    public static func shown(_ caption: String) -> String {
        guard caption.contains(marker) else { return caption }
        let whole = NSRange(caption.startIndex..., in: caption)
        return links.stringByReplacingMatches(in: caption, range: whole, withTemplate: "@$1")
    }

    /// Whom `caption` mentions, in order, each profile once.
    public static func people(in caption: String) -> [MentionedPerson] {
        guard caption.contains(marker) else { return [] }
        var seen: Set<String> = []
        return links.matches(in: caption, range: NSRange(caption.startIndex..., in: caption)).compactMap { match in
            guard let handle = Range(match.range(at: 1), in: caption), let id = Range(match.range(at: 2), in: caption),
                  seen.insert(String(caption[id])).inserted
            else { return nil }
            return MentionedPerson(handle: String(caption[handle]), profileID: ProfileID(String(caption[id])))
        }
    }

    /// In every link, and in next to nothing else: the cheap way out of the
    /// captions that mention nobody.
    private static let marker = "](profile:"

    private static let links: NSRegularExpression = {
        // A constant pattern: it compiles or no caption is ever read.
        guard let links = try? NSRegularExpression(pattern: #"\[@([^\]\n]*)\]\(profile:([0-9A-Za-z_-]+)\)"#) else {
            preconditionFailure("the mention link's pattern does not compile")
        }
        return links
    }()
}
