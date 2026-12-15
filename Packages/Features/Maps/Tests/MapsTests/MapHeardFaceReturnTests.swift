import CoreModels
import CoreVideo
import FeedInterface
import Testing
import UIKit
@testable import Maps

/// A reader opened from the heard face closes home to it live (#2926): the
/// face's player is kept while the viewer reads on, and the face adopts it
/// at the landing instead of starting another.
@MainActor
struct MapHeardFaceReturnTests {
    private final class Return: FeedHeardReturn {
        let landed: Playback
        private(set) var shows: [Bool] = []
        private(set) var began = 0
        private(set) var abandoned = 0
        private(set) var released = 0
        private(set) var crossed: [CGFloat] = []

        init(_ landed: Playback) { self.landed = landed }

        func readerShowsOpenedPost(_ shows: Bool) { self.shows.append(shows) }
        func beginArrival() -> UIView? {
            began += 1
            return UIView()
        }
        func crossArrival(_ share: CGFloat) { crossed.append(share) }
        func abandonArrival() { abandoned += 1 }
        func land() -> (any FeedHeardPlayback)? { began > abandoned ? landed : nil }
        func release() { released += 1 }
    }

    private final class Playback: FeedHeardPlayback {
        let sound = FeedHeardSound.clip
        private(set) var ended: [Bool] = []
        var kept: Return?
        var onFrame: ((CVPixelBuffer) -> Void)?
        var hasPicture: Bool { true }
        func fadeSound(to level: Float, over duration: TimeInterval) {}
        func makeLiveView() -> UIView? { nil }
        func end(opened: Bool) { ended.append(opened) }
        func mirror(onto surface: UIView) -> Bool { false }
        func resume(at seconds: TimeInterval?) {}
        func pause() {}
        func unmirror(from surface: UIView) {}
        func hold() {}
        func playOn() {}
        func keepForReturn() -> (any FeedHeardReturn)? { kept }
        func soundChoiceChanged() {}
    }

    private static let top = [MapHeardFace.Top(faceID: "face-a", postID: PostID("a"))]

    /// The heard face's playback, opened and kept, and how many starts the
    /// feed saw.
    private static func opened() -> (MapHeardFace, Return, () -> Int) {
        var starts = 0
        let first = Playback()
        let kept = Return(Playback())
        first.kept = kept
        let heard = MapHeardFace(sound: { _ in .clip }, start: { _ in
            starts += 1
            return starts == 1 ? first : Playback()
        })
        heard.update(tops: top, mayPlay: true)
        _ = heard.takeForOpen(PostID("a"), keepingForReturn: true)
        #expect(first.ended.isEmpty, "a kept playback was ended as opened")
        return (heard, kept, { starts })
    }

    @Test func theReaderParksAndRejoinsTheKeptFace() {
        let (heard, kept, _) = Self.opened()
        heard.readerShows(PostID("a"))
        heard.readerShows(PostID("b"))
        heard.readerShows(PostID("a"))
        #expect(kept.shows == [true, false, true])
    }

    @Test func aLiveCloseIsAdoptedByTheFaceWithoutAStart() {
        let (heard, kept, starts) = Self.opened()
        #expect(heard.beginArrival() != nil)
        heard.crossArrival(0.4)
        let crossed: [CGFloat] = [0.4]
        #expect(kept.crossed == crossed)

        heard.update(tops: Self.top, mayPlay: true) // The map back: the face is heard again.
        #expect(starts() == 1, "the face started another player instead of adopting the one it landed on")
        #expect(heard.current?.playback === kept.landed)
        #expect(heard.kept == nil)
    }

    @Test func aCloseThatNeverFlewLiveStartsAsAlways() {
        let (heard, kept, starts) = Self.opened()
        heard.update(tops: Self.top, mayPlay: true)
        #expect(starts() == 2)
        heard.releaseKept()
        #expect(kept.released == 1)
    }

    @Test func aNewOpenLetsTheKeptFaceGo() {
        let (heard, kept, _) = Self.opened()
        heard.update(tops: Self.top, mayPlay: true)
        _ = heard.takeForOpen(PostID("a"), keepingForReturn: false)
        #expect(kept.released == 1)
    }
}
