import Testing
import UIKit
@testable import CoreNavigation
@testable import Transitions

/// A source's own look as the hero's content (#2988): a tile of words, a
/// shelf's text card. Laid out once at its size, it rides the window scaled
/// by the window's width — never re-laid out — and says its words are laid
/// out apart from the page's, so the flight carries the page's words as the
/// other operand.
@MainActor
struct ZoomTwinContentTests {
    private func twin(size: CGSize = CGSize(width: 120, height: 160)) -> (ZoomTwinContent, UIView) {
        let view = UIView(frame: CGRect(origin: .zero, size: size))
        return (ZoomTwinContent(twin: view, cornerRadius: 14), view)
    }

    @Test func itDeclaresWordsLaidOutApartThatPlaceThemselves() {
        let (content, _) = twin()
        #expect(content.zoomContentRelation == .differentLayout)
        #expect(content.zoomContentPlacesItself == true)
        #expect(content.zoomContentDrawsWords == true)
        #expect(content.zoomRestingCornerRadius == 14)
        let picture = ZoomTwinContent(twin: UIView(frame: CGRect(x: 0, y: 0, width: 10, height: 10)),
                                      cornerRadius: 0, drawsWords: false)
        #expect(picture.zoomContentDrawsWords == false)
    }

    /// In a window it rides the window's width from its top-left corner, and
    /// its own view keeps the size it was laid out at.
    @Test func itScalesWithTheWindowAndIsNeverResized() {
        let (content, view) = twin()
        let window = UIView(frame: CGRect(x: 0, y: 0, width: 120, height: 160))
        window.addSubview(content)
        content.zoomCardDidEnterPageWindow()
        #expect(abs(content.debugScale - 1) < 1e-6)
        window.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
        content.setZoomContentBlend(0.3)
        #expect(abs(content.debugScale - 402.0 / 120.0) < 1e-6)
        #expect(content.frame.origin == .zero, "the twin left the window's top-left")
        #expect(view.bounds.size == CGSize(width: 120, height: 160), "the twin was re-laid out")
    }

    /// Out of a window (before the flight takes it), nothing is posed.
    @Test func outOfAWindowItStaysAsBuilt() {
        let (content, _) = twin()
        content.setZoomContentBlend(0)
        #expect(content.transform == .identity)
        #expect(content.bounds.size == CGSize(width: 120, height: 160))
    }
}
