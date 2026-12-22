import CoreModels
import FeedInterface
import Foundation

/// The Text Post screen's publisher: Feed's seam, answered by the one pipeline
/// every post goes through.
///
/// One per screen, so its `intent` is that screen's publish intent (#795): a
/// retry of the same text as the same author goes under the same CreatePost
/// key, an edited text under a new one. The place an unasked post is given
/// (`places`) is kept with it, for the same reason.
struct ComposerTextPostPublisher: TextPostPublishing {
    let composer: any PostComposing
    let places: PostPlaceKeeper
    let intent = PublishIntentKey()

    init(composer: any PostComposing, places: PostPlaceKeeper = PostPlaceKeeper(nil)) {
        self.composer = composer
        self.places = places
    }

    func publishTextPost(_ text: String, as author: AuthorSummary?) async throws -> FeedEntry {
        try await publishTextPost(text, voice: nil, place: PostPlaceChoice(), as: author)
    }

    func publishTextPost(_ text: String, voice: TextPostVoice?, as author: AuthorSummary?) async throws -> FeedEntry {
        try await publishTextPost(text, voice: voice, place: PostPlaceChoice(), as: author)
    }

    /// Words, or a voice post (#2209): the take is uploaded, then the text
    /// post is created carrying it. The key covers the voice and the place
    /// too: a new take, or another place, is a new post.
    func publishTextPost(
        _ text: String, voice: TextPostVoice?, place: PostPlaceChoice, as author: AuthorSummary?
    ) async throws -> FeedEntry {
        let place = await places.resolved(place)
        let key = intent.key(for: Self.content(
            text, attached: voice?.fileURL.lastPathComponent, place: place, author: author
        ))
        let entry: FeedEntry
        if let voice {
            entry = try await composer.publishVoicePost(
                caption: text, voice: voice, place: place, as: author, idempotencyKey: key
            )
        } else {
            entry = try await composer.publish(
                media: [], caption: text, as: author, place: place, idempotencyKey: key, progress: { _ in }
            )
        }
        await settle()
        return entry
    }

    /// A showcase (#2216): the text post created carrying the embed and the
    /// place. The key covers both: another channel, or another place, is
    /// another post.
    func publishTextPost(
        _ text: String, embed: PostEmbed, place: PostPlaceChoice, as author: AuthorSummary?
    ) async throws -> FeedEntry {
        let place = await places.resolved(place)
        let content = Self.showcaseContent(text, embed: embed, place: place, author: author)
        let entry = try await composer.publishShowcasePost(
            caption: text, embed: embed, place: place, as: author, idempotencyKey: intent.key(for: content)
        )
        await settle()
        return entry
    }

    private func settle() async {
        intent.settle()
        await places.settle()
    }

    /// What a showcase's key is minted from (#795): the author, the words,
    /// the conversation and the place.
    static func showcaseContent(
        _ text: String, embed: PostEmbed, place: PostPlaceChoice, author: AuthorSummary?
    ) -> String {
        let target: String
        switch embed {
        case .channel(let channel): target = "channel:" + channel.conversationID.rawValue
        }
        return content(text, attached: target, place: place, author: author)
    }

    /// What any post here has its key minted from: who, what, and where.
    private static func content(
        _ text: String, attached: String?, place: PostPlaceChoice, author: AuthorSummary?
    ) -> String {
        let authorID: String = author?.id.rawValue ?? ""
        let trimmed: String = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return [authorID, trimmed, attached ?? "", place.intentContent].joined(separator: "\u{1F}")
    }
}
