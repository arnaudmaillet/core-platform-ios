import CoreModels
import FeedInterface
import CoreNavigation
import CoreNetworking
import EntityStore
import Foundation
import ThreadKit

/// The comments' two orders (#2007): Recent, the server's chronology; Popular,
/// its ranking (`ListTopLevel` POPULARITY) — each a tab of the panel.
public enum CommentSortOrder: Sendable, Hashable {
    case recent
    case popular
}

/// When a post's comments have a Popular tab at all (#2007).
///
/// A ranking of a handful of comments reorders nothing anyone would notice,
/// and a selector that visibly does nothing reads as broken — so below the
/// threshold there is one Recent stream, no selector, and the bar's width
/// stays the author's. The owner can lower it to zero, here.
enum CommentSortPolicy {
    /// ⚠️ NO THRESHOLD (#2287, the owner 2026-11-11: "Popular toujours"): both
    /// tabs are live whatever the count, so every panel opens on Popular and
    /// a swipe changes tab. Until then it was 10, and a post with fewer
    /// comments showed Popular greyed and opened on Recent.
    static let minimumComments = 0

    static func isAvailable(commentCount: Int) -> Bool {
        commentCount >= minimumComments
    }
}

@MainActor
public final class PostDetailViewModel {
    public nonisolated enum Phase: Equatable, Sendable {
        case loading
        case content(PostDetailDisplayModel)
        case failed(message: String)
        /// The server no longer shows this post to the viewer (#447): an
        /// answer, with nothing to try again.
        case unavailable(message: String)
    }

    nonisolated static let unavailableMessage = "This post isn\u{2019}t available"

    /// Whether the server shows this post to the viewer no more (#447). Its
    /// actions then do nothing (#1404): the screen has taken them away, and
    /// a like or a comment the server would refuse never leaves.
    var isUnavailable: Bool {
        if case .unavailable = phase { return true }
        return false
    }

    public struct EngagementState: Equatable, Sendable {
        public var likeCount: Int64
        public var isLiked: Bool
    }

    /// The comments section state.
    public nonisolated enum CommentsState: Equatable, Sendable {
        case loading
        case loaded([CommentDisplayModel])
        /// The FIRST page failed and there is nothing on screen to keep (#798).
        /// `retryComments()` asks for it again.
        ///
        /// ⚠️ Never sent over comments already shown — a prefetched page, a
        /// refresh, pages below the first: a failure leaves those as they are.
        /// Only an empty stream that never got an answer reads as failed,
        /// because that is the one case where the alternative — `.loaded([])`
        /// — says "No comments yet" about a post that may have hundreds.
        case failed(message: String)
    }

    public var onPhaseChange: ((Phase) -> Void)?
    public var onEngagementChange: ((EngagementState) -> Void)?
    public var onCommentsChange: ((CommentsState) -> Void)?
    /// The Popular tab's stream (#2007): the comments in the server's
    /// popularity order, with the viewer's own leading. `.loading` until its
    /// first page answers.
    public var onPopularCommentsChange: ((CommentsState) -> Void)?
    /// Recent's older page, as the panel's "Earlier comments" row shows it
    /// (#2298): on its way, failed, or neither.
    enum OlderCommentsLoad: Equatable {
        case idle
        case loading
        case failed
    }

    /// Where Recent's older page stands (#2298). A failure stays until the
    /// next ask, so the row can offer it again in place.
    private(set) var olderCommentsLoad: OlderCommentsLoad = .idle {
        didSet {
            guard olderCommentsLoad != oldValue else { return }
            onOlderCommentsLoadChange?(olderCommentsLoad)
        }
    }

    /// Told when `olderCommentsLoad` changes.
    var onOlderCommentsLoadChange: ((OlderCommentsLoad) -> Void)?
    /// True while a comment is being posted (disables the send control).
    public var onComposingChange: ((Bool) -> Void)?
    /// Who is composing — the bar's leading avatar. Fires once per load, and
    /// only when the provider knows: the placeholder disc stays otherwise.
    public var onViewerIdentityChange: ((ViewerIdentity) -> Void)?

    /// The draft's first message was published: this screen is that post now,
    /// and every action from here on targets it.
    var onPublished: ((FeedEntry) -> Void)?
    /// Publishing failed: the text, which the composer had already cleared.
    var onPublishFailed: ((String) -> Void)?
    /// Why the last publish failed (a refused mention, #397); nil: plain.
    private(set) var publishFailureReason: String?
    /// A comment the server didn't take: its text, and whether the author's setting refused it.
    var onCommentFailed: ((_ text: String, _ refused: Bool) -> Void)?
    /// The viewer's comment landed: its id, said just BEFORE the stream that
    /// holds it is emitted — so the host can play the row's arrival (#920).
    var onCommentPosted: ((_ commentID: String) -> Void)?
    /// The viewer's comment, reply or voice comment landed on `authorID`'s post: its bell (#2715).
    var onViewerCommented: ((_ authorID: ProfileID?) -> Void)?
    /// Approving or declining a held comment failed; the comment stays held.
    var onReviewFailed: ((_ approve: Bool) -> Void)?

    /// Internal, not private: the compose bar's boost button spends against
    /// this identity, and the view controller is the one holding the wallet.
    ///
    /// ⚠️ NIL FOR A DRAFT — the "+" menu's Text Post, whose post does not exist
    /// until its first message is sent. Every read says what a draft does
    /// instead, and `adoptPublished` is the one place it is set afterwards.
    private(set) var postID: PostID?
    /// How a draft becomes a post. Nil for every screen showing one that exists.
    private var draft: PostDetailDraft?
    var isDraft: Bool { postID == nil }
    private let repository: any FeedProviding
    private let engagementProvider: (any EngagementProviding)?
    private let commentsProvider: (any CommentsProviding)?
    private let router: (any Router)?
    let now: @Sendable () -> Date

    private var comments: [CommentEntry] = [] {
        didSet { forgetUnsentIfItLanded() }
    }
    /// The comment that failed last — its text, its parent and the id it was
    /// sent under — kept so that sending it again is a RETRY (#795).
    ///
    /// ⚠️ **THE ID IS comment.v1's IDEMPOTENCY KEY.** A failure is not proof
    /// the server didn't take it: the write can land and only the answer be
    /// lost. The failed text goes back into the composer
    /// (`onCommentFailed`), and when the viewer sends that same text under
    /// the same parent it goes under the same id, so the server answers with
    /// the comment it already has instead of posting a twin. Edited text, or
    /// another parent, is a new comment and takes a new id.
    private var unsent: (body: String, parentID: String?, commentID: String)?

