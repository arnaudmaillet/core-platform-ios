import CoreGraphics
import CoreLocation
import Testing
@testable import Maps

/// The faces laid out where a glide will stop, before the map is there
/// (#3213): as the pass at rest will lay them.
struct MapGlideAheadTests {
    private static let paris = CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522)
    private static let zoom = 14.0
    private static let perPoint = WebMercator.worldSide / (512 * pow(2, zoom))

    private static func frame(at centre: MapPoint, pitch: Double) -> MapFacesFrame {
        pitch == 0
            ? MapFacesProjectionTests.flatFrame(centre: centre.coordinate, zoom: zoom)
            : MapFacesTiltTests.frame(pitch: pitch, zoom: zoom, centre: centre.coordinate).frame
    }

    /// Seen from the lift, a post stands where the map at rest will show it,
    /// at its size there, flat or tilted.
    @Test(arguments: [0.0, 35.0]) func aPostStandsWhereTheRestShowsIt(pitch: Double) throws {
        let start = MapPoint(Self.paris), way = SIMD2(420.0, -260.0) * Self.perPoint
        let rest = MapPoint(x: start.x + way.x, y: start.y + way.y)
        let visible = MapRect(
            x: start.x - 215 * Self.perPoint, y: start.y - 466 * Self.perPoint, width: 430 * Self.perPoint,
            height: 932 * Self.perPoint
        )
        let ahead = PlacementAhead(frame: Self.frame(at: start, pitch: pitch), way: way, visible: visible, keepOut: [])
        for (x, y) in [(0.0, 0.0), (120, -300), (-180, 250)] {
            let post = MapPoint(x: rest.x + x * Self.perPoint, y: rest.y + y * Self.perPoint)
            let seen = try #require(ahead.placed(post))
            let truth = try #require(Self.frame(at: rest, pitch: pitch).placed(MapFaceAnchor(post.coordinate)))
            #expect(hypot(seen.point.x - truth.point.x, seen.point.y - truth.point.y) < 0.05, "\(seen) \(truth)")
            #expect(abs(seen.scale - truth.scale) < 1e-3)
        }
        #expect(abs(ahead.arrival.midX - rest.x) < 1e-3 && abs(ahead.arrival.midY - rest.y) < 1e-3)
    }

    /// The chrome stays where it is on the screen: the post it covers at the
    /// lift is a face at rest, and the one that comes under it a dot.
    @Test func theChromeIsWhereItWillBeAtRest() throws {
        let start = MapPoint(Self.paris), way = SIMD2(0, 400) * Self.perPoint
        let visible = MapRect(
            x: start.x - 215 * Self.perPoint, y: start.y - 466 * Self.perPoint, width: 430 * Self.perPoint,
            height: 932 * Self.perPoint
        )
        let bar = CGRect(x: 0, y: 820, width: 430, height: 112)
        let ahead = PlacementAhead(
            frame: Self.frame(at: start, pitch: 0), way: way, visible: visible, keepOut: [bar]
        )
        func candidate(_ id: String, down points: Double) -> PlacementCandidate {
            PlacementCandidate(
                id: id, anchor: MapPoint(x: start.x, y: start.y + points * Self.perPoint),
                priority: PlacementPriority(rank: .rest)
            )
        }
        let config = PlacementConfig.map
        let layout = PlacementEngine.layout(PlacementSnapshot(
            index: PlacementIndex([candidate("under the bar now", down: 400), candidate("under it then", down: 800)]),
            region: PlacementRegion.covering(visible: ahead.arrival, overscan: config.overscan),
            projection: ahead.projection(config), config: config
        ))
        let tiers = Dictionary(uniqueKeysWithValues: layout.entries.map { ($0.id, $0.tier) })
        #expect(tiers["under the bar now"]?.isFace == true)
        #expect(tiers["under it then"]?.isFace != true)
    }

    // MARK: - The post it chose keeps its face

    private static let region = MapRect(x: -1000, y: -1000, width: 2000, height: 2000)

    /// Posts of one spot, by their likes: a tie goes to the smaller id.
    private static func layouts(
        _ likes: [String: Double], heard: String? = nil, kept: String?, after previous: PlacementLayout? = nil
    ) -> PlacementRoomLayouts {
        PlacementEngine.layouts(PlacementSnapshot(
            index: PlacementIndex(likes.map { id, likes in
                PlacementCandidate(
                    id: id, anchor: MapPoint(x: 0, y: 0), priority: PlacementPriority(rank: .rest, score: likes)
                )
            }),
            region: region, projection: .mercator(origin: MapPoint(x: 0, y: 0), pointsPerMapPoint: 1),
            topIDs: heard.map { [$0] } ?? [], previous: previous, config: .map, keptID: kept
        ))
    }

    private static func faces(_ layout: PlacementLayout) -> [String] {
        layout.entries.filter(\.tier.isFace).map(\.id)
    }

    /// Several posts on one spot, their likes not there yet: the glide chooses
    /// the one with the face. The likes come while the map glides, and another
    /// has more: the chosen one keeps the face, at its plain size, to the rest
    /// and once heard there — the map never stops on a post for another to be
    /// heard.
    @Test func thePostItChoseKeepsItsFaceAsTheLikesCome() {
        let before = Self.layouts(["m4": 0, "m6": 0, "m9": 0], kept: nil)
        #expect(Self.faces(before.shown) == ["m4"])

        let likes = ["m4": 456.0, "m6": 530, "m9": 678]
        let free = Self.layouts(likes, kept: nil, after: before.resting)
        #expect(Self.faces(free.shown) == ["m9"], "a free glide's faces follow the likes, as ever")

        let gliding = Self.layouts(likes, kept: "m4", after: before.resting)
        #expect(Self.faces(gliding.shown) == ["m4"])
        #expect(gliding.shown.entries.first?.tier == .large, "not grown before it is heard")
        #expect(Set(gliding.shown.groups["m4"] ?? []) == ["m6", "m9"], "the others behind it")

        let heard = Self.layouts(likes, heard: "m4", kept: nil, after: gliding.resting)
        #expect(Self.faces(heard.shown) == ["m4"], "at rest, as any heard post")
    }

    /// A finger or another move takes the map: the pile's face goes to the
    /// post with the most likes, as before any glide.
    @Test func aChoiceLetGoGivesTheFaceBack() {
        let likes = ["m4": 456.0, "m6": 530, "m9": 678]
        let gliding = Self.layouts(likes, kept: "m4")
        #expect(Self.faces(gliding.shown) == ["m4"])
        #expect(Self.faces(Self.layouts(likes, kept: nil, after: gliding.resting).shown) == ["m9"])
    }

    /// The post it chose is on the map no more, or its picture never came: a
    /// marker without one is not laid, and its neighbours are as without it.
    @Test func aChoiceThatIsNotThereChangesNothing() {
        let likes = ["m6": 530.0, "m9": 678]
        #expect(Self.layouts(likes, kept: "m4") == Self.layouts(likes, kept: nil))
    }

    /// The likes were there, and a neighbour had the face already: the chosen
    /// post takes it.
    @Test func thePostItChoseTakesTheFaceBack() {
        let likes = ["m4": 456.0, "m9": 678]
        let theirs = Self.layouts(likes, kept: nil)
        #expect(Self.faces(theirs.shown) == ["m9"])
        #expect(Self.faces(Self.layouts(likes, kept: "m4", after: theirs.resting).shown) == ["m4"])
    }

    /// A choice made, changed or let go runs one pass, then none; and none
    /// runs for a free glide.
    @Test func aChoiceRunsOnePass() {
        let camera = PlacementCamera(
            zoom: 14, visible: MapRect(x: 0, y: 0, width: 100, height: 100), isGlobe: false, isMoving: true, time: 1
        )
        func decide(_ kept: String?, after last: String?) -> PlacementDecision {
            PlacementSchedule.decide(
                last: PlacementRun(camera: camera, region: Self.region, dataVersion: 1, keptID: last), camera: camera,
                dataVersion: 1, keptID: kept
            )
        }
        #expect(decide("m4", after: nil) == .run(.glideChoiceChanged))
        #expect(decide("m9", after: "m4") == .run(.glideChoiceChanged))
        #expect(decide(nil, after: "m4") == .run(.glideChoiceChanged))
        #expect(decide("m4", after: "m4") == .reuse)
        #expect(decide(nil, after: nil) == .reuse)
    }
}
