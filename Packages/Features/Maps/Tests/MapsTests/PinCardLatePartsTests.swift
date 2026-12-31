import CoreModels
import MediaCore
import MediaCoreFixtures
import Testing
import UIKit
@testable import Maps

/// A marker's card builds what its post wears, and no more (#3238).
@MainActor
struct PinCardLatePartsTests {
    private func marker(_ kind: MapPin.Kind) -> MapMarkerView {
        let view = MapMarkerView()
        view.configure(
            with: MapPin(postID: PostID("p"), latitude: 0, longitude: 0, thumbnailURL: nil, kind: kind),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher())
        )
        return view
    }

    @Test(arguments: [MapPin.Kind.photo, .video])
    func aMediaMarkerBuildsNeitherAVideoViewNorATextFace(_ kind: MapPin.Kind) {
        let card = marker(kind).card
        #expect(card.builtVideoView == nil && card.builtTextFace == nil)
        // Asking what it carries builds nothing.
        #expect(card.zoomLiveMediaSurface == nil && card.zoomLiveMediaNativeSize == nil && card.zoomLiveMediaIsDrawing)
        card.setBlend(0.4)
        card.setBlend(1)
        #expect(card.builtVideoView == nil && card.builtTextFace == nil)
    }

    @Test func aTextMarkerBuildsItsFaceAlone() {
        let card = marker(.text).card
        #expect(card.builtVideoView == nil)
        #expect(card.builtTextFace?.isHidden == false)
    }

    /// A flight reserves its surface before its first frame: there, full-bleed,
    /// between the departure's still and the faces, and at the blend's alpha.
    @Test func aFlightsVideoViewStandsInItsPlaceMidBlend() throws {
        let card = PinCardView(frame: CGRect(x: 0, y: 0, width: 56, height: 56))
        card.setFace(.media)
        card.setDeparturePicture(UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).image { _ in })
        card.setBlend(0.25)
        card.bounds.size = CGSize(width: 200, height: 300)
        card.layoutIfNeeded()
        let video = try #require(card.zoomReservedLiveMediaSurface)
        #expect(video.isHidden && video.frame == card.contentView.bounds)
        #expect(video.layer.anchorPoint == .zero)
        #expect(abs(video.alpha - card.departureCoverView.alpha) < 0.001 && video.alpha < 0.9)
        let order = card.contentView.subviews
        let place = try #require(order.firstIndex(of: video))
        #expect(order.firstIndex(of: card.departureCoverView) == place - 1)
        let donated = try #require(order.firstIndex(of: card.donatedMediaHost))
        #expect(donated > place)
    }

    /// A media marker's post becomes a text one (an edit): the face joins under
    /// the icon's, over every picture.
    @Test func aTextFaceBuiltLaterStandsOverThePictures() throws {
        let card = marker(.photo).card
        card.setFace(.text)
        let face = try #require(card.builtTextFace)
        let order = card.contentView.subviews
        let icon = try #require(order.firstIndex(of: card.iconFaceView))
        #expect(!face.isHidden && order.firstIndex(of: face) == icon - 1)
    }
}
