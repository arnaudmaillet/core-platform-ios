import CoreModels
import Foundation
import PostSurfaces
import Testing
@testable import Feed
@testable import ThreadKit

private func entry(_ id: String, _ body: String) -> CommentEntry {
    CommentEntry(
        id: id,
        authorID: ProfileID("prof-1"),
        authorName: "Ava",
        authorHandle: "ava",
        body: body,
        createdAt: Date(timeIntervalSince1970: 1000)
    )
}

private func shortEntries(_ count: Int) -> [CommentEntry] {
    (0..<count).map { entry("c\($0)", "Nice one \($0)") }
}

struct CommentTickerBuilderTests {
    private let builder = CommentTickerBuilder()

    @Test func hidesBandBelowMinimumGate() {
        let sparse = builder.build(shortEntries(CommentTickerBuilder.minTickerCount - 1), postID: PostID("post-1"))
        #expect(sparse.isEmpty)

        let dense = builder.build(shortEntries(CommentTickerBuilder.minTickerCount), postID: PostID("post-1"))
        #expect(dense.count == CommentTickerBuilder.minTickerCount)
    }

    /// Twelve (#3194): fewer would come back in under ~10 s at the band's
    /// speed, and the page shows its comments one at a time instead.
    @Test func theBandNeedsTwelveReactions() {
        #expect(builder.build(shortEntries(11), postID: PostID("post-1")).isEmpty)
        #expect(builder.build(shortEntries(12), postID: PostID("post-1")).count == 12)
    }

    /// The author's initials ride into the model too (#1308): the bubble's
    /// disc has something to say when there is no picture.
    @Test func carriesTheAuthorsInitialsIntoTheModel() {
        let entries = (0..<CommentTickerBuilder.minTickerCount).map { index in
            CommentEntry(
                id: "c\(index)", authorID: ProfileID("p\(index)"), authorName: "Ava Moreau",
                authorHandle: "ava", body: "Nice one \(index)",
                createdAt: Date(timeIntervalSince1970: 1000)
            )
        }
        let queue = builder.build(entries, postID: PostID("post-1"))
        #expect(!queue.isEmpty)
        #expect(queue.allSatisfy { $0.monogram == "AM" })
    }

    /// The author's avatar rides from the comment entry into the ticker
    /// model, so the bubble can draw it leading the text.
    @Test func carriesTheAuthorAvatarIntoTheModel() {
        let url = URL(string: "mock://avatar/3?w=128&h=128")!
        let entries = (0..<CommentTickerBuilder.minTickerCount).map { index in
            CommentEntry(
                id: "c\(index)", authorID: ProfileID("p\(index)"), authorName: "Ava",
                authorHandle: "ava", authorAvatarURL: url, body: "Nice one \(index)",
                createdAt: Date(timeIntervalSince1970: 1000)
            )
        }
        let models = builder.build(entries, postID: PostID("post-1"))
        #expect(!models.isEmpty)
        #expect(models.allSatisfy { $0.avatarURL == url })
    }

    @Test func gateCountsOnlyQualifyingComments() {
        // One short of the gate + 4 disqualified, which it must not count.
        let entries = shortEntries(CommentTickerBuilder.minTickerCount - 1) + [
            entry("long", String(repeating: "x", count: CommentTickerBuilder.maxCharacterCount + 1)),
            entry("multiline", "two\nlines"),
            entry("dupe", "Nice one 0"),
            entry("phrase", "how is this so good"), // within chars, past the word cap
        ]
        #expect(builder.build(entries, postID: PostID("post-1")).isEmpty)
    }

    @Test func filtersLongMultilineDuplicateAndBlankBodies() {
        let entries = shortEntries(CommentTickerBuilder.minTickerCount) + [
            entry("long", String(repeating: "x", count: 200)),
            entry("multiline", "first\nsecond"),
            entry("dupe-case", "NICE ONE 0"), // case-insensitive duplicate
            entry("blank", "   \n  "),
        ]
        let queue = builder.build(entries, postID: PostID("post-1"))
        let ids = Set(queue.map(\.id))
        #expect(queue.count == CommentTickerBuilder.minTickerCount)
        #expect(ids.isDisjoint(with: ["long", "multiline", "dupe-case", "blank"]))
    }

