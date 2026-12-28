import CoreModels
import Testing
import Transitions
import TransitionsTestKit
import UIKit
@testable import Maps
@testable import MediaPlayback

/// The map's faces through the hero's conformance kit (#3016):
/// `MapPinZoomSource` and `PinCardView`. The pin's card keeps its picture
/// under its live surface at all times, so none of the core's gaps shows on it.
@MainActor
struct HeroConformanceMapsTests {
    /// A face that shows a still, on the map.
    @Test func aStillFace() async {
        let report = await HeroConformance.check(Self.adopter("still face", landingWaits: false) { stage in
            let (canvas, face) = Self.canvas(on: stage)
            return MapPinZoomSource(canvas: canvas, anchor: .marker(face), thumbnail: Self.still)
        })
        #expect(report.violations.isEmpty, "\(report.violations)")
        #expect(report.knownGaps.isEmpty)
    }

    /// The heard face (#2769, #2805): its clip flies live, and the card stays
    /// over it at the close until the face draws the clip again. Only the
    /// closing session keeps this source (#3003).
    @Test func theHeardFace() async {
        let report = await HeroConformance.check(
            Self.adopter("heard face", opensLive: true, landingWaits: true) { stage in
                let (canvas, face) = Self.canvas(on: stage)
                let source = MapPinZoomSource(
                    canvas: canvas, anchor: .marker(face), thumbnail: Self.still,
                    liveView: stage.departingSurface ?? Self.surface().view
                )
                source.liveFaceDraws = { [weak stage] in stage?.landingIsShown ?? false }
                return source
            }
        )
        #expect(report.violations.isEmpty, "\(report.violations)")
        #expect(report.knownGaps.isEmpty)
    }

    /// A person's face in the row over the map (#2934).
    @Test func aRowFace() async {
        let report = await HeroConformance.check(Self.adopter("row face", landingWaits: false) { stage in
            let (canvas, _) = Self.canvas(on: stage)
            let person = ProfileID("ada")
            let row = MapFilterBarView()
            row.frame = CGRect(x: 0, y: 300, width: 402, height: MapFilterBarView.barHeight)
            row.setContent(MapRowContent(entries: [.person(MapRowContent.Person(
                favorite: MapFavorite(profileID: person, title: "Ada", handle: "ada"),
                isFriend: false, isFavorite: false, hasUnseen: false
            ))]))
            stage.presenter.view.addSubview(row)
            row.layoutIfNeeded()
            return MapPinZoomSource(canvas: canvas, row: row, anchor: .rowFace(person), thumbnail: Self.still)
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
        _ name: String, opensLive: Bool = false, landingWaits: Bool,
        makeSource: @escaping @MainActor (HeroStage) -> MapPinZoomSource
    ) -> HeroAdopterFixture {
        HeroAdopterFixture(
            name: name, picture: picture, makeSurface: surface, opensLive: opensLive, landingWaits: landingWaits,
            makeSource: makeSource
        )
    }

    /// A surface handed a frame its layer has not drawn.
    private static func surface() -> HeroTestSurface {
        let view = VideoRenderView()
        view.paintsOpaqueGround = false
        view.drawnFirstFrameOverride = false
        view.frameDidEnqueue()
        return HeroTestSurface(view: view) { view.drawnFirstFrameOverride = $0 }
    }

    /// A map on the presenting screen, with one face in the middle of it.
    private static func canvas(on stage: HeroStage) -> (FakeMapCanvas, MapAnnotation) {
        let canvas = FakeMapCanvas()
        canvas.view.isUserInteractionEnabled = false
        stage.presenter.view.addSubview(canvas.view)
        // The map screen owns its canvas; the source only looks at it.
        stage.ownedByScreen.append(canvas)
        let face = MapAnnotation(pin: MapPin(
            postID: PostID("p"), latitude: 0, longitude: 0, thumbnailURL: nil, kind: .video
        ))
        let point = MapPoint(face.coordinate)
        canvas.visibleRect = MapRect(x: point.x - 390, y: point.y - 844, width: 780, height: 1_688)
        canvas.addMarkers([face])
        return (canvas, face)
    }
}
