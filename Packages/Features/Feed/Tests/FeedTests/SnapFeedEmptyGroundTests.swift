import CoreModels
import CoreStorage
import MediaCore
import MediaCoreFixtures
import MediaPlayback
import FeedInterface
import PostGrid
import Testing
import UIKit
@testable import Feed
@testable import PostSurfaces

/// **A FEED PUSHED BEFORE ITS CORPUS ARRIVES HAS NOTHING TO DRAW, so what fills
/// the screen is whatever colour its floors were built with.**
///
/// The reveal already lends the page the tone of the card it opened from, so
/// the window opens as the thing that was tapped. But that loan is routed to
/// `activeSnapCell?`, and a cold open has no cell: `makeSnapFeedViewController`
/// seeds synchronously only when the cache answers for EVERY id, so one miss
/// pushes the feed with zero items and the write goes nowhere. What remained
/// were two literal blacks assigned at construction. Filmed from a map text
/// pin as a black flash between the marker's face and the post — on the FIRST
/// open of a pin and never on the second, because the first is what populates
/// the cache the seed reads.
///
/// ⚠️ AND RE-ROUTING THE LOAN WOULD NOT HAVE BEEN ENOUGH. The transition hands
/// the ground back — `setDestinationGround(nil)` — from INSIDE the opening
/// spring. A borrowed colour is therefore returned mid-window, so what `nil`
/// resolves to has to be right on its own; with no data there is no format to
/// derive it from. Hence a stored ground, set from the route that opened the
/// screen. `theLentGroundSurvivesTheTransitionHandingItBack` is the test that
/// separates a real fix from one that merely moves the black later.
@MainActor
struct SnapFeedEmptyGroundTests {
    private func model(_ id: String, media: URL?) -> FeedItemDisplayModel {
        FeedItemDisplayModel(
            id: PostID(id), authorID: ProfileID("a"), authorName: "Ava", metaText: "",
            avatarURL: nil, caption: "caption", mediaURL: media, mediaKind: .image,
            thumbnailURL: nil, audioText: nil, likeCount: 0
        )
    }

    private func feed() -> SnapFeedViewController {
        let controller = SnapFeedViewController(
            viewModel: FeedViewModel(repository: SilentFeed(), unavailablePosts: UnavailablePosts(viewerEvents: ViewerEvents())),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            makeCommentsPanelContent: { _ in
                let panel = UIViewController()
                panel.view.backgroundColor = .clear
                return panel
            },
            bookmarks: PostBookmarkStore(scope: StorageScope()),
            savedSounds: SavedSoundStore(scope: StorageScope()),
            viewer: { nil }
        )
        controller.loadViewIfNeeded()
        controller.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        controller.view.layoutIfNeeded()
        return controller
    }

    private func collection(_ feed: SnapFeedViewController) -> UICollectionView? {
        feed.view.subviews.compactMap { $0 as? UICollectionView }.first
    }

    /// The premise: nothing lends a ground, nothing changes. Every route that
    /// is not a reveal is byte for byte what it was.
    @Test func anEmptyFeedIsBlackByDefault() throws {
        let feed = feed()
        #expect(feed.view.backgroundColor == .black)
        #expect(try #require(collection(feed)).backgroundColor == .black)
    }

    /// The user's frame 0: a feed with no pages wears what was tapped, on BOTH
    /// floors — they used to disagree, the pager following the format and the
    /// root view holding a literal black.
    @Test func aRevealLendsItsGroundToAFeedWithNoPages() throws {
        let feed = feed()
        feed.setEmptyGround(.secondarySystemBackground)

        #expect(feed.view.backgroundColor == .secondarySystemBackground)
        #expect(try #require(collection(feed)).backgroundColor == .secondarySystemBackground)
    }

    /// ⚠️ THE CENTRAL ONE. The tint is lent and handed back while the window is
    /// still opening; the floors must not fall to black when it is.
    @Test func theLentGroundSurvivesTheTransitionHandingItBack() throws {
        let feed = feed()
        feed.setEmptyGround(.secondarySystemBackground)

        feed.setRevealGroundTint(.secondarySystemBackground)
        feed.setRevealGroundTint(nil)

        #expect(feed.view.backgroundColor == .secondarySystemBackground)
        #expect(try #require(collection(feed)).backgroundColor == .secondarySystemBackground)
    }

    /// The inverse flash: a light window resolving to a MEDIA page must take
    /// the ground back at the first render, without waiting for a settle.
    @Test func aMediaPageTakesTheGroundBackFromTheLoan() throws {
        let feed = feed()
        feed.setEmptyGround(.secondarySystemBackground)

        feed.seedProjection([model("a", media: URL(string: "https://example.test/a.jpg"))])

        #expect(feed.view.backgroundColor == .black)
        #expect(try #require(collection(feed)).backgroundColor == .black)
    }

    /// A text page's ground as the reader paints it (#2901): the page's
    /// `systemBackground` at a content page's level, elevated in the dark.
    private func isTextPageGround(_ color: UIColor?) -> Bool {
        guard let color else { return false }
        let light = UITraitCollection(userInterfaceStyle: .light)
        let dark = UITraitCollection(userInterfaceStyle: .dark)
        let elevated = dark.modifyingTraits { $0.userInterfaceLevel = .elevated }
        return color.resolvedColor(with: light) == UIColor.systemBackground.resolvedColor(with: light)
            && color.resolvedColor(with: dark) == UIColor.systemBackground.resolvedColor(with: elevated)
    }

    /// …and a TEXT page keeps a light one, so the arrival is a tone change
    /// rather than a black frame.
    @Test func aTextPageKeepsALightGroundAcrossTheHandover() throws {
        let feed = feed()
        feed.setEmptyGround(.secondarySystemBackground)

        feed.seedProjection([model("a", media: nil)])

        #expect(isTextPageGround(feed.view.backgroundColor))
        #expect(isTextPageGround(try #require(collection(feed)).backgroundColor))
    }

