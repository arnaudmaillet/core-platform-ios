import CoreModels
import MediaCore
import MediaCoreFixtures
import PostGrid
import Testing
import UIKit
@testable import Feed
@testable import ThreadKit

/// The post arrives when the test says so (`arrive`).
private actor HeldPost: FeedProviding {
    private let entry: FeedEntry
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var hasArrived = false

    init(_ entry: FeedEntry) { self.entry = entry }

    func arrive() {
        hasArrived = true
        waiting.forEach { $0.resume() }
        waiting = []
    }

    func cachedFirstPage() async -> [FeedEntry]? { nil }
    func loadFirstPage() async throws -> FeedPage { FeedPage(entries: [], nextPageToken: nil, isCold: false) }
    func loadPage(afterToken token: String) async throws -> FeedPage {
        FeedPage(entries: [], nextPageToken: nil, isCold: false)
    }
    func loadPost(_ id: PostID) async throws -> FeedEntry {
        if !hasArrived { await withCheckedContinuation { waiting.append($0) } }
        return entry
    }
}

private struct TwoComments: CommentsProviding {
    nonisolated func cachedTopComments(for postID: PostID) -> [CommentEntry]? { nil }
    func loadComments(for postID: PostID) async throws -> [CommentEntry] {
        (0..<2).map { index in
            CommentEntry(
                id: "c\(index)", authorID: ProfileID("o"), authorName: "Olu", authorHandle: "olu",
                body: "Comment \(index)", createdAt: Date(timeIntervalSinceNow: -Double(index + 1) * 600)
            )
        }
    }
    func addComment(_ body: String, to postID: PostID, parentID: String?, commentID: String) async throws -> CommentEntry {
        throw CommentsError.transport(message: "not used")
    }
}

/// THE POST'S CARD OVER ITS COMMENTS (#3174), in a media post's comments
/// sheet: the text page's own cell, its media left out, its words cut at half
/// the sheet's room, and the same first row before and after the post loads.
@MainActor
struct CaptionCardTests {
    private nonisolated static let oneLine = "Golden hour over the harbour."
    private nonisolated static let long = Array(repeating: "Two crashes that only reproduced on a cold launch.", count: 20)
        .joined(separator: " ")

    private func settle(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<1_000 where !condition() {
            try? await Task.sleep(for: .milliseconds(10))
        }
        return condition()
    }

    private static func media(_ caption: String) -> FeedEntry {
        FeedEntry(
            post: Post(
                id: PostID("p"), authorID: ProfileID("ava"), caption: caption,
                attachments: [MediaAttachment(
                    url: URL(string: "mock://photo/0"), thumbnailURL: URL(string: "mock://poster/0"),
                    mimeType: "image/jpeg", pixelWidth: 1080, pixelHeight: 1080
                )],
                publishedAt: Date(timeIntervalSinceNow: -7_200)
            ),
            author: AuthorSummary(id: ProfileID("ava"), handle: "ava", displayName: "Ava Moreau", avatarURL: nil)
        )
    }