    /// ⚠️ **A FAILED COMMENT THAT TURNS UP IN THE STREAM DID LAND.** Its id is
    /// spent: kept, the viewer's next comment with the same words would go
    /// out under it and be answered with the one already there — a comment
    /// they meant to post again, swallowed. Asked on every change to the
    /// stream, so a refresh, a page or a merge all count.
    private func forgetUnsentIfItLanded() {
        guard let id = unsent?.commentID, comments.contains(where: { $0.id == id }) else { return }
        unsent = nil
    }
    /// Where the next page of comments starts; nil when there is none, or
    /// before the first page has answered (#589).
    private var nextPageToken: String?
    /// The page being fetched — one at a time.
    private var pageLoad: Task<Void, Never>?
    /// Where each thread's replies continue (#637), by parent id: from the
    /// page that brought the thread, then from each "View more" page. A
    /// thread with none here starts from its first page (one the cache
    /// opened, which keeps no cursor), dropping what it already shows.
    private var replyCursors: [String: String] = [:]
    /// The threads whose next replies are on their way — one fetch each.
    private(set) var replyLoads: Set<String> = []
    /// Bumped by every reset, so a page from before it neither lands nor
    /// frees the slot a newer fetch holds.
    private var pagingGeneration = 0
    /// The first page's load is out: a near-end reached meanwhile is honoured
    /// as soon as it says whether there is more.
    /// Internal-readable for the test that overlaps two first-page loads.
    private(set) var isLoadingFirstPage = false
    /// Bumped by every first-page load (#798). First-page loads OVERLAP — a
    /// pull while the first is out, the check after a review — and without a
    /// token whichever ended first cleared `isLoadingFirstPage` for the one
    /// still out, and a late failure could cover an answer that had landed.
    /// Only the latest load clears the flag or reports a failure.
    private var firstPageGeneration = 0
    /// The newest first-page load whose answer has landed: an OLDER answer
    /// arriving after it is stale and dropped.
    private var appliedFirstPageGeneration = 0
    /// The viewer's comments, each with the newest first-page load asked for
    /// BEFORE it landed (#993).
    ///
    /// ⚠️ A FIRST PAGE ASKED FOR BEFORE A COMMENT CANNOT CARRY IT. Opened on a
    /// cached page, the stream refreshes it at once; post while that refresh
    /// is out and its answer — the page as it was before the comment —
    /// replaced the stream and took the viewer's comment back off the screen,
    /// right after it had bounced in. Under load the refresh lands that late
    /// (the suite caught it). Such a page keeps these comments; one asked for
    /// after them is the truth about them, and retires them.
    private var postedDuringFirstPage: [(entry: CommentEntry, askedBefore: Int)] = []
    /// The view is showing an answer — a loaded stream, empty or not — rather
    /// than its skeleton or the failed row. What a failure must never cover.
    private var showsAnswer = false
    /// The last first-page load failed with nothing on screen (`.failed`):
    /// what `retryComments()` answers to.
    private var firstPageFailed = false
    /// What the failed stream says (#798).
    nonisolated static let commentsFailureMessage = "Couldn't load comments"
    private var wantsNextPage = false
    /// Pages beyond the first are on screen: a refresh merges its first page
    /// over them rather than replacing the stream.
    private var hasLaterPages = false
    /// A page filtered down to nothing still carries a token; this many in a
    /// row are walked through before giving up until the next approach.
    static let maxEmptyPagesInARow = 5
    /// The Popular tab's stream (#2007), beside Recent's (`comments`).
    let popular = RankedCommentsStream()
    /// The comments' likes, from the server (#637): point stakes like a
    /// post's, read with engagement's `BatchGetLikes` as comments arrive and
    /// moved optimistically by the viewer's taps. Living in the VIEW MODEL,
    /// likes are part of the data pipeline: every row reads one truth.
    private var commentLikes: [String: CommentLikes] = [:]
    /// The comments whose likes were asked for — once each.
    private var commentLikesAsked: Set<String> = []
    /// The comments with a like on its way — one at a time each.
    private var commentLikesInFlight: Set<String> = []
    /// Comment likes are a capability of the engagement provider.
    private var commentLiking: (any CommentLiking)? { engagementProvider as? any CommentLiking }
    /// Held comments whose review is on its way to the server.
    private var reviewing: Set<String> = []
    private(set) var isComposing = false

    private var recovery: RecoveryObservation?
    /// The monitor whose recoveries reload this store — the shared one; a
    /// test hands its own (the shared one is process-wide).
    var connectivity: ConnectivityMonitor = .shared
    var phase: Phase = .loading { didSet { onPhaseChange?(phase) } }
    /// The viewer's own like, and the count the post was loaded with — the
    /// fallback for a post the store no longer holds.
    private var engagement = EngagementState(likeCount: 0, isLiked: false)
    /// The post's live count (#896): a like placed in the feed, on a card or
    /// in this page's own comments bar, and every realtime tick, all reach
    /// this page through it.
    let entities: any EntityReading & EntityWriting
    private var entityObservation: EntityObservation?
    private var likeInFlight = false
    private var authorID: ProfileID?
    /// The loaded author's identity slice — attached to the `.profile` route
    /// so the destination composes its chrome synchronously.
    private var authorStub: ProfileIdentityStub?
    private var load: Task<Void, Never>?
    /// The face the composer — and, on a draft, the page's bars — is wearing.
    /// A draft publishes as THIS rather than as a fresh lookup, which could
    /// answer with a different profile, or with none.
    private(set) var shownIdentity: ViewerIdentity?

    /// The same face twice is not news: the cached identity and the fetched
    /// one usually agree, and a second push would restart the avatar's fetch
    /// over a picture already on screen.
    private func show(_ identity: ViewerIdentity) {
        guard identity != shownIdentity else { return }
        let couldReview = isViewerPostOwner
        let before = shownIdentity?.profileID
        shownIdentity = identity
        onViewerIdentityChange?(identity)
        // Who may review held comments follows the viewer.
        let reviewChanged = isViewerPostOwner != couldReview && comments.contains(where: \.isHeld)
        // And so does whose threads lead the stream (#921).
        let ownChanged = before != identity.profileID && comments.contains {
            Self.isOwnThread($0, viewer: before) || Self.isOwnThread($0, viewer: identity.profileID)
        }
        if showsAnswer, reviewChanged || ownChanged { emitComments() }
    }

    /// The viewer is the post's author — the one who reviews its held comments.
    private var isViewerPostOwner: Bool {
        guard let authorID, let viewer = shownIdentity?.profileID else { return false }
        return authorID == viewer
    }

    public init(
        postID: PostID,
        repository: any FeedProviding,
        engagementProvider: (any EngagementProviding)? = nil,
        commentsProvider: (any CommentsProviding)? = nil,
        router: (any Router)? = nil,
        entities: (any EntityReading & EntityWriting)? = nil,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.postID = postID
        self.repository = repository
        self.engagementProvider = engagementProvider
        self.commentsProvider = commentsProvider
        self.router = router
        self.entities = entities ?? EntityStore()
        self.now = now
        observeEntity(postID)
    }

    /// A post that does not exist yet: the "+" menu's Text Post. It fetches
    /// nothing, shows an empty stream from its first frame, and its first send
    /// PUBLISHES the post (`draft`) instead of commenting on one — after which
    /// it is exactly the view model of that post.
    init(
        draft: PostDetailDraft,
        repository: any FeedProviding,
        engagementProvider: (any EngagementProviding)? = nil,
        commentsProvider: (any CommentsProviding)? = nil,
        router: (any Router)? = nil,
        entities: (any EntityReading & EntityWriting)? = nil,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.postID = nil
        self.draft = draft
        self.repository = repository
        self.engagementProvider = engagementProvider
        self.commentsProvider = commentsProvider
        self.router = router
        self.entities = entities ?? EntityStore()
        self.now = now
    }

    /// Re-draws the like whenever the post's count moves in the store —
    /// whoever moved it.
    private func observeEntity(_ id: PostID) {
        entityObservation = entities.observePost(id) { [weak self] changed in
            guard let self, changed == self.postID else { return }
            self.onEngagementChange?(self.engagementState)
            self.showEditedCaption()
        }
    }

