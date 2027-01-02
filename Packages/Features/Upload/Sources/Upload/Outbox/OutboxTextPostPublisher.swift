import CoreModels
import CoreStorage
import FeedInterface
import Foundation

/// The Text Post page's publisher (#3107): its words, or its recording, go out
/// the way a post with media does, from a stored copy, one at a time, waiting
/// for the network when there is none. The page is gone by then (#3272).
///
/// A showcase (#2216, behind `-channels`) goes straight out: a draft holds no
/// card.
@MainActor
final class OutboxTextPostPublisher: TextPostPublishing {
    private let outbox: PostOutbox
    private let showcases: ShowcasePublisher

    init(outbox: PostOutbox, showcases: ShowcasePublisher) {
        self.outbox = outbox
        self.showcases = showcases
    }

    func post(
        _ text: String, voice: TextPostVoice?, place: PostPlaceChoice, as author: AuthorSummary?
    ) async throws {
        try await outbox.take(text, voice: voice, place: place, as: author)
    }

    func publishShowcase(
        _ text: String, embed: PostEmbed, place: PostPlaceChoice, as author: AuthorSummary?
    ) async throws {
        outbox.wentStraightOut(try await showcases.publish(text, embed: embed, place: place, as: author))
    }
}

extension PostOutbox {
    /// Stores a text or voice post, then sends it like any other. Returns once
    /// it is stored.
    func take(_ text: String, voice: TextPostVoice?, place: PostPlaceChoice, as author: AuthorSummary?) async throws {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty || voice != nil else { throw ComposeError.emptyPost }
        // Said while the words are still on the page, not once it is gone.
        try PostRules.check(items: 0, caption: words)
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
            try await work.beginPublishing()
        } catch {
            await work.discard()
            throw ComposeError.media("There may not be enough room left on this iPhone.")
        }
        publish(work)
    }
}
