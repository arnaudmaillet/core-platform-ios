import CoreModels
import CoreVideo
import FeedInterface
import DesignSystem
import Testing
import TestSupport
import UIKit
@testable import Maps

/// The heard face (#2769): of the top three, the best ranked with a sound
/// plays — at most one — its playback the feed's, given back on every stop.
@MainActor
struct MapHeardFaceTests {
    private final class Playback: FeedHeardPlayback {
        let sound: FeedHeardSound
        let postID: PostID
        private(set) var ended: [Bool] = []
        private(set) var holds = 0
        private(set) var playsOn = 0
        private(set) var soundChoices = 0
        var onFrame: ((CVPixelBuffer) -> Void)?
        var hasPicture: Bool { false }

        init(_ postID: PostID, sound: FeedHeardSound) {
            self.postID = postID
            self.sound = sound
        }

        func fadeSound(to level: Float, over duration: TimeInterval) {}
        func makeLiveView() -> UIView? { nil }
        func end(opened: Bool) { ended.append(opened) }
        func mirror(onto surface: UIView) -> Bool { false }
        func resume(at seconds: TimeInterval?) {}
        func pause() {}
        func unmirror(from surface: UIView) {}
        func hold() { holds += 1 }
        func playOn() { playsOn += 1 }
        func soundChoiceChanged() { soundChoices += 1 }
    }

    /// A feed whose posts are heard by `sounds`; it records each start.
    @MainActor
    private final class Feed {
        var sounds: [PostID: FeedHeardSound] = [:]
        private(set) var started: [Playback] = []
        /// Every playback started, with the ones before it ended first.
        private(set) var overlaps = 0

        func start(_ id: PostID) -> (any FeedHeardPlayback)? {
            guard let sound = sounds[id] else { return nil }
            if started.contains(where: { $0.ended.isEmpty }) { overlaps += 1 }
            let playback = Playback(id, sound: sound)
            started.append(playback)
            return playback
        }
    }

    private static func tops(_ ids: String...) -> [MapHeardFace.Top] {
        ids.map { MapHeardFace.Top(faceID: "face-\($0)", postID: PostID($0)) }
    }

    private static func make(_ feed: Feed) -> MapHeardFace {
        MapHeardFace(sound: { feed.sounds[$0] }, start: { feed.start($0) })
    }

    // MARK: - Which face

    /// The sound follows the halo, the first of the three: a text post
    /// first and a video second, nothing plays — never the video beside it.
    @Test func aTextPostFirstPlaysNothing() {
        let sounds: [PostID: FeedHeardSound] = [PostID("video"): .clip]
        #expect(MapHeardFace.pick(Self.tops("text", "video", "photo")) { sounds[$0] } == nil)
        #expect(MapHeardFace.pick(Self.tops("video", "text")) { sounds[$0] }?.postID == PostID("video"))
    }

    /// A photograph with a track first plays; a voice post first (no sound
    /// for the map) never does, whatever follows it.
    @Test func aPhotoWithATrackPlaysAndAVoicePostNever() {
        let sounds: [PostID: FeedHeardSound] = [PostID("photo"): .track, PostID("video"): .clip]
        #expect(MapHeardFace.pick(Self.tops("photo", "video")) { sounds[$0] }?.postID == PostID("photo"))
        #expect(MapHeardFace.pick(Self.tops("voice", "photo", "video")) { sounds[$0] } == nil)
        #expect(MapHeardFace.pick([]) { sounds[$0] } == nil)
    }

    /// At most one face plays: one start, whatever the three.
    @Test func atMostOneFacePlays() {
        let feed = Feed()
        feed.sounds = [PostID("a"): .clip, PostID("b"): .clip, PostID("c"): .track]
        let heard = Self.make(feed)
        var faces: [String?] = []
        heard.onFaceChange = { id, _ in faces.append(id) }
        heard.update(tops: Self.tops("a", "b", "c"), mayPlay: true)
        #expect(feed.started.map(\.postID) == [PostID("a")])
        #expect(heard.faceID == "face-a" && faces == ["face-a"])
        // The same three again: nothing restarts.
        heard.update(tops: Self.tops("a", "b", "c"), mayPlay: true)
        #expect(feed.started.count == 1)
    }