    // MARK: - Inputs

    public func viewDidLoad() {
        armRecovery()
        // A DRAFT HAS NOTHING TO LOAD — no post, so no comments — and it shows
        // a LOADED empty stream on its first frame rather than a skeleton: the
        // page is empty because it is new, not because it is waiting. Only the
        // viewer is asked for, because the viewer is the author.
        guard !isDraft else {
            showsAnswer = true
            onCommentsChange?(.loaded([]))
            loadViewerIdentity()
            return
        }
        // Comments FIRST, and not chained to the post.
        //
        // `loadComments` used to be called at the end of the post's load task,
        // after `await repository.loadPost` — so a prefetched first page,
        // sitting in the cache and readable synchronously, still could not
        // reach the screen until a network round trip for the POST came back.
        // The panel showed its skeleton throughout, which for a text page
        // opened by a hero flight is the whole transition.
        //
        // Nothing in the comment stream depends on the post entry: it is keyed
        // by `postID` and stamped with `now`. The caption row arrives with the
        // post and introduces itself without animating
        // (`animatesStreamApply(introducesCaption:)`), which is exactly the
        // case that seam already existed for.
        loadComments()
        reload()
        loadViewerIdentity()
    }

    /// Reloads after an outage (#793): what failed while the network was gone
    /// comes back on its own when it returns — the viewer no longer has to
    /// find a way to retry, screen by screen.
    private func armRecovery() {
        guard recovery == nil else { return }
        recovery = connectivity.onRecovery { [weak self] in self?.recoverFromOutage() }
    }

    private func recoverFromOutage() {
        guard case .failed = phase else { return }
        refresh()
    }

    public func refresh() {
        guard load == nil, !isDraft else { return }
        // Explicitly, because the comment load is no longer chained to the
        // post's: a pull-to-refresh that silently stopped refreshing the
        // comments would be the obvious cost of unchaining them.
        loadComments()
        reload()
    }

    /// The failed stream's Try Again (#798): the first page, asked again. A
    /// no-op unless the stream is showing `.failed` and nothing is already out.
    public func retryComments() {
        guard firstPageFailed, !isLoadingFirstPage else { return }
        loadComments()
    }

    /// Try Again past "taking longer" (#1770): the first page is asked again
    /// even while one is still out — the newer read supersedes it
    /// (`firstPageGeneration`).
    public func retryCommentsAfterWait() {
        guard firstPageFailed || isLoadingFirstPage else { return }
        loadComments()
    }

    /// The post's live count — the store's, else the one it was loaded with.
    public var engagementState: EngagementState {
        var state = engagement
        if let postID, let live = entities.post(postID)?.likeCount { state.likeCount = live }
        return state
    }

    /// Optimistic like: one point on the post (#676), shown at once, taken
    /// back if it does not land. Final — there is no unlike. One in flight
    /// at a time. The point goes on the store's count, so every screen
    /// showing the post shows it (#896); the store's change re-draws this one.
    public func like() {
        guard let engagementProvider, let postID, !likeInFlight, !isUnavailable else { return }
        let wasLiked = engagement.isLiked
        let before = engagementState.likeCount
        engagement.isLiked = true
        likeInFlight = true
        if entities.post(postID)?.likeCount == nil {
            entities.setLikeCount(before + 1, for: postID)
        } else {
            entities.addLikes(1, to: postID)
        }

        Task { [weak self] in
            guard let self else { return }
            do {
                try await engagementProvider.like(postID)
            } catch {
                self.engagement.isLiked = wasLiked
                self.entities.addLikes(-1, to: postID)
            }
            self.likeInFlight = false
        }
    }

    /// Author tapped — route to their profile (the same cross-feature path the
    /// feed uses). Post detail never imports Profile.
    public func didTapAuthor() {
        guard let authorID else { return }
        router?.route(to: .profile(authorID, stub: authorStub))
    }

    /// Posts a comment. Disables the composer while in flight; on success a
    /// top-level comment is prepended, a reply (non-nil `parentID`) is
    /// inserted at the END of its parent's reply block — the thread reads
    /// downward, oldest reply first, matching the repository's order.
    /// Empty/whitespace input is ignored.
    ///
    /// On a DRAFT the text is not a comment: it is the post, and sending it
    /// publishes it (`publish(_:through:)`).
    public func submitComment(_ text: String, parentID: String? = nil) {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty, !isComposing else { return }
        if let draft { return publish(body, through: draft) }
        guard let commentsProvider, let postID, !isUnavailable else { return }
        let commentID: String
        if let unsent, unsent.body == body, unsent.parentID == parentID {
            commentID = unsent.commentID
        } else {
            commentID = UUID().uuidString
        }
        setComposing(true)
        Task { [weak self] in
            guard let self else { return }
            do {
                let entry = try await commentsProvider.addComment(
                    body, to: postID, parentID: parentID, commentID: commentID
                )
                self.unsent = nil
                self.postedDuringFirstPage.append((entry, self.firstPageGeneration))
                // Only a row that is NEW arrives: a replay answered with a
                // comment already on screen (#795) is not one.
                if self.insertSubmitted(entry) { self.onCommentPosted?(entry.id) }
                self.onViewerCommented?(self.authorID)
                // At Popular's top too, as the viewer's own (#2007); the
                // emission below renders both.
                self.popular.addOwn(entry, notify: false)
                self.emitComments()
                self.setComposing(false)
            } catch {
                self.unsent = (body, parentID, commentID)
                // A reload during the send may already have shown it landed.
                self.forgetUnsentIfItLanded()
                self.setComposing(false)
                self.onCommentFailed?(body, (error as? CommentsError) == .notAllowed)
            }
        }
    }

    /// Publishes the draft's first message as the post, authored by the face
    /// the composer is wearing at the moment of sending — the doctrine
    /// `adoptActiveViewer` states for comments: what you see is who it is by.
    ///
    /// ⚠️ THE TASK HOLDS THE DRAFT, NOT THE SCREEN. Closing the page while it
    /// publishes must not cancel a post the viewer has already sent: it lands
    /// with nobody here to become it, and the feed still receives it.
    private func publish(_ body: String, through draft: PostDetailDraft) {
        setComposing(true)
        let commentsProvider = commentsProvider
        let shown = shownIdentity?.author
        let showcase = draftShowcase
        Task { [weak self] in
            // The face on screen; asked for only when none has been shown yet.
            // And NEVER nil: an author-less publish goes out as the account's
            // first profile — a post by someone the viewer did not see named.
            var author = shown
            if author == nil { author = await commentsProvider?.viewerIdentity()?.author }
            // On a failure, composing ends BEFORE the text comes back: a host
            // deciding from both (the Text Post page's swipe guard) must see
            // writing to lose, not a post still on its way.
            guard let author else {
                self?.setComposing(false)
                self?.onPublishFailed?(body)
                return
            }
            do {
                let entry: FeedEntry
                // A showcase's words go with its card and its place (#2216);
                // with the card removed, they are a plain text post.
                if let showcase, let publishShowcase = draft.publishShowcase {
                    entry = try await publishShowcase(body, showcase.embed, showcase.place, author)
                } else {
                    entry = try await draft.publish(body, author)
                }
                self?.adoptPublished(entry)
                self?.setComposing(false)
            } catch {
                self?.setComposing(false)
                self?.publishFailureReason = (error as? LocalizedError)?.errorDescription
                self?.onPublishFailed?(body)
            }
        }
    }

