import CoreModels
import CoreStorage
import DesignSystem
import MediaCore
import MediaCoreFixtures
import PostGrid
import Testing
import UIKit
@testable import Chat
@testable import ThreadKit

/// A shared carousel in a conversation (#2820): a grid of square tiles, the
/// 9th veiled past nine pages, no "1/3"; a tile opens the post at its page
/// and the close lands on the tile of the page showing; an old message keeps
/// the single cover; a single photo is unchanged.
@MainActor
struct ConversationSharedGalleryTests {
    @MainActor
    private final class Reader {
        var held: [PostID: GalleryPost] = [:]
        var heroes: [(id: PostID, origin: SnapFeedHeroOrigin)] = []

        /// ⚠️ WEAK, NEVER UNOWNED: a screen may call these after the test.
        var reader: SharedPostReader {
            SharedPostReader(
                heldPost: { [weak self] id in self?.held[id] },
                prewarm: { _ in },
                openHero: { [weak self] id, _, origin in self?.heroes.append((id, origin)) },
                push: { _, _, _ in }
            )
        }
    }

    private final class Driver: ConversationThreadDriving {
        var onPhaseChange: ((ConversationThreadPhase) -> Void)?
        var onPeerChange: ((ConversationThreadPerson) -> Void)?
        var onViewerChange: ((ConversationThreadPerson) -> Void)?
        var onReplyStateChange: ((ConversationThreadReplyDraft?) -> Void)?
        var onActionNotice: ((String, String) -> Void)?
        var onPinnedChange: ((Bool?) -> Void)?
        var onLoadingOlderChange: ((Bool) -> Void)?
        let sendsMedia = false
        let messages: [ConversationThreadMessage]
        let postReader: SharedPostReader?

        init(messages: [ConversationThreadMessage], reader: SharedPostReader?) {
            self.messages = messages
            postReader = reader
        }

        func viewDidLoad() {
            onPeerChange?(ConversationThreadPerson(id: ProfileID("them"), name: "Ava", avatarURL: nil))
            onPhaseChange?(.content(messages))
        }
        func refresh() {}
        func send(_ text: String) {}
        func beginReply(to messageID: String) {}
        func cancelReply() {}
        func forward(_ messageID: String) {}
        func delete(_ messageID: String) {}
        func didTapIdentity() {}
        func togglePinned() {}
        func pickMedia(_ source: ConversationThreadMediaSource, from presenter: UIViewController) {}
        func retry(_ messageID: String) {}
        func openPost(_ postID: String) {}
    }

    private static let wes = SharedPostPreview.Author(
        profileID: ProfileID("prof-wes"), handle: "wes", displayName: "Wes Bramley", avatarURL: nil, isFriend: false
    )

    /// A carousel of `pageCount` pages carrying its first nine (none: an old
    /// message); every 4th page a video.
    private static func carousel(_ id: String, pageCount: Int, carriesPages: Bool = true) -> SharedPost {
        let pages = carriesPages ? (0..<min(pageCount, 9)).map { index in
            SharedPostPreview.Media.Page(
                kind: index % 4 == 3 ? .video : .photo, thumbnailURL: URL(string: "mock://page/\(id)/\(index)")
            )
        } : []
        return .available(SharedPostPreview(postID: id, author: wes, content: .media(.init(
            kind: .carousel, coverURL: URL(string: "mock://page/\(id)/0"), pixelWidth: 1080, pixelHeight: 1350,
            pageCount: pageCount, pages: pages
        ))))
    }

    private static let photo = SharedPost.available(SharedPostPreview(postID: "post-photo", author: wes, content: .media(.init(
        kind: .photo, coverURL: URL(string: "mock://cover/photo"), pixelWidth: 1080, pixelHeight: 1350
    ))))

    private static func message(_ id: String, post: SharedPost) -> ConversationThreadMessage {
        ConversationThreadMessage(
            id: id, senderID: ProfileID("them"), body: "", sentAt: Date(), isMine: false, quote: nil, sharedPost: post
        )
    }

    private func screen(_ messages: [ConversationThreadMessage], reader: SharedPostReader? = nil)
        -> (ConversationThreadViewController, UIWindow) {
        let screen = ConversationThreadViewController(
            driver: Driver(messages: messages, reader: reader), mode: .full, prefill: "",
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            presence: SectionPresenceStore(scope: StorageScope()),
            voicePlayed: VoicePlayedStore(scope: StorageScope())
        )
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = UINavigationController(rootViewController: screen)
        window.isHidden = false
        screen.view.layoutIfNeeded()
        return (screen, window)
    }

