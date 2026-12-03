import CoreGraphics
import CoreLocation
import Foundation
import LaunchArguments
import Testing
import UIKit
@testable import Maps

// The faces' shapes (#2648; the owner on the device, 2026-12-01: squares and
// circles, squares by default): a media post's face is a rounded square, its
// side the tier's diameter, placed as a square, hit inside it; text, icon
// and dot faces stay circles; `-map-face-circles` makes every face a circle.
// The rims are thinner in both.

/// A candidate of `shape` standing at `point` on `camera`'s screen.
private func candidate(
    _ id: String, at point: CGPoint, on camera: PlacementTestCamera, score: Double = 0,
    shape: MapFaceShape = .circle
) -> PlacementCandidate {
    let visible = camera.visible
    let anchor = MapPoint(x: visible.minX + point.x / camera.scale, y: visible.minY + point.y / camera.scale)
    return PlacementCandidate(
        id: id, anchor: anchor, priority: PlacementPriority(rank: .rest, score: score), shape: shape.outline
    )
}

/// Which faces are squares, and the square's corner.
struct MapFaceShapeChoiceTests {
    @Test func aMediaPostsFaceIsASquareAndEveryOtherACircle() {
        #expect(MapFaceShape.of(isText: false, squares: true) == .square)
        #expect(MapFaceShape.of(isText: true, squares: true) == .circle)
        #expect(MapFaceShape.of(isText: nil, squares: true) == .circle, "a marker with no post")
    }

    /// The corner is the MapKit media marker's ratio of the side: 19.2 pt on
    /// a 48 pt square, 35.2 on the top three's 88.
    @Test func theCornerIsTheMarkersRatioOfTheSide() {
        let ratio = Double(PinCardView.cornerRadius / 56)
        #expect(abs(ratio - 0.3995) < 0.001)
        #expect(abs(MapFaceShape.square.outline.corner * 24 - 48 * ratio) < 1e-9)
        #expect(abs(MapFaceShape.square.outline.corner * 44 - 88 * ratio) < 1e-9)
        #expect(MapFaceShape.circle.outline == .circle)
        #expect(PlacementShape.circle.isCircle && !MapFaceShape.square.outline.isCircle)
    }
}

/// The square is drawn as the app's rounded tile (#2673, the owner,
/// 2026-12-02): the super-ellipse 2.6 of `AvatarShape.roundedTile`, not a
/// square with circular corners. `MapFaceShape.outlineDistance` is the MSL
/// `outline`'s twin.
struct MapFaceTileOutlineTests {
    let square = MapFaceShape.squareCorner

    /// A point on the super-ellipse of exponent `n` at parameter `t`.
    func tilePoint(_ t: Double, _ n: Double = 2.6) -> (x: Double, y: Double) {
        let c = cos(t), s = sin(t)
        return (copysign(pow(abs(c), 2 / n), c), copysign(pow(abs(s), 2 / n), s))
    }

    @Test func theExponentIsTheTilesAtTheSquareAndTheCirclesAtOne() {
        #expect(MapFaceShape.tileExponent == 2.6)
        #expect(abs(square - 0.799) < 0.001)
        #expect(MapFaceShape.exponent(corner: 1) == 2)
        #expect(abs(MapFaceShape.exponent(corner: square) - 2.6) < 1e-12)
        #expect(MapFaceShape.exponent(corner: (1 + square) / 2) > 2, "a square turning into a dot")
    }

    /// At a corner of 1 the outline is the circle, to the bit: the text,
    /// icon and dot faces did not change.
    @Test func theCircleIsUnchanged() {
        for (x, y) in [(0.0, 0.0), (0.3, 0.4), (1.2, -0.5), (-1.0, 0.0)] {
            #expect(MapFaceShape.outlineDistance(x: x, y: y, corner: 1) == (x * x + y * y).squareRoot() - 1)
        }
    }