    /// The comments sheet on a media post captioned `caption`, `size` large.
    private func sheet(
        _ caption: String, size: CGSize = CGSize(width: 440, height: 573), bottomInset: CGFloat = 34
    ) -> (panel: PostDetailViewController, post: HeldPost, window: UIWindow) {
        let entry = Self.media(caption)
        let post = HeldPost(entry)
        let panel = PostDetailViewController(
            viewModel: PostDetailViewModel(postID: PostID("p"), repository: post, commentsProvider: TwoComments()),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher())
        )
        panel.setComposerTracksKeyboard(false)
        panel.seedCommentCount(2)
        panel.seedCaption(
            caption, timestamp: "2h", publishedAt: entry.post.publishedAt, authorID: ProfileID("ava"),
            authorName: "Ava Moreau", authorHandle: "ava"
        )
        SnapCommentsSheetViewController.prepare(panel, commentCount: 2)
        let content = SnapCommentsSheetViewController(panel: panel, walletBadge: nil, onWalletTap: nil)
        let window = UIWindow(frame: CGRect(origin: .zero, size: size))
        window.rootViewController = content
        window.isHidden = false
        content.composerBottomInset = bottomInset
        content.view.layoutIfNeeded()
        content.applyPanelInsets()
        content.view.layoutIfNeeded()
        return (panel, post, window)
    }

    private func card(_ panel: PostDetailViewController) throws -> TextPageCardCell {
        let list = panel.popular.collectionView
        list.layoutIfNeeded()
        return try #require(list.cellForItem(at: IndexPath(item: 0, section: 0)) as? TextPageCardCell,
                            "the sheet's first row is not the post's card")
    }

    /// Its words and its counts, and never the picture above the sheet.
    @Test func theSheetsFirstRowIsTheCardWithoutItsMedia() async throws {
        let (panel, post, window) = sheet(Self.oneLine)
        defer { window.isHidden = true }
        await post.arrive()
        #expect(await settle { panel.latestPost != nil })
        let drawn = try #require(panel.popular.captionCardPost()).post
        #expect(drawn.kind == .text && drawn.thumbnailURL == nil, "the card draws the media again")
        #expect(drawn.caption == Self.oneLine && drawn.commentCount == 2)
        _ = try card(panel)
    }

    /// ⚠️ NO JUMP AS THE POST LANDS, with words and without: the row the seed
    /// drew is the row the post draws.
    @Test(arguments: [Self.oneLine, "", Self.long])
    func theSeededRowIsAsTallAsTheLoadedOne(caption: String) async throws {
        let (panel, post, window) = sheet(caption)
        defer { window.isHidden = true }
        #expect(await settle { panel.popular.commentsLoaded })
        let seeded = try card(panel).frame
        #expect(panel.latestPost == nil, "the premise: the row is the seed's")
        await post.arrive()
        #expect(await settle { panel.latestPost != nil })
        let loaded = try card(panel).frame
        #expect(abs(seeded.height - loaded.height) < 0.5, "\(seeded.height) then \(loaded.height)")
        #expect(abs(seeded.minY - loaded.minY) < 0.5)
    }

    /// Without words the actions stand right under the author: the card is
    /// one line of words and its gap shorter, and no taller than that.
    @Test func aPostWithoutWordsLeavesNoGap() throws {
        func height(_ caption: String) throws -> CGFloat {
            let (panel, _, window) = sheet(caption)
            defer { window.isHidden = true }
            return panel.popular.captionRowHeight(width: 408)
        }
        let line = UIFont.appFont(forTextStyle: .body).lineHeight
        let saved = try height(Self.oneLine) - height("")
        #expect(saved >= line, "the wordless card keeps an empty line: \(saved) pt less for a \(line) pt line")
        #expect(try height("") > 80, "the wordless card lost its author or its actions")
        #expect(try abs(height("   ") - height("")) < 0.5, "blank words draw an empty line")
    }

    /// Long words are cut at half the sheet's room and unfold in place.
    @Test func longWordsTakeHalfTheRoomAndUnfold() async throws {
        let (panel, post, window) = sheet(Self.long)
        defer { window.isHidden = true }
        await post.arrive()
        #expect(await settle { panel.latestPost != nil && panel.popular.commentsLoaded })
        let stream = panel.popular
        let fold = try #require(stream.captionFold)
        #expect(abs(fold.limit - stream.debugCutRoom / 2) < 0.5)
        let folded = try card(panel).frame.height
        let drawn = try card(panel).card.frame.height
        #expect(drawn <= fold.limit + 0.5 && drawn > fold.limit - 30, "\(drawn) pt of \(fold.limit)")
        try card(panel).card.onRevealFullCaption?()
        // Drawn again, as a like landing draws it: it stays unfolded.
        stream.reconfigureCaption()
        #expect(await settle { ((try? card(panel).frame.height) ?? 0) > folded + 20 }, "See more unfolded nothing")
        #expect(stream.captionFold?.unfolded == true)
        // Popular keeps the threads it opened with.
        #expect(try abs(stream.captionRowHeight(width: card(panel).frame.width) - folded) < 0.5)
    }

    /// ⚠️ THE SMALLEST SHEET SHOWS A WHOLE COMMENT under a one-line post: an
    /// iPhone SE's, and Display Zoom's 320 pt.
    @Test(arguments: [CGFloat(375), 320])
    func theSmallestSheetShowsAWholeComment(width: CGFloat) async throws {
        let height = CommentsSheetLayout.standard.minimumSheetHeight
        let (panel, post, window) = sheet(Self.oneLine, size: CGSize(width: width, height: height), bottomInset: 0)
        defer { window.isHidden = true }
        await post.arrive()
        #expect(await settle { panel.latestPost != nil && panel.popular.commentsLoaded })
        let list = panel.popular.collectionView
        #expect(await settle {
            list.layoutIfNeeded()
            return list.cellForItem(at: IndexPath(item: 1, section: 0)) != nil
        }, "no comment under the post at \(width) × \(height)")
        let comment = try #require(list.cellForItem(at: IndexPath(item: 1, section: 0)))
        let bottom = comment.convert(comment.bounds, to: nil).maxY
        let composer = panel.composeBar.convert(panel.composeBar.bounds, to: nil).minY
        #expect(bottom <= composer + 0.5, "the first comment ends at \(bottom), the composer starts at \(composer)")
    }
}
