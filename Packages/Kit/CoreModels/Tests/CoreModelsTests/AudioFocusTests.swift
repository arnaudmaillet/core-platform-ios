import CoreModels
import Foundation
import Testing

/// One sound at a time, the last one a person started (#3173): the owner of
/// the sound, on a clock of its own.
@MainActor
struct AudioFocusTests {
    /// A clock the test moves: what is due runs as it passes.
    final class Clock {
        var now: TimeInterval = 100
        private var due: [(at: TimeInterval, body: @MainActor () -> Void)] = []

        @MainActor func after(_ delay: TimeInterval, _ body: @escaping @MainActor () -> Void) {
            due.append((now + delay, body))
        }

        @MainActor func advance(_ seconds: TimeInterval) {
            now += seconds
            let ready = due.filter { $0.at <= now + 0.0001 }
            due.removeAll { $0.at <= now + 0.0001 }
            ready.forEach { $0.body() }
        }
    }

    /// Who follows the floor, and what it was told.
    final class Media { var cues: [AudioFocus.Cue] = [] }
    final class Speaker { var yields: [AudioFocus.Source] = [] }

    let clock = Clock()
    let media = Media()
    let focus: AudioFocus

    init() {
        let clock = clock
        focus = AudioFocus(now: { clock.now }, after: { clock.after($0, $1) })
        focus.follow(media) { [media] in media.cues.append($0) }
    }

    @discardableResult
    private func take(_ source: AudioFocus.Source, _ speaker: Speaker) -> TimeInterval? {
        focus.take(source, by: speaker) { [weak speaker] in speaker?.yields.append($0) }
    }

    @Test func theMediaHoldForAVoiceAndResumeHalfASecondAfterIt() {
        let voice = Speaker()
        take(.voice, voice)
        #expect(focus.holdsMedia && media.cues == [.yield(atOnce: false)])
        focus.release(by: voice)
        clock.advance(0.4)
        #expect(focus.holdsMedia && media.cues.count == 1, "the media came back at once")
        clock.advance(0.1)
        #expect(!focus.holdsMedia && media.cues == [.yield(atOnce: false), .resume])
    }

    @Test func twoVoicesInARowNeverBringTheMediaBackBetweenThem() {
        let first = Speaker(), second = Speaker()
        take(.voice, first)
        focus.release(by: first)
        clock.advance(0.3)
        take(.voice, second)
        clock.advance(5)
        #expect(focus.holdsMedia && media.cues == [.yield(atOnce: false)])
        focus.release(by: second)
        clock.advance(0.5)
        #expect(media.cues == [.yield(atOnce: false), .resume])
    }

    @Test func theLastOneStartedWins() {
        let first = Speaker(), second = Speaker()
        take(.voice, first)
        take(.voice, second)
        #expect(first.yields == [.voice] && second.yields.isEmpty)
        #expect(focus.isHeld(by: second))
    }

    /// The defect of the two notifications: a voice cut by a take let go AFTER
    /// the take began, and the sound came back under the microphone.
    @Test func theReleaseOfOneThatNoLongerHoldsChangesNothing() {
        let voice = Speaker(), take = Speaker()
        self.take(.voice, voice)
        self.take(.recording, take)
        focus.release(by: voice)
        clock.advance(5)
        #expect(focus.isRecording && focus.holdsMedia && media.cues == [.yield(atOnce: false)])
    }

    @Test func aTakeSilencesAtOnceAndRefusesTheRest() {
        let recorder = Speaker(), voice = Speaker()
        take(.recording, recorder)
        #expect(media.cues == [.yield(atOnce: true)])
        #expect(take(.voice, voice) == nil && !focus.takeForMedia())
        #expect(focus.isHeld(by: recorder) && recorder.yields.isEmpty)
    }

