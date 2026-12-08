import CoreModels
import CoreVideo
import FeedInterface
import Testing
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
    /// covered or left (`mayPlay` false), and a stop asked outright.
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
        #expect(feed.started[1].ended == [false], "a covered map kept the player")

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
        let center = NotificationCenter()
        let heard = Self.make(Feed())
        var changes = 0
        heard.followVoiceFloor(on: center) { changes += 1 }
        center.post(name: AudioFocus.voiceDidTake, object: nil)
        #expect(heard.voiceHoldsFloor && changes == 1)
        center.post(name: AudioFocus.voiceDidRelease, object: nil)
        #expect(!heard.voiceHoldsFloor && changes == 2)
    }
}
