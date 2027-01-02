import CoreContracts
import CoreModels
import Foundation
import MediaCore
import MediaCoreFixtures
import Testing
import TestSupport
import UIKit
@testable import Feed
@testable import ThreadKit

/// The comments' source, its viewer and its answers the test's own. A class
/// with a lock: the synchronous conditions read it.
private final class Source: CommentsProviding, @unchecked Sendable {
    struct Sent: Equatable {
        let body: String
        let parentID: String?
        let commentID: String
    }

    private let lock = NSLock()
    private var storedViewer: ProfileID?
    private var storedComments: [CommentEntry]
    private var storedHasOlder = false
    private var storedSent: [Sent] = []
    private var held: [CheckedContinuation<Bool, Never>] = []
    private var storedHolds = false

    init(viewer: String? = "me", comments: [CommentEntry] = []) {
        storedViewer = viewer.map { ProfileID($0) }
        storedComments = comments
    }

    var viewer: ProfileID? {
        get { lock.withLock { storedViewer } }
        set { lock.withLock { storedViewer = newValue } }
    }
    var comments: [CommentEntry] {
        get { lock.withLock { storedComments } }
        set { lock.withLock { storedComments = newValue } }
    }
    var hasOlder: Bool {
        get { lock.withLock { storedHasOlder } }
        set { lock.withLock { storedHasOlder = newValue } }
    }
    /// Whether a send waits for `answer`.
    var holds: Bool {
        get { lock.withLock { storedHolds } }
        set { lock.withLock { storedHolds = newValue } }
    }
    var sent: [Sent] { lock.withLock { storedSent } }
    var isWaiting: Bool { lock.withLock { !held.isEmpty } }

    func answer(landed: Bool) {
        let waiting = lock.withLock {
            defer { held = [] }
            return held
        }
        waiting.forEach { $0.resume(returning: landed) }
    }

    func loadComments(for postID: PostID) async throws -> [CommentEntry] { comments }
    func loadCommentsPage(for postID: PostID, after pageToken: String?) async throws -> CommentPage {
        lock.withLock {
            return CommentPage(entries: storedComments, nextPageToken: storedHasOlder ? "older" : nil)
        }
    }
    nonisolated func cachedViewerIdentity() -> ViewerIdentity? {
        viewer.map { ViewerIdentity(name: $0.rawValue, avatarURL: nil, profileID: $0) }
    }
    func viewerIdentity() async -> ViewerIdentity? { cachedViewerIdentity() }

    func addComment(_ body: String, to postID: PostID, parentID: String?, commentID: String) async throws -> CommentEntry {
        let waits = lock.withLock {
            storedSent.append(Sent(body: body, parentID: parentID, commentID: commentID))
            return storedHolds
        }
        if waits {
            let landed = await withCheckedContinuation { continuation in
                lock.withLock { held.append(continuation) }
            }
            guard landed else { throw CommentsError.transport(message: "offline") }
        }
        return comment(commentID, body, parentID: parentID)
    }
}

private struct OnePostFeed: FeedProviding {
    func cachedFirstPage() async -> [FeedEntry]? { nil }
    func loadFirstPage() async throws -> FeedPage { FeedPage(entries: [], nextPageToken: nil, isCold: false) }
    func loadPage(afterToken token: String) async throws -> FeedPage { FeedPage(entries: [], nextPageToken: nil, isCold: false) }
    func loadPost(_ id: PostID) async throws -> FeedEntry {
        FeedEntry(
            post: Post(id: id, authorID: ProfileID("ava"), caption: "hi", attachments: [], publishedAt: Date(timeIntervalSince1970: 0)),
            author: AuthorSummary(id: ProfileID("ava"), handle: "ava", displayName: "Ava", avatarURL: nil),
            likeCount: 0
        )
    }
}

private func comment(_ id: String, _ body: String = "nice", parentID: String? = nil) -> CommentEntry {
    CommentEntry(
        id: id, authorID: ProfileID("ava"), authorName: "Ava", authorHandle: "ava", body: body,
        createdAt: Date(timeIntervalSince1970: 0), parentID: parentID
    )
}

/// THE WORDS LEFT UNSENT COME BACK (#2843): a comments sheet's panel goes with
/// it, by its ✕, a pull on its header or, now, on its writing bar; what was
/// being written waits for the next one.
@MainActor
struct UnsentCommentTests {
    private let post = PostID("p1")
    private let kept = SnapUnsentComments()

