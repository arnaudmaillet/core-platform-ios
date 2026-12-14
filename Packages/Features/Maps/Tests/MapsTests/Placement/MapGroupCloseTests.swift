import CoreModels
import Testing
import UIKit
@testable import Maps

/// A tapped face opens its post, then the posts it hides (#2794). Swiped to
/// one of those, the viewer closes: the card leaves as the post they are on
/// and lands on the face that was tapped — the hidden post has no face of its
/// own to land on.
@MainActor
struct MapGroupCloseTests {
    private static func pin(_ id: String, _ latitude: Double, _ longitude: Double) -> MapAnnotation {
        MapAnnotation(pin: MapPin(
            postID: PostID(id), latitude: latitude, longitude: longitude, thumbnailURL: nil, kind: .photo
        ))
    }

    @Test func theCloseAfterSwipingToAGroupMemberReturnsToTheTappedFace() throws {
        let tapped = Self.pin("tapped", 48.8566, 2.3522)
        let hidden = Self.pin("hidden", 48.8567, 2.3523)
        let canvas = FakeMapCanvas()
        let centre = MapPoint(tapped.coordinate)
        let around = MapRect(x: centre.x - 500, y: centre.y - 1_000, width: 1_000, height: 2_000)
        canvas.setVisibleRect(around, motion: .instant)
        canvas.addMarkers([tapped])

        // The feed the tap opens: the face's post, then the one it hides.
        let feed = MapsViewController.postIDs(of: tapped, hidden: [hidden])
        #expect(feed == [PostID("tapped"), PostID("hidden")])

        // Swiped to the hidden post: the card leaves as that post's picture…
        let swiped = try #require(UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).image { _ in })
        let departure = MapReturnCover.resolve(
            departure: feed[1], arrival: MapsViewController.postIDs(of: tapped).first, picture: { _ in swiped }
        )
        #expect(departure == .picture(swiped), "the card leaves as the tapped face's post, not the one on screen")

        // …and lands on the tapped face, where it is drawn now.
        let source = MapPinZoomSource(
            canvas: canvas, anchor: .marker(tapped), thumbnail: nil, departureCover: { _ in departure }
        )
        source.zoomSourceWillStageDismissal()
        #expect(source.zoomSourceIsOnScreen, "the tapped face is gone: the card collapses in the centre")
        let landing = source.zoomHeroFrame(in: canvas.view)
        let face = canvas.point(for: tapped.coordinate)
        #expect(abs(landing.midX - face.x) < 0.5 && abs(landing.midY - face.y) < 0.5)
        let hiddenPoint = canvas.point(for: hidden.coordinate)
        #expect(abs(landing.midX - hiddenPoint.x) > 0.5 || abs(landing.midY - hiddenPoint.y) > 0.5,
                "the test cannot tell the faces apart")
    }
}
