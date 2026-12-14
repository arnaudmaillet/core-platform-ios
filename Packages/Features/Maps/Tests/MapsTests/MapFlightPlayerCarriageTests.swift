import CoreModels
import Foundation
import Testing
@testable import Maps

/// What a marker's flight card is carrying, which is the fact the arriving page
/// reads to decide whether to hold its own playback back.
///
/// ⚠️ THE ANSWER IS ABOUT A PLAYER, NOT ABOUT MEDIA. A video pin wearing a
/// baked sprite sheet is animating and is not playing: the sheet is a bundled
/// picture with no `AVPlayer` behind it, so the page it opens can start
/// decoding at take-off instead of at the landing. Deferring there bought a
/// beat of poster-then-black against a collision that cannot happen — the
/// defect this rule exists to end.
///
/// No marker flies a player since the grown featured preview went (#2688):
/// the touch-down warm only starts the page's video sooner, and the page
/// joins it at the landing.
@MainActor
struct MapFlightPlayerCarriageTests {
    @Test("A marker flies its still or its sheet, and neither is anybody's player")
    func aMarkerCarriesNoPlayer() {
        let pin = MapPin(postID: PostID("p"), latitude: 0, longitude: 0, thumbnailURL: nil, kind: .video)
        let source = MapPinZoomSource(canvas: FakeMapCanvas(), anchor: .marker(MapAnnotation(pin: pin)), thumbnail: nil)
        #expect(source.zoomFlightCarriesLivePlayer == false)
    }
}
