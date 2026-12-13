import CoreGraphics
import Foundation
import Metal
import Testing
@testable import Maps

/// A flower's branch (#2863, the owner's construction rules 3 and 4): thin
/// over a long way, flaring late, landing tangent to its petal, its sides
/// curved all along, merged with the dot's core and its neighbours by a
/// smooth minimum.
struct MapFlowerBranchTests {
    private static let dot = CGPoint(x: 200, y: 200)
    private static let arrival = 58.0 * Double.pi / 180

    private static func petal(at centre: CGPoint, radius: Double = 24, corner: Double? = nil,
                              aspect: Double = 1) -> MapFaceSlot {
        MapFaceSlot(id: "p", centre: centre, radius: radius, isDot: false, tier: .small, corner: corner, aspect: aspect)
    }

    private static func branch(_ petal: MapFaceSlot) throws -> MapFlowerBranch {
        try #require(MapFlowerBranch(dot: dot, petal: petal, alpha: 0.28))
    }

    /// Where it lands, its half width is the petal's circle's height there,
    /// R·sin φ, and its slope the circle's, cot φ: it lands tangent.
    @Test func aBranchLandsTangentOnARoundPetal() throws {
        let branch = try Self.branch(Self.petal(at: CGPoint(x: 290, y: 200)))
        #expect(branch.landing == 24)
        #expect(branch.flareCurve > MapFlowerBranch.flareFloor, "the tangent's power: \(branch.flareCurve)")
        #expect(abs(branch.halfWidth(at: 1) - 24 * sin(Self.arrival)) < 1e-9)
        #expect(abs(branch.slope(at: 1) - cos(Self.arrival) / sin(Self.arrival)) < 1e-9)
        // The landing point is on the petal's circle.
        let landing = CGPoint(x: Self.dot.x + branch.end, y: Self.dot.y + branch.halfWidth(at: 1))
        #expect(abs(Double(hypot(landing.x - 290, landing.y - 200)) - 24) < 1e-9)
        // Thin over a long way: under a third of its landing width half way.
        #expect(branch.halfWidth(at: 0.5) < branch.halfWidth(at: 1) / 3, "\(branch.halfWidth(at: 0.5))")
    }

    /// The half width only falls then rises — every term convex — so the
    /// sides are concave all along, no straight run and no bump.
    @Test func aBranchsSidesCurveAllAlong() throws {
        let branch = try Self.branch(Self.petal(at: CGPoint(x: 200, y: 105)))
        #expect(branch.swell > 0, "a swell at the core: \(branch.swell)")
        let steps = 400
        let widths: [Double] = (0...steps).map { (step: Int) -> Double in
            branch.halfWidth(at: Double(step) / Double(steps))
        }
        // Typed in parts: Xcode 26 cannot type-check the one-line sum in time.
        let bends: [Double] = (1..<steps).map { (step: Int) -> Double in
            let before: Double = widths[step - 1]
            let here: Double = widths[step]
            let after: Double = widths[step + 1]
            return before - 2 * here + after
        }
        #expect(bends.allSatisfy { $0 > 0 }, "convex everywhere, never straight")
        let slopes: [Double] = (0...steps).map { (step: Int) -> Double in
            branch.slope(at: Double(step) / Double(steps))
        }
        #expect(slopes.first.map { $0 < 0 } == true, "it narrows off the core")
        #expect(slopes.last.map { $0 > 0 } == true, "it flares into the petal")
        #expect(zip(slopes, slopes.dropFirst()).allSatisfy { $0 < $1 }, "down once, then up")
    }

    /// A rounded rectangle's branch lands on its edge, never past it: both
    /// landing points on or inside the outline, the nearer one on it.
    @Test func aRectanglesBranchFlaresIntoItsEdge() throws {
        let centre = CGPoint(x: 300, y: 260)
        let petal = Self.petal(at: centre, radius: 48, corner: 26, aspect: 0.8)
        let branch = try Self.branch(petal)
        let width = branch.halfWidth(at: 1)
        let along = CGVector(dx: branch.axis.dx * branch.end, dy: branch.axis.dy * branch.end)
        let clearances = [-1.0, 1.0].map { side in
            let point = CGPoint(
                x: Self.dot.x + along.dx - side * width * branch.axis.dy,
                y: Self.dot.y + along.dy + side * width * branch.axis.dx
            )
            return branch.outline.clearance(
                of: CGVector(dx: point.x - centre.x, dy: point.y - centre.y), radius: 0
            )
        }
        #expect(clearances.allSatisfy { $0 < 1e-3 }, "\(clearances)")
        #expect(clearances.contains { abs($0) < 1e-3 }, "\(clearances)")
        #expect(branch.landing > petal.halves.width - 1e-9, "wider than its short side's circle")
    }

