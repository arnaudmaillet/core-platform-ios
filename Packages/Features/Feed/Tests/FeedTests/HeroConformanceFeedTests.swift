import CoreModels
import PostGrid
import Testing
import Transitions
import TransitionsTestKit
import UIKit
@testable import MediaPlayback
@testable import PostSurfaces

/// Every shape of `SnapFeedHeroOrigin` through the hero's conformance kit
/// (#3016): `ExternalHeroZoomSource` and `PostGridFlightCard`, the pair behind
/// each grid, list, shelf, sound sheet, wallet and conversation. PostSurfaces
/// has no test target of its own, so they run here.
@MainActor
struct HeroConformanceFeedTests {
    /// A tile that plays, opened and closed on its own post. The card is clear
    /// under a surface that had a frame, so it meets the core's three gaps.
    @Test func aPlayingTile() async {
        let report = await HeroConformance.check(
            Self.adopter("playing tile", opensLive: true, landingWaits: true) { stage in
                Self.origin(stage, style: .tile, donates: true, landingWaits: true)
            }
        )
        #expect(report.violations.isEmpty, "\(report.violations)")
        #expect(report.knownGaps == [.stallOnPresent, .stallOnTapBack, .landingBeforeTheGate])
    }

    /// A list row's media, words on the card at the close, its own corner.
    @Test func aRowsMedia() async {
        let report = await HeroConformance.check(
            Self.adopter("row", opensLive: true, landingWaits: true) { stage in
                Self.origin(stage, style: .listMedia, donates: true, landingWaits: true, cornerRadius: 14)
            }
        )
        #expect(report.violations.isEmpty, "\(report.violations)")
        #expect(report.knownGaps == [.stallOnPresent, .stallOnTapBack, .landingBeforeTheGate])
    }

    /// Closed from ANOTHER post: the page's still is the card's far end, so
    /// its ground is opaque on the way home and the tap back has no gap.
    @Test func aTileClosedFromAnotherPost() async {
        let report = await HeroConformance.check(HeroAdopterFixture(
            name: "tile, another post", picture: Self.picture, makeSurface: Self.surface,
            opensLive: true, landingWaits: true
        ) { stage in
            ExternalHeroZoomSource(
                origin: Self.origin(stage, style: .tile, donates: true, landingWaits: true),
                settle: { (id: PostID("another"), cover: Self.still, page: nil) }
            )
        })
        #expect(report.violations.isEmpty, "\(report.violations)")
        #expect(report.knownGaps == [.stallOnPresent, .landingBeforeTheGate])
    }

    /// A shared gallery's tile (#2820): it flies no player out, and the
    /// page's home.
    @Test func aGalleryTileThatFliesNoPlayer() async {
        let report = await HeroConformance.check(
            Self.adopter("gallery tile", opensLive: false, landingWaits: false) { stage in
                Self.origin(stage, style: .listMedia, fliesNoPlayer: true)
            }
        )
        #expect(report.violations.isEmpty, "\(report.violations)")
        #expect(report.knownGaps == [.stallOnTapBack])
    }

    /// A photograph: no live media at either end (a notification's row, the
    /// wallet's stake, a photo tile).
    @Test func aStill() async {
        let report = await HeroConformance.check(HeroAdopterFixture(
            name: "still", picture: Self.picture, landingWaits: false
        ) { stage in
            ExternalHeroZoomSource(origin: Self.origin(stage, style: .tile, kind: .photo))
        })
        #expect(report.violations.isEmpty, "\(report.violations)")
        #expect(report.knownGaps.isEmpty)
    }

    // MARK: - Fixtures

    private static let picture = UIColor(red: 1, green: 0.5, blue: 0, alpha: 1)
    private static let still = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 40)).image { context in
        picture.setFill()
        context.fill(CGRect(x: 0, y: 0, width: 40, height: 40))
    }

    private static func adopter(
        _ name: String, opensLive: Bool, landingWaits: Bool,
        origin: @escaping @MainActor (HeroStage) -> SnapFeedHeroOrigin
    ) -> HeroAdopterFixture {
        HeroAdopterFixture(
            name: name, picture: picture, makeSurface: surface, opensLive: opensLive, landingWaits: landingWaits
        ) { stage in
            ExternalHeroZoomSource(origin: origin(stage))
        }
    }

    /// A surface handed a frame its layer has not drawn, on no ground of its
    /// own, as the flights mint theirs (`makeAttachedSurface`).
    private static func surface() -> HeroTestSurface {
        let view = VideoRenderView()
        view.paintsOpaqueGround = false
        view.drawnFirstFrameOverride = false
        view.frameDidEnqueue()
        return HeroTestSurface(view: view) { view.drawnFirstFrameOverride = $0 }
    }

    private static func origin(
        _ stage: HeroStage, style: SnapFeedHeroStyle, kind: GalleryPost.Kind = .video,
        donates: Bool = false, landingWaits: Bool = false, cornerRadius: CGFloat? = nil, fliesNoPlayer: Bool = false
    ) -> SnapFeedHeroOrigin {
        let isReady: () -> Bool = { [weak stage] in stage?.landingIsShown ?? false }
        return SnapFeedHeroOrigin(
            post: GalleryPost(
                id: PostID("tapped"), kind: kind, isRepost: false, thumbnailURL: nil, caption: "", publishedAtMS: 0
            ),
            cover: still, style: style,
            frame: { [place = stage.place] _ in place }, isOnScreen: { true }, setConcealed: { _ in },
            donateLiveMedia: donates ? { [weak stage] in stage?.departingSurface } : nil,
            cornerRadius: cornerRadius,
            adoptLandingLiveMedia: landingWaits ? { _ in } : nil,
            landingMediaIsReady: landingWaits ? isReady : nil,
            returnLandingIsReady: landingWaits ? isReady : nil,
            fliesNoPlayer: fliesNoPlayer
        )
    }
}