    /// Whether the draft's first message can be a voice (#2209).
    var acceptsVoice: Bool { draft?.publishVoice != nil }

    /// Whether the draft can publish a showcase (#2216): a card to attach.
    var acceptsShowcase: Bool { draft?.publishShowcase != nil }

    /// The card and the place the draft's first message is published with
    /// (#2216) — set by the Text Post screen opened from a channel's "Share
    /// as a Post", cleared when the author removes the card. Nil: a plain
    /// text post. Ignored by a draft that publishes no embed.
    var draftShowcase: DraftShowcase?

    /// A voice post's first message (#2209): the take, with `text` (possibly
    /// empty) under it, published as the post. A failure gives the take back
    /// (`onVoicePublishFailed`) so the viewer can try again.
    func publishVoice(_ voice: TextPostVoice, text: String) {
        guard let draft, let publishVoice = draft.publishVoice else { return }
        setComposing(true)
        let commentsProvider = commentsProvider
        let shown = shownIdentity?.author
        Task { [weak self] in
            var author = shown
            if author == nil { author = await commentsProvider?.viewerIdentity()?.author }
            guard let author else {
                self?.setComposing(false)
                self?.onVoicePublishFailed?(voice, text)
                return
            }
            do {
                let entry = try await publishVoice(text, voice, author)
                self?.adoptPublished(entry)
                self?.setComposing(false)
            } catch {
                self?.setComposing(false)
                self?.publishFailureReason = (error as? LocalizedError)?.errorDescription
                self?.onVoicePublishFailed?(voice, text)
            }
        }
    }

    /// A voice post that didn't go (#2209): its take and words, to try again.
    var onVoicePublishFailed: ((TextPostVoice, String) -> Void)?

    // MARK: - Voice comments (#2309)

    /// A voice comment the viewer sent that the server doesn't hold yet: on
    /// its way, or failed. Drawn at once as the viewer's own row — the take
    /// playing from the device — as a sent message is (#719): a spinner in
    /// its time's place, the red mark when it failed, and a tap sends it
    /// again (`retryVoiceComment`).
    struct PendingVoiceComment: Equatable {
        /// comment.v1's idempotency key (#795), minted once for this comment
        /// and sent again with every retry — and the row's id meanwhile.
        let commentID: String
        let take: CommentVoiceTake
        /// The typed words that go with it; empty for a voice alone.
        let body: String
        let parentID: String?
        let createdAt: Date
        /// The take's asset once uploaded: a retry after a failed create
        /// doesn't upload it again.
        var uploaded: PostVoice?
        var failed = false
    }

    /// The voice comments on their way or failed, newest first.
    private(set) var pendingVoiceComments: [PendingVoiceComment] = []

    /// Whether the comments' field records a voice comment (#2309): a post's
    /// comments — never a draft, whose host records a voice POST (#2209) —
    /// from a source that uploads voices.
    var acceptsVoiceComments: Bool { !isDraft && commentsProvider?.uploadsCommentVoices == true }

    /// A voice comment failed: whether the author refused it (#397), rather
    /// than it simply failing. The row keeps it, with its retry.
    var onVoiceCommentFailed: ((_ refused: Bool) -> Void)?

    /// Sends `take` as a voice comment, with `text` (possibly empty) as its
    /// body, under `parentID` for a reply. Optimistic, as a message is: its
    /// row shows at once, sending; the take uploads (the voice posts' way,
    /// #2209), then the comment is created carrying it, and the server's
    /// comment takes the row's place.
    func submitVoiceComment(_ take: CommentVoiceTake, text: String, parentID: String?) {
        guard acceptsVoiceComments, postID != nil, !isUnavailable, take.duration > 0 else { return }
        let pending = PendingVoiceComment(
            commentID: UUID().uuidString, take: take, body: text.trimmingCharacters(in: .whitespacesAndNewlines),
            parentID: parentID, createdAt: now()
        )
        pendingVoiceComments.insert(pending, at: 0)
        // The row arrives where the viewer can see it (#921).
        onCommentPosted?(pending.commentID)
        emitComments()
        sendVoiceComment(pending.commentID)
    }

    /// A failed voice comment, sent again: the same take under the same id
    /// (#795) — and not uploaded twice when only the create failed.
    func retryVoiceComment(_ commentID: String) {
        guard let index = pendingVoiceComments.firstIndex(where: { $0.commentID == commentID }),
              pendingVoiceComments[index].failed else { return }
        pendingVoiceComments[index].failed = false
        emitComments()
        sendVoiceComment(commentID)
    }

    private func sendVoiceComment(_ commentID: String) {
        guard let commentsProvider, let postID,
              let pending = pendingVoiceComments.first(where: { $0.commentID == commentID }) else { return }
        Task { [weak self] in
            do {
                let voice: PostVoice
                if let uploaded = pending.uploaded {
                    voice = uploaded
                } else {
                    voice = try await commentsProvider.uploadCommentVoice(pending.take, commentID: commentID)
                    self?.voiceCommentUploaded(commentID, voice: voice)
                }
                let entry = try await commentsProvider.addComment(
                    pending.body, attachment: .voice(voice), to: postID, parentID: pending.parentID,
                    commentID: commentID
                )
                self?.voiceCommentLanded(commentID, entry: entry, take: pending.take)
            } catch {
                self?.voiceCommentFailed(commentID, refused: (error as? CommentsError) == .notAllowed)
            }
        }
    }

    private func voiceCommentUploaded(_ commentID: String, voice: PostVoice) {
        guard let index = pendingVoiceComments.firstIndex(where: { $0.commentID == commentID }) else { return }
        pendingVoiceComments[index].uploaded = voice
    }

    /// The server's comment in the sending row's place. The author's own
    /// voice goes on playing from the take, as a voice post's does (#2209).
    private func voiceCommentLanded(_ commentID: String, entry: CommentEntry, take: CommentVoiceTake) {
        pendingVoiceComments.removeAll { $0.commentID == commentID }
        let landed = entry.playing(from: take.fileURL)
        postedDuringFirstPage.append((landed, firstPageGeneration))
        insertSubmitted(landed)
        popular.addOwn(landed, notify: false)
        emitComments()
        onViewerCommented?(authorID)
    }

    private func voiceCommentFailed(_ commentID: String, refused: Bool) {
        guard let index = pendingVoiceComments.firstIndex(where: { $0.commentID == commentID }) else { return }
        // A failure is not proof it didn't land (#795): a reload that brought
        // it in has the last word.
        if comments.contains(where: { $0.id == commentID }) {
            pendingVoiceComments.remove(at: index)
        } else {
            pendingVoiceComments[index].failed = true
            onVoiceCommentFailed?(refused)
        }
        emitComments()
    }