    // MARK: - Stops

    /// A new pick on another face: the old one ends first (its sound fades
    /// out, its player goes back), then the new one starts.
    @Test func aNewPickHandsTheSoundOver() {
        let feed = Feed()
        feed.sounds = [PostID("a"): .clip, PostID("b"): .clip]
        let heard = Self.make(feed)
        heard.update(tops: Self.tops("a", "b"), mayPlay: true)
        heard.update(tops: Self.tops("b", "a"), mayPlay: true)
        #expect(feed.started.map(\.postID) == [PostID("a"), PostID("b")])
        #expect(feed.started[0].ended == [false])
        #expect(feed.overlaps == 0, "two faces played at once")
        #expect(heard.faceID == "face-b")
    }

    /// Every stop gives the player back: the face leaving the three, the map
    /// left (`mayPlay` false, not covered), and a stop asked outright.
    @Test func everyStopGivesThePlayerBack() {
        let feed = Feed()
        feed.sounds = [PostID("a"): .clip, PostID("b"): .track]
        let heard = Self.make(feed)
        var faces: [String?] = []
        heard.onFaceChange = { id, _ in faces.append(id) }

        heard.update(tops: Self.tops("a"), mayPlay: true)
        heard.update(tops: Self.tops("x"), mayPlay: true)
        #expect(feed.started[0].ended == [false], "leaving the three kept the player")

        heard.update(tops: Self.tops("b"), mayPlay: true)
        heard.update(tops: Self.tops("b"), mayPlay: false)
        #expect(feed.started[1].ended == [false], "a map left kept the player")

        heard.update(tops: Self.tops("a"), mayPlay: true)
        heard.stop()
        #expect(feed.started[2].ended == [false])
        #expect(heard.current == nil && heard.faceID == nil)
        #expect(faces == ["face-a", nil, "face-b", nil, "face-a", nil])
        // Nothing plays while the map may not.
        heard.update(tops: Self.tops("a"), mayPlay: false)
        #expect(feed.started.count == 3)
    }

    /// From one face straight to the next: the faces hear "b" with no
    /// "none" between, so the halo can travel across (`MapHaloHandoff`).
    @Test func aNewPickGoesStraightToTheNextFace() {
        let feed = Feed()
        feed.sounds = [PostID("a"): .clip, PostID("b"): .clip]
        let heard = Self.make(feed)
        var faces: [String?] = []
        heard.onFaceChange = { id, _ in faces.append(id) }
        heard.update(tops: Self.tops("a"), mayPlay: true)
        heard.update(tops: Self.tops("b"), mayPlay: true)
        #expect(faces == ["face-a", "face-b"])
        #expect(feed.started[0].ended == [false], "the first face kept its player")
    }

    /// The same post under another face (a re-keyed group) plays on.
    @Test func theSamePostUnderAnotherFacePlaysOn() {
        let feed = Feed()
        feed.sounds = [PostID("a"): .clip]
        let heard = Self.make(feed)
        heard.update(tops: [MapHeardFace.Top(faceID: "one", postID: PostID("a"))], mayPlay: true)
        heard.update(tops: [MapHeardFace.Top(faceID: "two", postID: PostID("a"))], mayPlay: true)
        #expect(feed.started.count == 1 && feed.started[0].ended.isEmpty)
        #expect(heard.faceID == "two")
    }

    // MARK: - Opening

    /// The heard face's post opens: its playback goes to the page, ended as
    /// opened — the page joins its player — and the map holds none.
    @Test func theOpenHandsThePlaybackToThePage() {
        let feed = Feed()
        feed.sounds = [PostID("a"): .clip]
        let heard = Self.make(feed)
        heard.update(tops: Self.tops("a"), mayPlay: true)
        #expect(heard.isHeard(PostID("a")))
        #expect(heard.takeForOpen(PostID("b")) == nil)
        let taken = heard.takeForOpen(PostID("a"))
        #expect(taken === feed.started[0])
        #expect(feed.started[0].ended == [true])
        #expect(heard.current == nil && !heard.isHeard(PostID("a")))
    }

