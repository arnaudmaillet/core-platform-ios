import CoreModels
import CoreNavigation
import CoreStorage
import FeedInterface
import Foundation
import MediaCore
import PostGrid
import Testing
import Transitions
import UIKit
@testable import Feed
@testable import PostSurfaces

/// How the Following shelf's cards CLOSE (2026-09-29, after #312).
///
/// Three reported defects, each pinned here at the seam that decides it:
///
/// 1. **Media card → text page → no grab, a chevron whose hero failed.** The
///    feed is a pager; once it is on words there is nothing to fly, and the
///    only driver that closes a card (`RowCardCloseLanding`) is armed only for
///    an origin that carries a window. The rows carried one for text posts
///    only. Every origin now carries it (`RowOrigins`).
/// 2. **The window came home beside the item.** A close measured the item
///    while the list's inset was drifting under the pop and while a press was
///    still scaling it. The close now pins the list and brings the item into
///    its row first, and the rect is the item AT REST.
/// 3. **A play glyph in the transition window** — see
///    `aFlightCardDrawsNoPlayGlyph`.
@MainActor
struct ShelfCloseTests {
    // MARK: - 1. Every card flies (#2988)

    /// A card of ANY kind flies through the hero: a picture its picture, a
    /// text card its own twin — and a feed paged onto the other kind closes
    /// through the same hero (#2987).
    @Test(arguments: [GalleryPost.Kind.photo, .video, .text])
    func everyCardFlies(kind: GalleryPost.Kind) throws {
        let tapped = Self.post("c-\(kind)", kind: kind)
        let fixture = Fixture(cards: [tapped, Self.post("after", kind: .text)])
        let origin = PostShelfOrigins.card(
            tapped, stream: fixture.lead.shelf.cards, shelf: fixture.lead.shelf,
            page: fixture.page, host: fixture.host.view
        )
        #expect(origin.hasHero, "a \(kind) card does not fly")
        #expect((origin.words != nil) == (kind == .text), "only a text card flies its twin")
    }

    /// A text card's twin is the card's own component at the card's size,
    /// laid out apart from the page's words (#2988).
    @Test func aTextCardFliesTheCardsTwin() throws {
        let tapped = Self.post("t", kind: .text)
        let fixture = Fixture(cards: [tapped])
        let origin = PostShelfOrigins.card(
            tapped, stream: [tapped], shelf: fixture.lead.shelf, page: fixture.page, host: fixture.host.view
        )
        let card = try #require(origin.frame(fixture.host.view))
        let twin = try #require(origin.words?(nil) as? ZoomTwinContent)
        #expect(twin.zoomContentRelation == .differentLayout)
        #expect(twin.twin is PostGridListRowCell, "the twin is not the card's component")
        #expect(abs(twin.twin.bounds.width - card.width) < 0.5 && abs(twin.twin.bounds.height - card.height) < 0.5)
    }

    // MARK: - 2. The close measures the item where it rests

    /// The close pins the list's inset before it reads a rect, and hands it
    /// back when it is over.
    @Test func theClosePinsTheListAndHandsItBack() throws {
        let tapped = Self.post("m", kind: .photo)
        let fixture = Fixture(cards: [tapped])
        let origin = PostShelfOrigins.card(
            tapped, stream: [tapped], shelf: fixture.lead.shelf, page: fixture.page, host: fixture.host.view
        )
        #expect(!fixture.isFrozen, "precondition")

        origin.willStageDismissal()
        #expect(fixture.isFrozen, "the flight measured an unpinned list")
        origin.setConcealed(false)
        #expect(!fixture.isFrozen, "the flight's landing kept the list pinned")
    }

