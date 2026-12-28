import CoreModels
import CoreNavigation
import CoreStorage
import Foundation
import MediaCore
import MediaCoreFixtures
@testable import MediaPlayback
import PostGrid
import Testing
import UIKit
@testable import Chat
@testable import ThreadKit

/// A shared video's bubble plays muted, on a loop, while it is the one
/// nearest the middle (#2742): one at a time, handed over as the conversation
/// scrolls; nothing while the screen is covered or Autoplay is off; the tap
/// carries the bubble's player into the flight; no reader or no pool, the
/// posters of #2720.
///
/// Nothing decodes in the test host: what plays is read off the coordinator's
/// loans, which a start takes in the same turn.
@MainActor
struct ConversationBubbleAutoplayTests {
    /// A source that hands back a fixed URL without touching the disk.
    private struct FixedVideoSource: VideoSource {
        let url: URL
        func playableURL(for url: URL) async throws -> URL { self.url }
    }

    @MainActor
    final class Reader {
        var held: [PostID: GalleryPost] = [:]
        var heroes: [(id: PostID, origin: SnapFeedHeroOrigin)] = []
        var autoplays = true
        let activity = AppActivity()
        lazy var pool = VideoPlaybackController(
            source: FixedVideoSource(url: FileManager.default.temporaryDirectory.appendingPathComponent("stub.mp4")),
            poolSize: 3, activity: activity
        )

        /// ⚠️ WEAK, NEVER UNOWNED: the conversation screen keeps these and
        /// may call one after the test that made them has ended (a deferred
        /// autoplay pass) — an unowned read of the freed reader crashed the
        /// whole Chat lane, twice on CI (2026-12-08).
        func reader(withPool: Bool = true) -> SharedPostReader {
            SharedPostReader(
                heldPost: { [weak self] id in self?.held[id] },
                prewarm: { _ in },
                openHero: { [weak self] id, _, origin in self?.heroes.append((id, origin)) },
                push: { _, _, _ in },
                videoPlayback: withPool ? pool : nil,
                autoplays: { [weak self] in self?.autoplays ?? false }
            )
        }
    }

    final class Driver: ConversationThreadDriving {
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
        profileID: ProfileID("prof-wes"), handle: "wes", displayName: "Wes Bramley",
        avatarURL: nil, isFriend: false
    )

    private static func video(_ id: String) -> SharedPost {
        .available(SharedPostPreview(postID: id, author: wes, content: .media(.init(
            kind: .video, coverURL: URL(string: "mock://cover/\(id)"), pixelWidth: 1080, pixelHeight: 1350,
            duration: 12, pageCount: 1
        ))))
    }

    private static func heldVideo(_ id: String) -> GalleryPost {
        GalleryPost(
            id: PostID(id), kind: .video, isRepost: false, thumbnailURL: URL(string: "mock://cover/\(id)"),
            videoURL: URL(string: "mock://video/\(id)"), aspectRatio: 0.8, caption: "", publishedAtMS: 0
        )
    }

    private static func message(_ id: String, post: SharedPost?) -> ConversationThreadMessage {
        ConversationThreadMessage(
            id: id, senderID: ProfileID("them"), body: post == nil ? "Hello \(id)" : "", sentAt: Date(),
            isMine: false, quote: nil, sharedPost: post
        )
    }

    /// Three shared videos, each between runs of words so any can sit in the
    /// middle.
    static func threeVideos() -> [ConversationThreadMessage] {
        func texts(_ run: Int) -> [ConversationThreadMessage] {
            (0..<8).map { message("t\(run)-\($0)", post: nil) }
        }
        return texts(0) + [message("v0", post: video("post-v0"))] + texts(1)
            + [message("v1", post: video("post-v1"))] + texts(2)
            + [message("v2", post: video("post-v2"))] + texts(3)
    }

    func screen(_ messages: [ConversationThreadMessage], reader: SharedPostReader?)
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

