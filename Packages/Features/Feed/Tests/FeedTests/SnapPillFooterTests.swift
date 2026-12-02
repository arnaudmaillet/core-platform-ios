import CoreModels
import CoreStorage
import MediaCore
import MediaCoreFixtures
import Testing
import UIKit
@testable import Feed
@testable import PostSurfaces
@testable import ThreadKit

/// The pill footer (#671, the layout since #680): the author pill leads the
/// toolbar; the column's lower bubble is the sound's.
///
/// ```
///  NAV      [‹] ……………………………… [points]
///  PAGE     … [♥]
///             [◉ sound]      tap: mute · hold: the sound sheet · 🔇 badge
///  TOOLBAR  [author pill] ……… [🔖 ⇄] [⋯]   ⋯: Share · Not interested · Report
/// ```
@MainActor
struct SnapPillFooterTests {
    private typealias Layout = SnapActionColumnLayoutTests

    private static func photo(_ id: String = "p1") -> FeedItemDisplayModel {
        FeedItemDisplayModel(
            id: PostID(id), authorID: ProfileID("a"), authorName: "Ava", metaText: "",
            avatarURL: nil, caption: "caption",
            mediaURL: URL(string: "https://example.test/a.jpg"), mediaKind: .image,
            thumbnailURL: URL(string: "https://example.test/a-thumb.jpg"), audioText: nil, likeCount: 0
        )
    }

    private static func text(_ id: String = "t1") -> FeedItemDisplayModel {
        FeedItemDisplayModel(
            id: PostID(id), authorID: ProfileID("a"), authorName: "Ava", metaText: "",
            avatarURL: nil, caption: "words", mediaURL: nil, mediaKind: .image,
            thumbnailURL: nil, audioText: nil
        )
    }

    private func feed() -> SnapFeedViewController {
        let controller = SnapFeedViewController(
            viewModel: FeedViewModel(repository: SilentFooterProvider(), unavailablePosts: UnavailablePosts(viewerEvents: ViewerEvents())),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            reporting: FooterReporter(),
            bookmarks: PostBookmarkStore(scope: StorageScope()),
            savedSounds: SavedSoundStore(scope: StorageScope()),
            viewer: { nil }
        )
        // The classic screen: these hold its bars (#2651 made the new layout the default).
        controller.layout = .classic
        controller.loadViewIfNeeded()
        controller.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        controller.seedProjection([Self.photo()])
        controller.view.layoutIfNeeded()
        return controller
    }

    // MARK: - The bars

    /// `[author pill] … [🔖 ⇄] [⋯]`, and no pill in the nav bar.
    @Test func thePillLeadsTheToolbarAndLeavesTheNavBar() throws {
        do {
            let feed = feed()
            let items = try #require(feed.toolbarItems)
            #expect(items.count == 6, "the bar is [pill][flex][save][repost][fixed][⋯]: \(items.count)")
            #expect(items.first?.customView is SnapAuthorIdentityView)
            #expect(items[1].customView == nil, "a dynamic space after the pill")
            let actions = items.dropFirst(2).prefix(2).compactMap(\.accessibilityLabel)
            #expect(actions == ["Save", "Repost"], "the capsule is not [save, repost]: \(actions)")
            #expect(items.last?.identifier == SnapFooterToolbar.ID.sound, "the sound does not end the bar (#1999)")
            #expect(!items.contains { $0.customView is SnapMediaAttributionView }, "the audio capsule stayed")

            let nav = feed.navigationItem.rightBarButtonItems ?? []
            #expect(!nav.contains { $0.customView is SnapAuthorIdentityView }, "the pill is still in the nav bar")
        }
    }

    /// The sound is the footer's last item (#1999, where Share was, #1728),
    /// and the share sheet still holds Not interested and Report.
    @Test func theSoundEndsTheFooter() {
        do {
            #expect(feed().toolbarItems?.last?.identifier == SnapFooterToolbar.ID.sound)
            #expect(feed().shareSheetActions(for: PostID("p1")).map(\.title) == ["Not interested", "Report"])
        }
    }

    // MARK: - The sound bubble's face

