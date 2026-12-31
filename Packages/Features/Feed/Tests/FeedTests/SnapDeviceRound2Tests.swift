import CoreModels
import CoreStorage
import DesignSystem
import MediaCore
import MediaCoreFixtures
import Testing
import UIKit
@testable import Feed
@testable import PostSurfaces
@testable import ThreadKit

/// The owner's second device check of the single layout (#683): the like pill
/// and the sound bubble fly in with the toolbar's ink, the record follows the
/// sound, and the field centres its line.
@MainActor
struct SnapDeviceRound2Tests {
    private typealias Layout = SnapActionColumnLayoutTests

    private static func media(_ id: String = "p1") -> FeedItemDisplayModel {
        FeedItemDisplayModel(
            id: PostID(id), authorID: ProfileID("a"), authorName: "Ava", metaText: "",
            avatarURL: nil, caption: "caption",
            mediaURL: URL(string: "mock://media/1"), mediaKind: .image,
            thumbnailURL: nil, audioText: nil, likeCount: 12
        )
    }

    /// ⚠️ THE CHROME CARRIES ITS OWN THEME: over media its glass is dark and
    /// its ink white from `configure`, before any window themes a cell — in a
    /// LIGHT window, which is what the hero flight's container is.
    @Test func theChromeWearsItsThemeFromConfigure() {
        let window = UIWindow(frame: Layout.screen)
        window.overrideUserInterfaceStyle = .light
        window.isHidden = false
        defer { window.isHidden = true }

        let chrome = SnapChromeView(frame: Layout.screen)
        window.addSubview(chrome)
        chrome.configure(with: Self.media())
        // Every media page wears a sound face: it stands the sound bubble in
        // the column's glass (#1872).
        chrome.setSoundFace(SnapSoundFace(coverURL: nil, isAvailable: true))
        chrome.layoutIfNeeded()
        #expect(chrome.overrideUserInterfaceStyle == .dark)
        #expect(chrome.debugBoostButton.traitCollection.userInterfaceStyle == .dark, "the like pill flew light")
        #expect(chrome.debugSoundBubble.traitCollection.userInterfaceStyle == .dark)

        let text = SnapChromeView(frame: Layout.screen)
        text.configure(with: FeedItemDisplayModel(
            id: PostID("t"), authorID: ProfileID("a"), authorName: "Ava", metaText: "",
            avatarURL: nil, caption: "words", mediaURL: nil, mediaKind: .image,
            thumbnailURL: nil, audioText: nil
        ))
        #expect(text.overrideUserInterfaceStyle == .unspecified, "a text page takes the device's theme")
    }

    /// The hero flight's replica wears the sound bubble, so it flies in with
    /// the page instead of appearing at the landing.
    @Test func theFlightReplicaWearsTheSoundBubble() throws {
        let feed = SnapFeedViewController(
            viewModel: FeedViewModel(repository: RoundTwoSilentProvider(), unavailablePosts: UnavailablePosts(viewerEvents: ViewerEvents())),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            bookmarks: PostBookmarkStore(scope: StorageScope()),
            savedSounds: SavedSoundStore(scope: StorageScope()),
            viewer: { nil }
        )
        feed.loadViewIfNeeded()
        feed.view.frame = Layout.screen
        feed.seedProjection([Self.media()])
        feed.view.layoutIfNeeded()

        let replica = try #require(feed.zoomFlightChrome() as? SnapChromeView)
        replica.frame = Layout.screen
        replica.layoutIfNeeded()
        #expect(!replica.debugSoundBubble.isHidden, "the sound bubble waits for the landing")
        // Its look is the hero's to hand it (`HeroGround`, #3129).
        #expect(replica.overrideUserInterfaceStyle == .unspecified)
    }

    /// A TEXT page flies no replica (#2952): the map's text tile flies into
    /// it through the hero, and a media page's rail, emotes and counts flew
    /// over its words. A media page keeps its replica (above).
    @Test func aTextPageFliesNoReplica() {
        let feed = SnapFeedViewController(
            viewModel: FeedViewModel(repository: RoundTwoSilentProvider(), unavailablePosts: UnavailablePosts(viewerEvents: ViewerEvents())),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            bookmarks: PostBookmarkStore(scope: StorageScope()),
            savedSounds: SavedSoundStore(scope: StorageScope()),
            viewer: { nil }
        )
        feed.loadViewIfNeeded()
        feed.view.frame = Layout.screen
        feed.seedProjection([FeedItemDisplayModel(
            id: PostID("t"), authorID: ProfileID("a"), authorName: "Ava", metaText: "",
            avatarURL: nil, caption: "words", mediaURL: nil, mediaKind: .image,
            thumbnailURL: nil, audioText: nil
        )])
        feed.view.layoutIfNeeded()
        #expect(feed.zoomFlightChrome() == nil, "a media rail flew over a text page")
    }

