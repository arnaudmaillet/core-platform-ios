import Testing
import UIKit
@testable import Transitions

/// A landing hold keeps the source it asks (#3003, the owner's device,
/// 2026-12-18). The map's face (`MapPinZoomSource`) is owned only by the
/// flight's transition controller, which went in the middle of the hold as
/// the pop ended the session; asked through a weak reference, the gone
/// source read as "ready", and the card left before the face showed its
/// clip.
@MainActor
struct ZoomLandingHoldSourceTests {
    @Test func aSourceOnlyTheFlightOwnedStillGatesTheHold() {
        var source: HoldProbeSource? = HoldProbeSource()
        weak var watched = source
        // What the hold keeps is its two questions, nothing else.
        let isWaiting = ZoomLandingHoldSource(source).isWaiting
        let finalize = ZoomLandingHoldSource(source).finalize
        // The flight's controller lets go of it mid-hold.
        source = nil
        #expect(watched != nil, "the hold let its source go: nothing asks the face any more")
        #expect(isWaiting(), "a source gone mid-hold read as ready: the card left before the face showed its clip")

        watched?.isReady = true
        #expect(!isWaiting(), "a ready source kept the card over it")
        finalize()
        #expect(watched?.finalized == true, "the landing was not finalized on the source")
    }

    /// No source at all: nothing to wait for, as before.
    @Test func aHoldWithNoSourceDoesNotWait() {
        #expect(!ZoomLandingHoldSource(nil).isWaiting())
    }
}

private final class HoldProbeSource: NSObject, ZoomTransitionSource {
    var isReady = false
    private(set) var finalized = false
    func zoomHeroFrame(in container: UICoordinateSpace) -> CGRect { .zero }
    var zoomSourceIsOnScreen: Bool { true }
    func makeZoomFlightCard() -> any ZoomFlightCard { fatalError("unused: a hold never makes a card") }
    func setZoomSourceHidden(_ hidden: Bool) {}
    var zoomLandingMediaIsReady: Bool { isReady }
    func zoomFinalizeLanding() { finalized = true }
}
