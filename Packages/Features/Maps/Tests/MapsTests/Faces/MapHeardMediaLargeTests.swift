import CacheKit
import CoreGraphics
import CoreVideo
import Foundation
import MediaCore
import Synchronization
import Testing
@testable import Maps

/// The heard media large (#2811; the map's own since #2944): the first of the
/// three a third of the screen wide in 4:5 when its post is a media; the
/// other two no larger since #2982 (the top three are no longer a size), text
/// posts and every other face as today.
struct MapHeardMediaLargeTests {
    /// One face `a` at `tier`: a media (a square shape, a picture of
    /// `aspect`) or a text post (a circle), with the media sizes of a
    /// `width` screen, or none (no screen width yet: the discs' sizes).
    func model(
        tier: PlacementTier, media: Bool = true, aspect: MapFaceAspect = .portrait, width: Double? = 402
    ) -> MapFacesModel {
        var config = PlacementConfig()
        config.topMediaDiameters = width.map { PlacementTopThree.mediaDiameters(screenWidth: $0) }
        var model = MapFacesModel(placement: config)
        model.upsert(id: "a", coordinate: PlacementFixtures.paris.coordinate, priority: .init(rank: .rest),
                     isLocked: false, shape: media ? .square : .circle)
        model.setPicture(cell: 1, aspect: media ? aspect : .square, for: "a", at: 0)
        model.apply(layout(tier), at: 0)
        model.step(at: 5)
        return model
    }

    func layout(_ tier: PlacementTier) -> PlacementLayout {
        PlacementLayout(entries: [PlacementEntry(id: "a", tier: tier, offset: .zero)], region: .world, considered: 1)
    }

    func frame(_ model: MapFacesModel) throws -> CGRect {
        try #require(model.slot(of: "a") { _ in MapFacePlaced(point: CGPoint(x: 200, y: 400), scale: 1) }).frame
    }

    @Test(arguments: [375.0, 402, 440])
    func theHeardMediaIsAThirdOfTheScreenWideIn45(width: Double) throws {
        let frame = try frame(model(tier: .topFirst, width: width))
        #expect(abs(frame.width - width / 3) < 0.01)
        #expect(abs(frame.height - width / 3 * 5 / 4) < 0.01)
    }

    @Test func aLandscapeMediaTakesTheSameArea() throws {
        let portrait = try frame(model(tier: .topFirst))
        let landscape = try frame(model(tier: .topFirst, aspect: .landscape))
        #expect(abs(landscape.width - portrait.height) < 0.01 && abs(landscape.height - portrait.width) < 0.01)
        let square = try frame(model(tier: .topFirst, aspect: .square))
        #expect(abs(square.width * square.height - portrait.width * portrait.height) < 0.5)
    }

    /// One seat (#2982, the owner 2026-12-16: the top three are no longer a
    /// size): only the heard media takes a media size; ranks 2–3 keep their
    /// discs' sizes, a screen width or not.
    @Test func onlyTheHeardMediaTakesAMediaSize() throws {
        #expect(PlacementTopThree.mediaDiameters(screenWidth: 402).count == 1)
        for tier in [PlacementTier.topSecond, .topThird] {
            #expect(try frame(model(tier: tier)) == frame(model(tier: tier, width: nil)), "\(tier)")
        }
    }

    @Test func aTextPostAndTheFacesBelowTheThreeKeepTodaysSize() throws {
        for tier in [PlacementTier.topFirst, .topSecond, .topThird] {
            #expect(try frame(model(tier: tier, media: false)) == frame(model(tier: tier, media: false, width: nil)))
        }
        for tier in [PlacementTier.large, .medium, .small] {
            #expect(try frame(model(tier: tier)) == frame(model(tier: tier, width: nil)))
        }
    }

    @Test func withoutAScreenWidthTheMediaTakeTheDiscsSizesExactly() throws {
        let config = PlacementConfig()
        #expect(config.topMediaDiameters == nil)
        for tier in PlacementTier.allCases {
            #expect(config.radius(of: tier, media: true) == config.radius(of: tier))
        }
        // Rank 1 in 4:5 at its 88 pt square's area, as #2785 left it.
        let frame = try frame(model(tier: .topFirst, width: nil))
        #expect(abs(frame.width - 78.7) < 0.1 && abs(frame.height - 98.4) < 0.1)
    }

