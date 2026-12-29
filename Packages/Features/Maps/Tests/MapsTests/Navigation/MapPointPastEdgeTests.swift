import CoreGraphics
import CoreLocation
import Testing
@testable import Maps

/// A glide is followed past the screen's edges (#3213): Mapbox answers
/// (-1, -1) there, and what is left to run is still exact.
struct MapPointPastEdgeTests {
    private static let paris = CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522)
    private static let size = CGSize(width: 430, height: 932)

    /// The map as Mapbox answers for it: nothing past its edges.
    private static func mapbox(_ frame: MapFacesFrame) -> (CLLocationCoordinate2D) -> CGPoint {
        { coordinate in
            let point = frame.project(MapFaceAnchor(coordinate)).point
            return CGRect(origin: .zero, size: size).contains(point) ? point : CGPoint(x: -1, y: -1)
        }
    }

    /// The map's frame once it has slid by `slide` points from `paris`.
    private static func frame(slid slide: CGVector, pitch: Double = 0) -> MapFacesFrame {
        let zoom = 14.0, perPoint = 1 / (512 * pow(2, zoom))
        let from = WebMercator.point(for: paris), world = WebMercator.worldSide
        let centre = MapPoint(
            x: from.x - Double(slide.dx) * perPoint * world, y: from.y - Double(slide.dy) * perPoint * world
        ).coordinate
        return pitch == 0
            ? MapFacesProjectionTests.flatFrame(centre: centre, zoom: zoom)
            : MapFacesTiltTests.frame(pitch: pitch, zoom: zoom, centre: centre).frame
    }

    private static func near(_ one: CGPoint, _ other: CGPoint, within gap: CGFloat = 0.01) -> Bool {
        hypot(one.x - other.x, one.y - other.y) < gap
    }

    /// Off the screen to the right, the left, the bottom and the top: the
    /// lift's centre slid that far, and the glide has the rest to run.
    @Test(arguments: [
        CGVector(dx: 400, dy: 0), CGVector(dx: -400, dy: 0), CGVector(dx: 0, dy: 700), CGVector(dx: 0, dy: -700),
        CGVector(dx: -330, dy: 520)
    ])
    func whatIsLeftToRunIsExactPastEachEdge(slid: CGVector) {
        let centre = CGPoint(x: Self.size.width / 2, y: Self.size.height / 2)
        let whole = CGVector(dx: slid.dx * 1.25, dy: slid.dy * 1.25)
        let lift = MapFreeNavGlide.Lift(id: nil, glide: whole, centre: Self.paris, point: centre)
        let now = Self.frame(slid: slid), mapbox = Self.mapbox(now)
        #expect(mapbox(Self.paris) == MapFacesFrame.pastEdge, "the lift's centre is still on the screen")
        let left = lift.remaining(centreNow: now.point(for: Self.paris, map: mapbox))
        #expect(abs(left.dx - slid.dx * 0.25) < 0.01 && abs(left.dy - slid.dy * 0.25) < 0.01, "\(left)")
    }

    /// The last frame drawn is a camera late in the map's own event: the
    /// point is where the map is now, not where it was drawn.
    @Test func aFrameDrawnBeforeTheMapMovedIsCorrected() {
        let drawn = Self.frame(slid: CGVector(dx: -420, dy: 6)), now = Self.frame(slid: CGVector(dx: -445, dy: 0))
        let truth = now.project(MapFaceAnchor(Self.paris)).point
        let point = drawn.point(for: Self.paris, map: Self.mapbox(now))
        #expect(Self.near(point, truth), "\(point) for \(truth)")
    }

    /// Tilted, the ground past an edge runs at another scale: the matrices
    /// know it.
    @Test func aTiltedMapIsFollowedPastItsEdgesToo() {
        let now = Self.frame(slid: CGVector(dx: -420, dy: 0), pitch: 30)
        let truth = now.project(MapFaceAnchor(Self.paris)).point
        #expect(Self.mapbox(now)(Self.paris) == MapFacesFrame.pastEdge)
        #expect(Self.near(now.point(for: Self.paris, map: Self.mapbox(now)), truth))
    }

    /// On the screen, the map's own answer: nothing changes there.
    @Test func onTheScreenTheMapAnswers() {
        let now = Self.frame(slid: CGVector(dx: -100, dy: 40))
        let point = now.point(for: Self.paris) { _ in CGPoint(x: 115.5, y: 506) }
        #expect(point == CGPoint(x: 115.5, y: 506))
    }
}