    /// The square's outline is the curve itself: on it at the axes, the
    /// diagonal and in between.
    @Test func theSquaresOutlineIsTheSuperEllipse() {
        for step in 0..<48 {
            let p = tilePoint(Double(step) / 48 * 2 * .pi)
            #expect(abs(MapFaceShape.outlineDistance(x: p.x, y: p.y, corner: square)) < 1e-9, "\(p)")
        }
        let diagonal = pow(2, -1 / 2.6)
        #expect(abs(MapFaceShape.outlineDistance(x: diagonal, y: diagonal, corner: square)) < 1e-9)
        #expect(abs(MapFaceShape.outlineDistance(x: 1, y: 0, corner: square)) < 1e-12)
    }

    /// No straight run: where the old rounded square ran flat (|y| up to 0.2
    /// of the radius on each side), the tile already curves inward.
    @Test func itsSidesBulgeWithNoStraightRun() {
        for y in [0.05, 0.1, 0.2] {
            #expect(MapFaceShape.outlineDistance(x: 1, y: y, corner: square) > 0, "x = 1 is outside at y = \(y)")
            #expect(abs(PlacementShape.roundedBoxDistance(dx: 1, dy: y, half: 1, corner: square)) < 1e-12,
                    "the old rounded square ran flat here")
        }
        // The side's x on the curve keeps falling as y grows: a bulge.
        func sideX(_ y: Double) -> Double { pow(1 - pow(y, 2.6), 1 / 2.6) }
        #expect(sideX(0.1) < sideX(0.05) && sideX(0.2) < sideX(0.1) && sideX(0.05) < 1)
    }

    /// The distance is divided by its gradient: a step out along the normal
    /// reads as that step, so the rim is one width all round.
    @Test func theRimIsOneWidthAllRound() {
        let step = 0.03
        #expect(abs(MapFaceShape.outlineDistance(x: 1 + step, y: 0, corner: square) - step) < 1e-3)
        let d = pow(2, -1 / 2.6), out = step / 2.squareRoot()
        #expect(abs(MapFaceShape.outlineDistance(x: d + out, y: d + out, corner: square) - step) < 2e-3)
    }

    /// The placement and the taps keep the rounded square: it holds the tile
    /// (at most 0.012 pt outside it at 56 pt, on the diagonal) and stands at
    /// most 0.32 pt beyond it, so the packing and the golden fingerprint
    /// never moved.
    @Test func thePlacementsSquareHoldsTheTile() {
        var outside = -Double.infinity, beyond = Double.infinity
        for step in 0..<720 {
            let p = tilePoint(Double(step) / 720 * 2 * .pi)
            let d = PlacementShape.roundedBoxDistance(dx: p.x, dy: p.y, half: 1, corner: square)
            outside = max(outside, d)
            beyond = min(beyond, d)
        }
        #expect(outside * 28 < 0.02)
        #expect(-beyond * 28 < 0.33)
    }
}

/// The rounded square's distance and the ray out of it: the placement's
/// and the hit test's arithmetic.
struct PlacementShapeDistanceTests {
    @Test func theCircleIsTheRoundedSquareWhoseCornerIsItsHalfSide() {
        for (dx, dy) in [(0.0, 0.0), (3.0, 4.0), (30.0, -7.0), (-24.0, 0.0)] {
            let box = PlacementShape.roundedBoxDistance(dx: dx, dy: dy, half: 24, corner: 24)
            #expect(abs(box - ((dx * dx + dy * dy).squareRoot() - 24)) < 1e-12)
        }
    }

    @Test func aRoundedSquareIsFlatOnItsSidesAndRoundInItsCorners() {
        let distance = { (dx: Double, dy: Double) in
            PlacementShape.roundedBoxDistance(dx: dx, dy: dy, half: 24, corner: 19.2)
        }
        #expect(abs(distance(24, 0)) < 1e-12)
        #expect(abs(distance(0, -24)) < 1e-12)
        #expect(abs(distance(26, 0) - 2) < 1e-12)
        #expect(distance(23.9, 23.9) > 0, "the corner is rounded: the square's own corner is outside")
        #expect(distance(18, 18) < 0, "but inside past its inscribed circle (25.5 pt out)")
        #expect(distance(0, 0) == -24)
    }