    /// A row scrolled under the open post is brought back before the close
    /// measures, so the card lands on a card in view rather than off the edge.
    @Test func aCardScrolledAwayIsBroughtBackBeforeTheCloseMeasures() throws {
        let cards = (0..<8).map { Self.post("c\($0)", kind: .photo) }
        let fixture = Fixture(cards: cards)
        let row = try #require(fixture.cardsRow)
        let origin = PostShelfOrigins.card(
            cards[0], stream: cards, shelf: fixture.lead.shelf, page: fixture.page, host: fixture.host.view
        )
        row.contentOffset.x = row.contentSize.width - row.bounds.width
        fixture.window.layoutIfNeeded()
        #expect(origin.frame(fixture.host.view) == nil, "precondition: the card scrolled away")

        origin.willStageDismissal()

        let landed = try #require(origin.frame(fixture.host.view))
        let lead = fixture.lead.stack.convert(fixture.lead.stack.bounds, to: fixture.host.view)
        #expect(lead.minX <= landed.minX && landed.maxX <= lead.maxX, "\(landed) is not wholly in view")
    }

    /// ⚠️ A PRESS SCALES THE ITEM; THE LANDING IS WHERE IT RESTS. A card whose
    /// cell (or content) wears a transform reports the rect it has at identity.
    @Test func aCardsLandingIgnoresATransformOnIt() throws {
        let tapped = Self.post("m", kind: .photo)
        let fixture = Fixture(cards: [tapped])
        let resting = try #require(fixture.lead.shelf.cardFrame(for: tapped.id, in: fixture.host.view))
        let cell = try #require(fixture.cardsRow?.visibleCells.first)

        cell.transform = CGAffineTransform(scaleX: 0.95, y: 0.95)
        cell.contentView.transform = CGAffineTransform(scaleX: 0.9, y: 0.9)

        #expect(fixture.lead.shelf.cardFrame(for: tapped.id, in: fixture.host.view) == resting)
        #expect(cell.convert(cell.bounds, to: fixture.host.view) != resting, "precondition: UIKit's own answer moves")
    }

