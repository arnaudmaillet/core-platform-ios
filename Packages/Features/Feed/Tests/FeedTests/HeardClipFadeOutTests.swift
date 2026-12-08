import Testing
@testable import Feed

/// The map's heard clip fading out as another post opens (#2793, the owner
/// on the device 2026-12-08: the opened video stayed silent). The pool's
/// audible level is one number: the fade may only move it while the heard
/// clip is still the one heard.
@MainActor
struct HeardClipFadeOutTests {
    /// Heard, the level falls with the fade.
    @Test func whileHeardTheLevelFollowsTheFade() {
        var levels: [Float] = []
        let step = HeardClipPlayback.fadeOutLevel(isHeard: { true }, set: { levels.append($0) })
        step(0.6)
        step(0.2)
        step(0)
        #expect(levels == [0.6, 0.2, 0])
    }

    /// Another page took the sound midway: the level goes back to full once,
    /// and the rest of the fade leaves it alone.
    @Test func onceAnotherIsHeardTheLevelIsFullAndLeftAlone() {
        var heard = true
        var levels: [Float] = []
        let step = HeardClipPlayback.fadeOutLevel(isHeard: { heard }, set: { levels.append($0) })
        step(0.7)
        heard = false
        step(0.4)
        step(0.1)
        heard = true
        step(0)
        #expect(levels == [0.7, 1], "the fade carried the opened post's level down")
    }
}