    @Test func theRayLeavesTheSquareWhereItsOutlineIs() throws {
        let side = try #require(PlacementShape.exitDistance(px: 0, py: 0, ux: 1, uy: 0, half: 24, corner: 19.2))
        #expect(abs(side - 24) < 1e-12)
        let diagonal = try #require(PlacementShape.exitDistance(
            px: 1, py: 2, ux: 0.6, uy: 0.8, half: 24, corner: 19.2
        ))
        let out = PlacementShape.roundedBoxDistance(
            dx: 1 + 0.6 * diagonal, dy: 2 + 0.8 * diagonal, half: 24, corner: 19.2
        )
        #expect(abs(out) < 1e-9)
        #expect(PlacementShape.exitDistance(px: 40, py: 0, ux: 1, uy: 0, half: 24, corner: 4) == nil)
    }
}

/// Squares in the placement: they collide as squares, no centre is
/// covered, and the top three's media are squares at their ranks' sides.
struct PlacementShapeLayoutTests {
    let camera = PlacementTestCamera(centre: PlacementFixtures.paris, zoom: 14)

    /// The placement's own field, each candidate a circle or a square in
    /// turn.
    var shapedField: [PlacementCandidate] {
        PlacementFixtures.field(count: 600, centre: camera.centre, spread: camera.visible.width * 0.5, seed: 2648)
            .enumerated().map { number, candidate in
                var shaped = candidate
                shaped.shape = (number % 2 == 0 ? MapFaceShape.circle : .square).outline
                return shaped
            }
    }

    /// `layout`'s faces and dots as the model draws them once its springs
    /// rest.
    func slots(_ candidates: [PlacementCandidate], _ layout: PlacementLayout) -> [MapFaceSlot] {
        var model = MapFacesModel()
        for (number, candidate) in candidates.enumerated() {
            model.upsert(
                id: candidate.id, coordinate: candidate.anchor.coordinate, priority: candidate.priority,
                isLocked: false, shape: candidate.shape.isCircle ? .circle : .square
            )
            model.setPicture(cell: UInt32(number), for: candidate.id, at: 0)
        }
        model.apply(layout, at: 0)
        model.step(at: 5)
        let projection = camera.projection
        return model.slots { anchor in
            projection.screenPoint(MapPoint(
                x: anchor.mercator.x * WebMercator.worldSide, y: anchor.mercator.y * WebMercator.worldSide
            ))
        }
    }

    @Test func squaresNeverOverlapAndNoCentreIsCovered() {
        let candidates = shapedField
        let layout = PlacementEngine.layout(camera.snapshot(PlacementIndex(candidates)))
        let slots = slots(candidates, layout)
        let faces = slots.filter { !$0.isDot }
        #expect(faces.count > 50)
        #expect(Set(faces.map(\.isCircle)).count == 2, "circles and squares together")
        #expect(MapFacesQA.overlaps(faces) == 0)
        #expect(MapFacesQA.coveredCentres(slots) == 0)
        for slot in faces {
            #expect(abs(slot.radius - PlacementConfig.default.radius(of: slot.tier)) < 0.01)
        }
    }