    /// The arithmetic on its own: transforms below the ancestor are left out,
    /// a scroll view's offset (a bounds origin, not a transform) is honoured.
    @Test func theRestingFrameLeavesOutTransformsAndKeepsScrolling() {
        let root = UIView(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
        let row = UIScrollView(frame: CGRect(x: 0, y: 100, width: 400, height: 200))
        row.contentSize = CGSize(width: 1000, height: 200)
        row.contentOffset = CGPoint(x: 50, y: 0)
        root.addSubview(row)
        let cell = UIView(frame: CGRect(x: 60, y: 10, width: 100, height: 150))
        row.addSubview(cell)
        let content = UIView(frame: cell.bounds)
        cell.addSubview(content)
        let disc = UIView(frame: CGRect(x: 10, y: 10, width: 64, height: 64))
        content.addSubview(disc)
        content.transform = CGAffineTransform(scaleX: 0.9, y: 0.9)
        disc.transform = CGAffineTransform(scaleX: 0.8, y: 0.8)

        let resting = RowGeometry.restingFrame(of: disc, below: row, in: root)

        // disc (10,10) in content → cell (10,10) → row content (70,20) → root:
        // minus the row's offset, plus its origin.
        #expect(resting == CGRect(x: 20, y: 120, width: 64, height: 64))
        #expect(disc.convert(disc.bounds, to: root) != resting, "precondition: UIKit's answer is scaled")
    }

    /// And the flight hands the origin its staging FIRST — before the rect the
    /// close flies to is read.
    @Test func theFlightStagesItsOriginBeforeItMeasures() {
        var events: [String] = []
        let origin = SnapFeedHeroOrigin(
            post: Self.post("m", kind: .photo),
            cover: nil,
            style: .listMedia,
            frame: { _ in events.append("frame"); return CGRect(x: 1, y: 2, width: 3, height: 4) },
            isOnScreen: { true },
            setConcealed: { _ in },
            willStageDismissal: { events.append("stage") }
        )
        let source = ExternalHeroZoomSource(origin: origin)

        source.zoomSourceWillStageDismissal()
        _ = source.zoomHeroFrame(in: UIView())

        #expect(events == ["stage", "frame"])
    }

    // MARK: - 3. No play glyph in any transition window

    /// ⚠️ THE CARD IS THE TILE'S TWIN, and the tile draws no play glyph — so
    /// neither does the card, at either end of a flight, for any post. The
    /// brick's one count (reach, trailing foot) is all its furniture.
    @Test(arguments: [GalleryPost.Kind.video, .photo])
    func aFlightCardDrawsNoPlayGlyph(kind: GalleryPost.Kind) throws {
        for style in [PostGridFlightCard.Style.tile, .listMedia] {
            let card = PostGridFlightCard(post: Self.post("p", kind: kind), cover: nil, style: style)
            card.frame = CGRect(x: 0, y: 0, width: 130, height: 130)
            card.layoutIfNeeded()
            let chrome = try #require(card.zoomRestingChrome)

            #expect(!Self.drawsPlayGlyph(card), "\(style) \(kind) flies a play glyph")
            // A brick's count, over the brick's gradient (#1509); nothing on a row.
            #expect(chrome.subviews.count == (style == .tile ? 2 : 0))
            if style == .tile {
                #expect(chrome.subviews.contains { $0 is PostTileCountGradientView }, "the twin lost the brick's gradient")
                let count = try #require(chrome.subviews.first { $0 is PostMetricLabel })
                #expect(abs(count.frame.maxX - (130 - 8)) < 0.5, "the count sits where the tile's does")
            }
        }
    }

    // MARK: - Fixtures

    private static func post(_ id: String, kind: GalleryPost.Kind) -> GalleryPost {
        GalleryPost(
            id: PostID(id), kind: kind, isRepost: false,
            thumbnailURL: kind == .text ? nil : URL(string: "https://example.com/\(id).jpg"),
            caption: "caption \(id)", publishedAtMS: 1,
            authorID: ProfileID("bo"), authorName: "Bo", authorHandle: "bo"
        )
    }

    /// ⚠️ BY THE SYMBOL'S NAME, `system: play…`. A bare "play" also matches
    /// every symbol's trait dump ("DisplayScale"), which failed this for the
    /// count's glyph — and a probe that fires on any symbol proves nothing.
    private static func drawsPlayGlyph(_ view: UIView) -> Bool {
        if let image = (view as? UIImageView)?.image, !view.isHidden,
           image.isSymbolImage, String(describing: image).contains("system: play") {
            return true
        }
        return view.subviews.contains(where: drawsPlayGlyph)
    }

    /// The probe itself can see a play glyph — or its silence means nothing.
    @Test func thePlayGlyphProbeSeesAPlayGlyph() {
        let host = UIView()
        host.addSubview(UIImageView(image: UIImage(systemName: "heart.fill")))
        #expect(!Self.drawsPlayGlyph(host), "the probe fires on any symbol")
        host.addSubview(UIImageView(image: UIImage(systemName: "play.fill")))
        #expect(Self.drawsPlayGlyph(host), "the probe cannot see the glyph it is for")
    }

    private struct SilentFetcher: ImageFetching {
        func fetchImageData(for url: URL) async throws -> Data { Data() }
    }

    /// The rows in a real window, laid out, over the list page they lead.
    @MainActor
    private final class Fixture {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let host = UIViewController()
        let lead: ShelfLeadFixture
        let page: PostGridPageView

        init(cards: [GalleryPost] = []) {
            let pipeline = ImagePipeline(fetcher: SilentFetcher())
            lead = ShelfLeadFixture(pipeline: pipeline, videoPlayback: nil)
            page = PostGridPageView(imagePipeline: pipeline, style: .discover, videoPlayback: nil,
            bookmarks: PostBookmarkStore(scope: StorageScope()),
            withheldPosts: UnavailablePosts(viewerEvents: ViewerEvents()))
            // Rendered before it has a window, so the rows apply unanimated.
            lead.render(following: cards)
            window.rootViewController = host
            window.isHidden = false
            page.frame = host.view.bounds
            host.view.addSubview(page)
            lead.stack.frame = CGRect(x: 0, y: 120, width: 402, height: lead.stack.preferredHeight(forWidth: 402))
            host.view.addSubview(lead.stack)
            window.layoutIfNeeded()
            lead.stack.layoutIfNeeded()
            for row in lead.stack.subviews.compactMap({ $0 as? UICollectionView }) { row.layoutIfNeeded() }
        }

        /// Following's media row.
        var cardsRow: UICollectionView? { lead.shelf.mediaView }

        var isFrozen: Bool { page.debugInsetState.contains("frozen=Y") }
    }
}