    /// The smooth minimum is continuous, never above the plain minimum, and
    /// IS the minimum once the two are a fillet apart.
    @Test func theSmoothMinimumIsContinuous() {
        let radius = MapFlowerBranch.fillet
        let step = 0.01
        var previous = MapFlowerBranch.smoothMin(3, -20, radius: radius).value
        for index in 1...4_000 {
            let other = -20 + Double(index) * step
            let merged = MapFlowerBranch.smoothMin(3, other, radius: radius)
            #expect(abs(merged.value - previous) <= step * 1.0001 + 1e-12)
            #expect(merged.value <= min(3, other) + 1e-12)
            if abs(other - 3) >= radius { #expect(abs(merged.value - min(3, other)) < 1e-12) }
            previous = merged.value
        }
        #expect(abs(MapFlowerBranch.smoothMin(3, 3, radius: radius).value - (3 - radius / 4)) < 1e-12, "the fillet")
    }

    /// The flower's field: negative inside a petal and on a branch's axis,
    /// positive far away and between two branches.
    @Test func theFieldIsNegativeOnTheFlowerAndPositiveAway() throws {
        let centres = [CGPoint(x: 290, y: 200), CGPoint(x: 200, y: 110), CGPoint(x: 110, y: 205)]
        let branches = try centres.map { try Self.branch(Self.petal(at: $0)) }
        func field(_ point: CGPoint) -> Double {
            MapFlowerBranch.field(at: point, dot: Self.dot, branches: branches).distance
        }
        for centre in centres { #expect(field(centre) < -20, "inside a petal") }
        #expect(field(Self.dot) < 0, "on the core")
        for branch in branches {
            for share in [0.1, 0.5, 0.9] {
                let along = branch.start + share * (branch.end - branch.start)
                let point = CGPoint(x: Self.dot.x + branch.axis.dx * along, y: Self.dot.y + branch.axis.dy * along)
                #expect(field(point) < 0, "on the axis at \(share)")
            }
        }
        #expect(field(CGPoint(x: 500, y: 500)) > 100, "far away")
        #expect(field(CGPoint(x: 250, y: 150)) > 5, "between two branches")
        // The shade rides with it: clear on the core, darkest by the petal.
        let core = MapFlowerBranch.field(at: Self.dot, dot: Self.dot, branches: branches).shade
        let nearPetal = MapFlowerBranch.field(at: CGPoint(x: 262, y: 200), dot: Self.dot, branches: branches).shade
        #expect(core < 1e-3)
        #expect(abs(nearPetal - 0.28 * MapFlowerShadows.ramp(62.0 / 66)) < 1e-6, "\(nearPetal)")
    }

    /// The shader's cull is exact: a branch's bound never exceeds its
    /// distance where it is positive, and skipping by it leaves the field
    /// and its shade as they were — across a ten-petal flower, round and
    /// square petals and a large 4:5 one.
    @Test func theCullNeverChangesTheField() throws {
        var petals = [Self.petal(at: CGPoint(x: 200 - 22 - 73 * 0.8.squareRoot(), y: 200), radius: 73, corner: 40,
                                 aspect: 0.8)]
        for index in 0..<9 {
            let angle = (-108 + 25 * Double(index)) * Double.pi / 180
            let reach = index.isMultiple(of: 2) ? 120.0 : 150.0
            petals.append(Self.petal(
                at: CGPoint(x: 200 + cos(angle) * reach, y: 200 + sin(angle) * reach),
                corner: index % 3 == 1 ? 19.2 : nil
            ))
        }
        let branches = try petals.map { try Self.branch($0) }
        for row in stride(from: 0.0, through: 400, by: 7) {
            for column in stride(from: 0.0, through: 400, by: 7) {
                let point = CGPoint(x: column, y: row)
                for branch in branches {
                    let bound = branch.lowerBound(to: point, from: Self.dot)
                    if bound > 0 { #expect(bound <= branch.distance(to: point, from: Self.dot) + 1e-9) }
                }
                let culled = MapFlowerBranch.field(at: point, dot: Self.dot, branches: branches)
                let full = MapFlowerBranch.field(at: point, dot: Self.dot, branches: branches, culls: false)
                #expect(culled.distance == full.distance && culled.shade == full.shade, "at \(point)")
            }
        }
    }

    /// A petal standing on the core draws its leaf alone, no branch.
    @Test func aPetalOnTheCoreHasNoBranch() throws {
        let branch = try Self.branch(Self.petal(at: CGPoint(x: 215, y: 200)))
        #expect(!branch.hasBranch)
        #expect(branch.instance.profile.y == 0)
        #expect(MapFlowerBranch(dot: Self.dot, petal: Self.petal(at: Self.dot), alpha: 1) == nil)
    }

    /// The shader's records are the MSL structs' four `float4`s, and its
    /// pipeline builds from the faces' library.
    @Test func theFlowersPipelineBuilds() throws {
        #expect(MemoryLayout<MapFlowerBranchInstance>.stride == 64)
        #expect(MemoryLayout<MapFlowerInstance>.stride == 64)
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let library = try device.makeLibrary(source: MapFacesShaders.library, options: nil)
        #expect(library.makeFunction(name: MapFlowerShaders.fragmentName) != nil)
        let key = MapFacesShaderCache.Key(color: .bgra8Unorm, depth: .invalid, samples: 1)
        #expect(MapFacesShaderCache.shared.pipeline(device: device, key: key, program: .flower) != nil)
    }
}