    @Test func aZoomStepWithSquaresLandsWithoutOverlap() {
        let candidates = shapedField
        let index = PlacementIndex(candidates)
        let first = PlacementEngine.layout(camera.snapshot(index))
        for step in [0.3, -0.4] {
            let zoomed = PlacementTestCamera(centre: camera.centre, zoom: camera.zoom + step)
            let second = PlacementEngine.layout(zoomed.snapshot(index, previous: first))
            let placed = second.entries.compactMap { entry -> MapFaceSlot? in
                guard let slot = index.slot(of: entry.id),
                      let point = zoomed.projection.screenPoint(index.candidates[slot].anchor) else { return nil }
                let radius = PlacementConfig.default.radius(of: entry.tier)
                let corner = entry.tier.isFace ? index.candidates[slot].shape.corner : 1
                return MapFaceSlot(
                    id: entry.id, centre: CGPoint(x: point.x + entry.offset.dx, y: point.y + entry.offset.dy),
                    radius: radius, isDot: !entry.tier.isFace, tier: entry.tier, corner: radius * corner
                )
            }
            #expect(MapFacesQA.overlaps(placed.filter { !$0.isDot }) == 0, "zoom \(step)")
            #expect(MapFacesQA.coveredCentres(placed) == 0, "zoom \(step)")
        }
    }

    /// Two squares 36 pt apart on both axes: their circles (51 pt apart,
    /// radius 24) would fit, their squares overlap in the corner — the
    /// second is moved or shrunk. A square is a square, not its circle.
    @Test func squaresCollideInTheirCornersWhereCirclesWouldNot() {
        let index = PlacementIndex([
            candidate("a", at: CGPoint(x: 200, y: 400), on: camera, score: 2, shape: .square),
            candidate("b", at: CGPoint(x: 236, y: 436), on: camera, score: 1, shape: .square),
        ])
        let second = PlacementEngine.layout(camera.snapshot(index)).entries.first { $0.id == "b" }
        #expect(second.map { $0.offset != .zero || $0.tier != .large } == true)
        let circles = PlacementIndex([
            candidate("a", at: CGPoint(x: 200, y: 400), on: camera, score: 2),
            candidate("b", at: CGPoint(x: 236, y: 436), on: camera, score: 1),
        ])
        #expect(PlacementEngine.layout(camera.snapshot(circles)).entries.allSatisfy {
            $0.offset == .zero && $0.tier == .large
        })
    }

    /// A circle against a square's corner: where two circles fit, the
    /// circle meets the square's corner and moves.
    @Test func aCircleMeetsASquaresCorner() {
        let index = PlacementIndex([
            candidate("square", at: CGPoint(x: 200, y: 400), on: camera, score: 2, shape: .square),
            candidate("circle", at: CGPoint(x: 236, y: 436), on: camera, score: 1),
        ])
        let circle = PlacementEngine.layout(camera.snapshot(index)).entries.first { $0.id == "circle" }
        #expect(circle.map { $0.offset != .zero || $0.tier != .large } == true)
    }

    /// A kept square overlapped by a newcomer above it is nudged out by just
    /// the overlap and the spacing, along the line between them.
    @Test func aKeptSquareIsNudgedOutByItsOverlap() throws {
        let index = PlacementIndex([
            candidate("big", at: CGPoint(x: 200, y: 400), on: camera, score: 2, shape: .square),
            candidate("kept", at: CGPoint(x: 200, y: 430), on: camera, score: 1, shape: .square),
        ])
        let previous = PlacementLayout(entries: [
            PlacementEntry(id: "kept", tier: .large, offset: .zero),
        ], region: camera.region(), considered: 2)
        let layout = PlacementEngine.layout(camera.snapshot(index, previous: previous))
        let kept = try #require(layout.entries.first { $0.id == "kept" })
        #expect(kept.tier == .large)
        // 48 pt squares, 2 pt apart: from 30 pt to 50 pt below.
        #expect(abs(kept.offset.dy - 20) < 1e-6 && abs(kept.offset.dx) < 1e-9)
    }

    /// The top three's media are squares of 88, 72 and 60 pt, placed first,
    /// their neighbours clear.
    @Test func theTopThreesMediaAreSquaresAtTheirRanksSides() {
        let tops = [
            candidate("one", at: CGPoint(x: 120, y: 300), on: camera, score: 900, shape: .square),
            candidate("two", at: CGPoint(x: 280, y: 420), on: camera, score: 800, shape: .square),
            candidate("three", at: CGPoint(x: 150, y: 600), on: camera, score: 700, shape: .square),
        ]
        let candidates = tops + shapedField
        let index = PlacementIndex(candidates)
        let resting = PlacementEngine.layout(camera.snapshot(index))
        let layouts = PlacementEngine.layouts(camera.snapshot(index, previous: resting).with(
            room: nil, topIDs: ["one", "two", "three"], previous: resting
        ))
        #expect(layouts.shown.entries.prefix(3).map(\.tier) == PlacementTier.tops)
        let slots = slots(candidates, layouts.shown)
        let ratio = MapFaceShape.cornerRatio
        for (id, side) in [("one", 88.0), ("two", 72.0), ("three", 60.0)] {
            let slot = slots.first { $0.id == id }
            let sized = slot.map { abs($0.frame.width - side) < 0.01 && abs($0.corner - side * ratio) < 0.01 }
            #expect(sized == true, "\(id)")
        }
        #expect(MapFacesQA.overlaps(slots.filter { !$0.isDot }) == 0)
        #expect(MapFacesQA.coveredCentres(slots) == 0)
    }

    /// Circles given explicitly place exactly as the default: without shapes
    /// the arithmetic is #2627's (`PlacementDeterminismTests` pins it).
    @Test func explicitCirclesPlaceExactlyAsBefore() {
        let candidates = PlacementFixtures.Scene.denseCity.candidates
        let explicit = candidates.map {
            PlacementCandidate(id: $0.id, anchor: $0.anchor, priority: $0.priority, shape: .circle)
        }
        let camera = PlacementFixtures.Scene.denseCity.camera
        #expect(PlacementEngine.layout(camera.snapshot(PlacementIndex(explicit)))
            == PlacementEngine.layout(camera.snapshot(PlacementIndex(candidates))))
    }
}