    /// `list` with the viewer's voice comments still on their way where a
    /// new comment goes (`inserting`): a top-level one first, a reply after
    /// its parent's replies — and only under a parent the list shows. One
    /// the list already holds (a reload brought it in) is not drawn twice.
    private func withPendingVoices(_ list: [CommentEntry]) -> [CommentEntry] {
        guard !pendingVoiceComments.isEmpty else { return list }
        let present = Set(list.map(\.id))
        let author = shownIdentity
        // Oldest first, so the newest ends on top.
        return pendingVoiceComments.reversed().reduce(list) { result, pending in
            guard !present.contains(pending.commentID),
                  pending.parentID.map({ parent in result.contains { $0.id == parent } }) ?? true else { return result }
            return Self.inserting(pending.entry(by: author), into: result)
        }
    }

    /// Becomes the post the draft just published — in ONE turn, so nothing can
    /// observe a screen that is half draft and half post.
    ///
    /// ⚠️ THE POST FIRST, then the comments: the caption row has to exist before
    /// the empty stream re-applies, or the empty page is sized as though there
    /// were no caption above it and the published page scrolls.
    private func adoptPublished(_ entry: FeedEntry) {
        draft = nil
        postID = entry.post.id
        authorID = entry.author.id
        authorStub = ProfileIdentityStub(handle: entry.author.handle, displayName: entry.author.displayName)
        engagement = EngagementState(likeCount: entry.likeCount, isLiked: false)
        observeEntity(entry.post.id)
        entities.upsert([entry], tier: .recent, counts: .fresh)
        phase = .content(PostDetailDisplayModel(entry: entry, now: now()))
        comments = []
        resetPaging()
        popular.reset()
        emitComments()
        onEngagementChange?(engagementState)
        onPublished?(entry)
        // Refreshed as any post's comments are, but WITHOUT a skeleton: the
        // empty stream on screen is already the answer, and the refresh only
        // speaks if it finds a different one.
        loadComments(showing: comments)
    }

    /// Returns whether the comment is new to the stream.
    @discardableResult
    private func insertSubmitted(_ entry: CommentEntry) -> Bool {
        // ⚠️ A REPLAY CAN ANSWER WITH A COMMENT ALREADY ON SCREEN (#795): the
        // write landed, a reload brought it in, and the resend's answer is
        // that same comment. Inserted again, the stream holds one id twice —
        // and a diffable snapshot traps on a duplicate identifier.
        if let index = comments.firstIndex(where: { $0.id == entry.id }) {
            comments[index] = entry
            return false
        }
        comments = Self.inserting(entry, into: comments)
        // The viewer's reply is one more in its thread's count (#637), or
        // "View N more" would count it among the ones not shown.
        if let parentID = entry.parentID,
           let parentIndex = comments.firstIndex(where: { $0.id == parentID }),
           let count = comments[parentIndex].replyCount {
            comments[parentIndex].replyCount = count + 1
        }
        return true
    }

    /// `list` with the viewer's `entry` where a new comment goes: a top-level
    /// one first, a reply after its parent's last reply.
    static func inserting(_ entry: CommentEntry, into list: [CommentEntry]) -> [CommentEntry] {
        var list = list
        guard let parentID = entry.parentID,
              let parentIndex = list.firstIndex(where: { $0.id == parentID }) else {
            list.insert(entry, at: 0)
            return list
        }
        var insertAt = parentIndex + 1
        while insertAt < list.count, list[insertAt].parentID == parentID {
            insertAt += 1
        }
        list.insert(entry, at: insertAt)
        return list
    }

    /// A landed first page asked for as load `generation`, with the viewer's
    /// comments it cannot know about put back (`postedDuringFirstPage`).
    private func keepingPostedComments(in page: [CommentEntry], generation: Int) -> [CommentEntry] {
        let carried = postedDuringFirstPage.filter { generation <= $0.askedBefore }.map(\.entry)
        postedDuringFirstPage.removeAll { generation > $0.askedBefore }
        let present = Set(page.map(\.id))
        // Oldest first, so the newest ends on top as it did when posted. A
        // reply goes back only under its parent: one whose thread the page
        // does not have (declined, or on a later page) is not made a thread.
        return carried
            .filter { !present.contains($0.id) && ($0.parentID.map(present.contains) ?? true) }
            .reduce(page) { Self.inserting($1, into: $0) }
    }

    /// A comment row's avatar tapped — route to that author's profile,
    /// pre-seeded with the identity the comment already carries (the same
    /// cross-feature path `didTapAuthor` uses; the keep-and-stack outbound
    /// lifecycle needs nothing special from us).
    public func didTapCommentAuthor(commentID: String) {
        guard let entry = comments.first(where: { $0.id == commentID }) else { return }
        router?.route(to: .profile(
            entry.authorID,
            stub: ProfileIdentityStub(handle: entry.authorHandle, displayName: entry.authorName)
        ))
    }

    // MARK: - Loading

    private func reload() {
        // A draft has no post to load — see `postID`.
        guard let postID else { return }
        load?.cancel()
        // ⚠️ THE WARM CACHE IS READ FIRST, SYNCHRONOUSLY (charter P7). A post
        // opened from a feed is in the repository's mirror already, and this
        // screen used to open on a spinner and fetch it again. `peekPost` is
        // the same read the pin-opened feed seeds from: nil on a miss, never
        // a fetch. The fetch then confirms it, and re-renders only if the
        // post changed underneath. It goes past the warm cache (#447): a
        // post taken down since it was cached must say so here, not open.
        var seeded: FeedEntry?
        if case .loading = phase, let cached = repository.peekPost(postID) {
            seeded = cached
            show(cached)
        }
        load = Task { [weak self] in
            guard let self else { return }
            do {
                let entry = try await self.repository.revalidatePost(postID)
                if entry != seeded { self.show(entry) }
            } catch is CancellationError {
                // Superseded; leave the phase alone.
            } catch FeedError.notFound {
                self.phase = .unavailable(message: Self.unavailableMessage)
            } catch {
                if case .content = self.phase {} else {
                    // "You're offline" when that is why (#794).
                    self.phase = .failed(message: FailureCopy.message(for: error, fallback: "Couldn't load this post"))
                }
            }
            self.load = nil
        }
    }

    private func show(_ loaded: FeedEntry) {
        let entry = entities.withCaptionEdit(loaded)
        let couldReview = isViewerPostOwner
        authorID = entry.author.id
        if isViewerPostOwner != couldReview, comments.contains(where: \.isHeld) { emitComments() }
        authorStub = ProfileIdentityStub(
            handle: entry.author.handle,
            displayName: entry.author.displayName
        )
        engagement = EngagementState(likeCount: entry.likeCount, isLiked: false)
        // The repository's copy may be older than the store's count (its
        // cache keeps a post as it was fetched): it only fills one.
        entities.upsert([entry], tier: .recent, counts: .ifUnknown)
        phase = .content(PostDetailDisplayModel(entry: entry, now: now()))
        onEngagementChange?(engagementState)
    }

