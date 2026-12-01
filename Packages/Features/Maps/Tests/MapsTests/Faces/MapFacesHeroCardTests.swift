import Testing
import UIKit
@testable import Maps

/// The hero from a packed face (#2629, kept by #2645 for the top three): the
/// flying card rests on the face's circle, not on the media tile's corner.
@MainActor
struct MapFacesHeroCardTests {
    @Test func theHerosCardRestsOnTheFacesCircle() {
        let card = PinCardView(frame: CGRect(x: 0, y: 0, width: 48, height: 48))
        card.setFace(.media)
        #expect(card.zoomRestingCornerRadius == PinCardView.cornerRadius)
        card.restingCornerOverride = 24
        card.setFace(.media)
        #expect(card.zoomRestingCornerRadius == 24)
        #expect(card.layer.cornerRadius == 24)
        card.restingCornerOverride = nil
        #expect(card.zoomRestingCornerRadius == PinCardView.cornerRadius)
    }
}
