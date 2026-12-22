import CoreModels
import CoreStorage
import MediaCore
import MediaCoreFixtures
import Testing
import UIKit
@testable import Feed
@testable import PostSurfaces
@testable import ThreadKit

// A text page and its stand-in say the same thing about the post's comments
// (#3054). The owner's recording: a channel showcase opened from the map
// landed on Popular with its 2 comments, then ~0.9 s later — no gesture —
// sank to the bottom of an empty Recent while the sort faded out of the bar.
// The stand-in had drawn the showcase as a commented text post (its held
// comments, the sort, "All 2 comments"); the panel that replaced it followed
// #2216 — a showcase takes no comments — so it was Recent alone, its card
// anchored at the bottom as a short conversation is (#1799). A showcase now
// takes comments as any text post does (#3116): the stand-in and the panel
// both draw it as one, from the first frame.

/// Two comments, `c0` the newer.
private final class TwoComments: CommentsProviding, @unchecked Sendable {
    let entries = (0..<2).map { index in
        CommentEntry(
            id: "c\(index)", authorID: ProfileID("o"), authorName: "Olu", authorHandle: "olu",
            body: "Comment \(index)", createdAt: Date(timeIntervalSinceNow: -Double(index + 1) * 600)
        )
    }
    nonisolated func cachedTopComments(for postID: PostID) -> [CommentEntry]? { nil }
    func loadComments(for postID: PostID) async throws -> [CommentEntry] { entries }
    func addComment(_ body: String, to postID: PostID, parentID: String?, commentID: String) async throws -> CommentEntry {
        throw CommentsError.transport(message: "not used")
    }
}

/// The post never arrives: the page runs on what the opener seeded.
private final class NoPost: FeedProviding, @unchecked Sendable {
    func cachedFirstPage() async -> [FeedEntry]? { nil }
    func loadFirstPage() async throws -> FeedPage { FeedPage(entries: [], nextPageToken: nil, isCold: false) }
    func loadPage(afterToken token: String) async throws -> FeedPage {
        FeedPage(entries: [], nextPageToken: nil, isCold: false)
    }
    func loadPost(_ id: PostID) async throws -> FeedEntry {
        try await Task.sleep(for: .seconds(3600))
        throw CancellationError()
    }
}

@MainActor
struct TextPageShowcaseTests {
    private static let looks = 1_000

    private let embed = PostEmbed.channel(ChannelEmbed(
        conversationID: ConversationID("ch-film"), name: "Film stock club", description: "What came back from the lab.",
        subscriberCount: 50_000, visibility: .public, viewerState: .requested
    ))

    private func settle(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<Self.looks where !condition() {
            try? await Task.sleep(for: .milliseconds(10))
        }
        return condition()
    }