/// The model with shapes: the corner's spring, the thinner rims, the GPU's
/// corner, the taps on the square, the hero's outline.
struct MapFacesShapeModelTests {
    func model(shape: MapFaceShape = .square) -> MapFacesModel {
        var model = MapFacesModel()
        model.upsert(id: "a", coordinate: PlacementFixtures.paris.coordinate, priority: .init(rank: .rest),
                     isLocked: false, shape: shape)
        model.apply(PlacementLayout(
            entries: [PlacementEntry(id: "a", tier: .large, offset: .zero)], region: .world, considered: 1
        ), at: 0)
        return model
    }

    /// A media face is a square from the start: before its picture (a dot)
    /// and after (a 48 pt square, its corner the ratio of its side).
    @Test func aMediaFaceIsASquareFromTheStart() {
        var model = model()
        model.step(at: 3)
        #expect(model.records["a"]?.current.dot == 1)
        #expect(model.records["a"]?.current.corner == MapFaceShape.square.outline.corner)
        model.setPicture(cell: 1, for: "a", at: 3)
        model.step(at: 6)
        let slot = model.slots { _ in CGPoint(x: 100, y: 100) }.first
        #expect(slot?.frame.size == CGSize(width: 48, height: 48))
        #expect(slot.map { abs($0.corner - 48 * MapFaceShape.cornerRatio) < 1e-9 } == true)
    }

    /// A face turning from circle to square (a group whose representative
    /// changed kind) springs: between the two a frame later.
    @Test func aCircleTurningSquareSpringsAndNeverJumps() {
        var model = model(shape: .circle)
        model.setPicture(cell: 1, for: "a", at: 0)
        model.step(at: 3)
        #expect(model.records["a"]?.current.corner == 1)
        let changed = model.setShape(.square, for: "a", at: 3)
        let again = model.setShape(.square, for: "a", at: 3)
        #expect(changed)
        #expect(!again, "the same shape again changes nothing")
        model.step(at: 3 + 1.0 / 120)
        let mid = model.records["a"]?.current.corner ?? 0
        let square = MapFaceShape.square.outline.corner
        #expect(mid < 1 && mid > square, "a frame later the corner is between: \(mid)")
        model.step(at: 6)
        #expect(model.records["a"]?.current.corner == square)
        #expect(model.active.isEmpty)
    }

