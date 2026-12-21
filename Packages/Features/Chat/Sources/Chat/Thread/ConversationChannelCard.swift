import CoreModels
import Foundation
import PostGrid

/// How a channel's thread draws its history for the viewer (#3053).
enum ConversationThreadHistoryDrawing: Equatable, Sendable {
    /// The messages.
    case readable
    /// Placeholder messages under the centred card — the thread sharp, only
    /// each message's content blurred — never built from the channel's
    /// messages, which are never read for this viewer.
    case placeholders
    /// Nothing: the card says why (banned, deleted, private).
    case none
}

extension ConversationThreadReaderStanding {
    /// A CHANNEL's history at this standing (#3053, the owner 2026-12-19):
    /// blurred only where joining waits for an admin — on request and never
    /// asked, or asked and waiting. A public channel is joined in one tap,
    /// and reading before joining is what makes someone join (Telegram's
    /// public channel preview): it reads.
    var channelHistory: ConversationThreadHistoryDrawing {
        switch self {
        case .canRequest, .requested: .placeholders
        case .unavailable: .none
        case .subscribed, .canJoin, .canJoinOrFollow, .following, .closed: .readable
        }
    }
}

/// The card centred over a channel's history while the viewer can't read
/// it (#3053): the channel's photo, name and count, then what this viewer
/// is told — the description and the showcase's author's words before they
/// ask, a note once they have, why there is nothing to read when there
/// isn't.
struct ConversationChannelCard: Equatable, Sendable {
    enum Body: Equatable, Sendable {
        /// On request, never asked: what it is about, and the showcase's
        /// author's words with their face, so the pitch is not lost.
        case pitch(description: String, pitch: ChannelPitch?)
        /// Asked, waiting for an admin.
        case requested
        /// Banned, deleted, private: the existing wording, nothing under it.
        case unavailable(String)
    }

    let name: String
    let photoURL: URL?
    /// "50K subscribers"; nil for a channel that can't be shown.
    let subtitle: String?
    let body: Body

    /// What the card stands over.
    var history: ConversationThreadHistoryDrawing {
        if case .unavailable = body { return .none }
        return .placeholders
    }

    /// Whether the card says why there is nothing to read: the bottom bar
    /// then offers nothing, and says nothing either (#3053's table).
    var isUnavailable: Bool { history == .none }

    static let requestedNote = "Request sent. You'll read it once an admin lets you in."
    static let bannedNote = "You can't join this channel."

    /// The card for a channel's viewer at `standing` — the state table's
    /// card column, pure. Nil where the history is readable.
    ///
    /// - `availability`: what the showcase's card said of the channel —
    ///   deleted, private or blocked keep their wording (`ChannelEmbedCopy`).
    static func card(
        name: String, photoURL: URL?, subscriberCount: Int, description: String,
        standing: ConversationThreadReaderStanding?, isPrivate: Bool,
        availability: ChannelEmbed.Availability = .available, pitch: ChannelPitch? = nil
    ) -> ConversationChannelCard? {
        guard let standing, standing.channelHistory != .readable else { return nil }
        let subtitle = ChannelCopy.subscriberCount(subscriberCount)
        switch standing {
        case .requested:
            return ConversationChannelCard(name: name, photoURL: photoURL, subtitle: subtitle, body: .requested)
        case .canRequest:
            let words = description.trimmingCharacters(in: .whitespacesAndNewlines)
            return ConversationChannelCard(
                name: name, photoURL: photoURL, subtitle: subtitle, body: .pitch(description: words, pitch: pitch)
            )
        default:
            // A channel the card could not show (deleted, private, blocked)
            // says so as the card did; a banned viewer is told they can't
            // join, the channel's identity above it.
            if availability != .available, let words = ChannelEmbedCopy.unavailable(availability) {
                return ConversationChannelCard(name: name, photoURL: nil, subtitle: nil, body: .unavailable(words))
            }
            if isPrivate, let words = ChannelEmbedCopy.unavailable(.private) {
                return ConversationChannelCard(name: name, photoURL: nil, subtitle: nil, body: .unavailable(words))
            }
            return ConversationChannelCard(
                name: name, photoURL: photoURL, subtitle: subtitle, body: .unavailable(bannedNote)
            )
        }
    }

    /// What VoiceOver reads for the card, in one element: the channel,
    /// then what the viewer is told. The button under it is its own.
    var accessibilityLabel: String {
        var parts = ["Channel \(name)"]
        if let subtitle { parts.append(subtitle) }
        switch body {
        case .pitch(let description, let pitch):
            if !description.isEmpty { parts.append(description) }
            if let pitch { parts.append(pitch.line) }
        case .requested:
            parts.append(Self.requestedNote)
        case .unavailable(let words):
            parts.append(words)
        }
        return parts.joined(separator: ", ")
    }
}
