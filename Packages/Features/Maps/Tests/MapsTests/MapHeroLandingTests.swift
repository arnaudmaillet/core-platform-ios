import CoreModels
import Testing
import Transitions
@testable import Maps

/// How a reader's close lands on the map (#3006, the owner 2026-12-17: a
/// small bounce on the way back, "on for the map's annotations"): a face on
/// the map asks the one hero for its bounce; a row face settles. Read
/// through the existential, as the transition reads it.
@MainActor
struct MapHeroLandingTests {
    private let pin = MapPin(postID: PostID("p"), latitude: 0, longitude: 0, thumbnailURL: nil, kind: .photo)

    @Test func aCloseOntoAFaceOnTheMapBounces() {
        let source: any ZoomTransitionSource = MapPinZoomSource(
            canvas: FakeMapCanvas(), anchor: .marker(MapAnnotation(pin: pin)), thumbnail: nil
        )
        #expect(source.zoomLanding == .bounces)
    }

    @Test func aCloseOntoARowFaceSettles() {
        let source: any ZoomTransitionSource = MapPinZoomSource(
            canvas: FakeMapCanvas(), anchor: .rowFace(ProfileID("lea")), thumbnail: nil
        )
        #expect(source.zoomLanding == .settles)
    }

    /// The stories (#2934): a reader opened from a face but closing onto the
    /// row face of the person in front answers for where it LANDS, once the
    /// close has staged.
    @Test func aCloseAnswersForWhereItLands() {
        let source = MapPinZoomSource(
            canvas: FakeMapCanvas(), anchor: .marker(MapAnnotation(pin: pin)), thumbnail: nil,
            landing: { .rowFace(ProfileID("tom")) }
        )
        #expect(source.zoomLanding == .bounces)
        source.zoomSourceWillStageDismissal()
        #expect(source.zoomLanding == .settles)
    }
}