    /// Joining the top three, a square grows to its rank's side and keeps
    /// its corner's ratio: the corner, in points, springs with the size.
    @Test func aSquareJoiningTheTopThreeGrowsWithItsCorner() {
        var model = model()
        model.setPicture(cell: 1, for: "a", at: 0)
        model.step(at: 3)
        model.apply(PlacementLayout(
            entries: [PlacementEntry(id: "a", tier: .topFirst, offset: .zero)], region: .world, considered: 1
        ), at: 3)
        model.step(at: 3.05)
        let mid = model.slots { _ in .zero }.first
        #expect(mid.map { $0.radius > 24 && $0.radius < 44 } == true)
        #expect(mid.map { abs($0.corner - $0.radius * MapFaceShape.square.outline.corner) < 1e-9 } == true)
        model.step(at: 6)
        #expect(model.slots { _ in .zero }.first?.frame.width == 88)
    }

    /// The thinner rims (the owner's, for every annotation): 1.5 pt round a
    /// square or a circle, 1 pt round a dot.
    @Test func theRimsAreThinnerOnSquaresCirclesAndDots() throws {
        #expect(MapFacesModel.rimWidth == 1.5 && MapFacesModel.dotRimWidth == 1)
        for shape in MapFaceShape.allCases {
            var face = model(shape: shape)
            face.setPicture(cell: 1, for: "a", at: 0)
            face.step(at: 3)
            #expect(face.instances().first?.rim == 1.5, "\(shape)")
        }
        let dot = model()
        let record = try #require(dot.records["a"])
        #expect(MapFacesModel.instance(of: record, size: 48).rim == 1)
    }

    /// The corner rides in the flags' high bits: a circle's flags are what
    /// they were (the instance stays 80 bytes), a square's corner reads back.
    @Test func theGPUReadsTheCornerFromTheFlagsAndACirclesFlagsAreUnchanged() {
        var circle = model(shape: .circle)
        circle.setPicture(cell: 1, for: "a", at: 0)
        circle.step(at: 3)
        #expect(circle.instances().first?.flags == 0)
        var square = model()
        square.setPicture(cell: 1, for: "a", at: 0)
        square.setHighlighted("a")
        square.step(at: 3)
        let flags = square.instances().first?.flags ?? 0
        #expect(flags & 0xFFFF == MapFaceInstance.Flags.highlight)
        let corner = MapFaceInstance.Flags.corner(of: flags)
        #expect(abs(Double(corner) - MapFaceShape.square.outline.corner) < 1e-4)
        #expect(MapFaceInstance.Flags.corner(of: 0) == 1)
        #expect(MapFaceInstance.Flags.cornerBits(1) == 0)
        #expect(MemoryLayout<MapFaceInstance>.stride == 80)
    }

    /// A tap hits the square: in its corner region, past its inscribed
    /// circle; not past its rounded corner.
    @Test func aTapHitsTheSquareIncludingPastItsInscribedCircle() {
        let ratio = MapFaceShape.cornerRatio
        let big = MapFaceSlot(
            id: "big", centre: CGPoint(x: 100, y: 100), radius: 44, isDot: false, tier: .topFirst, corner: 88 * ratio
        )
        #expect(MapFacesModel.hitTest(CGPoint(x: 138, y: 128), in: [big]) == "big", "47 pt out, inside the square")
        #expect(MapFacesModel.hitTest(CGPoint(x: 100, y: 143), in: [big]) == "big")
        #expect(MapFacesModel.hitTest(CGPoint(x: 140, y: 140), in: [big]) == nil, "its corner is rounded")
        #expect(MapFacesModel.hitTest(CGPoint(x: 145, y: 100), in: [big]) == nil)
        let items = MapFacesAccessibility.items(slots: [big]) { _ in ("Photo", nil, nil) }
        #expect(items.first?.frame == CGRect(x: 56, y: 56, width: 88, height: 88))
    }

