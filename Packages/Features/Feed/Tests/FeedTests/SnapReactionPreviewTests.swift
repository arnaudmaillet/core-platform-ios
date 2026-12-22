import CoreModels
import DesignSystem
import EmoteKit
import Foundation
import MediaCore
import MediaCoreFixtures
import MediaPlayback
import PostGrid
import Testing
import TestSupport
import UIKit
@testable import Feed

/// The copy the reaction rail lifts (#3086), made from the page and kept the
/// page's (the owner: « vérifier qu'elle soit bien synchronisée à 100 % »):
/// a clip's copy is a second surface on the page's OWN player — one player,
/// never two; a carousel's, the page on show; a text page's, its card. It
/// lifts from exactly where the page shows the picture and lands back there.
@MainActor
@Suite(.serialized)
struct SnapReactionPreviewTests {
    private struct StubSource: VideoSource {
        func playableURL(for url: URL) async throws -> URL {
            FileManager.default.temporaryDirectory.appendingPathComponent("stub.mp4")
        }
    }

    /// What the rail asks of its screen: nothing the preview needs.
    private final class Screen: UIViewController, SnapReactionRailHost {
        lazy var pagerScrollLock = SnapPagerScrollLock { nil }
        func react(_ text: String, to id: PostID) {}
        func likeState(for id: PostID) -> SnapReactionRail.LikeState { .init(count: 3, liked: false) }
    }

    /// The same rect, within a hair (a conversion through the window).
    private static func same(_ one: CGRect?, _ other: CGRect?) -> Bool {
        guard let one, let other else { return one == nil && other == nil }
        return abs(one.minX - other.minX) < 0.01 && abs(one.minY - other.minY) < 0.01
            && abs(one.width - other.width) < 0.01 && abs(one.height - other.height) < 0.01
    }

