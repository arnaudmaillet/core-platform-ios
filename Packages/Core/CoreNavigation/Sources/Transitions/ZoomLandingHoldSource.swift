/// What a landing hold (`ZoomAnimator.holdCard`) asks the source it lands on:
/// whether its landing media is ready, and to finish its landing.
///
/// ⚠️ THE HOLD KEEPS THE SOURCE IT ASKS, STRONGLY, for the hold's 0.75 s at
/// most (#3003, the owner's device, 2026-12-18). Both holds — the grab's and
/// the tap-back's — captured it weak, and read a released source as ready
/// (`?? false`). A source only the flight owns — the map's face
/// (`MapPinZoomSource`) — went with its transition controller in the middle
/// of the hold, as the pop ended the session (logged at every map landing:
/// the hold's BEGIN, the controller's deinit, the hold's END 75 ms later). The
/// card left at the hold's minimum, before the face showed its clip, and the
/// face cross-faded in from its still after it.
@MainActor
struct ZoomLandingHoldSource {
    private let source: (any ZoomTransitionSource)?

    init(_ source: (any ZoomTransitionSource)?) {
        self.source = source
    }

    /// The hold's `while:`: the source's landing media is not ready yet. No
    /// source at all (the hold began without one) has nothing to wait for.
    var isWaiting: () -> Bool {
        { [source] in source.map { !$0.zoomLandingMediaIsReady } ?? false }
    }

    /// The hold's `finalizeLanding:`.
    var finalize: () -> Void {
        { [source] in source?.zoomFinalizeLanding() }
    }
}