    /// A frame of the heard clip reaches the scene with its face.
    @Test func theClipsFramesReachItsFace() throws {
        let feed = Feed()
        feed.sounds = [PostID("a"): .clip]
        let heard = Self.make(feed)
        var frames: [String] = []
        heard.onFrame = { id, _ in frames.append(id) }
        heard.update(tops: Self.tops("a"), mayPlay: true)
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, 4, 4, kCVPixelFormatType_32BGRA, nil, &buffer)
        feed.started[0].onFrame?(try #require(buffer))
        #expect(frames == ["face-a"])
    }

    /// The face plays live once heard AND drawn (#2805): the closing card,
    /// the page's live picture, waits for that before it goes.
    @Test func aFaceDrawsLiveOnceItsFirstFrameArrives() throws {
        let feed = Feed()
        feed.sounds = [PostID("a"): .clip, PostID("b"): .clip]
        let heard = Self.make(feed)
        heard.update(tops: Self.tops("a"), mayPlay: true)
        #expect(!heard.drawsLive(PostID("a")), "live before any frame")
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, 4, 4, kCVPixelFormatType_32BGRA, nil, &buffer)
        feed.started[0].onFrame?(try #require(buffer))
        #expect(heard.drawsLive(PostID("a")))
        #expect(!heard.drawsLive(PostID("b")), "another post's face reads live")
        heard.update(tops: Self.tops("b"), mayPlay: true)
        #expect(!heard.drawsLive(PostID("b")), "the new face inherited the old one's frame")
    }

    /// A voice holding the floor is followed.
    @Test func aVoiceTakingTheFloorIsHeard() {
        let focus = AudioFocus(after: { $1() }), voice = NSObject()
        let heard = Self.make(Feed())
        var changes = 0
        heard.followVoiceFloor(of: focus) { changes += 1 }
        focus.take(.voice, by: voice) { _ in }
        #expect(heard.voiceHoldsFloor && changes == 1)
        focus.release(by: voice)
        #expect(!heard.voiceHoldsFloor && changes == 2)
    }

    /// A call ended the voice (#3173): the face held stays held, until the
    /// viewer's map picks another.
    @Test func aCallEndingTheVoiceLeavesTheFaceHeld() {
        let feed = Feed()
        feed.sounds = [PostID("a"): .clip, PostID("b"): .clip]
        let heard = Self.make(feed)
        let focus = AudioFocus(after: { $1() }), voice = NSObject()
        heard.followVoiceFloor(of: focus) { [weak heard] in
            guard let heard else { return }
            heard.update(tops: Self.tops("a"), mayPlay: !heard.voiceHoldsFloor, covered: heard.voiceHoldsFloor)
        }
        heard.update(tops: Self.tops("a"), mayPlay: true)
        focus.take(.voice, by: voice) { _ in }
        #expect(heard.isHeld)
        focus.release(by: voice, interrupted: true)
        heard.update(tops: Self.tops("a"), mayPlay: true)
        #expect(heard.isHeld && feed.started[0].playsOn == 0, "a call's end played the map")
        heard.update(tops: Self.tops("b"), mayPlay: true)
        #expect(heard.isPlaying && feed.started.count == 2)
    }

    // MARK: - Covers (#2839)

    /// A cover over the map holds the face on its frame — no end, no "none"
    /// for the scene, the halo stays — and its end plays it on: the same
    /// playback, no new start, without a camera move.
    @Test func aCoverHoldsTheFaceAndItsEndPlaysItOn() {
        let feed = Feed()
        feed.sounds = [PostID("a"): .clip]
        let heard = Self.make(feed)
        var faces: [String?] = []
        heard.onFaceChange = { id, _ in faces.append(id) }
        heard.update(tops: Self.tops("a"), mayPlay: true)
        heard.update(tops: Self.tops("a"), mayPlay: false, covered: true)
        let playback = feed.started[0]
        #expect(playback.holds == 1 && playback.ended.isEmpty)
        #expect(heard.isHeld && !heard.isPlaying && heard.faceID == "face-a")
        // The poll's next look under the same cover changes nothing.
        heard.update(tops: Self.tops("a"), mayPlay: false, covered: true)
        #expect(playback.holds == 1)

        heard.update(tops: Self.tops("a"), mayPlay: true)
        #expect(playback.playsOn == 1 && heard.isPlaying)
        #expect(feed.started.count == 1, "the cover's end started the clip again")
        #expect(faces == ["face-a"])
    }