    /// The size follows the halo: the face that becomes the first grows to
    /// the heard size on the springs, and gives it back when it stops being
    /// the first.
    @Test func theSizeFollowsTheFirstPlace() throws {
        var model = model(tier: .topSecond)
        let second = try frame(model)
        model.apply(layout(.topFirst), at: 5)
        model.step(at: 5.05)
        let growing = try frame(model)
        model.step(at: 10)
        let first = try frame(model)
        #expect(growing.width > second.width && growing.width < first.width, "it grows on the springs")
        #expect(abs(first.width - 134) < 0.01)
        model.apply(layout(.topSecond), at: 10)
        model.step(at: 15)
        #expect(abs(try frame(model).width - second.width) < 0.01)
    }

    /// The heard media's corner is a little tighter (the owner, 2026-12-10:
    /// "réduire un peu le radius, garder l'effet ellipse"), by its size since
    /// #2949: a tighter super-ellipse, never a straight corner; its springs
    /// carry the tile's corner, the size draws it; a text post stays round.
    @Test func theHeardMediaHasATighterCorner() throws {
        #expect(abs(MapFaceShape.exponent(corner: MapFaceShape.squareCorner) - MapFaceShape.tileExponent) < 1e-9)
        #expect(MapFaceShape.exponent(corner: 1) == 2)
        #expect(MapFaceShape.exponent(corner: 0.1) == MapFaceShape.exponent(corner: MapFaceShape.squarestCorner))
        var config = PlacementConfig.map
        config.topMediaDiameters = PlacementTopThree.mediaDiameters(screenWidth: 402)
        var model = MapFacesModel(placement: config)
        model.upsert(id: "a", coordinate: PlacementFixtures.paris.coordinate, priority: .init(rank: .rest),
                     isLocked: false, shape: .square)
        model.setPicture(cell: 1, aspect: .portrait, for: "a", at: 0)
        model.apply(layout(.topFirst), at: 0)
        model.step(at: 5)
        let first = try #require(model.records["a"])
        #expect(abs(first.current.corner - MapFaceShape.squareCorner) < 1e-6, "the springs carry the tile's")
        let slot = try #require(model.slot(of: "a") { _ in MapFacePlaced(point: .zero, scale: 1) })
        let short = min(slot.halves.width, slot.halves.height)
        let heard = MapFaceShape.exponent(corner: slot.corner / short)
        #expect(heard > MapFaceShape.tileExponent, "\(heard)")
        #expect(heard < MapFaceShape.exponent(corner: MapFaceShape.squarestCorner), "never the squarest: \(heard)")
        let text = try #require(self.model(tier: .topFirst, media: false).records["a"])
        #expect(text.current.corner == 1, "a text post stays a circle")
    }

    /// The placement reserves the larger rectangle.
    @Test func thePlacementReservesTheHeardSize() {
        var config = PlacementConfig()
        config.topMediaDiameters = PlacementTopThree.mediaDiameters(screenWidth: 402)
        #expect(config.radius(of: .topFirst, media: true) * 2 > 140)
        #expect(config.largestTopRadius == config.radius(of: .topFirst, media: true))
        #expect(config.radius(of: .topFirst, media: false) == 44)
    }

    /// The owner's recording (2026-12-10): stepping in Paris got stuck on the
    /// large face — a step reached a post it covers and was sent back to it.
    /// A post hidden by the heard face itself is the focus; one hidden by any
    /// other face goes to its hider, as before.
    @Test func aPostTheHeardFaceHidesTakesTheFocus() {
        #expect(MapSnappedFocus.shown("h", drawn: ["big"], hider: "big", first: "big") == "h")
        #expect(MapSnappedFocus.shown("h", drawn: ["big", "other"], hider: "other", first: "big") == "other")
        #expect(MapSnappedFocus.shown("h", drawn: ["h"], hider: nil, first: "big") == "h")
        #expect(MapSnappedFocus.shown("h", drawn: [], hider: nil, first: "big") == nil)
    }