    private func settle(_ condition: () -> Bool) async {
        for _ in 0..<300 where !condition() {
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    /// `id`'s bubble once its first tile (or cover) has drawn.
    private func bubble(_ screen: ConversationThreadViewController, _ id: String) async throws -> ThreadSharedPostView {
        await settle {
            screen.collectionView.layoutIfNeeded()
            return screen.postCell(for: id)?.postView.coverImage != nil
        }
        let view = try #require(screen.postCell(for: id)?.postView)
        view.layoutIfNeeded()
        return view
    }

    // MARK: - The grid

    @Test func threePagesAreThreeSquareTilesAndNoCount() async throws {
        let (screen, window) = screen([Self.message("g", post: Self.carousel("post-g", pageCount: 3))])
        defer { window.isHidden = true }
        let view = try await bubble(screen, "g")
        let tiles = view.debugGalleryTileFrames
        #expect(tiles.count == 3)
        #expect(tiles.allSatisfy { abs($0.width - $0.height) < 0.01 })
        #expect(Set(tiles.map(\.minY)).count == 1, "one row")
        #expect(view.debugPageMark == nil, "the grid says how many pages: no 1/3")
        #expect(view.debugGalleryVeil == nil)
        #expect(abs(view.debugFrameSize.height - tiles[0].height) < 0.5, "the bubble is the grid's height")
    }

    @Test func twelvePagesAreNineTilesTheLastVeiled() async throws {
        let (screen, window) = screen([Self.message("g", post: Self.carousel("post-g", pageCount: 12))])
        defer { window.isHidden = true }
        let view = try await bubble(screen, "g")
        #expect(view.debugGalleryTileFrames.count == 9)
        #expect(view.debugGalleryVeil == "+3")
        #expect(view.debugGalleryVideoTiles == [3, 7], "a video page shows its ▶ (the veiled 9th none)")
    }

    /// VoiceOver: the chip, then each tile, in order.
    @Test func voiceOverReadsTheChipThenEachTile() async throws {
        let (screen, window) = screen([Self.message("g", post: Self.carousel("post-g", pageCount: 12))])
        defer { window.isHidden = true }
        let view = try await bubble(screen, "g")
        let labels = view.debugAccessibilityElements.compactMap { ($0 as? UIView)?.accessibilityLabel }
        #expect(labels.count == 10)
        #expect(labels.first == "Wes Bramley's profile")
        #expect(labels[1] == "Photo 1 of 12")
        #expect(labels[4] == "Video 4 of 12")
        #expect(labels.last == "Photo 9 of 12, 3 more")
    }

    @Test func anOldMessageKeepsTheCoverAndItsCount() async throws {
        let (screen, window) = screen([
            Self.message("g", post: Self.carousel("post-g", pageCount: 3, carriesPages: false)),
            Self.message("p", post: Self.photo),
        ])
        defer { window.isHidden = true }
        let old = try await bubble(screen, "g")
        #expect(old.debugGalleryTileFrames.isEmpty)
        #expect(old.debugPageMark == "1/3")
        let photo = try await bubble(screen, "p")
        #expect(photo.debugGalleryTileFrames.isEmpty, "a single photo is unchanged")
        #expect(photo.debugShape == "media")
    }

    // MARK: - Opening at the page, landing on its tile

    /// Tile 2 opens the post on page 2, flying from tile 2; the bubble follows
    /// the pages turned, so the close lands on the page showing's tile — the
    /// veiled 9th past it — and only that tile hides under the card.
    @Test func aTileOpensItsPageAndTheCloseLandsOnThePageShowing() async throws {
        let recorder = Reader()
        recorder.held[PostID("post-g")] = GalleryPost(
            id: PostID("post-g"), kind: .photo, isRepost: false, thumbnailURL: URL(string: "mock://page/post-g/0"),
            aspectRatio: 0.8, caption: "", publishedAtMS: 0
        )
        let (screen, window) = screen(
            [Self.message("g", post: Self.carousel("post-g", pageCount: 12))], reader: recorder.reader
        )
        defer { window.isHidden = true }
        let view = try await bubble(screen, "g")
        await settle { view.coverImage(page: 2) != nil }
        view.debugTapGallery(page: 2)

        let hero = try #require(recorder.heroes.first)
        #expect(hero.id == PostID("post-g"))
        #expect(hero.origin.mediaPage == 2, "the reader opens on the tapped tile's page")
        #expect(hero.origin.frame(window) == view.mediaFrame(in: window, page: 2), "it leaves from tile 3")
        let tileSide = view.mediaFrame(in: window, page: 2)?.width ?? 0
        let corner = AvatarShape.roundedTile.cornerRadius(side: ThreadSharedGalleryLayout.cornerSide(tileSide: tileSide))
        #expect(abs((hero.origin.cornerRadius ?? 0) - corner) < 0.01, "the tile's own corner, scaled to its side")
        #expect((hero.origin.cornerRadius ?? 0)
                < AvatarShape.roundedTile.cornerRadius(side: ThreadSharedPostView.tileCornerSide), "less than a single media's")
        let follow = try #require(hero.origin.followMediaPage, "the bubble follows the pages turned")

        follow(PostID("post-g"), 5)
        #expect(hero.origin.frame(window) == view.mediaFrame(in: window, page: 5), "closed on page 6: tile 6")
        hero.origin.setConcealed(true)
        #expect(view.debugGalleryConcealedTile == 5, "only that tile hides under the card")
        hero.origin.setConcealed(false)
        #expect(view.debugGalleryConcealedTile == nil)

        follow(PostID("post-g"), 11)
        #expect(hero.origin.frame(window) == view.mediaFrame(in: window, page: 8), "past the 9th: the veiled tile")
        follow(PostID("other"), 0)
        #expect(hero.origin.frame(window) == view.mediaFrame(in: window, page: 8), "another post's page changes nothing")
    }
}
