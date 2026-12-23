import AVFoundation
import Foundation
import MediaPlayback
import Testing
import UIKit
@testable import Upload

/// Filming to a sound (#3113): the arithmetic that keeps every clip in step, and
/// what the camera's sound does around it. What only a phone can say (that the
/// speaker does not come back in the voice, that the ear agrees) is not here.
@MainActor
struct FilmedSoundTests {
    /// ⚠️ **60 SECONDS IN SEVERAL TAKES, EACH OPENING LATE BY ITS OWN WHILE.** What
    /// is heard at any picture is what will be laid under it: the sound's start
    /// plus the picture's place in the joined film. Off by nothing, where the
    /// issue allows a tenth of a second.
    @Test func whatIsHeardIsWhatIsLaidUnderEveryPictureOfAMinuteLongTake() {
        let start = 17.25
        let clips: [(length: Double, wait: Double)] = [
            (7.4333, 0.21), (0.9667, 0.34), (18.1, 0.12), (3.0333, 0.41), (12.5, 0.18), (18.0, 0.27)
        ]
        var film = 0.0
        var tapped = 1_000.0
        for clip in clips {
            let opened = tapped + clip.wait
            let clock = FilmedSoundClock(start: start, filmed: film, openedAt: opened)
            // Told of the opening some time after it, as a delegate is.
            let cue = clock.cue(at: opened + 0.045)
            for place in stride(from: cue.host - opened, through: clip.length, by: 0.5) {
                let heard = cue.position + (opened + place - cue.host)
                let laid = start + film + place
                #expect(abs(heard - laid) < 1e-6, "at \(place)s of a clip opening at \(film)s")
            }
            film += clip.length
            tapped = opened + clip.length + 5
        }
        #expect(film > 60)
    }

    @Test func aSoundIsAlwaysStartedALittleAheadOfTheClock() {
        let clock = FilmedSoundClock(start: 0, filmed: 0, openedAt: 100)
        #expect(clock.cue(at: 100.03).host == 100.03 + FilmedSoundClock.lead)
        #expect(clock.cue(at: 99).host == 100 + FilmedSoundClock.lead, "never before the first picture")
        #expect(clock.position(at: 99) == 0)
    }

    // MARK: - The camera's sound

    @MainActor private struct Filming {
        let soundtrack: CaptureSoundtrack
        let player: SoundFakes.Player
        let session: SoundFakes.Session
        let host = SoundFakes.Host()
        let source = SoundFakes.Source()
    }

    private func filming(start: Double = 4) -> Filming {
        let player = SoundFakes.Player()
        let session = SoundFakes.Session()
        let song = VideoSoundtrack(fileURL: URL(fileURLWithPath: "/tmp/song.m4a"), title: "Song", startSeconds: start)
        let soundtrack = CaptureSoundtrack(song: song, player: player, session: session)
        let filming = Filming(soundtrack: soundtrack, player: player, session: session)
        _ = soundtrack.makePill(on: filming.host)
        return filming
    }

    @Test func theCameraRecordsThroughTheSessionTheSoundTook() async {
        let filming = filming()
        #expect(await filming.soundtrack.open(filming.source))
        #expect(filming.source.filmsToSound)
        #expect(filming.session.takes == 1)
        #expect(filming.player.prepared == [4])

        filming.soundtrack.willRecord(with: filming.source)
        filming.soundtrack.clipOpened(atHost: 50, now: 50.02)
        let cue = filming.player.cues.first
        #expect(filming.player.cues.count == 1)
        #expect(abs((cue?.position ?? 0) - (4.02 + FilmedSoundClock.lead)) < 0.000_1)
        #expect(abs((cue?.host ?? 0) - (50.02 + FilmedSoundClock.lead)) < 0.000_1)

        filming.soundtrack.close()
        #expect(filming.session.releases == 1)
        #expect(filming.player.stops == 1)
    }

    /// Left while iOS was still handing the audio over: the camera must not
    /// start behind the screen that covers it.
    @Test func aCameraLeftMeanwhileDoesNotStart() async {
        let filming = filming()
        filming.session.whileTaking = { filming.soundtrack.close() }
        #expect(await filming.soundtrack.open(filming.source) == false)
        #expect(filming.session.releases == 1)
    }

    /// A finger lifted at once: the output opens the file after the stop.
    @Test func aClipOpeningAfterItsStopPlaysNothing() async {
        let filming = filming()
        _ = await filming.soundtrack.open(filming.source)
        filming.soundtrack.willRecord(with: filming.source)
        filming.soundtrack.clipStopping()
        filming.soundtrack.clipOpened(atHost: 50, now: 50.02)
        #expect(filming.player.cues.isEmpty)
    }

    /// Out loud on a phone whose microphone hears the speaker, the voice is left
    /// out rather than recorded with the sound over it, and the author is told
    /// once; with earphones in, it is back.
    @Test func theVoiceIsNeverRecordedWithTheSoundOverIt() async {
        let filming = filming()
        _ = await filming.soundtrack.open(filming.source)
        filming.session.recordsTheSoundToo = true
        filming.soundtrack.willRecord(with: filming.source)
        filming.soundtrack.willRecord(with: filming.source)
        #expect(!filming.source.recordsVoice)
        #expect(filming.host.said == [CaptureSoundtrack.voiceLeftOut])

        filming.session.recordsTheSoundToo = false
        filming.soundtrack.willRecord(with: filming.source)
        #expect(filming.source.recordsVoice)
    }

    @Test func onlyWhatTheWearerAloneHearsIsNotOutLoud() {
        #expect(SystemCaptureSoundSession.isOutLoud([.builtInSpeaker]))
        #expect(SystemCaptureSoundSession.isOutLoud([.airPlay]))
        #expect(!SystemCaptureSoundSession.isOutLoud([.bluetoothA2DP]))
        #expect(!SystemCaptureSoundSession.isOutLoud([.headphones]))
    }

    /// Once a clip is filmed, moving the start would put it out of step.
    @Test func theStartIsSettledByTheFirstClip() {
        let filming = filming()
        filming.host.take.append(CaptureClip(url: URL(fileURLWithPath: "/tmp/a.mov"), duration: 2))
        filming.soundtrack.debugTapPill()
        #expect(filming.host.said == [CaptureSoundtrack.startIsSettled])
        #expect(filming.host.presentedViewController == nil)
    }

    @Test func theStartsWindowAlwaysLeavesTheSoundRoomToMove() {
        #expect(CaptureSoundStartViewController.window(under: 60) == 15)
        #expect(CaptureSoundStartViewController.window(under: 12) == 6)
    }
}
