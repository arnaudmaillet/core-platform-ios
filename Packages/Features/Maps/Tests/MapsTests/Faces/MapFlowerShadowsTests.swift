import CoreGraphics
import Testing
@testable import Maps

/// A flower's dot and its petals' cast shadows (#2863), drawn from where the
/// petals stand now: one field per flower, a branch from the dot to each
/// petal (`MapFlowerBranchTests`), under every face; the shadows and the dot
/// fading as the petals close in.
struct MapFlowerShadowsTests {
    private static let dot = CGPoint(x: 200, y: 200)

    private static func petal(_ id: String, at centre: CGPoint, radius: Double = 24, corner: Double? = nil,
                              aspect: Double = 1) -> MapFaceSlot {
        MapFaceSlot(id: id, centre: centre, radius: radius, isDot: false, tier: .small, corner: corner, aspect: aspect)
    }

    /// Open at the clearance an open flower keeps; shut once the petal
    /// reaches the dot.
    @Test func theOpennessFollowsThePetalsGapFromTheDot() {
        let clear = 24 + PlacementFlower.dotDiameter / 2 + PlacementFlower.dotClearance
        let open = Self.petal("p", at: CGPoint(x: Self.dot.x, y: Self.dot.y - clear))
        let half = Self.petal("p", at: CGPoint(x: Self.dot.x, y: Self.dot.y - clear + PlacementFlower.dotClearance / 2))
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
        // A petal on an open ring: its branch is darkest at the petal's
        // nearest edge, as dark as the shadow gets.
        let distance = 87.0
        let petal = Self.petal("p", at: CGPoint(x: Self.dot.x, y: Self.dot.y - distance))
        let branch = try #require(
            MapFlowerShadows.draw([MapFlowerShadows.Flower(anchor: "p", dot: Self.dot, petals: [petal])])
                .pass.branches.first
        )
        #expect(abs(Double(branch.span.z) - (distance - 24)) < 1e-4, "\(branch.span.z)")
        #expect(abs(Double(branch.leaf.w) - MapFlowerShadows.shadowOpacity) < 1e-6, "its darkest is the shadow's")
        // At the dot's edge it is nearly clear.
        let atDotEdge = PlacementFlower.dotDiameter / 2 / (distance - 24)
        #expect(MapFlowerShadows.ramp(atDotEdge) < 0.05, "\(MapFlowerShadows.ramp(atDotEdge))")
    }

    /// Every flower's field is drawn before every dot, so no shadow falls on
    /// a dot; a field reads its own branches; a shut flower draws nothing.
    @Test func theShadowsAreDrawnUnderTheDots() {
        let clear = 24 + PlacementFlower.dotDiameter / 2 + PlacementFlower.dotClearance
        let one = MapFlowerShadows.Flower(anchor: "a", dot: Self.dot, petals: [
            Self.petal("a", at: CGPoint(x: Self.dot.x, y: Self.dot.y - clear)),
            Self.petal("b", at: CGPoint(x: Self.dot.x, y: Self.dot.y + clear))
        ])
        let other = MapFlowerShadows.Flower(anchor: "c", dot: CGPoint(x: 500, y: 200), petals: [
            Self.petal("c", at: CGPoint(x: 500 + clear, y: 200))
        ])
        let drawn = MapFlowerShadows.draw([one, other])
        let kinds = drawn.pass.instances.map(\.extra.z)
        let field = MapFlowerInstance.field, dot = MapFlowerInstance.dot
        #expect(kinds == [field, field, dot, dot])
        #expect(drawn.pass.instances.prefix(2).map { [$0.shape.z, $0.shape.w] } == [[0, 2], [2, 1]], "first, count")
        #expect(drawn.pass.branches.count == 3)
        #expect(drawn.dots.map(\.anchor) == ["a", "c"])
        // The field's quad holds the dot's core and every petal.
        let bounds = drawn.pass.instances[0].bounds
        #expect(bounds.x < Float(Self.dot.x - 24) && bounds.z > Float(Self.dot.x + 24))
        #expect(bounds.y < Float(Self.dot.y - clear - 24) && bounds.w > Float(Self.dot.y + clear + 24))
        let shut = MapFlowerShadows.Flower(anchor: "s", dot: Self.dot, petals: [Self.petal("s", at: Self.dot)])
        #expect(MapFlowerShadows.draw([shut]).pass.isEmpty)
    }

    /// A ring on its way out fades whole, its dot too (#3161).
    @Test func aRingThatGoesFades() throws {
        let clear = 24 + PlacementFlower.dotDiameter / 2 + PlacementFlower.dotClearance
        var ring = MapFlowerShadows.Flower(
            anchor: "a", dot: Self.dot, petals: [Self.petal("a", at: CGPoint(x: Self.dot.x, y: Self.dot.y - clear))]
        )
        ring.share = 0.5
        let drawn = MapFlowerShadows.draw([ring])
        let branch = try #require(drawn.pass.branches.first)
        #expect(abs(Double(branch.leaf.w) - MapFlowerShadows.shadowOpacity / 2) < 1e-6)
        #expect(drawn.dots.map(\.alpha) == [0.5])
        let closing = MapClosingFlower(petals: ["a"], anchor: MapFaceAnchor(MapLoadJourney.home), since: 10)
        #expect(closing.share(at: 10) == 1 && closing.share(at: 10 + MapFacesLevels.fade) == 0)
    }

    /// The dot reads "around here" (#2930): its quad holds a soft area twice
    /// its radius, and the shadow a point below.
    @Test func theDotsQuadHoldsItsSoftArea() {
        let dot = MapFlowerShadows.dot(at: CGPoint(x: 100, y: 100), radius: 6, alpha: 1)
        #expect(dot.bounds.x <= 88 && dot.bounds.z >= 112)
        #expect(dot.bounds.y <= 88 && dot.bounds.w >= 113)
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
