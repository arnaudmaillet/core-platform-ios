import CoreModels
import FeedInterface
import Foundation
import MapKit
import MediaCore
import MediaCoreFixtures
@testable import MediaPlayback
import PostGrid
import Testing
import UIKit
@testable import Maps
@testable import MediaUI

/// One featured post of any type (#2610, the owner, 2026-11-29): text and
/// media share the bubble's one slot; a media post opens no bubble, its
/// marker grows half again and plays its clip live — the map's only player
/// — which holds while the map moves; the hero leaves from the grown marker
/// live, and a still marker flies its still.
///
/// This target never stands up an `MKMapView`: the pick, the bubble, the
/// clip and the hero's rules are asserted on their own pieces.
@MainActor
struct MapFeaturedPostTests {
    // MARK: - Fixtures

    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func pin(_ id: String, kind: MapPin.Kind) -> MapPin {
        MapPin(
            postID: PostID(id), latitude: 48.85, longitude: 2.35,
            thumbnailURL: kind == .text ? nil : URL(string: "mock://media/\(id)"), kind: kind
        )
    }

    private func post(_ id: String, kind: GalleryPost.Kind, pages: Int = 1) -> GalleryPost {
        let published = Int64((Self.now.timeIntervalSince1970 - 3_600) * 1000)
        guard kind != .text else {
            return GalleryPost(
                id: PostID(id), kind: .text, isRepost: false, thumbnailURL: nil, caption: "Golden hour",
                publishedAtMS: published, authorName: "Ava Moreau"
            )
        }
        let page = GalleryPost.MediaPage(thumbnailURL: URL(string: "mock://media/\(id)"))
        return GalleryPost(
            id: PostID(id), kind: kind, isRepost: false, pages: Array(repeating: page, count: pages),
            caption: "Golden hour at the pier", publishedAtMS: published, authorName: "Ava Moreau"
        )
    }

    /// A feed warm that answers as told and records what it was asked.
    private final class Warm: FeedPlaybackWarm {
        var mirrors = true
        var hasPicture = true
        private(set) var resumed = 0
        private(set) var mirrored = 0
        private(set) var ended: Bool?
        private(set) var paused = 0
        private(set) var unmirrored = 0
        func end(opened: Bool) { ended = opened }
        func pause() { paused += 1 }
        func unmirror(from surface: UIView) { unmirrored += 1 }
        func mirror(onto surface: UIView) -> Bool {
            mirrored += 1
            return mirrors
        }
        func resume(at seconds: TimeInterval?) { resumed += 1 }
    }

    /// A preview the clip plays in.
    private final class Host: MapFeaturedVideoHost {
        let videoRenderView = VideoRenderView()
        private(set) var shown: [Bool] = []
        func showLiveVideo(_ shown: Bool) { self.shown.append(shown) }
    }

    /// A playback whose starts and surface calls are recorded.
    @MainActor
    private final class Rig {
        var warms: [PostID: Warm] = [:]
        var started: [PostID] = []
        var gives = true
        var mirrors = true

        lazy var playback = MapFeaturedPlayback(
            start: { [unowned self] id in
                guard self.gives else { return nil }
                self.started.append(id)
                let warm = Warm()
                warm.mirrors = self.mirrors
                self.warms[id] = warm
                return warm
            }
        )

        /// Warms started and not ended: the players the map holds.
        var live: Int { warms.values.count { $0.ended == nil } }
    }

    // MARK: - One slot, any type

    /// Every marker speaks for its face's post, whatever its type — a lone
    /// pin's, a group's representative — and the pick is one for all: the
    /// nearest the centre wins, text or media.
    @Test func oneFeaturedPostOfEitherType() {
        typealias Map = MapsViewController
        #expect(Map.featuredPin(of: MapAnnotation(pin: pin("t", kind: .text)))?.postID == PostID("t"))
        #expect(Map.featuredPin(of: MapAnnotation(pin: pin("p", kind: .photo)))?.postID == PostID("p"))
        #expect(Map.featuredPin(of: MapAnnotation(pin: pin("v", kind: .video)))?.postID == PostID("v"))
        let group = MapComputedCluster(MapClusterEngine.Item(
            representative: pin("v", kind: .video), memberIDs: [PostID("v"), PostID("t")],
            latitude: 48.85, longitude: 2.35, place: nil
        ))
        #expect(Map.featuredPin(of: group)?.postID == PostID("v"), "a group led by a video is not featured by its face")
        let centre = CGPoint(x: 200, y: 300)
        let text = (id: PostID("t"), point: CGPoint(x: 200, y: 340))
        let video = (id: PostID("v"), point: CGPoint(x: 210, y: 300))
        #expect(MapCentrePick.pick(candidates: [text, video], centre: centre, current: nil) == PostID("v"))
        let photo = (id: PostID("p"), point: CGPoint(x: 200, y: 295))
        #expect(MapCentrePick.pick(candidates: [text, video, photo], centre: centre, current: nil) == PostID("p"))
    }

