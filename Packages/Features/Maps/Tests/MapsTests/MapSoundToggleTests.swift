import CoreGraphics
import Testing
@testable import Maps

/// Where the speaker sits on the heard face (#3046): in its round badge's
/// cut, centred below the face, at the seat's size — capped — fading in as
/// the badge's picture fades out; none on a soundless face. Its view is the
/// tap target only (#3070).
@MainActor
struct MapSoundToggleTests {
    /// The heard face, 134 pt, its seat at full growth.
    private static let heard = MapFaceSlot(
        id: "a", centre: CGPoint(x: 200, y: 300), radius: 67, isDot: false, tier: .topFirst,
        markDiameter: MapFaceMark.seatCap / 67
    )

    @Test func theSpeakerSitsInTheCutCentredOnTheFacesBottom() throws {
        let badge = try #require(Self.heard.badge)
        #expect(badge.centre.x == 200)
        #expect(abs(Double(badge.centre.y) - (300 + 67 + MapFaceMark.seatCap * -0.20)) < 1e-9)
        #expect(abs(badge.radius * 2 - MapFaceMark.seatCap) < 1e-9, "the seat isn't capped")
    }

    @Test func itShowsOnlyInASeatBigEnoughAndFadedIn() {
        #expect(MapSoundToggle.shows(MapSoundSeat(centre: .zero, diameter: 29, share: 1)))
        #expect(!MapSoundToggle.shows(MapSoundSeat(centre: .zero, diameter: 29, share: 0)), "the badge still shows")
        #expect(!MapSoundToggle.shows(MapSoundSeat(centre: .zero, diameter: 8, share: 1)), "a closing seat")
    }

    /// The view is the speaker's tap target only (#3070): a clear 44-pt
    /// button with its words — the glyph and its disc are the faces'
    /// shader's, in the cut.
    @Test func theViewIsAClearTargetWithItsWords() {
        let view = MapSoundToggleView()
        #expect(view.bounds.size == CGSize(width: 44, height: 44) && view.subviews == [view.button])
        #expect(view.button.image(for: .normal) == nil && view.backgroundColor == nil, "the view draws a speaker")
        view.setMuted(true)
        #expect(view.button.accessibilityLabel == "Turn Sound On" && view.button.accessibilityValue == "Muted")
        view.setMuted(false)
        #expect(view.button.accessibilityLabel == "Turn Sound Off" && view.button.accessibilityValue == nil)
        #expect(MapSoundToggleView.symbol(muted: true) == "core.speaker.slash.fill")
    }
}
