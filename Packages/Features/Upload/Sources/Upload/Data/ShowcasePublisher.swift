import CoreModels
import FeedInterface
import Foundation

/// Sends a showcase (#2216), a text post carrying a channel's card, through the
/// one pipeline every post goes through.
///
/// One per screen, so its `intent` is that screen's publish intent (#795): a
/// retry of the same post goes under the same CreatePost key, an edited text,
/// another channel or another place under a new one.
struct ShowcasePublisher {
    let composer: any PostComposing
    let intent = PublishIntentKey()

    func publish(
        _ text: String, embed: PostEmbed, place: PostPlaceChoice, as author: AuthorSummary?
    ) async throws -> FeedEntry {
        let content = Self.content(text, embed: embed, place: place, author: author)
        let entry = try await composer.publishShowcasePost(
            caption: text, embed: embed, place: place, as: author, idempotencyKey: intent.key(for: content)
        )
        intent.settle()
        return entry
    }

    /// What the key is minted from (#795): the author, the words, the
    /// conversation and the place.
    static func content(_ text: String, embed: PostEmbed, place: PostPlaceChoice, author: AuthorSummary?) -> String {
        let target: String
        switch embed {
        case .channel(let channel): target = "channel:" + channel.conversationID.rawValue
        }
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return [author?.id.rawValue ?? "", words, target, place.intentContent].joined(separator: "\u{1F}")
    }
}