    /// The heard face keeps its crown's room off the free map's edge (#2982,
    /// r25, the owner 2026-12-17; the margin of the owner's recording,
    /// 2026-12-10, within it): a satellite ring round it (#2995: no pill
    /// over it), else the step recentres.
    @Test func theHeardFaceKeepsItsCrownsRoomOffTheEdge() {
        let free = CGRect(x: 0, y: 100, width: 402, height: 600)
        let spot = CGPoint(x: 201, y: 400)
        let face = CGSize(width: 67, height: 84)
        let tuning = MapSnappedNavTuning.standard
        let ring = tuning.crownRingRoom
        #expect(ring == 66)
        // In the 20 % zone (from x 80.4), the face and its margin inside, but
        // no room for the W satellites: it recentres.
        let tight = CGPoint(x: 100, y: 400)
        #expect(tight.x > free.width * 0.2 && tight.x - face.width > tuning.faceMargin && tight.x - face.width < ring)
        #expect(MapSnappedCamera.centre(target: tight, spot: spot, free: free, viewCentre: spot, face: face) != nil)
        // In the zone (from y 220), the face inside, but no room for the N
        // satellites over it (r24: `edge`): it recentres.
        let high = CGPoint(x: 201, y: 240)
        #expect(high.y - face.height - free.minY > tuning.faceMargin)
        #expect(high.y - face.height - ring < free.minY)
        #expect(MapSnappedCamera.centre(target: high, spot: spot, free: free, viewCentre: spot, face: face) != nil)
        // With the crown's room: it stays.
        let roomy = CGPoint(x: face.width + ring + 2, y: 400)
        #expect(MapSnappedCamera.centre(target: roomy, spot: spot, free: free, viewCentre: spot, face: face) == nil)
        #expect(MapSnappedCamera.crownRoom(at: roomy, face: face) == CGRect(
            x: 2, y: 400 - 84 - 66, width: 2 * (67 + 66), height: 2 * (84 + 66)
        ))
    }

    /// A heard face chosen at rest (after a zoom out) against the edge: the
    /// least move that brings it a margin inside, no recentring (the owner's
    /// recording, 2026-12-10).
    @Test func aFaceChosenAtRestIsNudgedOffTheEdge() throws {
        let free = CGRect(x: 0, y: 100, width: 402, height: 600)
        let face = CGSize(width: 67, height: 84)
        let shift = try #require(MapSnappedCamera.nudge(
            target: CGPoint(x: 60, y: 150), face: face, free: free, margin: 16
        ))
        #expect(shift.dx == 60 - (67 + 16) && shift.dy == 150 - (100 + 84 + 16), "just enough, left and up")
        #expect(MapSnappedCamera.nudge(target: CGPoint(x: 201, y: 400), face: face, free: free, margin: 16) == nil)
        #expect(MapSnappedCamera.nudge(target: CGPoint(x: 60, y: 150), face: .zero, free: free, margin: 16) == nil)
        let right = try #require(MapSnappedCamera.nudge(
            target: CGPoint(x: 395, y: 400), face: face, free: free, margin: 16
        ))
        #expect(right.dx == 395 - (402 - 67 - 16) && right.dy == 0)
    }

    /// Option 1 (the owner, 2026-12-10: no second movement after a zoom out):
    /// the heard face against the edge grows away from it, a margin inside,
    /// on its springs — the camera stays.
    @Test func theHeardFaceGrowsAwayFromTheEdge() throws {
        let free = CGRect(x: 0, y: 100, width: 402, height: 600)
        let shift = try #require(MapFacesModel.edgeShift(
            centre: CGPoint(x: 60, y: 400), halves: CGSize(width: 67, height: 84), free: free, margin: 16
        ))
        #expect(shift.dx == (67 + 16) - 60 && shift.dy == 0, "inward, just enough")
        #expect(MapFacesModel.edgeShift(
            centre: CGPoint(x: 201, y: 400), halves: CGSize(width: 67, height: 84), free: free, margin: 16
        ) == nil)
        var model = model(tier: .topFirst)
        let before = try frame(model)
        model.setEdgeShift(("a", CGVector(dx: 23, dy: -5)), at: 10)
        model.step(at: 15)
        let after = try frame(model)
        #expect(abs(after.midX - before.midX - 23) < 0.01 && abs(after.midY - before.midY + 5) < 0.01)
        model.setEdgeShift(("other", CGVector(dx: 40, dy: 0)), at: 15)
        model.step(at: 20)
        #expect(abs(try frame(model).midX - before.midX) < 0.01, "another face's shift moves nothing here")
    }

    /// The comfort zone keeps the heard face wholly inside the free map.
    @Test func theComfortZoneKeepsTheLargerFaceInside() {
        let free = CGRect(x: 0, y: 0, width: 402, height: 300)
        let spot = CGPoint(x: 201, y: 150)
        // Inside the 20% zone, its crown's grid round a point (#2994: the
        // least middle key, ±33 pt, and a cell round it, 99 pt) inside the
        // free map; a 134 × 168 face there would take its grid past the
        // free map's bottom edge.
        let target = CGPoint(x: 201, y: 195)
        #expect(MapSnappedCamera.centre(target: target, spot: spot, free: free, viewCentre: spot) == nil)
        let moved = MapSnappedCamera.centre(
            target: target, spot: spot, free: free, viewCentre: spot, face: CGSize(width: 67, height: 84)
        )
        #expect(moved == CGPoint(x: 201, y: 195))
    }
}