    /// The hero flies from and lands on the layout model's outline: the
    /// rounded square's corner (28.8 pt at 72), a circle's half its side.
    @Test func theOutlineIsWhatTheHeroFliesFromAndLandsOn() {
        var model = model()
        model.setPicture(cell: 1, for: "a", at: 0)
        model.apply(PlacementLayout(
            entries: [PlacementEntry(id: "a", tier: .topSecond, offset: .zero)], region: .world, considered: 1
        ), at: 0)
        model.step(at: 5)
        let outline = model.records["a"].map { model.outline(of: $0.current) }
        #expect(outline.map { abs($0.radius - 36) < 1e-9 && abs($0.corner - 72 * MapFaceShape.cornerRatio) < 1e-9 }
            == true)
        var round = self.model(shape: .circle)
        round.setPicture(cell: 1, for: "a", at: 0)
        round.step(at: 5)
        #expect(round.records["a"].map { round.outline(of: $0.current) } == MapFaceOutline(radius: 24, corner: 24))
    }
}

/// The circles-only switch (#2648): squares by default, every face a circle
/// with `-map-face-circles`, the thin rims either way.
struct MapFaceCirclesFlagTests {
    @Test func mediaFacesAreSquaresByDefaultAndCirclesWithTheFlag() {
        #expect(MapEngine.facesAreSquares(circlesFlagOn: false))
        #expect(!MapEngine.facesAreSquares(circlesFlagOn: true))
    }

    @Test func theFlagIsSwitchableFromTheDashboardAndOffByDefault() {
        #expect(DebugFlags.all.contains { $0.argument == "-map-face-circles" })
        #expect(!DebugFlags.all.contains { $0.argument == "-map-face-shapes" })
        let defaults = UserDefaults(suiteName: "MapFaceCirclesFlagTests") ?? .standard
        defaults.removePersistentDomain(forName: "MapFaceCirclesFlagTests")
        #expect(!DebugFlags.isOn("-map-face-circles", arguments: [], defaults: defaults))
    }

    /// With the flag every face is a circle — a media post's, a text post's,
    /// a marker's with no post — drawn as before #2648 (a circle's flags,
    /// the circle's corner), with the thin rims.
    @Test func theCirclesFlagGivesCirclesEverywhereWithTheThinRims() throws {
        let squares = MapEngine.facesAreSquares(circlesFlagOn: true)
        var model = MapFacesModel()
        for (number, isText) in [false, true, nil].enumerated() {
            let id = "f\(number)"
            let shape = MapFaceShape.of(isText: isText, squares: squares)
            #expect(shape == .circle, "\(String(describing: isText))")
            model.upsert(
                id: id, coordinate: PlacementFixtures.paris.coordinate,
                priority: .init(rank: .rest, score: Double(number)), isLocked: false, shape: shape
            )
            model.setPicture(cell: UInt32(number), for: id, at: 0)
        }
        model.apply(PlacementLayout(entries: [
            PlacementEntry(id: "f0", tier: .large, offset: .zero),
            PlacementEntry(id: "f1", tier: .large, offset: CGVector(dx: 60, dy: 0)),
            PlacementEntry(id: "f2", tier: .dot, offset: CGVector(dx: -60, dy: 0)),
        ], region: .world, considered: 3), at: 0)
        model.step(at: 5)
        let instances = model.instances()
        #expect(instances.count == 3)
        #expect(instances.allSatisfy { $0.flags == 0 && MapFaceInstance.Flags.corner(of: $0.flags) == 1 })
        #expect(instances.map(\.rim).sorted() == [1, 1.5, 1.5])
        let slots = model.slots { _ in CGPoint(x: 200, y: 200) }
        let round = slots.allSatisfy { $0.isCircle }
        #expect(round && slots.count == 3)
    }
}