    /// The three changed under the cover: the held face ends, and the cover's
    /// end plays the new largest, not the old.
    @Test func anotherPickUnderTheCoverPlaysTheNewFaceAfter() {
        let feed = Feed()
        feed.sounds = [PostID("a"): .clip, PostID("b"): .clip]
        let heard = Self.make(feed)
        heard.update(tops: Self.tops("a"), mayPlay: true)
        heard.update(tops: Self.tops("a"), mayPlay: false, covered: true)
        heard.update(tops: Self.tops("b", "a"), mayPlay: false, covered: true)
        #expect(feed.started[0].ended == [false])
        #expect(heard.current == nil && !heard.isHeld)
        heard.update(tops: Self.tops("b", "a"), mayPlay: true)
        #expect(feed.started.map(\.postID) == [PostID("a"), PostID("b")])
        #expect(feed.started[1].holds == 0 && feed.started[1].playsOn == 0)
    }

    /// Left while held (a push, the background): it ends, and the way back
    /// is a fresh start, as before.
    @Test func leavingWhileHeldEndsIt() {
        let feed = Feed()
        feed.sounds = [PostID("a"): .track]
        let heard = Self.make(feed)
        heard.update(tops: Self.tops("a"), mayPlay: true)
        heard.update(tops: Self.tops("a"), mayPlay: false, covered: true)
        heard.update(tops: Self.tops("a"), mayPlay: false)
        #expect(feed.started[0].ended == [false] && !heard.isHeld)
        heard.update(tops: Self.tops("a"), mayPlay: true)
        #expect(feed.started.count == 2 && feed.started[1].playsOn == 0)
    }

    /// Opened while held: the page gets a playing player.
    @Test func openingAHeldFacePlaysItOnFirst() {
        let feed = Feed()
        feed.sounds = [PostID("a"): .clip]
        let heard = Self.make(feed)
        heard.update(tops: Self.tops("a"), mayPlay: true)
        heard.update(tops: Self.tops("a"), mayPlay: false, covered: true)
        #expect(heard.takeForOpen(PostID("a")) === feed.started[0])
        #expect(feed.started[0].playsOn == 1 && feed.started[0].ended == [true])
        #expect(!heard.isHeld)
    }

    /// The viewer's speaker (#2929) reaches the face heard, its picture kept:
    /// no stop, no new start — and with nothing heard, nothing.
    @Test func theViewersMuteReachesTheFaceHeardOnly() {
        let feed = Feed()
        feed.sounds = [PostID("a"): .clip]
        let heard = Self.make(feed)
        heard.soundChoiceChanged()
        #expect(feed.started.isEmpty)
        heard.update(tops: Self.tops("a"), mayPlay: true)
        heard.soundChoiceChanged()
        #expect(feed.started.count == 1 && feed.started[0].soundChoices == 1)
        #expect(feed.started[0].ended.isEmpty && heard.isPlaying)
    }

    /// The app inactive and active again (Notification or Control Centre)
    /// is told at once; a presentation joining or leaving this window, a
    /// turn later and once; another window's, never.
    @Test func theCoversAreFollowed() async {
        let center = NotificationCenter()
        let window = UIWindow(), other = UIWindow()
        var changes = 0
        let watch = MapHeardCoverWatch(center: center, window: { window }) { changes += 1 }
        center.post(name: UIApplication.willResignActiveNotification, object: nil)
        center.post(name: UIApplication.didBecomeActiveNotification, object: nil)
        #expect(changes == 2)

        center.post(name: AppWindow.subviewsDidChange, object: window)
        center.post(name: AppWindow.subviewsDidChange, object: window)
        #expect(changes == 2, "told before the chain settled")
        #expect(await settle { changes == 3 })
        center.post(name: AppWindow.subviewsDidChange, object: other)
        // The main queue is in order: a turn the watch would have taken has
        // run by the time this one does.
        var turned = false
        DispatchQueue.main.async { turned = true }
        #expect(await settle { turned })
        #expect(changes == 3, "another window's presentation was told")
        withExtendedLifetime(watch) {}
    }
}