/// The heard face's sharp cover (#2811): loaded at the heard size, the next
/// ones fetched ahead, drawn through the live path till the clip's frame.
@MainActor
struct MapHeardCoversTests {
    final class Requests: Sendable {
        let list = Mutex<[(URL, ImageBucket, CacheFillPriority)]>([])
        var all: [(URL, ImageBucket, CacheFillPriority)] { list.withLock { $0 } }
    }

    nonisolated static func image(width: Int = 40, height: Int = 50) -> CGImage? {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
        context?.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context?.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context?.makeImage()
    }

    @Test func theFirstLoadsItsCoverAtTheHeardSizeAndTheOthersAhead() async throws {
        let requests = Requests()
        let covers = MapHeardCovers { url, bucket, priority in
            requests.list.withLock { $0.append((url, bucket, priority)) }
            return Self.image()
        }
        let first = try #require(URL(string: "https://cdn.example/a.jpg"))
        let second = try #require(URL(string: "https://cdn.example/b.jpg"))
        var shown: [(String?, CVPixelBuffer?)] = []
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            covers.update(first: (id: "a", url: first), ahead: [second]) { id, buffer in
                shown.append((id, buffer))
                done.resume()
            }
        }
        let buffer = try #require(shown.first?.1)
        #expect(shown.first?.0 == "a")
        #expect(CVPixelBufferGetWidth(buffer) == 40 && CVPixelBufferGetHeight(buffer) == 50)
        #expect(CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_32BGRA)
        let all = requests.all
        #expect(all.contains { $0.0 == first && $0.1 == .px512 && $0.2 == .visible })
        #expect(covers.prefetched == [second])
        #expect(all.contains { $0.0 == second && $0.1 == .px512 && $0.2 == .next })
        // The same face again: nothing more is loaded or shown.
        covers.update(first: (id: "a", url: first), ahead: [second]) { _, _ in Issue.record("shown again") }
        // No media first any more: the cover goes.
        var cleared = false
        covers.update(first: nil, ahead: []) { id, buffer in cleared = id == nil && buffer == nil }
        #expect(cleared)
    }

    @Test func theLivePathDrawsTheCoverTillTheClipsFrame() throws {
        let live = MapFacesLive()
        #expect(!live.canDraw)
        let cover = try #require(Self.image().flatMap(MapHeardCovers.frame(of:)))
        live.setStill(cover)
        #expect(live.canDraw && live.still != nil && live.frame == nil)
        live.setStill(nil)
        #expect(!live.canDraw)
    }
}
