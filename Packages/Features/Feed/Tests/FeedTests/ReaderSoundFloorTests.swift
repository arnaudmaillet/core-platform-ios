import CoreModels
import FeedInterface
import MediaCore
import MediaCoreFixtures
import MediaPlayback
import PostGrid
import Testing
import UIKit
@testable import Feed
@testable import PostSurfaces

/// ONE SOUND AT A TIME IN THE READER (#3173), one test per rule: a real page,
/// its clip or its song, the real sound of the screen (`SnapSoundPlayback`), and
/// a floor of the test's own, on a clock the test moves.
///
/// ⚠️ No decoder here: the clip is a stub and muted, so it holds at once. What
/// its sound does on the way — out in 0.1 s, back in 0.3 s — is the pool's
/// (`ClipHoldingTests`).
@MainActor
struct ReaderSoundFloorTests {
    // MARK: - Fixtures

    fileprivate struct StubSource: VideoSource {
        func playableURL(for url: URL) async throws -> URL {
            FileManager.default.temporaryDirectory.appendingPathComponent("stub.mp4")
        }
    }

    fileprivate struct OneSong: PostSoundProviding {
        func sound(forPost postID: PostID) -> PostSound? {
            PostSound(
                id: "song", title: "Song", artist: "Ava", previewURL: URL(fileURLWithPath: "/tmp/song-3173.m4a"),
                artworkURL: nil, duration: nil
            )
        }
        func postIDs(using sound: PostSound) -> [PostID] { [] }
    }