    /// A text page's panel as its feed builds it: the opener's count of 2,
    /// its caption — a showcase's card with it, when `embed` — and the
    /// text page's engaged insets, under which a short Recent anchors.
    private func page(embed: PostEmbed?) -> (PostDetailViewController, UIWindow) {
        let controller = PostDetailViewController(
            viewModel: PostDetailViewModel(postID: PostID("p"), repository: NoPost(), commentsProvider: TwoComments()),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher())
        )
        controller.seedCommentCount(2)
        controller.setComposerTracksKeyboard(false)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = controller
        window.isHidden = false
        controller.seedCaption("Film stock club, the channel", timestamp: "17h", authorName: "Leo Marchetti", embed: embed)
        controller.setEngagedInsets(top: 100, bottomInset: 34)
        controller.view.layoutIfNeeded()
        return (controller, window)
    }

    /// The comment rows' bodies on `stream`, top to bottom.
    private static func bodies(_ stream: CommentStream) -> [String] {
        stream.collectionView.layoutIfNeeded()
        return stream.collectionView.indexPathsForVisibleItems.sorted().compactMap {
            stream.collectionView.cellForItem(at: $0).flatMap(PostDetailViewController.commentRow(in:))?
                .bodyTextLabel.text
        }
    }

    // MARK: - Popular, then Recent with its comments

    /// ⚠️ THE END STATE OF #3054: the page opens on Popular and stays there
    /// with nothing asked; Recent, shown after it, draws the two comments the
    /// footer counts — the newest at the bottom, the post above them — and
    /// the sort stays (the bar reads `showsPopular`). A showcase opens the
    /// same way as a text post (#3116).
    @Test(arguments: [false, true])
    func thePageStaysOnPopularAndRecentDrawsItsTwoComments(showcase: Bool) async throws {
        let (controller, window) = page(embed: showcase ? embed : nil)
        defer { window.isHidden = true }
        #expect(await settle { controller.popular.commentsLoaded && controller.recent.commentsLoaded })
        #expect(await settle { Self.bodies(controller.popular).count == 2 }, "Popular drew \(Self.bodies(controller.popular))")
        #expect(controller.visibleStreamKind == .popular, "the page left Popular on its own")
        #expect(controller.showsPopular, "the page has no Popular | Recent sort")
        #expect(controller.popular.toolbarState.moreTitle == "All 2 comments")

        controller.showStream(.recent, animated: false)
        controller.view.layoutIfNeeded()

        #expect(controller.visibleStreamKind == .recent)
        #expect(controller.showsPopular, "the sort left the bar on Recent")
        #expect(Self.bodies(controller.recent) == ["Comment 1", "Comment 0"], "Recent drew \(Self.bodies(controller.recent))")
        #expect(controller.recent.toolbarState.moreTitle == "All 2 comments")
        // The post above its comments, never alone over a blank page.
        let stream = controller.recent.collectionView
        let caption = try #require(stream.visibleCells.first { $0 is CaptionBubbleCell })
        let rows = stream.visibleCells.filter { PostDetailViewController.commentRow(in: $0) != nil }
        #expect(rows.count == 2)
        #expect(rows.allSatisfy { $0.frame.minY > caption.frame.minY }, "a comment stands above the post")
        if showcase {
            #expect((caption as? CaptionBubbleCell)?.debugEmbedView != nil, "the showcase lost its card")
        }
    }

    /// The composer opens over a showcase's page, as over any text post's
    /// (#3116: the 💬 and a comment's Reply take it there).
    @Test func theComposerOpensOverAShowcase() async {
        let (controller, window) = page(embed: embed)
        defer { window.isHidden = true }
        #expect(await settle { controller.popular.commentsLoaded })
        let composer = controller.textPage.composer
        composer.bar.debugTextView.raisesNoKeyboard()
        controller.textPage.openComposer()
        #expect(composer.isPresented, "no composer opened over a showcase")
        composer.dismiss()
    }

    // MARK: - The stand-in says what the panel will

    private func standIn(embed: PostEmbed?) -> RestingCommentsPlaceholderView {
        let model = FeedItemDisplayModel(
            id: PostID("p"), authorID: ProfileID("a"), authorName: "Leo", metaText: "", avatarURL: nil,
            caption: "words", mediaURL: nil, mediaKind: .image, thumbnailURL: nil, audioText: nil, likeCount: 3,
            timestampText: "17h", cardMetrics: PostCardMetrics(reactions: 3, comments: 2)
        )
        let view = RestingCommentsPlaceholderView(
            model: model, imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()), safeAreaTop: 59,
            heldComments: TwoComments().entries,
            textCard: .init(voice: nil, embed: embed, bind: nil, streamBottom: 100)
        )
        view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        view.layoutIfNeeded()
        return view
    }

    /// A showcase's stand-in draws the comments held for it, as a text
    /// post's does and as its panel then shows them: the rows stay, nothing
    /// sinks or fades at the swap.
    @Test func aShowcasesStandInDrawsItsHeldRowsAsATextPostsDoes() {
        for embed in [embed, nil] {
            let view = standIn(embed: embed)
            #expect(view.debugHeldRowIDs == ["c0", "c1"], "the stand-in drew \(view.debugHeldRowIDs)")
            #expect(view.debugBoneCount == 0)
        }
    }
}
