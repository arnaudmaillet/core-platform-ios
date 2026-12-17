import CoreGraphics
import Foundation
import Testing
@testable import Maps

/// The heard face's drift toward the free map's centre (#2996, DEBUG
/// `-map-free-nav`): half the way there, at most half its heard size, never
/// past the centre, inside the free map as far as that cap allows; none
/// with the flag off.
struct PlacementHeardDriftTests {
    private static let drift = PlacementHeardDrift.standard
    /// A tall free map, its centre at (500, 1000).
    private static let free = CGRect(x: 0, y: 0, width: 1000, height: 2000)
    /// A heard media face, 80 × 140: its larger side 140, so a 70 pt cap.
    private static let media = CGSize(width: 40, height: 70)

    private static func distance(_ lhs: CGPoint, _ rhs: CGPoint) -> Double {
        Double(hypot(lhs.x - rhs.x, lhs.y - rhs.y))
    }

    /// Whether `value` lies between `start` and `end`, ends included.
    private static func between(_ value: CGFloat, _ start: CGFloat, _ end: CGFloat) -> Bool {
        value >= min(start, end) - 1e-9 && value <= max(start, end) + 1e-9
    }

    /// Far from the centre the drift is the cap, half the face's larger
    /// side, straight toward the centre.
    @Test func theDriftIsCappedAtHalfTheFacesLargerSide() {
        let spot = Self.drift.centre(of: CGPoint(x: 500, y: 600), halves: Self.media, free: Self.free, margin: 16)
        #expect(abs(spot.x - 500) < 1e-9 && abs(spot.y - 670) < 1e-9, "70 pt down: \(spot)")
        let wide = CGSize(width: 90, height: 30)
        let across = Self.drift.centre(of: CGPoint(x: 100, y: 1000), halves: wide, free: Self.free, margin: 16)
        #expect(abs(across.x - 190) < 1e-9 && abs(across.y - 1000) < 1e-9, "90 pt right: \(across)")
    }

    /// Nearer than twice the cap, it goes half the way: a face near the
    /// centre barely moves.
    @Test func nearTheCentreItGoesHalfTheWay() {
        let spot = Self.drift.centre(of: CGPoint(x: 500, y: 900), halves: Self.media, free: Self.free, margin: 16)
        #expect(abs(spot.x - 500) < 1e-9 && abs(spot.y - 950) < 1e-9, "50 of 100 pt: \(spot)")
        let close = Self.drift.centre(of: CGPoint(x: 506, y: 992), halves: Self.media, free: Self.free, margin: 16)
        #expect(abs(close.x - 503) < 1e-9 && abs(close.y - 996) < 1e-9, "5 of 10 pt: \(close)")
    }

    /// A face standing on the centre stays there.
    @Test func aFaceAtTheCentreDoesNotMove() {
        let centre = CGPoint(x: Self.free.midX, y: Self.free.midY)
        #expect(Self.drift.centre(of: centre, halves: Self.media, free: Self.free, margin: 16) == centre)
    }

    /// Wherever it stands, in a roomy free map or a tight one, it never
    /// passes the centre on either axis and never moves past the cap.
    @Test func itNeverPassesTheCentreNorTheCap() {
        let tight = CGRect(x: 0, y: 100, width: 390, height: 560)
        for area in [Self.free, tight] {
            let centre = CGPoint(x: area.midX, y: area.midY)
            for halves in [Self.media, CGSize(width: 30, height: 30), CGSize(width: 120, height: 45)] {
                let limit = 2 * Double(max(halves.width, halves.height)) * Self.drift.cap
                for x in stride(from: area.minX - 40, through: area.maxX + 40, by: 37) {
                    for y in stride(from: area.minY - 40, through: area.maxY + 40, by: 53) {
                        let point = CGPoint(x: x, y: y)
                        let spot = Self.drift.centre(of: point, halves: halves, free: area, margin: 16)
                        #expect(Self.between(spot.x, point.x, centre.x), "x past the centre: \(point) → \(spot)")
                        #expect(Self.between(spot.y, point.y, centre.y), "y past the centre: \(point) → \(spot)")
                        #expect(Self.distance(spot, point) <= limit + 1e-9, "past the cap: \(point) → \(spot)")
                    }
                }
            }
        }
    }