    fileprivate final class Clock {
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

    /// A voice, or a microphone.
    fileprivate final class Speaker { var yields: [AudioFocus.Source] = [] }

    private static let clip = URL(string: "mock://video/lyon")!

    /// A screen with one page.
    @MainActor
    fileprivate final class Screen: SnapSoundPlaybackHost {
        var isOnScreen = true
        var playbackOwner: Int? = 0
        var orderedIDs: [PostID] = []
        var unavailablePostIDs: Set<PostID> = []
        var model: FeedItemDisplayModel?
        var cell: SnapFeedCell?
        var activeSnapCell: SnapFeedCell? { cell }
        var snapCells: [SnapFeedCell] { cell.map { [$0] } ?? [] }
        var viewIfLoaded: UIView?
        let viewportShareHost = UIView()
        var spins: [Bool] = []
        func displayModel(for id: PostID) -> FeedItemDisplayModel? { model }
        func lifecycleCell(at index: Int) -> SnapCellLifecycle? { cell }
        func refreshVisibility() {}
        func drawSoundSpinning(_ playing: Bool) { spins.append(playing) }
        func wearStoppedMark(_ cell: SnapFeedCell) { cell.setPausedMarkVisible(true) }
        #if DEBUG
        func publishViewportProbe() {}
        #endif
    }

    @MainActor
    fileprivate final class Reader {
        let clock = Clock()
        let focus: AudioFocus
        let activity = AppActivity()
        let pool: VideoPlaybackController
        let screen = Screen()
        let sound: SnapSoundPlayback
        let cell: SnapFeedCell

        init(kind: MediaKind) {
            let clock = clock
            focus = AudioFocus(now: { clock.now }, after: { clock.after($0, $1) })
            pool = VideoPlaybackController(source: StubSource(), poolSize: 2, capacity: 2, activity: activity)
            pool.feedSound = FeedSoundSession(
                otherAudioPlaying: { false }, observe: { _ in nil }, probeSilent: { _ in }, tick: { _ in nil }, focus: focus
            )
            let pipeline = ImagePipeline(fetcher: PlaceholderImageFetcher())
            let model = FeedItemDisplayModel(
                id: PostID("post-lyon"), authorID: ProfileID("profile-1"), authorName: "Ava", metaText: "@ava · 3m",
                avatarURL: nil, caption: "Lyon",
                mediaURL: kind == .video ? ReaderSoundFloorTests.clip : URL(string: "https://example.test/a.jpg"),
                mediaKind: kind, thumbnailURL: nil, audioText: nil, likeCount: 0, timestampText: "now"
            )
            cell = SnapFeedCell(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
            cell.configure(with: model, pipeline: pipeline, videoPlayback: pool)
            cell.layoutIfNeeded()
            screen.model = model
            screen.orderedIDs = [model.id]
            screen.cell = cell
            sound = SnapSoundPlayback(
                host: screen, videoPlayback: pool, imagePipeline: pipeline,
                soundState: SnapSoundState(provider: OneSong(), lowPowerMode: { false })
            )
        }

        var surface: VideoRenderView { cell.debugRenderSurface }
        var clipPlays: Bool { pool.isAdvancing(in: surface) }

        func speak(_ source: AudioFocus.Source = .voice) -> Speaker {
            let speaker = Speaker()
            focus.take(source, by: speaker) { [weak speaker] in speaker?.yields.append($0) }
            return speaker
        }

        func end(_ speaker: Speaker, interrupted: Bool = false) {
            focus.release(by: speaker, interrupted: interrupted)
            clock.advance(0.5)
        }
    }

    /// A page whose clip plays.
    fileprivate static func clipPage() async -> Reader {
        let reader = Reader(kind: .video)
        reader.cell.willBecomeActive()
        // The page's own start, and no other: a second one would replace it.
        for _ in 0..<5_000 where !reader.pool.hasPlayer(in: reader.surface) { await Task.yield() }
        return reader
    }

    /// A photograph whose song plays.
    fileprivate static func songPage() -> Reader {
        let reader = Reader(kind: .image)
        reader.sound.refreshAudibleSurface()
        return reader
    }

    // MARK: - Rules 1 to 3: it yields, paused, and comes back

    @Test func aVoicePausesTheClipWithNoMarkAndItResumesHalfASecondAfter() async {
        let reader = await Self.clipPage()
        #expect(reader.clipPlays, "the premise: the clip plays")
        let voice = reader.speak()
        #expect(!reader.clipPlays && !reader.cell.showsPausedMark)
        #expect(reader.pool.hasPlayer(in: reader.surface), "the clip was let go: its picture goes")
        reader.focus.release(by: voice)
        reader.clock.advance(0.4)
        #expect(!reader.clipPlays, "the clip came back before the wait")
        reader.clock.advance(0.1)
        #expect(reader.clipPlays)
    }

    @Test func aVoicePausesThePostsSongAndItResumesHalfASecondAfter() async {
        let reader = Self.songPage()
        #expect(reader.sound.debugSongPlays, "the premise: the song plays")
        let voice = reader.speak()
        #expect(!reader.sound.debugSongPlays)
        reader.end(voice)
        #expect(reader.sound.debugSongPlays)
    }

    @Test func twoVoicesInARowDoNotBringTheClipBackBetweenThem() async {
        let reader = await Self.clipPage()
        let first = reader.speak()
        reader.focus.release(by: first)
        reader.clock.advance(0.3)
        let second = reader.speak()
        reader.clock.advance(3)
        #expect(!reader.clipPlays)
        reader.end(second)
        #expect(reader.clipPlays)
    }

    // MARK: - Rule 4: when it stays paused

    @Test func aClipPausedByHandStaysPausedAfterTheVoice() async {
        let reader = await Self.clipPage()
        reader.cell.togglePlayback()
        reader.end(reader.speak())
        #expect(!reader.clipPlays && reader.cell.showsPausedMark)
    }

    @Test func aSongPausedByHandStaysPausedAfterTheVoice() async {
        let reader = Self.songPage()
        reader.sound.togglePostTrack(on: reader.cell, id: PostID("post-lyon"))
        #expect(!reader.sound.debugSongPlays)
        reader.end(reader.speak())
        #expect(!reader.sound.debugSongPlays)
    }

    /// A call, Siri, the headphones: nothing starts by itself, and the page
    /// says it is stopped. A tap plays it.
    @Test func anInterruptedVoiceLeavesTheClipStoppedUntilATap() async {
        let reader = await Self.clipPage()
        reader.end(reader.speak(), interrupted: true)
        reader.clock.advance(5)
        #expect(!reader.clipPlays && reader.cell.showsPausedMark)
        reader.cell.togglePlayback()
        #expect(reader.clipPlays && !reader.cell.showsPausedMark)
    }

    @Test func anInterruptedVoiceLeavesTheSongStoppedUntilATap() async {
        let reader = Self.songPage()
        reader.end(reader.speak(), interrupted: true)
        reader.sound.refreshAudibleSurface()
        #expect(!reader.sound.debugSongPlays && reader.sound.songPausedFor == PostID("post-lyon"))
        reader.sound.togglePostTrack(on: reader.cell, id: PostID("post-lyon"))
        #expect(reader.sound.debugSongPlays)
    }

    @Test func aPageLeftDuringTheVoiceDoesNotPlayAfterIt() async {
        let reader = await Self.clipPage()
        let voice = reader.speak()
        reader.cell.didResignActive(releasingPlayback: false)
        reader.end(voice)
        #expect(!reader.clipPlays)
    }

    // MARK: - Rule 6: the post played by hand

    @Test func aTapOnTheClipDuringAVoicePlaysItAndPausesTheVoice() async {
        let reader = await Self.clipPage()
        let voice = reader.speak()
        #expect(reader.cell.togglePlayback() == false)
        #expect(reader.clipPlays && voice.yields == [.media] && !reader.focus.holdsMedia)
        #expect(!reader.cell.showsPausedMark)
        // The next tap pauses it, as any.
        #expect(reader.cell.togglePlayback() == true)
        #expect(!reader.clipPlays)
    }

    @Test func aTapOnAPostWithASongDuringAVoicePlaysItAndPausesTheVoice() async {
        let reader = Self.songPage()
        let voice = reader.speak()
        reader.sound.togglePostTrack(on: reader.cell, id: PostID("post-lyon"))
        #expect(reader.sound.debugSongPlays && voice.yields == [.media])
    }

    // MARK: - Rule 7: what starts by itself waits

    @Test func aClipThatArrivesDuringAVoiceWaitsForItsEnd() async {
        let reader = Reader(kind: .video)
        let voice = reader.speak()
        reader.cell.willBecomeActive()
        // Bound, and held on its frame.
        for _ in 0..<500 where !reader.pool.hasPlayer(in: reader.surface) { await Task.yield() }
        for _ in 0..<500 where !reader.cell.playback.owesPlay { await Task.yield() }
        #expect(!reader.clipPlays && voice.yields.isEmpty)
        reader.end(voice)
        #expect(reader.clipPlays)
    }

    // MARK: - Rule 8: a take

    @Test func aTakeSilencesThePostAndATapDoesNotBringItBack() async {
        let reader = await Self.clipPage()
        let take = reader.speak(.recording)
        #expect(!reader.clipPlays)
        #expect(reader.cell.togglePlayback() == nil)
        #expect(!reader.clipPlays && take.yields.isEmpty)
        reader.end(take)
        #expect(reader.clipPlays)
    }

    /// The microphone waits for what is heard to be out: the session changed
    /// under it, a clip ran on behind a frozen picture, then jumped. With
    /// nothing heard it opens at once.
    @Test func aTakeWaitsForWhatIsHeardAndForNothingElse() async {
        let song = Self.songPage(), take = Speaker()
        #expect(song.focus.take(.recording, by: take) { _ in } == VideoPlaybackController.soundOut)
        let muted = await Self.clipPage()
        #expect(muted.focus.take(.recording, by: take) { _ in } == 0)

        for plays in [true, false] {
            let focus = AudioFocus()
            let holds = SoundSheetTrackHolds(
                focus: focus, activity: AppActivity(), isPlaying: { plays }, pause: { _ in }, play: {}, letGo: {}
            )
            #expect(focus.take(.recording, by: take) { _ in } == (plays ? VideoPlaybackController.soundOut : 0))
            withExtendedLifetime(holds) {}
        }
    }

    // MARK: - The app leaves (#3175)

    /// A glance at the switcher, Control Centre: held, no mark, and back.
    @Test func aGlanceHoldsTheClipWithNoMarkAndItGoesOn() async {
        let reader = await Self.clipPage()
        reader.activity.move(to: .inactive)
        #expect(!reader.clipPlays && !reader.cell.showsPausedMark && reader.sound.isForeground)
        reader.activity.move(to: .active)
        #expect(reader.clipPlays)
    }

    @Test func aGlanceHoldsThePostsSongAndItGoesOn() {
        let reader = Self.songPage()
        reader.activity.move(to: .inactive)
        #expect(!reader.sound.debugSongPlays)
        reader.activity.move(to: .active)
        #expect(reader.sound.debugSongPlays)
    }

    @Test func whatTheViewerPausedStaysPausedAfterAGlance() async {
        let reader = await Self.clipPage(), song = Self.songPage()
        reader.cell.togglePlayback()
        song.sound.togglePostTrack(on: song.cell, id: PostID("post-lyon"))
        for page in [reader, song] {
            page.activity.move(to: .inactive)
            page.activity.move(to: .active)
        }
        #expect(!reader.clipPlays && reader.cell.showsPausedMark && !song.sound.debugSongPlays)
    }

    /// The page is taken down in the real background only.
    @Test func theFullStopIsTheBackgroundsAlone() {
        let reader = Self.songPage()
        reader.activity.move(to: .inactive)
        #expect(reader.sound.isForeground)
        reader.activity.move(to: .background)
        #expect(!reader.sound.isForeground)
        reader.activity.move(to: .inactive)
        #expect(reader.sound.isForeground && !reader.sound.debugSongPlays)
        reader.activity.move(to: .active)
        #expect(reader.sound.debugSongPlays)
    }

    // MARK: - Two reasons at once

    /// The app away and a voice, in the four orders.
    @Test(arguments: [true, false], [true, false])
    func theAppAwayAndAVoiceTogetherHoldTheClipUntilBothAreGone(voiceFirst: Bool, voiceEndsFirst: Bool) async {
        let reader = await Self.clipPage()
        var voice: Speaker?
        if voiceFirst { voice = reader.speak() }
        reader.activity.move(to: .inactive)
        let speaker = voice ?? reader.speak()
        if voiceEndsFirst { reader.end(speaker) } else { reader.activity.move(to: .active) }
        #expect(!reader.clipPlays, "one reason gone started the clip under the other")
        if voiceEndsFirst { reader.activity.move(to: .active) } else { reader.end(speaker) }
        #expect(reader.clipPlays)
    }

    /// Whatever the order they leave in, the clip plays when none is left.
    @Test(arguments: [true, false])
    func aFingerAndAVoiceTogetherHoldTheClipUntilBothAreGone(fingerLeavesFirst: Bool) async {
        let reader = await Self.clipPage()
        let voice = reader.speak()
        reader.cell.playback.beginHold()
        if fingerLeavesFirst { reader.cell.playback.endHold() } else { reader.end(voice) }
        #expect(!reader.clipPlays, "one reason gone started the clip under the other")
        if fingerLeavesFirst { reader.end(voice) } else { reader.cell.playback.endHold() }
        #expect(reader.clipPlays)
    }

    @Test func theSoundSheetsTrackAndAVoiceTogetherHoldTheClip() async {
        let reader = await Self.clipPage()
        reader.cell.playback.setCovered(true, on: reader.surface)
        reader.end(reader.speak())
        #expect(!reader.clipPlays, "the voice's end played the clip under the sheet's track")
        reader.cell.playback.setCovered(false, on: reader.surface)
        #expect(reader.clipPlays)
    }
}

/// The sound sheet's own track (#3173): it holds for a voice, goes on after it,
/// and never plays over one.
@MainActor
struct SoundSheetTrackHoldsTests {
    private final class Track {
        var plays = true
        var fades: [Bool] = []
        var isLetGo = false
    }

    private final class Speaker { var yields: [AudioFocus.Source] = [] }

    private let activity = AppActivity()

    private func holds(_ track: Track, _ focus: AudioFocus) -> SoundSheetTrackHolds {
        SoundSheetTrackHolds(
            focus: focus, activity: activity, isPlaying: { track.plays },
            pause: { track.plays = false; track.fades.append($0) }, play: { track.plays = true },
            letGo: { track.isLetGo = true }
        )
    }

    @Test func theTrackGoesOnAfterAGlanceAndStopsInTheBackground() {
        let track = Track(), holds = holds(track, AudioFocus())
        activity.move(to: .inactive)
        #expect(!track.plays && track.fades == [true])
        activity.move(to: .active)
        #expect(track.plays && !track.isLetGo)
        activity.move(to: .inactive)
        activity.move(to: .background)
        #expect(track.isLetGo)
        holds.forget()
        activity.move(to: .active)
        #expect(!track.plays)
    }

    /// Two tracks, never together (the owner, 2026-10-31): the post played by
    /// hand under the sheet, and its track gives the sound back.
    @Test func thePostPlayedByHandTakesTheSoundFromTheTrack() async {
        let reader = await ReaderSoundFloorTests.clipPage(), track = Track(), holds = holds(track, reader.focus)
        #expect(holds.mayStart())
        reader.cell.setCoveredBySheet(true)
        #expect(!reader.clipPlays && !track.isLetGo)
        reader.cell.togglePlayback()
        #expect(reader.clipPlays && track.isLetGo)
    }

    @Test func aVoiceAndAGlanceTogetherHoldTheTrackUntilBothAreGone() {
        let focus = AudioFocus(after: { $1() }), track = Track(), voice = Speaker()
        let holds = holds(track, focus)
        focus.take(.voice, by: voice) { _ in }
        activity.move(to: .inactive)
        focus.release(by: voice)
        #expect(!track.plays)
        activity.move(to: .active)
        #expect(track.plays)
        withExtendedLifetime(holds) {}
    }

    @Test func theTrackHoldsForAVoiceAndGoesOnAfterIt() {
        let focus = AudioFocus(after: { $1() }), track = Track(), voice = Speaker()
        let holds = holds(track, focus)
        #expect(focus.take(.voice, by: voice) { _ in } == VideoPlaybackController.soundOut)
        #expect(!track.plays && track.fades == [true])
        focus.release(by: voice)
        #expect(track.plays)
        withExtendedLifetime(holds) {}
    }

    @Test func aTrackThatStoodPausedStaysPausedAndAnInterruptionResumesNothing() {
        let focus = AudioFocus(after: { $1() }), track = Track(), voice = Speaker()
        let holds = holds(track, focus)
        track.plays = false
        focus.take(.voice, by: voice) { _ in }
        focus.release(by: voice)
        #expect(!track.plays)
        track.plays = true
        focus.take(.voice, by: voice) { _ in }
        focus.release(by: voice, interrupted: true)
        #expect(!track.plays)
        withExtendedLifetime(holds) {}
    }

    @Test func theTrackPlayedByHandPausesTheVoiceButNeverATake() {
        let focus = AudioFocus(after: { $1() }), track = Track(), voice = Speaker(), take = Speaker()
        let holds = holds(track, focus)
        focus.take(.voice, by: voice) { [weak voice] in voice?.yields.append($0) }
        #expect(holds.mayStart() && voice.yields == [.media])
        focus.take(.recording, by: take) { _ in }
        #expect(!holds.mayStart() && focus.isRecording)
    }
}