    /// Comments are best-effort: a failure never fails the whole post. It
    /// leaves comments already on screen as they are, and an empty stream that
    /// never got an answer shows `.failed` with a retry — not the empty
    /// section it used to, which read as "No comments yet" (#798).
    ///
    /// `shown`: comments already on screen, treated exactly like a prefetched
    /// page — no skeleton, and silence unless the refresh finds different ones.
    /// A just-published draft's empty stream is the one caller.
    private func loadComments(showing shown: [CommentEntry]? = nil) {
        guard let commentsProvider, let postID else { return }
        // A prefetched first page renders NOW, with no skeleton in between.
        //
        // This is the whole point of the cache being synchronous: the panel
        // mounts inside a layout pass — during a hero flight, inside
        // `prepareForHeroPresentation` — and anything it awaits is a skeleton
        // on screen. With the page already in hand the destination is
        // complete before the flight starts, so the transition carries real
        // comments rather than placeholders that swap after landing.
        let prefetched = shown ?? commentsProvider.cachedTopComments(for: postID)
        if shown == nil, let prefetched {
            comments = prefetched
            emitComments()
        } else if prefetched == nil {
            onCommentsChange?(.loading)
        }
        let didShowPrefetch = prefetched != nil
        isLoadingFirstPage = true
        firstPageFailed = false
        firstPageGeneration += 1
        let generation = firstPageGeneration
        // Refreshed regardless: the cache is a head start, not the truth. A
        // page prefetched a minute ago can have missed a comment since.
        Task { [weak self] in
            guard let self else { return }
            // The error is kept only to word the failed row (#794).
            let page: CommentPage?
            let failure: (any Error)?
            do {
                page = try await commentsProvider.loadCommentsPage(for: postID, after: nil)
                failure = nil
            } catch {
                page = nil
                failure = error
            }
            // A load another one has superseded neither clears the flag the
            // newer one holds nor reports a failure; its answer, if it has
            // one, still lands unless a newer answer already has (#798).
            let isCurrent = generation == self.firstPageGeneration
            if isCurrent { self.isLoadingFirstPage = false }
            // ⚠️ A FAILURE IS NOT AN EMPTY PAGE (#798). With nothing on screen
            // — the view sitting in `.loading` — it is said as `.failed`, with
            // a retry; with anything on screen (a prefetched page, the stream
            // a refresh is checking, a published draft's, an answer an
            // overlapping load landed), it changes nothing. Decided before the
            // later-pages branch below on purpose: that branch only runs with
            // comments shown, and keeps them too.
            guard let page else {
                if isCurrent, !didShowPrefetch, self.comments.isEmpty, !self.showsAnswer {
                    self.firstPageFailed = true
                    self.onCommentsChange?(.failed(message: failure.map {
                        FailureCopy.message(for: $0, fallback: Self.commentsFailureMessage)
                    } ?? Self.commentsFailureMessage))
                }
                return
            }
            guard generation > self.appliedFirstPageGeneration else { return }
            self.appliedFirstPageGeneration = generation
            defer {
                if isCurrent, self.wantsNextPage {
                    self.wantsNextPage = false
                    self.loadMoreComments()
                }
            }
            // Pages below the first are on screen: the fresh first page goes
            // over the old one and the rest stays — a refresh, or the check
            // after a review, must not cut the stream under the viewer. A
            // failure leaves it all as it is.
            let firstPage = self.keepingPostedComments(in: page.entries, generation: generation)
            self.replyCursors.merge(page.replyTokens) { _, fresh in fresh }
            if self.hasLaterPages {
                let merged = Self.merging(firstPage: firstPage, over: self.comments)
                guard merged != self.comments else { return }
                self.comments = merged
                self.emitComments()
                return
            }
            let loaded = firstPage
            self.nextPageToken = page.nextPageToken
            // The equality skip applies ONLY when a prefetched page is already
            // on screen. Without one the view is sitting in `.loading` and has
            // to be told, even when the answer is the empty list it started
            // with — skipping there left the stream on its skeleton forever,
            // which the suite caught as a 120-second poll.
            guard !didShowPrefetch || loaded != self.comments else { return }
            self.comments = loaded
            self.emitComments()
        }
    }

    /// Whether Popular has another ranked page: what makes the panel's
    /// Popular end on "See all" even when what it holds fits (#2298).
    var hasMorePopularComments: Bool { popular.hasMore }
    /// The viewer's replies sent from this panel: Popular's cut leaves them out (#2572).
    var repliesSentHere: Set<String> { popular.sentReplies(plus: pendingVoiceComments) }

    /// Whether Recent has older comments still to load (#2007): its caption,
    /// the post's first message, waits above them.
    var hasOlderComments: Bool { nextPageToken != nil }

    /// The viewer neared the end of the stream (#589), or tapped the panel's
    /// "Earlier comments" (#2298): the next page, if there is one and none is
    /// already on its way. Appended, never reordering what is on screen; a
    /// failure is said (`olderCommentsLoad`) and retried on the next ask.
    func loadMoreComments() {
        guard let commentsProvider, let postID, pageLoad == nil else { return }
        guard let token = nextPageToken else {
            if isLoadingFirstPage { wantsNextPage = true }
            return
        }
        let generation = pagingGeneration
        olderCommentsLoad = .loading
        pageLoad = Task { [weak self] in
            await self?.appendPages(after: token, for: postID, from: commentsProvider, generation: generation)
        }
    }

    private func appendPages(
        after token: String, for postID: PostID, from provider: any CommentsProviding, generation: Int
    ) async {
        var token = token
        var fresh: [CommentEntry] = []
        for _ in 0..<Self.maxEmptyPagesInARow {
            let fetched = try? await provider.loadCommentsPage(for: postID, after: token)
            // A refresh replaced the stream while this was out.
            guard pagingGeneration == generation, self.postID == postID, nextPageToken == token else {
                // A reset already emptied the slot, and may have refilled it.
                if pagingGeneration == generation {
                    pageLoad = nil
                    olderCommentsLoad = .idle
                }
                return
            }
            guard let page = fetched else {
                pageLoad = nil
                olderCommentsLoad = .failed
                return
            }
            nextPageToken = page.nextPageToken
            replyCursors.merge(page.replyTokens) { _, fresh in fresh }
            // A comment can sit on both sides of a page boundary.
            let known = Set(comments.map(\.id))
            fresh = page.entries.filter { !known.contains($0.id) }
            // Filtered down to nothing: nothing new to display means no row
            // reaches the end to ask again, so the next one is asked now.
            guard !fresh.contains(where: { $0.parentID == nil }), let next = page.nextPageToken else { break }
            token = next
        }
        // ⚠️ THE SLOT FREES BEFORE THE ROWS RENDER. A page that lands wholly on
        // screen (a short, filtered one) asks for the next from its rows'
        // `willDisplay` inside the apply — freed afterwards, that ask found the
        // slot taken and was dropped, and with every row already displayed the
        // stream stopped there (found on the inbox, #593).
        pageLoad = nil
        // Once the rows it brought are rendered: the "Earlier comments" row
        // stops loading over the page that has landed above it (#2298).
        defer { olderCommentsLoad = .idle }
        guard let head = fresh.first(where: { $0.parentID == nil }) else { return }
        hasLaterPages = true
        comments += fresh
        emitComments()
    }

