import CoreModels
import CoreStorage
import FeedInterface
import Foundation

/// The Text Post page's publisher (#3107): its words, or its recording, go out
/// the way a post with media does, from a stored copy, one at a time, waiting
/// for the network when there is none. The page still becomes the post when it
/// lands, and may be closed before.
///
/// A showcase (#2216, behind `-channels`) goes straight out, as before: a draft
/// holds no card.
@MainActor
final class OutboxTextPostPublisher: TextPostPublishing {
    private let outbox: PostOutbox
    private let showcases: ComposerTextPostPublisher
    private let page = OutgoingTextPage()

    init(outbox: PostOutbox, showcases: ComposerTextPostPublisher) {
        self.outbox = outbox
        self.showcases = showcases
    }

    nonisolated var outlivesItsPage: Bool { true }
    func pageDidClose() { page.close() }

    func publishTextPost(_ text: String, as author: AuthorSummary?) async throws -> FeedEntry {
        try await publishTextPost(text, voice: nil, place: PostPlaceChoice(), as: author)
    }

    func publishTextPost(_ text: String, voice: TextPostVoice?, as author: AuthorSummary?) async throws -> FeedEntry {
        try await publishTextPost(text, voice: voice, place: PostPlaceChoice(), as: author)
    }

    func publishTextPost(
        _ text: String, voice: TextPostVoice?, place: PostPlaceChoice, as author: AuthorSummary?
    ) async throws -> FeedEntry {
        try await outbox.publish(text, voice: voice, place: place, as: author, for: page)
    }

    func publishTextPost(
        _ text: String, embed: PostEmbed, place: PostPlaceChoice, as author: AuthorSummary?
    ) async throws -> FeedEntry {
        try await showcases.publishTextPost(text, embed: embed, place: place, as: author)
    }
}

extension PostOutbox {
    /// Stores a text or voice post, then sends it like any other; returns once
    /// it is out.
    func publish(
        _ text: String, voice: TextPostVoice?, place: PostPlaceChoice, as author: AuthorSummary?,
        for page: OutgoingTextPage
    ) async throws -> FeedEntry {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty || voice != nil else { throw ComposeError.emptyPost }
        var post = StoredPost()
        post.caption = text
        post.author = author?.id.rawValue
        // As the page's row said it when it was sent, never read again (#3104).
        post.place = place
        var files: [MediaDraftPage.File] = []
        if let voice {
            let name = voice.fileURL.lastPathComponent
            post.voice = StoredPost.Voice(file: name, seconds: voice.duration, waveform: voice.waveform)
            files.append(MediaDraftPage.File(source: voice.fileURL, name: name))
        }
        let work = drafts.begin()
        do {
            try await work.write(MediaDraftPage(
                content: post.data(), files: files, text: MentionText.shown(words), words: voice == nil ? .text : .voice
            ))
            if let keys = page.keys.data { await work.writePublishKeys(keys) }
            try await work.beginPublishing()
        } catch {
            await work.discard()
            throw ComposeError.media("There may not be enough room left on this iPhone.")
        }
        return try await page.entry { publish(work, for: page) }
    }
}
