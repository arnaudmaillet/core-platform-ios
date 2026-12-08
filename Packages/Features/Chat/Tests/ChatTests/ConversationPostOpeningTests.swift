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

/// A shared post opens in place (#2721): a held media post flies from its
/// bubble into the reader with that post alone, and back into the bubble —
/// or fades when the bubble has scrolled away; a text post's page is pushed;
/// a media post not held yet slides in; an unavailable post opens nothing;
/// with no reader (a peek, the flag off), the post's route.
@MainActor
struct ConversationPostOpeningTests {
    /// The app's reader, recorded.
    @MainActor
    private final class Reader {
        var held: [PostID: GalleryPost] = [:]
        var warmed: [PostID] = []
        var heroes: [(id: PostID, origin: SnapFeedHeroOrigin)] = []
        var pushes: [(id: PostID, isText: Bool)] = []

        /// ⚠️ WEAK, NEVER UNOWNED: a screen may call these after the test
        /// that made them has ended (`ConversationBubbleAutoplayTests`).
        var reader: SharedPostReader {
            SharedPostReader(
                heldPost: { [weak self] id in self?.held[id] },
                prewarm: { [weak self] ids in self?.warmed += ids },
                openHero: { [weak self] id, _, origin in self?.heroes.append((id, origin)) },
                push: { [weak self] id, _, isText in self?.pushes.append((id, isText)) }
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
        private(set) var openedPosts: [String] = []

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
        func openPost(_ postID: String) { openedPosts.append(postID) }
    }

    private static let wes = SharedPostPreview.Author(
        profileID: ProfileID("prof-wes"), handle: "wes", displayName: "Wes Bramley",
        avatarURL: nil, isFriend: false
    )

    private static func media(_ id: String, kind: SharedPostPreview.Media.Kind = .photo) -> SharedPost {
        .available(SharedPostPreview(postID: id, author: wes, content: .media(.init(
            kind: kind, coverURL: URL(string: "mock://cover/\(id)"), pixelWidth: 1080, pixelHeight: 1350,
            duration: kind == .video ? 12 : nil, pageCount: kind == .carousel ? 3 : 1
        ))))
    }

    private static let text = SharedPost.available(SharedPostPreview(
        postID: "post-text", author: wes, content: .text(.init(excerpt: "Weekend build log"))
    ))

    private static func gallery(_ id: String, kind: GalleryPost.Kind = .photo) -> GalleryPost {
        GalleryPost(
            id: PostID(id), kind: kind, isRepost: false, thumbnailURL: URL(string: "mock://cover/\(id)"),
            aspectRatio: 0.8, caption: "", publishedAtMS: 0
        )
    }

    private static func message(_ id: String, post: SharedPost?) -> ConversationThreadMessage {
        ConversationThreadMessage(
            id: id, senderID: ProfileID("them"), body: post == nil ? "Hello \(id)" : "", sentAt: Date(),
            isMine: false, quote: nil, sharedPost: post
        )
    }

    private func screen(_ messages: [ConversationThreadMessage], reader: SharedPostReader?)
        -> (ConversationThreadViewController, Driver, UIWindow) {
        let driver = Driver(messages: messages, reader: reader)
        let screen = ConversationThreadViewController(
            driver: driver, mode: .full, prefill: "",
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            presence: SectionPresenceStore(scope: StorageScope()),
            voicePlayed: VoicePlayedStore(scope: StorageScope())
        )
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = UINavigationController(rootViewController: screen)
        window.isHidden = false
        screen.view.layoutIfNeeded()
        return (screen, driver, window)
    }

    private func settle(_ condition: () -> Bool) async {
        for _ in 0..<300 where !condition() {
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    /// The screen at rest: on its window, its stack still, so a tap opens.
    private func atRest(_ screen: ConversationThreadViewController) async {
        await settle {
            screen.view.window != nil && screen.navigationController?.transitionCoordinator == nil
                && screen.presentedViewController == nil
        }
        screen.collectionView.layoutIfNeeded()
    }

    /// Scrolls `id`'s row into view.
    private func reveal(
        _ screen: ConversationThreadViewController, _ id: String, at position: UICollectionView.ScrollPosition
    ) throws {
        let list = screen.collectionView
        let path = try #require(screen.dataSource.indexPath(for: .message(id)))
        list.scrollToItem(at: path, at: position, animated: false)
        list.layoutIfNeeded()
    }

    /// The bubble once its cover has drawn.
    private func drawnBubble(_ screen: ConversationThreadViewController, _ id: String) async throws
        -> ThreadSharedPostView {
        await settle {
            screen.collectionView.layoutIfNeeded()
            return screen.postCell(for: id)?.postView.coverImage != nil
        }
        let view = try #require(screen.postCell(for: id)?.postView)
        try #require(view.coverImage != nil, "the cover never drew")
        return view
    }

    // MARK: - How it opens

    @Test func theOpeningIsDecidedWithNothingAwaited() {
        let held = Self.gallery("p")
        typealias Screen = ConversationThreadViewController
        #expect(Screen.opening(for: Self.media("p"), held: held, hasCover: true) == .fly)
        #expect(Screen.opening(for: Self.media("p"), held: nil, hasCover: true) == .push(isText: false),
                "not held yet: it slides in onto the reader's loading page")
        #expect(Screen.opening(for: Self.media("p"), held: held, hasCover: false) == .push(isText: false),
                "no picture yet: nothing to fly")
        #expect(Screen.opening(for: Self.text, held: Self.gallery("t", kind: .text), hasCover: false)
                == .push(isText: true))
        #expect(Screen.opening(for: .unavailable(postID: "gone"), held: nil, hasCover: false) == .none)
    }