    /// "View N more replies" (#637): the thread's next page of replies, most
    /// popular first, appended under the ones it shows. One fetch per thread
    /// at a time; nothing when the thread has no more.
    ///
    /// ⚠️ THE SERVER RANKS AGAIN FOR EVERY PAGE: a reply whose likes moved
    /// can come back twice, so what the stream holds is dropped, and a page
    /// that brings nothing new asks for the next one.
    func loadMoreReplies(parentID: String) {
        // ⚠️ EITHER STREAM'S THREAD (#2007): Popular ranks threads Recent has
        // not paged in yet, so the parent is looked for in both, and the
        // replies land in whichever holds it — a Popular "View more" that
        // looked in Recent alone did nothing.
        let held = comments + popular.shown
        guard let commentsProvider, let postID, !replyLoads.contains(parentID),
              let parent = held.first(where: { $0.id == parentID }) else { return }
        let loaded = Set(held.filter { $0.parentID == parentID }.map(\.id)).count
        let cursor = replyCursors[parentID]
        guard cursor != nil || (parent.replyCount ?? 0) > loaded else { return }
        replyLoads.insert(parentID)
        let generation = pagingGeneration
        Task { [weak self] in
            var token = cursor
            var fresh: [CommentEntry] = []
            var exhausted = false
            for _ in 0..<Self.maxEmptyPagesInARow {
                let page = try? await commentsProvider.loadReplies(for: postID, to: parentID, after: token)
                guard let self, self.pagingGeneration == generation, self.postID == postID else { return }
                guard let page else { break }
                let known = Set((self.comments + self.popular.shown).map(\.id))
                fresh = page.entries.filter { !known.contains($0.id) && $0.parentID == parentID }
                token = page.nextPageToken
                exhausted = token == nil
                guard fresh.isEmpty, !exhausted else { break }
            }
            guard let self, self.pagingGeneration == generation, self.postID == postID else { return }
            self.replyLoads.remove(parentID)
            self.replyCursors[parentID] = token
            let list = Self.insertingReplies(fresh, under: parentID, exhausted: exhausted, into: self.comments)
            let popularChanged = self.popular.insertReplies(fresh, under: parentID, exhausted: exhausted)
            guard list != self.comments || popularChanged else { return }
            self.comments = list
            self.emitComments()
        }
    }

    /// `list` with a thread's newly loaded `fresh` replies after its last
    /// one, when the thread is in it. `exhausted`: the thread is all here, so
    /// its count is what it shows and the seam closes rather than offering
    /// replies the server filters out for this viewer. Pure, for tests.
    static func insertingReplies(
        _ fresh: [CommentEntry], under parentID: String, exhausted: Bool, into list: [CommentEntry]
    ) -> [CommentEntry] {
        var list = list
        guard var parentIndex = list.firstIndex(where: { $0.id == parentID }) else { return list }
        let known = Set(list.map(\.id))
        var end = parentIndex + 1
        while end < list.count, list[end].parentID == parentID { end += 1 }
        list.insert(contentsOf: fresh.filter { !known.contains($0.id) }, at: end)
        if exhausted {
            parentIndex = list.firstIndex(where: { $0.id == parentID }) ?? parentIndex
            list[parentIndex].replyCount = list.filter { $0.parentID == parentID }.count
        }
        return list
    }

    /// Internal, not private, for the one test that races a page against it:
    /// in the app only a draft becoming a post resets, and a draft pages
    /// nothing before that.
    func resetPaging() {
        pagingGeneration += 1
        pageLoad?.cancel()
        pageLoad = nil
        olderCommentsLoad = .idle
        nextPageToken = nil
        hasLaterPages = false
        wantsNextPage = false
        replyCursors = [:]
        replyLoads = []
    }

    /// A refreshed first page over a stream that runs past it: the page
    /// replaces every thread at least as new as its oldest, and every older
    /// thread stays where it is. The server lists newest first, so an old
    /// first-page thread missing from the new page either slid down (older:
    /// kept) or went away (newer: dropped). Pure, for tests.
    static func merging(firstPage: [CommentEntry], over shown: [CommentEntry]) -> [CommentEntry] {
        guard let oldest = firstPage.filter({ $0.parentID == nil }).map(\.createdAt).min() else { return shown }
        let fresh = Set(firstPage.map(\.id))
        var kept: [CommentEntry] = []
        var keepsThread = false
        for entry in shown {
            if entry.parentID == nil { keepsThread = !fresh.contains(entry.id) && entry.createdAt < oldest }
            if keepsThread, !fresh.contains(entry.id) { kept.append(entry) }
        }
        return firstPage + kept
    }

    /// The composer's avatar identity — its own task, not chained to the
    /// comments load: the bar is on screen and typable long before (and
    /// regardless of whether) the stream resolves.
    private func loadViewerIdentity() {
        guard let commentsProvider else { return }
        // The face already resolved this session, on frame one. A composer that
        // reads "Add a comment…" over a blank disc for a beat before naming the
        // viewer is a flicker — most visibly on the page a published Text Post
        // becomes, which mounts under a panel already showing the face.
        if let cached = commentsProvider.cachedViewerIdentity() {
            show(cached)
        }
        Task { [weak self] in
            guard let identity = await commentsProvider.viewerIdentity() else { return }
            self?.show(identity)
        }
    }

    /// The viewer became someone else (a guest signed in, an account
    /// signed out): the composer's face is re-read from the new viewer.
    public func reloadViewerIdentity() {
        loadViewerIdentity()
    }

    /// The viewer switched which of their profiles is active (from this
    /// screen's composer menu, or anywhere else while it is open).
    ///
    /// Tells the comments provider FIRST and re-reads the identity second,
    /// in that order: the re-read resolves through the value just adopted,
    /// so the face the composer ends up wearing is by construction the one
    /// the next comment will be posted as.
    public func adoptActiveViewer(_ id: ProfileID) {
        guard let commentsProvider else { return }
        Task { [weak self] in
            await commentsProvider.setActiveViewer(id)
            guard let identity = await commentsProvider.viewerIdentity() else { return }
            self?.show(identity)
        }
    }

    // MARK: - Popular (#2007)

    /// Popular's first page, once — asked by the panel as it opens on the tab,
    /// before Recent has answered, when the opener's count already reaches the threshold.
    func loadPopularIfNeeded() {
        guard let commentsProvider, let postID, !popular.hasAnswered else { return }
        if popular.onChange == nil { popular.onChange = { [weak self] in self?.emitPopular() } }
        popular.loadFirst(postID: postID, from: commentsProvider)
    }

    /// The Popular tab's first page again, after it failed.
    public func retryPopularComments() {
        guard popular.hasFailed else { return }
        popular.reset()
        loadPopularIfNeeded()
    }

    /// The viewer neared the end of the Popular tab: its next page. Not on
    /// the text page nor in the comments sheet, whose Popular is its first
    /// page cut to the room (#2298).
    public func loadMorePopularComments() {
        guard let commentsProvider, let postID else { return }
        popular.loadMore(postID: postID, from: commentsProvider)
    }

    /// The Popular tab's rows, with the same likes, review state and own
    /// threads as Recent's: one entity per comment.
    private func emitPopular() {
        guard popular.hasAnswered else {
            if popular.hasFailed { onPopularCommentsChange?(.failed(message: Self.commentsFailureMessage)) }
            return
        }
        onPopularCommentsChange?(.loaded(displayModels(for: withPendingVoices(popular.shown))))
        askForCommentLikes()
    }

    /// `list` as rows: each with its likes, its review state, whether it is
    /// one of the viewer's threads — and a voice comment still on its way
    /// drawn as such (`awaiting`).
    private func displayModels(for list: [CommentEntry]) -> [CommentDisplayModel] {
        let now = now()
        let viewer = shownIdentity?.profileID
        let canReview = isViewerPostOwner && commentsProvider is any HeldCommentReviewing
        let pendingFailed: [String: Bool] = Dictionary(
            pendingVoiceComments.map { ($0.commentID, $0.failed) }, uniquingKeysWith: { first, _ in first }
        )
        return list.map {
            let model = CommentDisplayModel(
                entry: $0, now: now, canReview: canReview && !reviewing.contains($0.id),
                isOwnThread: Self.isOwnThread($0, viewer: viewer), likes: commentLikes[$0.id]
            )
            guard let failed = pendingFailed[$0.id] else { return model }
            return model.awaiting(failed ? .failed : .sending)
        }
    }