    /// ⚠️ ONE DECISION, TWO CONSUMERS. The geometry's fill and the screen's
    /// pre-data ground are the same answer, so they are written in one place —
    /// the drift `TextRevealInstaller` exists to prevent.
    @Test func theInstallerLendsExactlyTheFillItPutsInTheGeometry() {
        let marker = TextRevealInstaller.sourceFill(
            for: TextRevealOrigin(
                rowFrame: { _ in nil }, captionEnd: nil, fill: .secondarySystemBackground
            )
        )
        #expect(marker == .secondarySystemBackground)
        // A row says nothing, and takes the card's own fill — resolved on
        // `TextRevealOrigin.init`, so that by the time the installer sees it
        // there is no absence left to interpret.
        let row = TextRevealInstaller.sourceFill(
            for: TextRevealOrigin(rowFrame: { _ in nil }, captionEnd: nil)
        )
        #expect(row == PostGridListRowCell.cardFillColor)
    }

    /// ⚠️ **AND A SOURCE WITH NO GROUND MUST REACH THE GEOMETRY AS `nil`.**
    ///
    /// This is the regression that cost four shipped fixes. `sourceFill(for:)`
    /// was `origin.fill ?? PostGridListRowCell.cardFillColor`, and that
    /// fallback is `.secondarySystemBackground` — the SAME COLOUR
    /// `MapPinRevealSource` passes for a disc. So a dressed icon's deliberate
    /// `nil`, which means "this marker is a mark and nothing else", came back
    /// as the exact value it was refusing. `RevealGeometry.sourceFill` was
    /// never nil on the map route, so every rule written on `sourceFill == nil`
    /// — the page-leaves law in both dismiss drivers — was unreachable from the
    /// day it was written, and the grey block it was written to remove stayed
    /// on screen through five recordings.
    ///
    /// Two questions, two functions: what the WINDOW wears may be nothing; what
    /// a bare pre-data SCREEN wears may not.
    @Test func aSourceWithNoGroundKeepsItsAbsenceAllTheWayToTheGeometry() {
        let dressedIcon = TextRevealOrigin(rowFrame: { _ in nil }, captionEnd: nil, fill: nil)

        #expect(TextRevealInstaller.sourceFill(for: dressedIcon) == nil,
                "a mark on the map has no ground, and the window must be told so")
        #expect(TextRevealInstaller.emptyGround(for: dressedIcon)
            == PostGridListRowCell.cardFillColor,
                "but a screen with no data still has to be some colour")
    }

    // MARK: - The plain push's floor (#2723)

    /// ⚠️ THE FILMED ONE: a map text marker's plain push, cold. The reader was
    /// pushed with no pages on its black floor and slid in as a black page
    /// for ~130 ms. Told it opens on a text page, it wears the text page's
    /// ground on both floors before the push lays it out — and the arrival's
    /// loading page, a whole panel, is drawn on the first quiet turn after
    /// the tap's, never in it (#2855).
    @Test func aColdTextPushSlidesInOnTheTextGroundWithItsLoadingPage() throws {
        let feed = feed()
        var turns: [@MainActor () -> Void] = []
        feed.debugPanelStaging.schedule = { turns.append($0) }
        feed.debugPanelStaging.isQuiet = { true }
        feed.armLoadingPage(for: PostID("a"))

        SnapFeedAssembly.groundColdOpening(feed, opening: .text)

        #expect(isTextPageGround(feed.view.backgroundColor))
        #expect(isTextPageGround(try #require(collection(feed)).backgroundColor))
        #expect(!feed.debugShowsLoadingPage, "the loading page was built in the tap's turn")
        turns.forEach { $0() }
        #expect(feed.debugShowsLoadingPage)
    }

    /// The control: a media opening, and one nobody can describe, keep black
    /// and draw no comment bones. A light floor before a black page would be
    /// the same flash inverted.
    @Test func aColdMediaOrUnknownPushKeepsTheBlackFloor() throws {
        for opening in [SnapFeedOpeningPage.media, nil] {
            let feed = feed()
            feed.armLoadingPage(for: PostID("a"))

            SnapFeedAssembly.groundColdOpening(feed, opening: opening)

            #expect(feed.view.backgroundColor == .black, "\(String(describing: opening))")
            #expect(try #require(collection(feed)).backgroundColor == .black)
            #expect(!feed.debugShowsLoadingPage)
        }
    }

    /// A post the app holds is seeded before the push, and its own page
    /// decides: a caller's hint cannot paint a held photograph's page white.
    @Test func aSeededFeedKeepsItsOwnPagesGround() throws {
        let feed = feed()
        feed.seedProjection([model("a", media: URL(string: "https://example.test/a.jpg"))])

        SnapFeedAssembly.groundColdOpening(feed, opening: .text)

        #expect(feed.view.backgroundColor == .black)
        #expect(try #require(collection(feed)).backgroundColor == .black)
        #expect(!feed.debugShowsLoadingPage)
    }
}

/// A repository that answers nothing, so the screen under test is the only
/// thing deciding what is drawn.
private final class SilentFeed: FeedProviding, @unchecked Sendable {
    func cachedFirstPage() async -> [FeedEntry]? { nil }
    func loadFirstPage() async throws -> FeedPage {
        FeedPage(entries: [], nextPageToken: nil, isCold: false)
    }
    func loadPage(afterToken token: String) async throws -> FeedPage {
        FeedPage(entries: [], nextPageToken: nil, isCold: false)
    }
    func loadPost(_ id: PostID) async throws -> FeedEntry {
        throw FeedError.transport(message: "silent")
    }
}