    /// The pick swaps between types past the give, and only then: a text
    /// post featured keeps the slot from a video 10 pt nearer; one 25 pt
    /// nearer takes it — and only a video plays in its grown marker.
    @Test func thePickSwapsBetweenTypesPastTheGive() {
        let centre = CGPoint(x: 200, y: 300)
        let text = (id: PostID("t"), point: CGPoint(x: 200, y: 330))
        let near = (id: PostID("v"), point: CGPoint(x: 200, y: 320))
        #expect(MapCentrePick.pick(candidates: [text, near], centre: centre, current: PostID("t")) == PostID("t"))
        let nearer = (id: PostID("v"), point: CGPoint(x: 200, y: 305))
        #expect(MapCentrePick.pick(candidates: [text, nearer], centre: centre, current: PostID("t")) == PostID("v"))
        typealias Map = MapsViewController
        #expect(Map.playsLive(post("v", kind: .video)))
        #expect(!Map.playsLive(post("t", kind: .text)), "a text post plays")
        #expect(!Map.playsLive(post("p", kind: .photo)), "a photo plays")
        #expect(!Map.playsLive(post("c", kind: .video, pages: 3)), "a carousel plays")
    }

    // MARK: - The grown marker

    private func grownMarker(_ kind: MapPin.Kind = .video, in window: UIWindow) -> MapAnnotationView {
        let view = MapAnnotationView(annotation: nil, reuseIdentifier: nil)
        view.configure(with: pin("v", kind: kind), imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()))
        view.center = CGPoint(x: 200, y: 400)
        window.addSubview(view)
        view.setFeatured(true, animated: false)
        return view
    }

    /// A grown marker keeps the area of a 168 pt square at its media's shape,
    /// clamped between 9:16 and 16:9; unknown is square.
    @Test func theGrownSizeKeepsTheSquaresAreaAtTheMediasShape() {
        typealias Halo = MapFeaturedHalo
        #expect(Halo.grownSize(aspect: nil, side: 56) == CGSize(width: 168, height: 168))
        #expect(Halo.grownSize(aspect: 1, side: 56) == CGSize(width: 168, height: 168))
        #expect(Halo.grownSize(aspect: 16.0 / 9, side: 56) == CGSize(width: 224, height: 126))
        #expect(Halo.grownSize(aspect: 9.0 / 16, side: 56) == CGSize(width: 126, height: 224))
        #expect(Halo.grownSize(aspect: 3, side: 56) == CGSize(width: 224, height: 126), "an over-wide media was not clamped")
        #expect(Halo.grownSize(aspect: 0.2, side: 56) == CGSize(width: 126, height: 224), "an over-tall media was not clamped")
    }

    /// The shape comes from the post, else the clip, else the picture; the
    /// post's default 1 says nothing.
    @Test func theShapeComesFromThePostThenTheClipThenThePicture() {
        typealias Map = MapsViewController
        let wide = GalleryPost(
            id: PostID("w"), kind: .video, isRepost: false, thumbnailURL: URL(string: "mock://media/w"),
            aspectRatio: 16.0 / 9, caption: "", publishedAtMS: 0
        )
        #expect(Map.mediaAspect(post: wide, videoSize: nil, imageSize: nil) == 16.0 / 9)
        let unsaid = post("u", kind: .video)
        #expect(Map.mediaAspect(post: unsaid, videoSize: CGSize(width: 720, height: 1280), imageSize: nil) == 0.5625)
        #expect(Map.mediaAspect(post: unsaid, videoSize: nil, imageSize: CGSize(width: 400, height: 300)) == 4.0 / 3)
        #expect(Map.mediaAspect(post: unsaid, videoSize: nil, imageSize: nil) == nil)
    }

    /// A media marker, featured, opens no bubble: it grows to its real size
    /// (sharp: no transform), about its place, and its card is what a clip
    /// plays in and the whole of it takes the tap. Square until its shape is
    /// known, then it morphs to it; taken back, it is 56 pt again, on its
    /// tile. A text marker keeps its bubble.
    @Test func aFeaturedMediaMarkerGrowsThenMorphsToItsShape() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.isHidden = false
        defer { window.isHidden = true }
        let view = grownMarker(in: window)
        let centre = view.card.center
        #expect(view.card.bounds.size == CGSize(width: 168, height: 168), "\(view.card.bounds)")
        #expect(view.card.transform == .identity, "the grown card is a scaled bitmap")
        #expect(view.featuredHalo.bubbleView == nil, "a media post opened a bubble")
        #expect(view.featuredMediaCard === view.card)
        view.featuredHalo.setGrownAspect(16.0 / 9, in: view, animated: false)
        #expect(view.card.bounds.size == CGSize(width: 224, height: 126), "it did not morph to its shape")
        #expect(view.card.center == centre, "the card left its place")
        #expect(view.card.transform == .identity)
        #expect(view.featuredHalo.bubbleHitFrame == view.card.frame, "the grown card does not take the tap")
        view.setFeatured(false, animated: false)
        #expect(view.card.bounds.size == CGSize(width: 56, height: 56) && !view.card.isReshaping)
        #expect(view.featuredMediaCard == nil)

        let text = MapAnnotationView(annotation: nil, reuseIdentifier: nil)
        text.configure(with: pin("t", kind: .text), imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()))
        window.addSubview(text)
        text.setFeatured(true, animated: false)
        #expect(text.featuredMediaCard == nil && text.card.bounds.width == 44, "a text marker grew")
    }

    /// A held-back phase of a move: what it is, the size it moves the card to,
    /// and how to end it.
    private struct Phase {
        let phase: MapFeaturedHalo.Phase
        let size: CGSize
        let end: (Bool) -> Void
        /// The clip's surface before and after the phase's changes.
        var surfaceBounds: CGRect = .zero
        var startTransform: CGAffineTransform = .identity
        var endTransform: CGAffineTransform = .identity
    }

    /// A featured video marker whose moves run phase by phase, by hand.
    private func steppedMarker(in window: UIWindow) -> (MapAnnotationView, () -> [Phase]) {
        let view = MapAnnotationView(annotation: nil, reuseIdentifier: nil)
        view.configure(with: pin("v", kind: .video), imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()))
        view.center = CGPoint(x: 200, y: 400)
        window.addSubview(view)
        var phases: [Phase] = []
        let card = view.card
        view.featuredHalo.animate = { phase, animations, completion in
            let before = card.videoRenderView.transform
            animations()
            var step = Phase(phase: phase, size: card.bounds.size, end: completion)
            step.surfaceBounds = card.videoRenderView.bounds
            step.startTransform = before
            step.endTransform = card.videoRenderView.transform
            phases.append(step)
        }
        return (view, { phases })
    }

    /// Marker → preview: a squeeze to 0.9×, then the grow spring out to the
    /// grown size; preview → marker: a swell to 1.05×, then the softer spring
    /// down. The late shape morph is the grow spring alone. The card is on
    /// its corner through every phase and back on its tile at the final
    /// settle — and the motion never touches the clip's visibility: no phase
    /// and no settle hides or reveals the surface. Phases are ended by hand.
    @Test func eachMoveAnticipatesThenSpringsAndLeavesTheClipAlone() throws {
        let motion = MapFeaturedHalo.motion
        #expect(motion == MapFeaturedHalo.Motion(
            squeeze: 0.9, squeezeDuration: 0.12, swell: 1.05, swellDuration: 0.1,
            grow: MapFeaturedHalo.Spring(damping: 0.65, duration: 0.45),
            shrink: MapFeaturedHalo.Spring(damping: 0.8, duration: 0.4)
        ))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.isHidden = false
        defer { window.isHidden = true }
        let (view, phases) = steppedMarker(in: window)
        let surface = view.card.videoRenderView

        view.setFeatured(true, animated: true)
        #expect(phases().map(\.phase) == [.anticipation(motion.squeezeDuration)])
        #expect(phases()[0].size == CGSize(width: 50, height: 50), "the marker did not squeeze to 0.9×")
        let shown = (surface.isHidden, surface.alpha)
        #expect(view.card.isReshaping)
        // A shape learnt during the squeeze is the spring's target, not a cut.
        view.featuredHalo.setGrownAspect(9.0 / 16, in: view, animated: true)
        #expect(phases().count == 1, "a shape learnt mid-squeeze cut the squeeze")
        phases()[0].end(true)
        #expect(phases().map(\.phase).last == .spring(motion.grow))
        #expect(phases()[1].size == CGSize(width: 126, height: 224))
        #expect(view.card.isReshaping)
        phases()[1].end(true)
        view.featuredHalo.setGrownAspect(1, in: view, animated: true)
        phases()[2].end(true)
        #expect(view.card.bounds.size == CGSize(width: 168, height: 168))
        #expect(!view.card.isReshaping)
        #expect((surface.isHidden, surface.alpha) == shown, "the grow changed the clip's visibility")

        view.featuredHalo.setGrownAspect(16.0 / 9, in: view, animated: true)
        #expect(phases().last?.phase == .spring(motion.grow), "the late morph anticipated or took another spring")
        #expect(phases().last?.size == CGSize(width: 224, height: 126))
        phases().last?.end(true)
        #expect((surface.isHidden, surface.alpha) == shown, "the morph changed the clip's visibility")

        let before = phases().count
        view.setFeatured(false, animated: true)
        #expect(phases()[before].phase == .anticipation(motion.swellDuration))
        #expect(phases()[before].size == CGSize(width: 235, height: 132), "the card did not swell to 1.05×")
        phases()[before].end(true)
        #expect(phases().last?.phase == .spring(motion.shrink))
        #expect(phases().last?.size == CGSize(width: 56, height: 56))
        phases().last?.end(true)
        #expect(!view.card.isReshaping && view.featuredHalo.isMoving == false)
    }

    /// The clip's surface renders through a grow: its bounds are laid out
    /// once at the size it frames and never change through the move — only
    /// its transform does, a uniform scale that starts as the marker's
    /// aspect-fill of the 56 pt square and ends at 1; a shape learnt
    /// mid-squeeze re-lays it once at the new size, posed to the card as it
    /// is. At rest it fills the card the ordinary way again.
    @Test func theClipsSurfaceOnlyTransformsThroughAGrow() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.isHidden = false
        defer { window.isHidden = true }
        let (view, phases) = steppedMarker(in: window)
        let surface = view.card.videoRenderView
        view.setFeatured(true, animated: true)
        let squeeze = try #require(phases().first)
        let square = CGSize(width: 168, height: 168)
        #expect(squeeze.surfaceBounds.size == square, "the surface is not laid out at the grown size")
        let start = MapFeaturedHalo.liveScale(card: CGSize(width: 56, height: 56), framing: square)
        #expect(abs(squeeze.startTransform.a - start) < 0.001 && squeeze.startTransform.a == squeeze.startTransform.d,
                "the surface does not start as the marker's aspect-fill")
        #expect(abs(squeeze.endTransform.a - 50.0 / 168) < 0.001, "the surface did not follow the squeeze")
        squeeze.end(true)
        let spring = try #require(phases().last)
        #expect(spring.surfaceBounds == squeeze.surfaceBounds, "the surface's bounds changed through the grow")
        #expect(spring.endTransform == .identity)
        spring.end(true)
        #expect(surface.transform == .identity && surface.frame == view.card.bounds,
                "the surface does not fill the card at rest")

        // A shape learnt mid-squeeze: laid out once at the new size, posed
        // to the card as it is (50 pt), then the spring.
        view.setFeatured(false, animated: false)
        view.setFeatured(true, animated: true)
        view.featuredHalo.setGrownAspect(9.0 / 16, in: view, animated: true)
        phases().last?.end(true)
        let tall = try #require(phases().last)
        #expect(tall.surfaceBounds.size == CGSize(width: 126, height: 224))
        let posed = MapFeaturedHalo.liveScale(card: CGSize(width: 50, height: 50), framing: CGSize(width: 126, height: 224))
        #expect(abs(tall.startTransform.a - posed) < 0.001, "the re-laid surface jumped")
        #expect(tall.endTransform == .identity)
    }

    /// Playback is the pick's and the map's, never the motion's: with a grow
    /// that never settles, the clip still starts at the pick, shows once its
    /// layer draws, and pauses on a map move; settling the grow afterwards
    /// changes nothing about it.
    @Test func playbackIsIndependentOfTheGrow() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.isHidden = false
        defer { window.isHidden = true }
        let (view, phases) = steppedMarker(in: window)
        let rig = Rig()
        let surface = view.card.videoRenderView
        view.setFeatured(true, animated: true)          // the grow starts, never settles
        rig.playback.play(PostID("v"), on: view.card)   // the pick, meanwhile
        let warm = try #require(rig.warms[PostID("v")])
        #expect(warm.resumed == 1 && rig.playback.isPlaying, "the clip waited for the grow")
        #expect(!surface.isHidden, "the surface waits for the grow, not for its layer")
        surface.drawnFirstFrameOverride = true
        surface.revealWhenDrawn()
        #expect(surface.alpha == 1, "the drawn clip did not come up mid-grow")
        rig.playback.pause()                             // the map moves
        #expect(warm.paused == 1 && !rig.playback.isPlaying)
        let state = (warm.resumed, warm.paused, warm.ended, rig.playback.isPlaying, surface.isHidden, surface.alpha)
        for step in phases() { step.end(true) }
        phases().last?.end(true)
        #expect((warm.resumed, warm.paused, warm.ended, rig.playback.isPlaying, surface.isHidden, surface.alpha) == state,
                "a settle changed the clip")
    }

    /// A move turned round halfway goes from where the card is: no
    /// anticipation, straight onto the other spring; the superseded move's
    /// later phases never run, and its settle does not end the new one.
    @Test func aMoveTurnedRoundStartsFromTheCurrentSize() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.isHidden = false
        defer { window.isHidden = true }
        let (view, phases) = steppedMarker(in: window)
        view.setFeatured(true, animated: true)
        phases()[0].end(true)                       // squeezed; the grow spring runs
        #expect(phases().count == 2)
        view.setFeatured(false, animated: true)     // turned round mid-spring
        #expect(phases().count == 3)
        #expect(phases()[2].phase == .spring(MapFeaturedHalo.motion.shrink), "the turn anticipated")
        phases()[1].end(false)                       // the superseded grow ends
        #expect(view.card.isReshaping, "the superseded move's settle ended the new one")
        #expect(phases().count == 3, "the superseded move ran another phase")
        phases()[2].end(true)
        #expect(!view.card.isReshaping && view.card.bounds.size == CGSize(width: 56, height: 56))
    }

    /// At any grown size and shape the card is the marker made larger: the
    /// marker's ring (its width, its corner) and the tile's own corners — the
    /// same squircle at 1:1, 16:9 and 9:16, never a larger or stretched one —
    /// with the media inset by the ring.
    @Test func theGrownCardKeepsTheMarkersRingAndCorners() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.isHidden = false
        defer { window.isHidden = true }
        // The tile's corner on its diagonal: 2^(-1/n) of the half side from
        // the centre, n = 2.6.
        let diagonal = 28 - 28 * pow(2, -1 / 2.6)
        for aspect in [1, 16.0 / 9, 9.0 / 16] as [CGFloat] {
            let view = grownMarker(in: window)
            view.featuredHalo.setGrownAspect(aspect, in: view, animated: false)
            let card = view.card
            let ring = card.ringView
            let content = card.debugContentView
            #expect(card.bounds.size == MapFeaturedHalo.grownSize(aspect: aspect, side: 56))
            #expect(ring.frame == card.bounds && content.frame == card.bounds)
            #expect(ring.layer.borderWidth == PinCardView.ringWidth, "the ring is not the marker's at \(aspect)")
            #expect(ring.layer.cornerRadius == PinCardView.Face.media.cornerRadius, "the ring's corner grew at \(aspect)")
            let mask = try #require((content.layer.mask as? CAShapeLayer)?.path, "no tile mask at rest at \(aspect)")
            #expect((ring.layer.mask as? CAShapeLayer)?.path == mask, "the ring is not on the tile at \(aspect)")
            let size = card.bounds.size
            // Every corner is the tile's: just inside its diagonal point is
            // inside, just outside is out — whatever the card's size.
            for corner in [CGPoint.zero, CGPoint(x: size.width, y: 0), CGPoint(x: 0, y: size.height),
                           CGPoint(x: size.width, y: size.height)] {
                let inward = CGPoint(x: corner.x == 0 ? 1 : -1, y: corner.y == 0 ? 1 : -1)
                func at(_ distance: CGFloat) -> CGPoint {
                    CGPoint(x: corner.x + inward.x * distance, y: corner.y + inward.y * distance)
                }
                #expect(mask.contains(at(diagonal + 0.4)), "the corner at \(corner) is not the tile's at \(aspect)")
                #expect(!mask.contains(at(diagonal - 0.4)), "the corner at \(corner) is rounder than the tile's at \(aspect)")
            }
            // Straight along each side, at its edge.
            #expect(mask.contains(CGPoint(x: size.width / 2, y: 0.5)) && mask.contains(CGPoint(x: 0.5, y: size.height / 2)))
            let media = card.imageView.convert(card.imageView.bounds, to: card)
            #expect(media == card.bounds, "the media does not run under the ring")
            view.removeFromSuperview()
        }
    }

    // MARK: - The clip

    /// The clip holds while the map moves and plays on at the rest: one
    /// player, never started again, paused and played on through the warm —
    /// the feed's pool, one clock — no jump.
    @Test func theClipHoldsWhileTheMapMovesAndPlaysOnAtRest() throws {
        let rig = Rig()
        let host = Host()
        rig.playback.play(PostID("v"), on: host)
        let warm = try #require(rig.warms[PostID("v")])
        #expect(warm.resumed == 1, "a preroll was not played on")
        #expect(rig.playback.isAttached && host.shown == [true])
        #expect(rig.playback.isPlaying && rig.playback.holds(PostID("v")))
        rig.playback.pause()
        #expect(warm.paused == 1 && !rig.playback.isPlaying, "the clip played on under a moving map")
        rig.playback.play(PostID("v"), on: host)
        #expect(warm.resumed == 2 && rig.playback.isPlaying)
        #expect(rig.started == [PostID("v")], "the rest started the clip again")
        #expect(warm.ended == nil)
    }

    /// Another post's pick stops the clip before it: one player at a time,
    /// the old preview back on its picture.
    @Test func oneClipAtATime() {
        let rig = Rig()
        let first = Host(), second = Host()
        rig.playback.play(PostID("a"), on: first)
        rig.playback.play(PostID("b"), on: second)
        #expect(rig.warms[PostID("a")]?.ended == false, "the first clip kept its player")
        #expect(rig.warms[PostID("a")]?.unmirrored == 1 && first.shown == [true, false])
        #expect(rig.live == 1 && rig.playback.holds(PostID("b")) && !rig.playback.holds(PostID("a")))
        rig.playback.stop()
        #expect(rig.live == 0 && second.shown == [true, false])
    }

    /// A clip the map moves on before it drew a frame is let go — the rest
    /// starts it again — and nothing to play leaves the picture as it is.
    @Test func aClipWithNoPictureYetIsLetGoAndNoneLeavesThePicture() {
        let rig = Rig()
        rig.mirrors = false
        let host = Host()
        rig.playback.play(PostID("v"), on: host)
        #expect(!rig.playback.isAttached)
        rig.playback.pause()
        #expect(rig.warms[PostID("v")]?.ended == false && rig.live == 0)
        rig.gives = false
        let still = Host()
        rig.playback.play(PostID("p"), on: still)
        #expect(still.shown.isEmpty && !rig.playback.holds(PostID("p")))
    }

    // MARK: - The hero

    /// A tap on the preview hands the running clip to the post: not ended,
    /// the map no longer holds it, and the landing's stop takes the
    /// preview's surface off the page's player without ending it. Only the
    /// featured post's clip can be handed over.
    @Test func theOpenTakesTheRunningClip() throws {
        let rig = Rig()
        let host = Host()
        rig.playback.play(PostID("v"), on: host)
        #expect(rig.playback.handOff(PostID("other")) == nil)
        let handed = try #require(rig.playback.handOff(PostID("v")))
        #expect(handed === rig.warms[PostID("v")])
        #expect(!rig.playback.holds(PostID("v")) && rig.warms[PostID("v")]?.ended == nil)
        rig.playback.stop()
        #expect(rig.warms[PostID("v")]?.unmirrored == 1, "the preview stayed on the page's player")
        #expect(rig.warms[PostID("v")]?.ended == nil, "the landing ended the page's player")
    }

    /// The flight carries the warm live only from the featured preview, once
    /// it has a picture; a still marker flies its still, and its video starts
    /// at the destination.
    @Test func onlyThePreviewFliesLive() {
        #expect(MapPinZoomSource.fliesWarm(fromFeaturedPreview: true, hasPicture: true))
        #expect(!MapPinZoomSource.fliesWarm(fromFeaturedPreview: true, hasPicture: false))
        #expect(!MapPinZoomSource.fliesWarm(fromFeaturedPreview: false, hasPicture: true), "a still marker flew live")
        #expect(!MapPinZoomSource.fliesWarm(fromFeaturedPreview: false, hasPicture: false))
    }

    /// A card adopting a live clip keeps its still until the clip's layer has
    /// drawn (#2610: four black frames at the take-off): its surface paints
    /// no ground and stays transparent over the cover, then fades in. The
    /// layer's readiness is injected: no player here.
    @Test func aCardAdoptingLiveMediaKeepsItsStillUntilTheLayerDraws() {
        let card = PinCardView(frame: CGRect(x: 0, y: 0, width: 56, height: 56))
        card.markAsTransitionCard()
        card.setFace(.media)
        card.imageView.image = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        }
        let surface = card.videoRenderView
        surface.drawnFirstFrameOverride = false
        card.adoptZoomLiveMedia { _ in true }
        card.fadeInAdoptedLiveMedia(over: 0.3)
        #expect(surface.alpha == 0, "the live surface covers the still before its layer drew")
        #expect(!surface.paintsOpaqueGround && surface.backgroundColor == .clear, "the surface paints a black ground")
        #expect(!card.imageView.isHidden && card.imageView.image != nil, "the still is gone")
        surface.drawnFirstFrameOverride = true
        surface.revealWhenDrawn()
        #expect(surface.alpha == 1, "the live clip never came up")
    }

    /// The flight leaves from the grown marker's real frame — 224 × 126 for
    /// a 16:9 clip, about its place — and lands on it; without one the
    /// marker's square stands.
    @Test func theHeroLeavesFromTheGrownMarkersFrame() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let view = grownMarker(in: window)
        view.featuredHalo.setGrownAspect(16.0 / 9, in: view, animated: false)
        let card = try #require(view.featuredMediaCard)
        #expect(MapPinZoomSource.previewFrame(card, in: window) == CGRect(x: 88, y: 337, width: 224, height: 126))
        #expect(MapPinZoomSource.previewFrame(nil, in: window) == nil)
    }

    // MARK: - The HUD's counts

    /// At rest, at most one player and no marker advancing: a field of
    /// still markers beside the featured clip, through a swap of picks.
    @Test func atRestOnePlayerAtMostAndNoMarkerAdvances() throws {
        let forced = AnimatedIconView.forcedPolicy
        AnimatedIconView.forcedPolicy = .full
        defer { AnimatedIconView.forcedPolicy = forced }
        let rig = Rig()
        let pipeline = ImagePipeline(fetcher: PlaceholderImageFetcher())
        let sheet = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 8)).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 64, height: 8))
        }
        let art = AnimatedIconArt.sheet(AnimatedIconSheet(sheet: sheet, frameCount: 8, columns: 8, frameDuration: 0.1))
        let markers = (0..<6).map { index -> MapAnnotationView in
            let view = MapAnnotationView(annotation: nil, reuseIdentifier: nil)
            view.configure(with: pin("m\(index)", kind: .video), imagePipeline: pipeline)
            view.card.setPreviewSheet((art, index))
            return view
        }
        for id in ["a", "b", "c"] {
            rig.playback.play(PostID(id), on: Host())
            #expect(rig.live <= 1, "\(rig.live) players at rest")
            let advancing = try markers.count { try #require(($0.card.debugPreviewSheetFace as? AnimatedIconView)).isAnimating }
            #expect(advancing == 0, "\(advancing) markers advance at rest")
        }
        rig.playback.pause()
        #expect(!rig.playback.isPlaying, "the clip played on under a moving map")
    }
}