    /// A panel as the sheet shows it, its first page read.
    private func panel(_ source: Source) async -> PostDetailViewController {
        let controller = PostDetailViewController(
            viewModel: PostDetailViewModel(postID: post, repository: OnePostFeed(), commentsProvider: source),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher())
        )
        controller.loadViewIfNeeded()
        #expect(await settle { controller.viewModel.appliedFirstPageGeneration > 0 }, "the comments never came")
        return controller
    }

    private func close(_ panel: PostDetailViewController, open: PostDetailViewController? = nil) {
        kept.keep(from: panel, for: post, open: { open })
    }

    private func reopen(_ source: Source) async -> PostDetailViewController {
        let next = await panel(source)
        kept.putBack(in: next, for: post)
        return next
    }

    @Test func theWordsComeBackOnceWithWhomTheyAnswer() async {
        let source = Source(comments: [comment("c1")])
        let first = await panel(source)
        #expect(first.unsentComment == nil, "an empty field leaves something behind")
        first.composeBar.draftText = "  \n"
        #expect(first.unsentComment == nil, "a blank field leaves something behind")
        first.setReplyTarget((parentID: "c1", name: "Ava"))
        first.composeBar.draftText = "Half a thought"
        close(first)

        let next = await reopen(source)
        #expect(next.composeBar.draftText == "Half a thought")
        #expect(next.replyTarget?.parentID == "c1", "a reply came back as a comment of its own")
        #expect(!next.composeBar.debugTextView.isFirstResponder, "the keys came up by themselves")
        next.composeBar.draftText = ""
        close(next)
        let last = await reopen(source)
        #expect(last.composeBar.draftText.isEmpty, "words rubbed out came back")
    }

    /// Another profile, or a guest, never finds them; their own writer does.
    @Test(arguments: ["other", nil] as [String?]) func nobodyElseFindsTheWords(viewer: String?) async {
        let source = Source()
        let mine = await panel(source)
        mine.composeBar.draftText = "Mine"
        close(mine)

        source.viewer = viewer.map { ProfileID($0) }
        let theirs = await reopen(source)
        #expect(theirs.composeBar.draftText.isEmpty, "one profile's words showed to \(viewer ?? "a guest")")
        close(theirs)

        source.viewer = ProfileID("me")
        let again = await reopen(source)
        #expect(again.composeBar.draftText == "Mine")
    }

    /// A comment sent leaves nothing, even if the sheet closes before the
    /// server answers.
    @Test func aSentCommentLeavesNothing() async {
        let source = Source()
        source.holds = true
        let first = await panel(source)
        first.composeBar.debugSend("Sent")
        #expect(await settle { source.isWaiting })
        close(first)
        source.answer(landed: true)
        #expect(await settle { !first.viewModel.isComposing })
        let next = await reopen(source)
        #expect(next.composeBar.draftText.isEmpty)
    }

    /// A send that fails once its sheet has gone gives its words back, once,
    /// and they go again under the same id (#795).
    @Test func aSendFailingAfterTheCloseGivesItsWordsBackOnce() async throws {
        let source = Source()
        source.holds = true
        let first = await panel(source)
        first.composeBar.debugSend("Lost on the way")
        #expect(await settle { source.isWaiting })
        close(first)
        source.answer(landed: false)
        #expect(await settle { !first.viewModel.isComposing })

        let next = await reopen(source)
        #expect(next.composeBar.draftText == "Lost on the way")
        let other = await reopen(source)
        #expect(other.composeBar.draftText.isEmpty, "the words came back twice")
        source.holds = false
        next.composeBar.debugSend(next.composeBar.draftText)
        #expect(await settle { source.sent.count == 2 })
        let failed = try #require(source.sent.first), last = try #require(source.sent.last)
        #expect(failed.commentID == last.commentID, "sent again as another comment")
    }

    /// The comments already open again by then take them at once — never over
    /// what is being written there.
    @Test(arguments: [false, true]) func aLateFailureReachesThePanelOpenByThen(writing: Bool) async {
        let source = Source()
        source.holds = true
        let first = await panel(source)
        first.composeBar.debugSend("Late")
        #expect(await settle { source.isWaiting })
        let second = await panel(source)
        if writing { second.composeBar.draftText = "Something else" }
        close(first, open: second)
        source.answer(landed: false)
        #expect(await settle { !first.viewModel.isComposing })
        #expect(second.composeBar.draftText == (writing ? "Something else" : "Late"))
        close(second)
        let next = await reopen(source)
        #expect(next.composeBar.draftText == (writing ? "Late\nSomething else" : "Late"), "some words were lost")
        next.composeBar.draftText = ""
        close(next)
        let last = await reopen(source)
        #expect(last.composeBar.draftText.isEmpty, "the words came back twice")
    }

    /// Typed while another comment was on its way, then closed: the comment
    /// fails, and neither takes the other's place — the failed words, then
    /// what was typed since, as in an open panel (`restoreUnsent`).
    @Test func wordsTypedDuringASendThatFailsAreKeptWithItsOwn() async {
        let source = Source()
        source.holds = true
        let first = await panel(source)
        first.composeBar.debugSend("First")
        #expect(await settle { source.isWaiting })
        first.composeBar.draftText = "Second"
        close(first)
        source.answer(landed: false)
        #expect(await settle { !first.viewModel.isComposing })
        let next = await reopen(source)
        #expect(next.composeBar.draftText == "First\nSecond")
    }

    /// A failed comment's words, changed before the close, are another
    /// comment: they come back even if the first one landed after all, and go
    /// under an id of their own.
    @Test func editedWordsComeBackEvenIfTheFirstOnesLanded() async throws {
        let source = Source()
        source.holds = true
        let first = await panel(source)
        first.composeBar.debugSend("Nice")
        #expect(await settle { source.isWaiting })
        source.answer(landed: false)
        #expect(await settle { first.composeBar.draftText == "Nice" })
        first.composeBar.draftText = "Nice, and more"
        close(first)
        let spent = try #require(source.sent.first).commentID
        source.comments = [comment(spent, "Nice")]
        source.holds = false
        let next = await reopen(source)
        #expect(next.composeBar.draftText == "Nice, and more", "the new words were taken for the old ones")
        next.composeBar.debugSend(next.composeBar.draftText)
        #expect(await settle { source.sent.count == 2 })
        #expect(source.sent.last?.commentID != spent)
    }

    /// Each profile's words wait for it on the same post.
    @Test func twoProfilesWordsWaitOnTheSamePost() async {
        let source = Source()
        let mine = await panel(source)
        mine.composeBar.draftText = "Mine"
        close(mine)
        source.viewer = ProfileID("other")
        let theirs = await reopen(source)
        theirs.composeBar.draftText = "Theirs"
        close(theirs)
        source.viewer = ProfileID("me")
        let again = await reopen(source)
        #expect(again.composeBar.draftText == "Mine", "another profile's words took their place")
        source.viewer = ProfileID("other")
        let other = await reopen(source)
        #expect(other.composeBar.draftText == "Theirs")
    }

    /// Written before the profile is known, they are nobody's: not kept.
    @Test func wordsOfNobodyAreNotKept() async {
        let source = Source(viewer: nil)
        let first = await panel(source)
        first.composeBar.draftText = "Whose?"
        close(first)
        let next = await reopen(source)
        #expect(next.composeBar.draftText.isEmpty)
    }

    /// An answer lost on the way is not a comment lost: found in the thread,
    /// its words are not offered again.
    @Test func wordsThatLandedAfterAllAreNotPutBack() async throws {
        let source = Source()
        source.holds = true
        let first = await panel(source)
        first.composeBar.debugSend("Landed")
        #expect(await settle { source.isWaiting })
        close(first)
        source.answer(landed: false)
        #expect(await settle { !first.viewModel.isComposing })
        let id = try #require(source.sent.first).commentID
        source.comments = [comment(id, "Landed")]
        let next = await reopen(source)
        #expect(next.composeBar.draftText.isEmpty)
    }

    /// The comment answered was deleted meanwhile: the words go as a plain
    /// comment. While older comments are still to be read it may be one of
    /// those, and the reply stays one.
    @Test(arguments: [false, true]) func aReplyToNothingGoesAsAComment(older: Bool) async {
        let source = Source(comments: [comment("c1"), comment("c2")])
        let first = await panel(source)
        first.setReplyTarget((parentID: "c1", name: "Ava"))
        first.composeBar.draftText = "Agreed"
        close(first)
        source.comments = [comment("c2")]
        source.hasOlder = older
        let next = await reopen(source)
        next.composeBar.debugSend(next.composeBar.draftText)
        #expect(await settle { source.sent.count == 1 })
        #expect(source.sent.first == Source.Sent(
            body: "Agreed", parentID: older ? "c1" : nil, commentID: source.sent.first?.commentID ?? ""
        ))
    }
}
