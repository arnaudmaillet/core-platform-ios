import AVFoundation
import CoreModels
import Testing
@testable import Chat

/// A message's video, full screen, against the one owner of the sound (#3173).
/// ⚠️ No file behind it: what is asserted is what the player was told.
@MainActor
struct ThreadVideoPlayerTests {
    private final class Speaker { var yields: [AudioFocus.Source] = [] }

    private let focus = AudioFocus(after: { $1() })

    private func player() -> ThreadVideoPlayer {
        let player = ThreadVideoPlayer(url: URL(fileURLWithPath: "/tmp/message-3173.mp4"), focus: focus)
        player.automaticallyWaitsToMinimizeStalling = false
        return player
    }

    @Test func openingAVideoPausesTheVoiceThatSpeaks() {
        let voice = Speaker(), player = player()
        focus.take(.voice, by: voice) { [weak voice] in voice?.yields.append($0) }
        player.open()
        #expect(voice.yields == [.media] && player.rate > 0)
    }

    @Test func aVideoOpenedDuringATakeStaysPaused() {
        let take = Speaker(), player = player()
        focus.take(.recording, by: take) { _ in }
        player.open()
        #expect(player.rate == 0 && focus.isRecording)
    }

    @Test func aVoiceHoldsTheVideoAndItGoesOnAfterIt() {
        let voice = Speaker(), player = player()
        player.open()
        focus.take(.voice, by: voice) { _ in }
        #expect(player.rate == 0)
        focus.release(by: voice)
        #expect(player.rate > 0)
    }
}