    /// A held photo: the flight, with that post alone, from the bubble's
    /// media at its tile corners; the bubble hides under the card.
    @Test func aHeldMediaPostFliesFromItsBubbleWithThatPostAlone() async throws {
        let recorder = Reader()
        recorder.held[PostID("post-photo")] = Self.gallery("post-photo")
        let (screen, driver, window) = screen([Self.message("m", post: Self.media("post-photo"))],
                                              reader: recorder.reader)
        defer { window.isHidden = true }
        let bubble = try await drawnBubble(screen, "m")
        bubble.debugTap()

        let hero = try #require(recorder.heroes.first)
        #expect(recorder.heroes.count == 1 && recorder.pushes.isEmpty)
        #expect(hero.id == PostID("post-photo"))
        #expect(hero.origin.stream.map(\.id) == [PostID("post-photo")], "that post alone: no feed around it")
        #expect(hero.origin.hasHero)
        #expect(hero.origin.cover != nil, "the bubble's picture is the first frame")
        #expect(hero.origin.cornerRadius == AvatarShape.roundedTile.cornerRadius(side: 40))
        let frame = try #require(hero.origin.frame(window))
        #expect(frame == bubble.mediaFrame(in: window), "it leaves from the bubble's media")
        #expect(hero.origin.isOnScreen())
        hero.origin.setConcealed(true)
        #expect(bubble.debugIsConcealed, "the card stands for the bubble in flight")
        hero.origin.setConcealed(false)
        #expect(!bubble.debugIsConcealed)
        #expect(driver.openedPosts.isEmpty, "no route besides")
    }

    /// The video and the carousel fly the same way.
    @Test func aVideoAndACarouselFlyToo() async throws {
        let recorder = Reader()
        recorder.held[PostID("post-video")] = Self.gallery("post-video", kind: .video)
        recorder.held[PostID("post-carousel")] = Self.gallery("post-carousel")
        let (screen, _, window) = screen([
            Self.message("v", post: Self.media("post-video", kind: .video)),
            Self.message("c", post: Self.media("post-carousel", kind: .carousel)),
        ], reader: recorder.reader)
        defer { window.isHidden = true }
        try await drawnBubble(screen, "v").debugTap()
        try await drawnBubble(screen, "c").debugTap()
        #expect(recorder.heroes.map(\.id) == [PostID("post-video"), PostID("post-carousel")])
    }

