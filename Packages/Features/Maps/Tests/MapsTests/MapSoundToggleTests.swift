import CoreGraphics
import Testing
@testable import Maps

/// Where the speaker sits on the heard face (#3046): in its round badge's
/// cut, centred below the face, at the seat's size — capped — fading in as
/// the badge's picture fades out; none on a soundless face.
@MainActor
struct MapSoundToggleTests {
    /// The heard face, 134 pt, its seat at full growth.
    private static let heard = MapFaceSlot(
        id: "a", centre: CGPoint(x: 200, y: 300), radius: 67, isDot: false, tier: .topFirst,
        markDiameter: MapFaceMark.seatCap / 67
    )

    @Test func theSpeakerSitsInTheCutCentredBelowTheFace() throws {
        let badge = try #require(Self.heard.badge)
        #expect(badge.centre.x == 200)
        #expect(abs(Double(badge.centre.y) - (300 + 67 + MapFaceMark.seatCap * 0.25)) < 1e-9)
        #expect(abs(badge.radius * 2 - MapFaceMark.seatCap) < 1e-9, "the seat isn't capped")
    }

    @Test func itShowsOnlyInASeatBigEnoughAndFadedIn() {
        #expect(MapSoundToggle.shows(MapSoundSeat(centre: .zero, diameter: 29, share: 1)))
        #expect(!MapSoundToggle.shows(MapSoundSeat(centre: .zero, diameter: 29, share: 0)), "the badge still shows")
        #expect(!MapSoundToggle.shows(MapSoundSeat(centre: .zero, diameter: 8, share: 1)), "a closing seat")
    }

    /// The disc takes the seat's size, its glyph its share; the target stays
    /// 44 pt.
    @Test func theViewTakesTheSeatsSizeAndKeepsItsTarget() {
        let view = MapSoundToggleView()
        view.setSeat(diameter: 29, share: 0.5)
        view.layoutIfNeeded()
        #expect(view.seatDiameter == 29 && view.bounds.size == CGSize(width: 44, height: 44))
        #expect(abs(view.button.alpha - 0.5) < 0.001)
    }
}