    private func hosting(_ body: (UIWindow) async throws -> Void) async rethrows {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 440, height: 956))
        window.isHidden = false
        defer {
            window.rootViewController = nil
            window.subviews.forEach { $0.removeFromSuperview() }
            window.isHidden = true
        }
        try await body(window)
    }

    /// A media page's card over the whole of `page`, drawing a 9:16 clip.
    private func clipCard(in page: UIView) -> SnapMediaCardView {
        let card = SnapMediaCardView()
        card.frame = page.bounds
        page.addSubview(card)
        card.configure(kind: .video)
        card.setDeclaredAspect(CGSize(width: 1080, height: 1920))
        card.layoutIfNeeded()
        return card
    }

    // MARK: - In step with the page

    /// A clip's copy is a second surface on the page's own player: the same
    /// player (one playback, two pictures — no player of its own, no loan),
    /// so a pause on the page is the copy's too; given back, it lets go of
    /// the player and the page plays on.
    @Test func aClipsCopyIsASecondSurfaceOnThePagesOwnPlayer() async throws {
        try await hosting { window in
            let pool = VideoPlaybackController(source: StubSource(), poolSize: 4)
            let card = clipCard(in: window)
            let url = try #require(URL(string: "mock://video/preview-clip"))
            await pool.play(url, in: card.renderView, scope: "p")
            try #require(pool.hasPlayer(in: card.renderView), "guard: the page plays")
            let players = pool.activePlayerCount
            let preview = try #require(SnapReactionPreview.media(of: card, surface: card.renderView, pool: pool))
            let mirror = try #require(preview.mirror, "the clip's copy is not a playback surface")
            #expect(preview.content.view === mirror)
            #expect(pool.sharesPlayback(mirror, with: card.renderView), "the copy is not on the page's player")
            #expect(!pool.hasPlayer(in: mirror), "the copy took a player of its own")
            #expect(pool.activePlayerCount == players, "a second player was made")
            #expect(pool.setPaused(true, in: card.renderView))
            #expect(pool.sharesPlayback(mirror, with: card.renderView), "the pause parted the copy from the page")
            preview.release()
            #expect(!pool.sharesPlayback(mirror, with: card.renderView), "the copy kept the page's player")
            #expect(pool.hasPlayer(in: card.renderView), "giving the copy back stopped the page")
        }
    }

    /// A carousel's copy is the page on show — its own picture, not the
    /// first page's — and a page with nothing to play has a still copy.
    @Test func aCarouselsCopyIsThePageOnShow() async throws {
        try await hosting { window in
            let card = SnapMediaCardView()
            card.frame = window.bounds
            window.addSubview(card)
            card.configure(kind: .image)
            let pages = (0..<3).map { index in
                GalleryPost.MediaPage(
                    thumbnailURL: URL(string: "mock://photo/preview-page-\(index)?w=40&h=50"), aspectRatio: 0.8
                )
            }
            card.showCollection(pages, imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()))
            card.layoutIfNeeded()
            #expect(await settle { card.currentPageCover != nil }, "guard: the first page's picture")
            let first = try #require(card.currentPageCover)
            card.setPage(1, animated: false)
            card.layoutIfNeeded()
            #expect(await settle { card.currentPage == 1 && card.currentPageCover.map { $0 !== first } == true })
            let preview = try #require(SnapReactionPreview.media(of: card, surface: nil, pool: nil))
            let copy = try #require(preview.content.view as? UIImageView, "the page's copy is not its picture")
            #expect(preview.mirror == nil)
            #expect(copy.image === card.currentPageCover, "the copy is not the page on show")
            #expect(copy.image !== first, "the copy is the first page's")
        }
    }

    /// Where the page shows the picture: a filling clip is seen through the
    /// whole page and runs past it on two sides; a fitted picture is seen
    /// whole, centred.
    @Test func theCopyStartsWhereThePageShowsThePicture() async throws {
        let page = CGRect(x: 0, y: 0, width: 440, height: 956)
        let fill = SnapReactionPreview.pictureFrames(aspect: CGSize(width: 9, height: 16), framing: .fill, in: page)
        #expect(fill.visible == page)
        #expect(abs(fill.whole.height - 956) < 0.001 && abs(fill.whole.width - 956 * 9 / 16) < 0.001)
        #expect(abs(fill.whole.midX - page.midX) < 0.001)
        let fit = SnapReactionPreview.pictureFrames(aspect: CGSize(width: 16, height: 9), framing: .fitBlack, in: page)
        #expect(fit.visible == fit.whole && fit.whole.width == 440 && abs(fit.whole.midY - page.midY) < 0.001)
        try await hosting { window in
            let card = clipCard(in: window)
            card.renderView.setPoster(UIImage.solid(.red, size: CGSize(width: 9, height: 16)))
            let preview = try #require(SnapReactionPreview.media(of: card, surface: nil, pool: nil))
            #expect(preview.content.visibleFrame == window.bounds, "not the page's window on the clip")
            #expect(preview.content.pictureFrame.height == 956 && preview.content.pictureFrame.width > 440)
            #expect(preview.content.cornerRadius == 0 && preview.content.restCornerRadius == Surface.mediaCornerRadius)
        }
    }

    /// The open and the close fly between exactly the page's picture and
    /// the preview's rest: the lift starts on it, the way home ends on it.
    @Test func theFlightBothWaysEndsOnThePagesPicture() async throws {
        try await hosting { window in
            let screen = Screen()
            window.rootViewController = screen
            let pool = VideoPlaybackController(source: StubSource(), poolSize: 4)
            let card = clipCard(in: screen.view)
            let url = try #require(URL(string: "mock://video/preview-flight"))
            await pool.play(url, in: card.renderView, scope: "p")
            let preview = try #require(SnapReactionPreview.media(of: card, surface: card.renderView, pool: pool))
            let rail = SnapReactionRail(
                host: screen, source: SimulatedPostReactions(catalog: .shared, recents: .shared) { _, _ in 0 },
                engine: .shared, recents: .shared
            )
            rail.reducesMotion = { false }
            rail.open(for: PostID("p"), from: card, preview: preview) {}
            let overlay = try #require(rail.debugOverlay)
            let lift = try #require(overlay.debugPreviewPoses.first)
            #expect(Self.same(lift.visible, card.convert(card.bounds, to: nil)), "the lift did not start on the media")
            #expect(Self.same(lift.whole, preview.content.pictureFrame) && lift.corner == 0)
            let rest = try #require(overlay.debugPreviewRest)
            #expect(abs(rest.midX - window.bounds.midX) < 0.001 && rest.maxY < overlay.rail.frame.minY)
            #expect(abs(rest.width / rest.height - 9.0 / 16) < 0.001, "the preview is not the clip's shape")
            rail.close()
            #expect(await settle { !rail.isOpen && rail.preview == nil }, "the copy was not given back")
            let home = try #require(overlay.debugPreviewPoses.last)
            #expect(Self.same(home.visible, lift.visible) && Self.same(home.whole, lift.whole) && home.corner == 0)
            #expect(!pool.sharesPlayback(try #require(preview.mirror), with: card.renderView))
        }
    }

    // MARK: - The text page

    /// The text page's card lifts whole, on the page's ground, never larger
    /// than the page shows it, with the media's corner (the owner,
    /// 2026-12-22: every preview has the same corners); its like moving draws
    /// its copy again.
    @Test func theTextPagesCardLiftsWholeOnThePagesGround() async throws {
        try await hosting { window in
            let page = UIView(frame: window.bounds)
            page.backgroundColor = .systemBackground
            window.addSubview(page)
            let card = UILabel(frame: CGRect(x: 16, y: 300, width: 408, height: 140))
            card.text = "words"
            page.addSubview(card)
            let preview = try #require(SnapReactionPreview.card(card))
            #expect(preview.content.visibleFrame == card.convert(card.bounds, to: nil))
            #expect(preview.content.pictureFrame == preview.content.visibleFrame)
            #expect(!preview.content.growsPastPage, "the card's type may grow")
            #expect(preview.content.restCornerRadius == Surface.mediaCornerRadius)
            #expect(preview.content.restCornerRadius == SnapReactionPreview.cornerRadius)
            let copy = try #require(preview.content.view as? UIImageView)
            let still = copy.image
            card.text = "words, liked"
            preview.refresh()
            #expect(copy.image !== still, "the copy kept the old card")
        }
    }
}

private extension UIImage {
    static func solid(_ colour: UIColor, size: CGSize) -> UIImage {
        UIGraphicsImageRenderer(size: size).image { context in
            colour.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
    }
}