    @discardableResult
    private func settle(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<300 where !condition() {
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(5))
        }
        return condition()
    }

    /// The screen appeared and is the viewer's.
    func active(_ screen: ConversationThreadViewController) async throws -> ConversationBubbleAutoplay {
        let autoplay = try #require(screen.bubbleAutoplay)
        await settle {
            autoplay.isActive && screen.navigationController?.transitionCoordinator == nil
        }
        try #require(autoplay.isActive, "the screen never appeared")
        await letGoOfTheTail(screen)
        return autoplay
    }

    /// At rest, and a few turns on: the conversation lets go of its tail a
    /// turn after appearing.
    private func letGoOfTheTail(_ screen: ConversationThreadViewController) async {
        await settle {
            screen.view.window != nil && screen.navigationController?.transitionCoordinator == nil
        }
        for _ in 0..<5 {
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    /// `id`'s row in the middle, its cover drawn, and the bubbles measured.
    func centre(_ screen: ConversationThreadViewController, _ id: String) async throws -> ThreadSharedPostView {
        let list = screen.collectionView
        let path = try #require(screen.dataSource.indexPath(for: .message(id)))
        list.scrollToItem(at: path, at: .centeredVertically, animated: false)
        list.layoutIfNeeded()
        await settle {
            list.layoutIfNeeded()
            return screen.postCell(for: id)?.postView.renderedCover != nil
        }
        // Again, once the rows around it have sized themselves.
        list.scrollToItem(at: path, at: .centeredVertically, animated: false)
        list.layoutIfNeeded()
        let bubble = try #require(screen.postCell(for: id)?.postView)
        try #require(bubble.renderedCover != nil, "the cover never drew")
        screen.reconcileBubbles(scrolling: false)
        return bubble
    }

    private func playing(_ autoplay: ConversationBubbleAutoplay, _ ids: [String]) -> [String] {
        ids.filter { autoplay.playback.loanedCell(PostID($0)) != nil }
    }

    func heldReader(_ ids: [String]) -> Reader {
        let recorder = Reader()
        for id in ids { recorder.held[PostID(id)] = Self.heldVideo(id) }
        return recorder
    }

    private static let posts = ["post-v0", "post-v1", "post-v2"]

    // MARK: - Which bubble plays

    /// One at a time: the bubble nearest the middle, handed over as the
    /// conversation scrolls.
    @Test func onlyTheBubbleNearestTheMiddlePlaysAndScrollingHandsOver() async throws {
        let recorder = heldReader(Self.posts)
        let (screen, window) = screen(Self.threeVideos(), reader: recorder.reader())
        defer { window.isHidden = true }
        let autoplay = try await active(screen)

        let middle = try await centre(screen, "v1")
        #expect(playing(autoplay, Self.posts) == ["post-v1"])
        #expect(autoplay.playback.loanedCell(PostID("post-v1")) === middle, "the centred bubble holds the player")
        #expect(autoplay.debugCandidates.first == PostID("post-v1"))

        _ = try await centre(screen, "v2")
        #expect(playing(autoplay, Self.posts) == ["post-v2"], "the next one takes over, the last one stops")
        _ = try await centre(screen, "v0")
        #expect(playing(autoplay, Self.posts) == ["post-v0"])
    }

    /// The ranking is the grids' (half of the media on screen, nearest the
    /// middle first), and a post shared twice plays in one bubble only: one
    /// decoder per clip.
    @Test func theCandidatesAreNearestFirstOnePerPost() {
        let viewport = CGRect(x: 0, y: 0, width: 390, height: 800)
        func bubble(_ id: String, y: CGFloat) -> ConversationBubbleAutoplay.Bubble {
            .init(postID: PostID(id), url: URL(string: "mock://video/\(id)")!, view: ThreadSharedPostView(),
                  mediaFrame: CGRect(x: 60, y: y, width: 240, height: 300))
        }
        let candidates = ConversationBubbleAutoplay.candidates(from: [
            bubble("far", y: 10),
            bubble("middle", y: 260),
            bubble("middle", y: 480), // the same post again, farther
            bubble("edge", y: 700), // a third on screen: not admitted
        ], in: viewport)
        #expect(candidates.map(\.id) == [PostID("middle")], "one plays; one never played is not started paused")
        #expect(ConversationBubbleAutoplay.concurrentPlayers == 1)
    }

    /// A shared gallery competes for the one live place (#2820, the owner
    /// 2026-12-10): by the videos' own rule — half its grid on screen, the
    /// nearest the middle — and against the video that would play.
    @Test func aGalleryTakesTheLivePlaceWhenItIsNearestTheMiddle() {
        let viewport = CGRect(x: 0, y: 0, width: 390, height: 800)
        func gallery(_ id: String, y: CGFloat) -> ConversationBubbleAutoplay.GalleryBubble {
            .init(postID: PostID(id), view: ThreadSharedPostView(), mediaFrame: CGRect(x: 60, y: y, width: 330, height: 220))
        }
        let middle = gallery("middle", y: 290) // centred on 400
        let edge = gallery("edge", y: 700) // a third on screen: not admitted
        #expect(ConversationBubbleAutoplay.liveGallery([edge, middle], in: viewport, againstVideoAt: nil)?.postID
                == PostID("middle"), "no video: the gallery nearest the middle")
        #expect(ConversationBubbleAutoplay.liveGallery([middle], in: viewport, againstVideoAt: 200)?.postID
                == PostID("middle"), "nearer than the video that would play")
        #expect(ConversationBubbleAutoplay.liveGallery([gallery("far", y: 40)], in: viewport, againstVideoAt: 20) == nil,
                "a video nearer the middle keeps the place")
        #expect(ConversationBubbleAutoplay.liveGallery([edge], in: viewport, againstVideoAt: nil) == nil,
                "not half on screen: never live")
    }

    /// A bubble that played and leaves the middle keeps its player, paused,
    /// its last frame up, while any of it is on screen; off the screen it is
    /// let go (the owner 2026-12-05: the poster coming back cut the picture).
    @Test func aBubbleThatPlayedIsPausedWhileOnScreen() {
        let viewport = CGRect(x: 0, y: 0, width: 390, height: 800)
        func bubble(_ id: String, y: CGFloat) -> ConversationBubbleAutoplay.Bubble {
            .init(postID: PostID(id), url: URL(string: "mock://video/\(id)")!, view: ThreadSharedPostView(),
                  mediaFrame: CGRect(x: 60, y: y, width: 240, height: 300))
        }
        let loaned: Set<PostID> = [PostID("before"), PostID("gone")]
        let candidates = ConversationBubbleAutoplay.candidates(from: [
            bubble("before", y: 650), // played, now mostly below: paused
            bubble("middle", y: 260), // plays
            bubble("gone", y: 900), // played, now off the screen: let go
        ], in: viewport) { loaned.contains($0.postID) }
        #expect(candidates.map(\.id) == [PostID("middle"), PostID("before")])
        #expect(candidates.map(\.isPaused) == [false, true])
        #expect(candidates[1].distanceFromCentre > candidates[0].distanceFromCentre, "the playing one ranks first")
    }

    /// A bubble drawing another post gives its player back at once.
    @Test func aRecycledBubbleGivesItsPlayerBack() async throws {
        let recorder = heldReader(Self.posts)
        let (screen, window) = screen(Self.threeVideos(), reader: recorder.reader())
        defer { window.isHidden = true }
        let autoplay = try await active(screen)
        let bubble = try await centre(screen, "v1")
        #expect(playing(autoplay, Self.posts) == ["post-v1"])
        bubble.configure(nil, pipeline: nil)
        #expect(playing(autoplay, Self.posts).isEmpty)
    }

    /// Not held yet: no stream to play, so the poster stays.
    @Test func aVideoNotHeldYetWaits() async throws {
        let recorder = Reader()
        let (screen, window) = screen(Self.threeVideos(), reader: recorder.reader())
        defer { window.isHidden = true }
        let autoplay = try await active(screen)
        _ = try await centre(screen, "v1")
        #expect(playing(autoplay, Self.posts).isEmpty)
        recorder.held[PostID("post-v1")] = Self.heldVideo("post-v1")
        screen.reconcileBubbles(scrolling: false)
        #expect(playing(autoplay, Self.posts) == ["post-v1"], "held, it plays at the next measure")
    }

    // MARK: - When nothing plays

    /// The viewport rule: under half of the display, or under a cover (a
    /// sheet at its large detent), nothing plays; back, the bubble resumes.
    @Test func nothingPlaysWhileTheConversationIsCovered() async throws {
        let recorder = heldReader(Self.posts)
        let (screen, window) = screen(Self.threeVideos(), reader: recorder.reader())
        defer { window.isHidden = true }
        let autoplay = try await active(screen)
        _ = try await centre(screen, "v1")
        #expect(playing(autoplay, Self.posts) == ["post-v1"])

        autoplay.viewportShare.report(0.3)
        #expect(!autoplay.isActive)
        #expect(playing(autoplay, Self.posts).isEmpty, "under half of the display")
        autoplay.viewportShare.report(1)
        #expect(playing(autoplay, Self.posts) == ["post-v1"], "back on display")

        let cover = ScreenCovers.of(window).begin(covers: true)
        await settle { !autoplay.isActive }
        #expect(playing(autoplay, Self.posts).isEmpty, "covered")
        screen.reconcileBubbles(scrolling: false)
        #expect(playing(autoplay, Self.posts).isEmpty, "a measure while covered starts nothing")
        cover.end()
        await settle { autoplay.isActive }
        #expect(playing(autoplay, Self.posts) == ["post-v1"], "the cover gone, it plays again")
    }

    /// Another tab, the app in the background: the bubble stops.
    @Test func nothingPlaysOnAnotherTabOrInTheBackground() async throws {
        let recorder = heldReader(Self.posts)
        let (screen, window) = screen(Self.threeVideos(), reader: recorder.reader())
        defer { window.isHidden = true }
        let autoplay = try await active(screen)
        _ = try await centre(screen, "v1")

        recorder.activity.move(to: .inactive)
        #expect(playing(autoplay, Self.posts) == ["post-v1"], "at a glance the bubble keeps its player")
        recorder.activity.move(to: .background)
        #expect(playing(autoplay, Self.posts).isEmpty, "in the background")
        screen.reconcileBubbles(scrolling: false)
        #expect(playing(autoplay, Self.posts).isEmpty)
        recorder.activity.move(to: .inactive)
        recorder.activity.move(to: .active)
        #expect(playing(autoplay, Self.posts) == ["post-v1"], "back in the foreground")

        // A tab switch: a disappearance with no transition.
        screen.beginAppearanceTransition(false, animated: false)
        screen.endAppearanceTransition()
        #expect(playing(autoplay, Self.posts).isEmpty, "another tab")
    }

    /// Autoplay off, or Low Power Mode (the same rule): posters only, the ▶
    /// and the whole length.
    @Test func autoplayOffShowsPostersOnly() async throws {
        let recorder = heldReader(Self.posts)
        recorder.autoplays = false
        let (screen, window) = screen(Self.threeVideos(), reader: recorder.reader())
        defer { window.isHidden = true }
        let autoplay = try await active(screen)
        let bubble = try await centre(screen, "v1")
        #expect(playing(autoplay, Self.posts).isEmpty)
        #expect(bubble.debugShowsPlayGlyph)
        #expect(bubble.debugVideoLength == "0:12")
    }

    /// A fling defers the start until the scroll settles.
    @Test func aFlingDefersTheStart() throws {
        let recorder = heldReader([])
        let (screen, window) = screen([Self.message("v", post: Self.video("post-v"))], reader: recorder.reader())
        defer { window.isHidden = true }
        let autoplay = try #require(screen.bubbleAutoplay)
        #expect(autoplay.allowsStarts(atOffset: 0, scrolling: true, now: 10))
        #expect(autoplay.allowsStarts(atOffset: 100, scrolling: true, now: 10.1), "1000 pt/s: a hand's drag")
        #expect(!autoplay.allowsStarts(atOffset: 600, scrolling: true, now: 10.2), "5000 pt/s: a fling")
        #expect(autoplay.allowsStarts(atOffset: 900, scrolling: false), "settled")
    }

    // MARK: - The mark

    /// While it plays, the ▶ goes and the length counts down; at rest, the
    /// ▶ and the whole length again.
    @Test func theLengthCountsDownWhileItPlays() {
        let bubble = ThreadSharedPostView()
        bubble.configure(Self.video("post-v"), pipeline: nil)
        #expect(bubble.debugShowsPlayGlyph && bubble.debugVideoLength == "0:12")
        bubble.showRemaining(7.2)
        #expect(!bubble.debugShowsPlayGlyph)
        #expect(bubble.debugVideoLength == "0:07")
        bubble.endVideoPreview()
        #expect(bubble.debugShowsPlayGlyph && bubble.debugVideoLength == "0:12")
    }

    // MARK: - The tap

    /// The flight takes off on the bubble's own player and lands back on
    /// it: the origin carries the live hooks, and the bubble's post is the
    /// claim of a handoff the reconcile leaves alone.
    @Test func theTapCarriesTheBubblesPlayer() async throws {
        let recorder = heldReader(Self.posts)
        let (screen, window) = screen(Self.threeVideos(), reader: recorder.reader())
        defer { window.isHidden = true }
        let autoplay = try await active(screen)
        let bubble = try await centre(screen, "v1")
        bubble.debugTap()

        let hero = try #require(recorder.heroes.first)
        #expect(hero.id == PostID("post-v1"))
        #expect(hero.origin.donateLiveMedia != nil, "the card takes off playing")
        #expect(hero.origin.adoptLandingLiveMedia != nil, "and the close hands the player back")
        #expect(hero.origin.landingMediaIsReady != nil)
        #expect(autoplay.playback.isHandingOff)
        #expect(autoplay.playback.focusedID == PostID("post-v1"))
        screen.reconcileBubbles(scrolling: false)
        #expect(autoplay.playback.loanedCell(PostID("post-v1")) === bubble, "the flying player is left alone")

        // The way back: the scope ends and the bubble plays on.
        screen.beginAppearanceTransition(true, animated: false)
        screen.endAppearanceTransition()
        #expect(!autoplay.playback.isHandingOff)
        #expect(autoplay.playback.focusedID == nil)
        #expect(playing(autoplay, Self.posts) == ["post-v1"])
    }

    /// The post closes back into its bubble and the bubble goes on with the
    /// player it was handed: it used to stop it and open the clip again, the
    /// cover standing in meanwhile (#3205).
    ///
    /// ⚠️ THE CLIP IS WATCHED, NOT THE PLAYER. A stopped player goes back to the
    /// pool, which hands the same one out for the next start: only its item is
    /// gone, and another opened.
    @Test func theWayBackKeepsTheVeryPlayer() async throws {
        let recorder = heldReader(Self.posts)
        let (screen, window) = screen(Self.threeVideos(), reader: recorder.reader())
        defer { window.isHidden = true }
        let autoplay = try await active(screen)
        let bubble = try await centre(screen, "v1")
        #expect(await settle { bubble.loadedVideoRenderView?.attachedPlayer?.currentItem != nil })
        let player = try #require(bubble.loadedVideoRenderView?.attachedPlayer, "the bubble never played")
        let clip = try #require(player.currentItem, "the bubble's player has no clip")
        let opened = recorder.pool.itemCreations
        let navigation = try #require(screen.navigationController)

        bubble.debugTap()
        navigation.pushViewController(OpenedPost(), animated: false)
        // The window has no scene: that the stack moved is checked, both ways.
        try #require(await settle { screen.viewIfLoaded?.window == nil && !autoplay.isActive },
                     "precondition: the conversation is away")
        try #require(autoplay.viewportShare.share == 1, "precondition: a hero moves no share")
        #expect(bubble.loadedVideoRenderView?.attachedPlayer === player && player.currentItem === clip,
                "the flying player is left alone")

        navigation.popViewController(animated: false)
        try #require(await settle { screen.viewIfLoaded?.window != nil && autoplay.isActive },
                     "the conversation never came back")
        #expect(!autoplay.playback.isHandingOff)
        #expect(player.currentItem === clip, "the landed player was stopped")
        // A start opens its clip a few turns later.
        await letGoOfTheTail(screen)
        #expect(recorder.pool.itemCreations == opened, "the clip was opened again")
        #expect(bubble.loadedVideoRenderView?.attachedPlayer === player && player.currentItem === clip)
        #expect(playing(autoplay, Self.posts) == ["post-v1"])
    }

    /// A post's page, as a hero opens it.
    private final class OpenedPost: UIViewController, FlightDestination {
        var concealsAppTabBar: Bool { true }
    }

    // MARK: - Without it

    /// The flag off (no reader) or no pool: today's posters, and a flight
    /// that carries the poster.
    @Test func withoutThePoolTheBubbleStaysAPoster() async throws {
        let recorder = heldReader(Self.posts)
        let (screen, window) = screen(Self.threeVideos(), reader: recorder.reader(withPool: false))
        defer { window.isHidden = true }
        #expect(screen.bubbleAutoplay == nil)
        await letGoOfTheTail(screen)
        let bubble = try await centre(screen, "v1")
        #expect(bubble.debugShowsPlayGlyph)
        bubble.debugTap()
        let hero = try #require(recorder.heroes.first)
        #expect(hero.origin.donateLiveMedia == nil)
        #expect(hero.origin.adoptLandingLiveMedia == nil)

        let (flagOff, flagOffWindow) = self.screen(Self.threeVideos(), reader: nil)
        defer { flagOffWindow.isHidden = true }
        #expect(flagOff.bubbleAutoplay == nil)
    }
}