    @Test func trimsWhitespaceAndMeasuresTrimmedLength() {
        // Raw body exceeds the threshold only through padding; it qualifies
        // and the queue carries the trimmed text.
        let padded = "  " + String(repeating: "y", count: CommentTickerBuilder.maxCharacterCount) + "   "
        let entries = shortEntries(CommentTickerBuilder.minTickerCount - 1) + [entry("padded", padded)]
        let queue = builder.build(entries, postID: PostID("post-1"))
        #expect(queue.count == CommentTickerBuilder.minTickerCount)
        #expect(queue.first { $0.id == "padded" }?.text == String(repeating: "y", count: CommentTickerBuilder.maxCharacterCount))
    }

    @Test func emojiRelaxesTheWordCapButPlainPhrasesAreRejected() {
        let entries = shortEntries(CommentTickerBuilder.minTickerCount - 1) + [
            entry("emoji-run", "🔥🔥🔥"),
            entry("emoji-phrase", "so good 😭 fr fr"), // >3 words, emoji-borne → rides
            entry("vs16-emoji", "love this ❤️"), // text-default scalar forced emoji (U+FE0F)
            entry("plain-phrase", "how is this so good"), // >3 words, no emoji → sheet
        ]
        let queue = builder.build(entries, postID: PostID("post-1"))
        let ids = Set(queue.map(\.id))
        #expect(ids.isSuperset(of: ["emoji-run", "emoji-phrase", "vs16-emoji"]))
        #expect(!ids.contains("plain-phrase"))
    }

    /// The pool is capped at a cycle per page the band may fetch, not at one
    /// cycle (#2005).
    @Test func capsThePoolAtMaxPoolItems() {
        let queue = builder.build(shortEntries(CommentTickerBuilder.maxPoolItems + 10), postID: PostID("post-1"))
        #expect(queue.count == CommentTickerBuilder.maxPoolItems)
        #expect(CommentTickerBuilder.maxPoolItems == CommentTickerBuilder.maxItems * (1 + FeedViewModel.maxExtraReactionPages))
    }

    /// In the order the comments came (#2005): deterministic, and a page that
    /// lands later only APPENDS to the pool — so the band merges it without
    /// a restart. The mix is the tape's, per cycle.
    @Test func thePoolKeepsTheCommentsOrderAndALaterPageOnlyAppends() {
        let first = shortEntries(12)
        let pool = builder.build(first, postID: PostID("post-1"))
        #expect(pool == CommentTickerBuilder().build(first, postID: PostID("post-1")))
        #expect(pool.map(\.id) == first.map(\.id))
        let more = (0..<8).map { entry("p2-\($0)", "W \($0)") }
        let grown = builder.build(first + more, postID: PostID("post-1"))
        #expect(Array(grown.prefix(pool.count)) == pool, "a later page reordered the pool")
        #expect(grown.count == pool.count + more.count)
    }
}

// MARK: - View-model seam

private final class StubFeedProvider: FeedProviding, @unchecked Sendable {
    func cachedFirstPage() async -> [FeedEntry]? { nil }
    func loadFirstPage() async throws -> FeedPage { throw FeedError.transport(message: "unused") }
    func loadPage(afterToken token: String) async throws -> FeedPage { throw FeedError.transport(message: "unused") }
    func loadPost(_ id: PostID) async throws -> FeedEntry { throw FeedError.transport(message: "unused") }
}

private final class FakeCommentsProvider: CommentsProviding, @unchecked Sendable {
    private let lock = NSLock()
    private let comments: [CommentEntry]
    private var loadCount = 0

    init(comments: [CommentEntry]) { self.comments = comments }

    var loads: Int { lock.withLock { loadCount } }

    func loadComments(for postID: PostID) async throws -> [CommentEntry] {
        lock.withLock {
            loadCount += 1
            return comments
        }
    }

    func addComment(
        _ body: String, to postID: PostID, parentID: String?, commentID: String
    ) async throws -> CommentEntry {
        throw CommentsError.transport(message: "unused")
    }
}

@MainActor
struct FeedViewModelStreamsTests {
    private func awaitStreamsEmission(_ viewModel: FeedViewModel, activating id: PostID) async -> (PostID, FeedViewModel.CommentStreams) {
        await withCheckedContinuation { continuation in
            viewModel.onCommentStreamsChange = { id, streams in
                viewModel.onCommentStreamsChange = nil
                continuation.resume(returning: (id, streams))
            }
            viewModel.pageDidBecomeActive(id)
        }
    }

