import CoreModels
import FeedInterface
import Foundation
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
/// This target never stands up a map: the pick, the bubble, the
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

    // MARK: - The HUD's counts

}
