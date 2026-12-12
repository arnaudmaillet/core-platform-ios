import CoreGraphics
import Testing
@testable import Maps

/// A flower's dot and its petals' cast shadows (#2863), drawn from where the
/// petals stand now: a cone from the dot to each petal's silhouette, under
/// every face; the shadows and the dot fading as the petals close in.
struct MapFlowerShadowsTests {
    private static let dot = CGPoint(x: 200, y: 200)

    private static func petal(_ id: String, at centre: CGPoint, radius: Double = 24, corner: Double? = nil,
                              aspect: Double = 1) -> MapFaceSlot {
        MapFaceSlot(id: id, centre: centre, radius: radius, isDot: false, tier: .small, corner: corner, aspect: aspect)
    }

    /// A round petal's silhouette is its two tangents from the dot: each
    /// point on the circle, at a right angle to the line from the dot.
    @Test func aRoundPetalsShadowRunsAlongItsTangents() throws {
        let centre = CGPoint(x: 200, y: 100)
        let base = try #require(MapFlowerShadows.silhouette(of: Self.petal("p", at: centre), from: Self.dot))
        for point in [base.left, base.right] {
            #expect(abs(hypot(point.x - centre.x, point.y - centre.y) - 24) < 1e-6, "on the circle")
            let toDot = CGVector(dx: Self.dot.x - point.x, dy: Self.dot.y - point.y)
            let radius = CGVector(dx: point.x - centre.x, dy: point.y - centre.y)
            #expect(abs(toDot.dx * radius.dx + toDot.dy * radius.dy) < 1e-6, "a tangent")
        }
        #expect((base.left.x - Self.dot.x) * (base.right.x - Self.dot.x) < 0, "one either side")
    }

    /// A rectangle's silhouette is its corners as seen from the dot: wider
    /// than its inscribed circle's.
    @Test func aRectanglesShadowIsAsWideAsItsCorners() throws {
        let centre = CGPoint(x: 200, y: 60)
        let wide = try #require(MapFlowerShadows.silhouette(
            of: Self.petal("p", at: centre, radius: 40, corner: 8, aspect: 1.25), from: Self.dot
        ))
        let round = try #require(
            MapFlowerShadows.silhouette(of: Self.petal("q", at: centre, radius: 40), from: Self.dot)
        )
        #expect(abs(wide.right.x - wide.left.x) > abs(round.right.x - round.left.x))
        let inside = MapFlowerShadows.silhouette(of: Self.petal("in", at: Self.dot), from: Self.dot)
        #expect(inside == nil, "the dot inside")
    }

    /// Open at the clearance an open flower keeps; shut once the petal
    /// reaches the dot.
    @Test func theOpennessFollowsThePetalsGapFromTheDot() {
        let clear = 24 + PlacementSpread.dotDiameter / 2 + 16
        let open = Self.petal("p", at: CGPoint(x: Self.dot.x, y: Self.dot.y - clear))
        let half = Self.petal("p", at: CGPoint(x: Self.dot.x, y: Self.dot.y - clear + 8))
        let shut = Self.petal("p", at: CGPoint(x: Self.dot.x, y: Self.dot.y - 10))
        #expect(abs(MapFlowerShadows.openness(of: open, dot: Self.dot) - 1) < 1e-9)
        #expect(abs(MapFlowerShadows.openness(of: half, dot: Self.dot) - 0.5) < 1e-9)
        #expect(MapFlowerShadows.openness(of: shut, dot: Self.dot) == 0)
    }

    /// A shadow is a gradient: clear at the dot, darker towards its petal,
    /// darkest where it meets the petal's nearest edge — so ten cones that
    /// meet at the dot no longer build a dark disc round it.
    @Test func aShadowIsClearAtTheDotAndDarkestAtItsPetal() throws {
        #expect(MapFlowerShadows.ramp(0) == 0)
        #expect(MapFlowerShadows.ramp(-1) == 0)
        #expect(MapFlowerShadows.ramp(1) == 1)
        #expect(MapFlowerShadows.ramp(2) == 1, "under the petal")
        let steps = (0...20).map { MapFlowerShadows.ramp(Double($0) / 20) }
        #expect(zip(steps, steps.dropFirst()).allSatisfy { $0 < $1 }, "darker all the way to the petal")
        #expect(MapFlowerShadows.ramp(0.5) < 0.4, "light half way: \(MapFlowerShadows.ramp(0.5))")
        // A petal on an open ring: the cone's darkest point is the petal's
        // nearest edge, as a share of the way to the silhouette's middle.
        let distance = 87.0
        let petal = Self.petal("p", at: CGPoint(x: Self.dot.x, y: Self.dot.y - distance))
        let cone = try #require(
            MapFlowerShadows.draw([MapFlowerShadows.Flower(anchor: "p", dot: Self.dot, petals: [petal])])
                .instances.first
        )
        let middle = (distance * distance - 24 * 24) / distance
        let darkest = (distance - 24) / middle
        #expect(abs(Double(cone.extra.w) - darkest) < 1e-4, "\(cone.extra.w) vs \(darkest)")
        #expect(abs(Double(cone.colour.w) - MapFlowerShadows.shadowOpacity) < 1e-6, "its darkest is the shadow's")
        // At the dot's edge it is nearly clear.
        let atDotEdge = PlacementSpread.dotDiameter / 2 / (distance - 24)
        #expect(MapFlowerShadows.ramp(atDotEdge) < 0.05, "\(MapFlowerShadows.ramp(atDotEdge))")
    }

    /// Every cone is drawn before every dot, so no shadow falls on a dot;
    /// a shut flower draws nothing.
    @Test func theShadowsAreDrawnUnderTheDots() {
        let clear = 24 + PlacementSpread.dotDiameter / 2 + 16
        let one = MapFlowerShadows.Flower(anchor: "a", dot: Self.dot, petals: [
            Self.petal("a", at: CGPoint(x: Self.dot.x, y: Self.dot.y - clear)),
            Self.petal("b", at: CGPoint(x: Self.dot.x, y: Self.dot.y + clear))
        ])
        let other = MapFlowerShadows.Flower(anchor: "c", dot: CGPoint(x: 500, y: 200), petals: [
            Self.petal("c", at: CGPoint(x: 500 + clear, y: 200))
        ])
        let drawn = MapFlowerShadows.draw([one, other])
        let kinds = drawn.instances.map(\.extra.z)
        #expect(kinds == [MapFlowerInstance.cone, MapFlowerInstance.cone, MapFlowerInstance.cone,
                          MapFlowerInstance.dot, MapFlowerInstance.dot])
        #expect(drawn.dots.map(\.anchor) == ["a", "c"])
        let shut = MapFlowerShadows.Flower(anchor: "s", dot: Self.dot, petals: [Self.petal("s", at: Self.dot)])
        #expect(MapFlowerShadows.draw([shut]).instances.isEmpty)
    }

    /// A tap within 22 points of a shown dot opens its anchor; a fading dot
    /// takes no tap.
    @Test func aTapOnTheDotOpensItsAnchor() {
        let dots = [MapFlowerShadows.Dot(anchor: "paris", point: Self.dot, alpha: 1),
                    MapFlowerShadows.Dot(anchor: "lille", point: CGPoint(x: 300, y: 200), alpha: 0.2)]
        #expect(MapFlowerShadows.hitTest(CGPoint(x: 215, y: 210), in: dots) == "paris")
        #expect(MapFlowerShadows.hitTest(CGPoint(x: 240, y: 200), in: dots) == nil)
        #expect(MapFlowerShadows.hitTest(CGPoint(x: 300, y: 200), in: dots) == nil, "a fading dot")
    }
}