    /// The replica is built in the opening tap's turn, so it takes a spare
    /// built at rest (#2126) — and is configured all the same.
    @Test func theFlightReplicaTakesASpare() throws {
        let feed = SnapFeedViewController(
            viewModel: FeedViewModel(repository: RoundTwoSilentProvider(), unavailablePosts: UnavailablePosts(viewerEvents: ViewerEvents())),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            bookmarks: PostBookmarkStore(scope: StorageScope()),
            savedSounds: SavedSoundStore(scope: StorageScope()),
            viewer: { nil }
        )
        feed.loadViewIfNeeded()
        feed.view.frame = Layout.screen
        feed.seedProjection([Self.media()])
        feed.view.layoutIfNeeded()

        SnapChromeSpares.debugRestock()
        let replica = try #require(feed.zoomFlightChrome() as? SnapChromeView)
        #expect(SnapChromeSpares.debugSpareCount == SnapChromeSpares.spareCapacity - 1, "the replica built its own")
        replica.frame = Layout.screen
        replica.layoutIfNeeded()
        #expect(!replica.debugSoundBubble.isHidden, "a spare replica was left unconfigured")
    }

    /// The record turns while asked to, and stops when asked to — the host
    /// asks for play AND sound on (#683).
    @Test func theRecordTurnsWhileTheSoundPlays() {
        guard !MotionPreference.reducesMotion else { return }
        let bubble = SnapSoundBubbleButton()
        bubble.frame = CGRect(x: 0, y: 0, width: 44, height: 44)
        bubble.setFace(SnapSoundFace(coverURL: nil, isAvailable: true), pipeline: nil)
        bubble.layoutIfNeeded()
        bubble.setSpinning(true)
        #expect(bubble.debugIsSpinning)
        bubble.setSpinning(false)
        #expect(!bubble.debugIsSpinning)
        bubble.setSpinning(true)
        #expect(bubble.debugIsSpinning, "the record did not turn again")
    }

    /// "No audio" never turns (#1871): a carousel's clips play muted, and a
    /// clip advancing asked the greyed record to spin.
    @Test func aBubbleWithNoSoundNeverTurns() {
        guard !MotionPreference.reducesMotion else { return }
        let bubble = SnapSoundBubbleButton()
        bubble.frame = CGRect(x: 0, y: 0, width: 44, height: 44)
        bubble.setFace(SnapSoundFace(coverURL: nil, isAvailable: false), pipeline: nil)
        bubble.layoutIfNeeded()
        bubble.setSpinning(true)
        #expect(!bubble.debugIsSpinning, "the greyed record turned")
        bubble.setFace(nil, pipeline: nil)
        bubble.setSpinning(true)
        #expect(!bubble.debugIsSpinning, "a bubble with no face turned")
    }

    /// Swiping onto a post with no sound stops a turning record at once, and
    /// back onto one with a sound turns it again (#1871).
    @Test func aFaceThatLosesItsSoundStopsTheRecord() {
        guard !MotionPreference.reducesMotion else { return }
        let bubble = SnapSoundBubbleButton()
        bubble.frame = CGRect(x: 0, y: 0, width: 44, height: 44)
        let sound = SnapSoundFace(coverURL: nil, isAvailable: true)
        bubble.setFace(sound, pipeline: nil)
        bubble.layoutIfNeeded()
        bubble.setSpinning(true)
        #expect(bubble.debugIsSpinning)
        bubble.setFace(SnapSoundFace(coverURL: nil, isAvailable: false), pipeline: nil)
        #expect(!bubble.debugIsSpinning, "the record kept turning on a post with no sound")
        bubble.setFace(sound, pipeline: nil)
        bubble.setSpinning(true)
        #expect(bubble.debugIsSpinning, "the record did not turn again on the post with a sound")
    }

    /// ONE LINE, CENTRED: the caret's middle is the field's, within a point,
    /// and the placeholder rides the same centre.
    @Test func oneLineIsCentredInTheField() throws {
        let bar = CommentsInputBar()
        bar.onPageSwipe = { _, _, _ in }
        let host = UIView(frame: CGRect(x: 0, y: 0, width: 360, height: 600))
        host.addSubview(bar)
        bar.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            bar.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            bar.bottomAnchor.constraint(equalTo: host.bottomAnchor),
        ])
        host.layoutIfNeeded()

        let field = bar.debugField
        let text = try #require(Layout.firstView(UITextView.self, in: field))
        let caret = text.caretRect(for: text.beginningOfDocument)
        let caretMid = text.convert(caret, to: field).midY
        #expect(abs(caretMid - field.bounds.midY) < 1, "caret at \(caretMid), field middle \(field.bounds.midY)")
        #expect(abs(field.bounds.height - CommentsInputBar.Metrics.controlSize) < 0.5)
    }
}

/// A repository that vends nothing: these tests are about the chrome.
private final class RoundTwoSilentProvider: FeedProviding, @unchecked Sendable {
    func cachedFirstPage() async -> [FeedEntry]? { nil }
    func loadFirstPage() async throws -> FeedPage {
        FeedPage(entries: [], nextPageToken: nil, isCold: false)
    }
    func loadPage(afterToken token: String) async throws -> FeedPage {
        FeedPage(entries: [], nextPageToken: nil, isCold: false)
    }
    func loadPost(_ id: PostID) async throws -> FeedEntry { throw CancellationError() }
}