    @Test func activationLoadsBuildsAndCachesTheStreams() async {
        let gate = CommentTickerBuilder.minTickerCount
        let provider = FakeCommentsProvider(comments: shortEntries(gate))
        let viewModel = FeedViewModel(repository: StubFeedProvider(), commentsProvider: provider,
        unavailablePosts: UnavailablePosts(viewerEvents: ViewerEvents()))
        let id = PostID("post-0042")

        let (emittedID, streams) = await awaitStreamsEmission(viewModel, activating: id)
        #expect(emittedID == id)
        #expect(streams.reactions.count == gate)
        #expect(streams.subtitles.isEmpty) // all short bodies — nothing semantic
        #expect(streams.commentCount == gate) // raw total, before any surface filter
        #expect(viewModel.commentStreams(for: id) == streams)

        // Re-activation re-emits the cached streams without another load.
        let (_, again) = await awaitStreamsEmission(viewModel, activating: id)
        #expect(again == streams)
        #expect(provider.loads == 1)
    }

    /// One fetch feeds both surfaces: mixed comments partition into the
    /// band's queue and the zone's cues with no overlap.
    @Test func mixedCommentsPartitionIntoBothStreams() async {
        let semantic = (0..<3).map { entry("sem\($0)", "This is a longer thought number \($0) worth reading.") }
        let gate = CommentTickerBuilder.minTickerCount
        let provider = FakeCommentsProvider(comments: shortEntries(gate) + semantic)
        let viewModel = FeedViewModel(repository: StubFeedProvider(), commentsProvider: provider,
        unavailablePosts: UnavailablePosts(viewerEvents: ViewerEvents()))

        let (_, streams) = await awaitStreamsEmission(viewModel, activating: PostID("post-0042"))
        #expect(streams.reactions.count == gate)
        #expect(streams.subtitles.count == 3)
        #expect(streams.commentCount == gate + 3)
        #expect(Set(streams.reactions.map(\.id)).isDisjoint(with: streams.subtitles.map(\.id)))
        #expect(provider.loads == 1)
    }

    /// A post BELOW the band's gate hands every comment to the zone. The
    /// band and the zone used to gate independently, so three short comments
    /// cleared neither and the page rendered a blank comment zone on a post
    /// that had a conversation. The band's RESOLVED emptiness is now what
    /// decides the partition, so nothing can be claimed by a surface that
    /// never shows it.
    @Test func aPostBelowTheBandsGateHandsEveryCommentToTheZone() async {
        let provider = FakeCommentsProvider(comments: shortEntries(3))
        let viewModel = FeedViewModel(repository: StubFeedProvider(), commentsProvider: provider,
        unavailablePosts: UnavailablePosts(viewerEvents: ViewerEvents()))

        let (_, streams) = await awaitStreamsEmission(viewModel, activating: PostID("post-0001"))
        #expect(streams.reactions.isEmpty)
        #expect(streams.subtitles.count == 3)
        #expect(streams.commentCount == 3) // a post fact, not a surface artifact
        #expect(streams.isLoaded)
    }

    /// A single comment is a stream. Nothing about the zone's rendering may
    /// depend on how many comments a post happens to have — only zero is
    /// special, and that is the empty-state pill's job.
    @Test func oneCommentStillFillsTheZone() async {
        let provider = FakeCommentsProvider(comments: [entry("only", "Where was this taken?")])
        let viewModel = FeedViewModel(repository: StubFeedProvider(), commentsProvider: provider,
        unavailablePosts: UnavailablePosts(viewerEvents: ViewerEvents()))

        let (_, streams) = await awaitStreamsEmission(viewModel, activating: PostID("post-0001"))
        #expect(streams.reactions.isEmpty)
        #expect(streams.subtitles.map(\.id) == ["only"])
        #expect(streams.commentCount == 1)
    }

    /// A post the backend answers with NO comments at all loads as
    /// KNOWN-zero: `isLoaded` is what separates it from the pre-load
    /// `.empty` sentinel (otherwise value-identical), and it is the seam
    /// the chrome's "No comments yet" empty state renders on — never
    /// while a fetch is still in flight.
    @Test func zeroCommentPostLoadsAsKnownZero() async {
        let provider = FakeCommentsProvider(comments: [])
        let viewModel = FeedViewModel(repository: StubFeedProvider(), commentsProvider: provider,
        unavailablePosts: UnavailablePosts(viewerEvents: ViewerEvents()))
        let id = PostID("post-0009")

        #expect(FeedViewModel.CommentStreams.empty.isLoaded == false)
        #expect(viewModel.commentStreams(for: id).isLoaded == false)

        let (_, streams) = await awaitStreamsEmission(viewModel, activating: id)
        #expect(streams.isLoaded)
        #expect(streams.commentCount == 0)
        #expect(streams.reactions.isEmpty)
        #expect(streams.subtitles.isEmpty)
        #expect(streams != .empty)
        #expect(viewModel.commentStreams(for: id) == streams)
    }
}