    /// A MEDIA post with no sound keeps its bubble, greyed, with the
    /// struck-through note (#683); a TEXT post with no sound has none (#1790,
    /// the owner 2026-10-27: such a post can have no sound at all).
    @Test func whoGetsASoundBubble() {
        do {
            let feed = feed()
            let photo = feed.soundFace(for: Self.photo())
            #expect(photo?.isAvailable == false, "a photograph with no audio is not greyed")
            #expect(photo?.localCover === SnapSoundFace.noSoundImage)
            #expect(feed.soundFace(for: Self.text()) == nil, "a text post with no sound kept a slot")
        }
    }

    /// The bubble stands on the repost bubble's frame, which it replaces; a
    /// tap opens the sheet, a hold mutes (#683), and the badge says when it is
    /// muted.
    @Test func theBubbleTakesTheRepostsPlace() {
        do {
            let chrome = Layout.chrome()
            let bubble = chrome.debugSoundBubble
            #expect(bubble.isHidden, "a bubble with no face")

            var sheets = 0
            chrome.actionColumn.onSoundSheetRequested = { sheets += 1 }
            chrome.setSoundFace(SnapSoundFace(coverURL: nil, isAvailable: true))
            chrome.layoutIfNeeded()
            #expect(!bubble.isHidden)
            #expect(bubble.debugCoverImage != nil, "the note did not draw")

            bubble.sendActions(for: .primaryActionTriggered)
            #expect(sheets == 1, "a tap did not open the sheet")
            // No hold on the record since #1931 (no in-app mute): only the way
            // back's, off while the record shows (#1929).
            #expect(chrome.debugSoundHold?.isEnabled == false, "a hold still does something")
            #expect(bubble.accessibilityValue == nil, "the bubble still says a sound state")

            chrome.setSoundFace(SnapSoundFace(coverURL: nil, isAvailable: false))
            #expect(!bubble.isEnabled, "a post with no audio took a tap")
            #expect(bubble.alpha < 1)
            #expect(!bubble.isHidden, "a post with no sound lost its bubble")
            #expect(bubble.debugCoverImage === SnapSoundFace.noSoundImage, "no struck-through note")
            #expect(bubble.accessibilityValue == "No audio")
        }
    }

    /// A text page wears the page's bubble too (#695): its composer only
    /// reserves the room.
    @Test func aTextPageWearsTheBubbleOnThePage() {
        do {
            let chrome = Layout.chrome(mediaURL: nil)
            chrome.setSoundFace(SnapSoundFace(coverURL: nil, isAvailable: true))
            #expect(!chrome.debugSoundBubble.isHidden)
        }
    }

    // MARK: - The comments layout

    /// The composer's rail slot wears the sound's cover, on the sound
    /// bubble's frame.
    @Test func theRailSlotWearsTheCoverOnTheBubblesFrame() throws {
        do {
            let media = Layout.mediaColumn()
            let (controller, window) = Layout.engagedPanel()
            controller.setRailSoundFace(SnapSoundFace(coverURL: nil, isAvailable: true))
            controller.view.layoutIfNeeded()
            let composer = try Layout.composerColumn(in: controller.view, space: window)
            #expect(composer.bar.debugRailSymbol == CommentsInputBar.soundRailSymbol)
            #expect(Layout.same(composer.rail, media.sound), "rail \(composer.rail) vs bubble \(media.sound)")

            controller.setRailSoundFace(nil)
            #expect(composer.bar.debugRailSymbol == nil, "a post with no sound kept a rail face")
        }
    }
}

private final class FooterReporter: ContentReporting, @unchecked Sendable {
    func report(_ subject: ReportSubject, reason: ReportReason, surface: String) async throws {}
}

private final class SilentFooterProvider: FeedProviding, @unchecked Sendable {
    func cachedFirstPage() async -> [FeedEntry]? { nil }
    func loadFirstPage() async throws -> FeedPage { FeedPage(entries: [], nextPageToken: nil, isCold: false) }
    func loadPage(afterToken token: String) async throws -> FeedPage {
        FeedPage(entries: [], nextPageToken: nil, isCold: false)
    }
    func loadPost(_ id: PostID) async throws -> FeedEntry {
        FeedEntry(
            post: Post(id: id, authorID: ProfileID("p"), caption: "", attachments: [], publishedAt: Date(timeIntervalSince1970: 0)),
            author: AuthorSummary(id: ProfileID("p"), handle: "ava", displayName: "Ava", avatarURL: nil),
            likeCount: 0
        )
    }
}