    /// The dismissal asks again where the bubble is: scrolled out of sight,
    /// it is off screen and the card fades instead of flying back.
    @Test func aBubbleScrolledAwayIsOffScreenForTheReturn() async throws {
        let recorder = Reader()
        recorder.held[PostID("post-photo")] = Self.gallery("post-photo")
        let texts = (0..<30).map { Self.message("t\($0)", post: nil) }
        let (screen, _, window) = screen([Self.message("m", post: Self.media("post-photo"))] + texts,
                                         reader: recorder.reader)
        defer { window.isHidden = true }
        await atRest(screen)
        // The bubble is the oldest row: scroll to it, open, then away.
        try reveal(screen, "m", at: .centeredVertically)
        try await drawnBubble(screen, "m").debugTap()
        let origin = try #require(recorder.heroes.first?.origin)
        #expect(origin.isOnScreen())

        try reveal(screen, "t29", at: .bottom)
        #expect(!origin.isOnScreen(), "scrolled away: the card fades")
    }

    @Test func aTextPostsPageIsPushedSideways() async throws {
        let recorder = Reader()
        let (screen, _, window) = screen([Self.message("t", post: Self.text)], reader: recorder.reader)
        defer { window.isHidden = true }
        await atRest(screen)
        try #require(screen.postCell(for: "t")).postView.debugTap()
        #expect(recorder.pushes.map(\.id) == [PostID("post-text")])
        #expect(recorder.pushes.first?.isText == true, "on the text page's floor (#2723)")
        #expect(recorder.heroes.isEmpty)
    }

    /// Not held yet: the reader slides in at once and loads it — never a
    /// dead tap.
    @Test func aMediaPostNotHeldYetSlidesIn() async throws {
        let recorder = Reader()
        let (screen, _, window) = screen([Self.message("m", post: Self.media("post-photo"))], reader: recorder.reader)
        defer { window.isHidden = true }
        try await drawnBubble(screen, "m").debugTap()
        #expect(recorder.pushes.map(\.id) == [PostID("post-photo")])
        #expect(recorder.pushes.first?.isText == false)
        #expect(recorder.heroes.isEmpty)
    }

    @Test func anUnavailablePostOpensNothing() throws {
        let recorder = Reader()
        let (screen, driver, window) = screen([Self.message("u", post: .unavailable(postID: "gone"))],
                                              reader: recorder.reader)
        defer { window.isHidden = true }
        try #require(screen.postCell(for: "u")).postView.debugTap()
        #expect(recorder.heroes.isEmpty && recorder.pushes.isEmpty && driver.openedPosts.isEmpty)
    }

    /// Each readable bubble warms its post as it is drawn: a media post to
    /// fly, a text post so its page arrives drawn. An unavailable one has
    /// nothing to warm.
    @Test func bubblesWarmTheirPosts() throws {
        let recorder = Reader()
        let (screen, _, window) = screen([
            Self.message("m", post: Self.media("post-photo")),
            Self.message("t", post: Self.text),
            Self.message("u", post: .unavailable(postID: "gone")),
        ], reader: recorder.reader)
        defer { window.isHidden = true }
        screen.collectionView.layoutIfNeeded()
        #expect(recorder.warmed.contains(PostID("post-photo")))
        #expect(recorder.warmed.contains(PostID("post-text")))
        #expect(recorder.warmed.count == 2)
    }

    /// No reader (a peek, or the flag off): the post's route, as before.
    @Test func withoutAReaderATapTakesThePostsRoute() throws {
        let (screen, driver, window) = screen([Self.message("m", post: Self.media("post-photo"))], reader: nil)
        defer { window.isHidden = true }
        try #require(screen.postCell(for: "m")).postView.debugTap()
        #expect(driver.openedPosts == ["post-photo"])
    }
}