    private func emitComments() {
        // ⚠️ RECENT IS A CONVERSATION (#2007): the server's chronology, the
        // viewer's threads in it — they lead Popular instead
        // (`RankedCommentsStream`).
        let ordered = withPendingVoices(comments)
        showsAnswer = true
        onCommentsChange?(.loaded(displayModels(for: ordered)))
        askForCommentLikes()
        // A like, a review, a reply count: the same comment in Popular too.
        if popular.hasAnswered { emitPopular() }
        // ⚠️ POPULAR ONLY WHERE THERE IS A TAB FOR IT (#2007): past
        // `CommentSortPolicy`'s threshold, as the selector is — right after
        // Recent's first page reaches it, so it is there before the viewer
        // can reach the tab. Below it, one Recent stream and no request.
        if CommentSortPolicy.isAvailable(commentCount: comments.count) { loadPopularIfNeeded() }
    }

    /// The likes of the comments on screen that were never asked for (#637):
    /// every emission funnels here, so a first page, a later one and a
    /// page of replies all get theirs. One read per batch; a failure leaves
    /// the hearts bare, asked again with the next comments.
    private func askForCommentLikes() {
        guard let commentLiking else { return }
        let ids = (comments + popular.shown).map(\.id).filter { !commentLikesAsked.contains($0) }
        guard !ids.isEmpty else { return }
        commentLikesAsked.formUnion(ids)
        Task { [weak self] in
            let likes = (try? await commentLiking.commentLikes(for: ids)) ?? [:]
            guard let self else { return }
            guard !likes.isEmpty else {
                self.commentLikesAsked.subtract(ids)
                return
            }
            // A tap that landed meanwhile already moved its comment's likes.
            for (id, fetched) in likes where !self.commentLikesInFlight.contains(id) {
                self.commentLikes[id] = fetched
            }
            self.emitComments()
        }
    }

    /// A thread the viewer started (#921): a top-level comment by the face the
    /// composer is wearing. Its replies stay with it; the viewer's replies to
    /// someone else's thread stay in THAT thread, where they make sense.
    nonisolated static func isOwnThread(_ entry: CommentEntry, viewer: ProfileID?) -> Bool {
        guard let viewer else { return false }
        return entry.parentID == nil && entry.authorID == viewer
    }

    // MARK: - Held comments

    /// The post's owner approves (`approve`) or declines a comment held for
    /// their review (#416). Not optimistic: the comment stays as it is until
    /// the server answers, then shows to everyone or goes; a failure leaves
    /// it held and says so.
    public func reviewHeldComment(_ commentID: String, approve: Bool) {
        guard let reviewer = commentsProvider as? any HeldCommentReviewing, let postID,
              isViewerPostOwner, !reviewing.contains(commentID),
              comments.contains(where: { $0.id == commentID && $0.isHeld })
        else { return }
        reviewing.insert(commentID)
        emitComments()
        Task { [weak self] in
            do {
                try await reviewer.reviewHeldComment(commentID, approve: approve)
                guard let self else { return }
                self.reviewing.remove(commentID)
                self.comments = approve
                    ? self.comments.map { $0.id == commentID ? $0.released() : $0 }
                    : self.comments.filter { $0.id != commentID && $0.parentID != commentID }
                self.popular.update { list in
                    approve
                        ? list.map { $0.id == commentID ? $0.released() : $0 }
                        : list.filter { $0.id != commentID && $0.parentID != commentID }
                }
                self.commentsProvider?.seedTopComments(self.comments, for: postID)
                self.emitComments()
                // The server has the last word — another device may have
                // reviewed it the other way first.
                self.loadComments(showing: self.comments)
            } catch {
                guard let self else { return }
                self.reviewing.remove(commentID)
                self.emitComments()
                self.onReviewFailed?(approve)
            }
        }
    }

    // MARK: - Comment likes

    /// One like on a comment (#637): a point staked on it, shown at once and
    /// taken back if it does not land — final, like a post's. One in flight
    /// per comment. Re-emits so the row shows it; nothing re-ranks on a tap —
    /// Popular is the server's.
    /// Whether the like was taken: the point added, its call on its way.
    @discardableResult
    public func likeComment(commentID: String) -> Bool {
        guard let commentLiking, !commentLikesInFlight.contains(commentID), !isUnavailable else { return false }
        let before = commentLikes[commentID] ?? CommentLikes(count: 0, mine: 0)
        commentLikes[commentID] = CommentLikes(count: before.count + 1, mine: before.mine + 1)
        commentLikesInFlight.insert(commentID)
        emitComments()
        Task { [weak self] in
            let landed = (try? await commentLiking.likeComment(commentID)) != nil
            guard let self else { return }
            self.commentLikesInFlight.remove(commentID)
            guard !landed, let now = self.commentLikes[commentID] else { return }
            self.commentLikes[commentID] = CommentLikes(count: max(0, now.count - 1), mine: max(0, now.mine - 1))
            self.emitComments()
        }
        return true
    }

    /// Whether the viewer has a point on the comment.
    public func isCommentLiked(_ commentID: String) -> Bool {
        (commentLikes[commentID]?.mine ?? 0) > 0
    }

    private func setComposing(_ composing: Bool) {
        isComposing = composing
        onComposingChange?(composing)
    }
}

extension PostDetailViewModel.PendingVoiceComment {
    /// The row it is drawn as meanwhile: the viewer's comment, by the face
    /// the composer wears ("You" before one is known), its voice playing
    /// from the take on the device.
    func entry(by author: ViewerIdentity?) -> CommentEntry {
        CommentEntry(
            id: commentID,
            authorID: author?.profileID ?? ProfileID(""),
            authorName: author?.name ?? "You",
            authorHandle: author?.handle ?? "",
            authorAvatarURL: author?.avatarURL,
            body: body,
            attachment: .voice(PostVoice(
                assetID: uploaded?.assetID ?? "", url: take.fileURL, duration: take.servedDuration,
                waveform: take.waveform
            )),
            createdAt: createdAt,
            parentID: parentID
        )
    }
}

extension CommentEntry {
    /// This comment with its voice playing from `fileURL` — the author's own
    /// take, on the device (#2309, as a voice post's, #2209). Anything else
    /// is unchanged.
    func playing(from fileURL: URL) -> CommentEntry {
        guard case .voice(let voice) = attachment else { return self }
        var entry = CommentEntry(
            id: id, authorID: authorID, authorName: authorName, authorHandle: authorHandle,
            authorAvatarURL: authorAvatarURL, authorAvatarFrameID: authorAvatarFrameID, body: body,
            attachment: .voice(PostVoice(
                assetID: voice.assetID, url: fileURL, duration: voice.duration, waveform: voice.waveform
            )),
            createdAt: createdAt, parentID: parentID, isHeld: isHeld
        )
        entry.replyCount = replyCount
        return entry
    }
}
