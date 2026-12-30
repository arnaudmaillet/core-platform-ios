import CoreModels
import FeedInterface
import Foundation
import Testing
@testable import Maps

/// WHICH PRESENTATION A TAPPED MARKER GETS.
///
/// The rule is one line, and it is worth a test because it is the only thing
/// standing between a text post and a hero flight about nothing — a card
/// carrying a symbol the destination will never show. Text markers opened as
/// a window growing out of the disc from #125, and with the platform's push
/// again since #2015 (the owner). The view controller that applies the rule
/// needs a live map view to exist, so the decision lives in a pure type and
/// this asserts it there.
struct MapMarkerPresentationTests {
    /// ⚠️ EVERY NON-MEDIA FACE IS PUSHED (#2015): a text marker, an avatar,
    /// an emote, a GIF — every face but `.media`, so a face added later gets
    /// the push by default. A heard text post's tile is a `.text` face too:
    /// it flew through the hero (#2952) until #3019, and the face alone
    /// decides now. (Rewritten from `aTextMarkerOpensAsAWindow`.)
    @Test("Every non-media marker opens with the native push")
    func everyNonMediaMarkerIsPushed() {
        for face in PinCardView.Face.allCases where face != .media {
            #expect(MapMarkerPresentation(face: face) == .plainPush, "\(face) is not pushed")
        }
    }

    /// Reduce Motion pushes every face, media included.
    @Test("Reduce Motion pushes every marker")
    func reduceMotionPushesEveryMarker() {
        for face in PinCardView.Face.allCases {
            #expect(MapMarkerPresentation(face: face, reducesMotion: true) == .plainPush)
        }
        #expect(MapMarkerPresentation(face: .media, reducesMotion: false) == .hero)
    }

    /// `-map-text-hero` (#3229): every face flies, but under Reduce Motion.
    /// Off, the tests above: nothing changes.
    @Test("With the switch, a text post flies as a photo does")
    func withTheSwitchTextFlies() {
        for face in PinCardView.Face.allCases {
            #expect(MapMarkerPresentation(face: face, fliesWords: true) == .hero, "\(face)")
            #expect(MapMarkerPresentation(face: face, fliesWords: false) == (face == .media ? .hero : .plainPush))
            #expect(MapMarkerPresentation(face: face, reducesMotion: true, fliesWords: true) == .plainPush)
        }
    }

    /// The control. Without it, "always reveal" would pass the test above and
    /// silently delete the map's hero flight.
    @Test("A media marker still flies")
    func aMediaMarkerStillFlies() {
        #expect(MapMarkerPresentation(face: .media) == .hero)
    }

    /// The face is the whole input, so the rule is exhaustive by construction:
    /// every marker on the map wears one of the two, and each maps to exactly
    /// one presentation.
    @Test("Every face resolves, and the two do not collide")
    func theRuleIsTotal() {
        #expect(MapMarkerPresentation(face: .text) != MapMarkerPresentation(face: .media))
    }

    /// ⚠️ THE FLOOR OF A COLD PUSH (#2723): every non-media face opens on a
    /// text page, so its push slides in on the text ground rather than black.
    /// A media face pushed under Reduce Motion keeps black.
    @Test("Every non-media marker opens on a text page")
    func everyNonMediaMarkerOpensOnText() {
        for face in PinCardView.Face.allCases {
            #expect(MapMarkerPresentation.openingPage(face: face) == (face == .media ? .media : .text), "\(face)")
        }
    }
}