    /// Finished, its session not given back yet: the draft may be listened to.
    @Test func aTakeOnItsWayOutNoLongerRefuses() {
        let recorder = Speaker(), voice = Speaker()
        take(.recording, recorder)
        focus.leaves(recorder)
        #expect(focus.holdsMedia && !focus.isRecording)
        #expect(take(.voice, voice) != nil && focus.isHeld(by: voice))
        focus.release(by: recorder)
        clock.advance(5)
        #expect(focus.holdsMedia, "the take's release gave the voice's floor back")
    }

    @Test func aMediaPlayedByHandPausesTheVoiceAndComesBackNow() {
        let voice = Speaker()
        take(.voice, voice)
        #expect(focus.takeForMedia())
        #expect(voice.yields == [.media] && !focus.holdsMedia && media.cues.last == .resume)
        focus.release(by: voice)
        clock.advance(5)
        #expect(media.cues.count == 2)
    }

    /// The sound sheet's track keeps the sound, paused too, until the post is
    /// played by hand; and it does not come back by itself.
    @Test func theNextMediaPlayedByHandTakesTheSoundFromTheOneThatKeptIt() {
        let track = Speaker()
        var letGo = 0
        #expect(focus.takeForMedia(by: track) { letGo += 1 })
        #expect(focus.takeForMedia(by: track) { letGo += 1 } && letGo == 0, "played again, it took from itself")
        #expect(!focus.holdsMedia, "a media holds no other media: what starts by itself is its screen's")
        #expect(focus.takeForMedia() && letGo == 1)
        #expect(focus.takeForMedia() && letGo == 1)
        #expect(focus.takeForMedia(by: track) { letGo += 1 })
        focus.leavesMedia(track)
        #expect(focus.takeForMedia() && letGo == 1, "its screen gone, it was asked again")
    }

    /// A voice only pauses the track: it does not take its place.
    @Test func aVoiceLeavesTheTrackItsSound() {
        let track = Speaker(), voice = Speaker()
        var letGo = 0
        focus.takeForMedia(by: track) { letGo += 1 }
        take(.voice, voice)
        focus.release(by: voice)
        clock.advance(5)
        #expect(letGo == 0)
        take(.voice, voice)
        #expect(focus.takeForMedia() && letGo == 1 && voice.yields == [.media])
    }

    @Test func anInterruptionLeavesTheMediaWhereTheyAre() {
        let voice = Speaker()
        take(.voice, voice)
        focus.release(by: voice, interrupted: true)
        #expect(!focus.holdsMedia && focus.endedByInterruption)
        clock.advance(5)
        #expect(media.cues == [.yield(atOnce: false), .stay])
    }

    /// A voice paused by hand keeps the floor 1.5 s: that is its wait.
    @Test func theWaitCountsFromWhenTheVoiceWentQuiet() {
        let voice = Speaker()
        take(.voice, voice)
        let quiet = clock.now
        clock.advance(1.5)
        focus.release(by: voice, quietSince: quiet)
        #expect(media.cues.last == .resume)
    }

    @Test func theTakerWaitsForTheSoundThatFadesOut() {
        #expect(take(.voice, Speaker()) == 0, "nothing was heard")
        let heard = AudioFocus()
        heard.follow(media) { _ in heard.goesQuiet(in: 0.1) }
        #expect(heard.take(.voice, by: media) { _ in } == 0.1)
    }

    @Test func aHolderGoneHoldsNothing() {
        var voice: Speaker? = Speaker()
        take(.voice, voice!)
        voice = nil
        #expect(!focus.holdsMedia && !focus.isTaken)
    }

    @Test func whoAskedToBeFirstIsToldFirst() {
        var told: [String] = []
        let late = Speaker(), later = Speaker()
        focus.follow(media) { _ in told.append("media") }
        focus.follow(late, first: true) { _ in told.append("late") }
        focus.follow(later, first: true) { _ in told.append("later") }
        take(.voice, Speaker())
        #expect(told == ["late", "later", "media"])
    }
}