    /// Near an edge, it keeps the margin inside the free map when the cap
    /// lets it; else it goes the whole cap.
    @Test func itStaysInsideTheFreeMapWhenTheCapAllows() {
        let area = CGRect(x: 0, y: 0, width: 200, height: 200)
        let round = CGSize(width: 60, height: 60)
        // Half the way puts it at x 70, 6 pt short of the margin: 6 more.
        let spot = Self.drift.centre(of: CGPoint(x: 40, y: 100), halves: round, free: area, margin: 16)
        #expect(abs(spot.x - 76) < 1e-9 && abs(spot.y - 100) < 1e-9, "inside: \(spot)")

        let tight = CGRect(x: 0, y: 100, width: 390, height: 560)
        let limit = 2 * Double(Self.media.height) * Self.drift.cap
        let inside = tight.insetBy(dx: Self.media.width + 16 - 1e-9, dy: Self.media.height + 16 - 1e-9)
        for x in stride(from: tight.minX, through: tight.maxX, by: 13) {
            for y in stride(from: tight.minY, through: tight.maxY, by: 17) {
                let point = CGPoint(x: x, y: y)
                let spot = Self.drift.centre(of: point, halves: Self.media, free: tight, margin: 16)
                let capped = abs(Self.distance(spot, point) - limit) < 1e-6
                #expect(inside.contains(spot) || capped, "neither inside nor capped: \(point) → \(spot)")
            }
        }
    }

    /// The flag off, nothing drifts: no config but the free map's own has
    /// a drift.
    @Test func onlyTheFreeMapsConfigDrifts() {
        #expect(PlacementConfig.default.heardDrift == nil)
        #expect(PlacementConfig.map.heardDrift == nil)
        #expect(PlacementConfig.map.drifting(false).heardDrift == nil)
        #expect(PlacementConfig.map.drifting(true).heardDrift == .standard)
        #expect(PlacementHeardDrift.standard.cap == 0.5 && PlacementHeardDrift.standard.pull == 0.5)
    }

    /// Through the lens: drifting, the heard face moves toward the free
    /// map's centre and, past 12 pt, its true point shows on a tether; the
    /// flag off, it grows where it stands, untethered.
    @Test func theLensDriftsTheHeardFaceAndTethersItsTruePoint() throws {
        func lensed(_ config: PlacementConfig) throws -> PlacementEntry {
            let entries = [PlacementEntry(id: "f", tier: .topFirst, offset: .zero, diameter: 48)]
            let layout = PlacementLayout(
                entries: entries, region: MapRect(x: 0, y: 0, width: 1000, height: 1000), considered: 1
            )
            let places = ["f": PlacementLens.Place(point: CGPoint(x: 100, y: 200), scale: 1, shape: .circle)]
            let free = CGRect(x: 0, y: 0, width: 1000, height: 1000)
            let lensed = PlacementLens.apply(layout, focus: "f", places: places, config: config, freeArea: free)
            #expect(lensed.tethers.contains("f") == (config.heardDrift != nil), "tether: \(lensed.tethers)")
            return try #require(lensed.entries.first { $0.id == "f" })
        }
        let still = try lensed(.default)
        #expect(still.offset == .zero, "the flag off: \(still.offset)")
        let drifted = try lensed(PlacementConfig.default.drifting(true))
        let offset = drifted.offset
        // Toward (500, 500): (400, 300), so 4 across for 3 down.
        #expect(abs(Double(offset.dx * 3 - offset.dy * 4)) < 1e-6 && offset.dx > 0, "toward the centre: \(offset)")
        #expect(hypot(offset.dx, offset.dy) > PlacementConfig.default.satelliteTetherShift, "\(offset)")
    }
}
