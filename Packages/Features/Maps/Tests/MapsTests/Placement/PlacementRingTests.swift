import CoreGraphics
import CoreLocation
import Foundation
import Testing
@testable import Maps

/// One ring of four faces at most a city, and nothing nearer its dot than
/// they are (#3161).
@MainActor
struct PlacementRingTests {
    private typealias Field = PlacementRingField
    private typealias Tuning = PlacementRingTuning

    /// Paris at (400, 400) and a smaller city `distance` points away,
    /// `degrees` clockwise from straight up.
    private static func pair(_ distance: Double, degrees: Double = 0) -> Field {
        let spot = PlacementFlower.spot(degrees: degrees, radius: distance)
        return Field(cities: [
            Field.City(id: "paris", x: 400, y: 400, posts: 900, loaded: 9, authors: 9),
            Field.City(id: "amiens", x: 400 + Double(spot.dx), y: 400 + Double(spot.dy), posts: 8),
        ])
    }

    /// The issue's table, at one distance of each row.
    @Test(arguments: [
        (200.0, PlacementRings.State.ring, 200.0), (160, .ring, 160), (130, .face, 130), (100, .face, 100),
        (90, .face, 100), (77, .face, 100), (75, .dot, 76), (60, .dot, 76), (51, .hidden, 0), (5, .hidden, 0),
    ])
    func theSmallerCityShowsWhatItsDistanceLeaves(distance: Double, state: PlacementRings.State, stands: Double) {
        for degrees in stride(from: 0.0, to: 360, by: 30) {
            let field = Self.pair(distance, degrees: degrees)
            let layout = field.layout()
            #expect(field.states(layout) == ["paris": .ring, "amiens": state], "\(distance) pt at \(degrees)°")
            guard state == .face || state == .dot, let one = field.drawn(layout).first(where: { $0.city == "amiens" })
            else { continue }
            let from = Field.distance(one.centre, CGPoint(x: 400, y: 400))
            #expect(abs(from - stands) < 0.01, "\(distance) pt at \(degrees)°: drawn \(from) pt away")
            #expect(Field.distance(one.centre, field.onScreen(field.cities[1].x, field.cities[1].y)) <= 24.01)
        }
    }

    /// At every distance, whatever the shapes: nothing stands nearer a dot
    /// than its own ring's faces, and no two markers cover each other,
    /// badges included.
    @Test func nothingComesNearerADotThanItsFacesAndNothingOverlaps() {
        for distance in stride(from: 4.0, through: 220, by: 6) {
            for degrees in stride(from: 0.0, to: 360, by: 20) {
                var field = Self.pair(distance, degrees: degrees)
                field.shape = Field.badged
                for step in 0..<8 {
                    let spot = PlacementFlower.spot(degrees: Double(step) * 45 + 9, radius: 30 + Double(step) * 14)
                    field.lone["lone-\(step)"] = CGPoint(x: 400 + spot.dx, y: 400 + spot.dy)
                }
                expectRules(field, field.layout(), "\(distance) pt at \(degrees)°")
            }
        }
    }

    private func expectRules(
        _ field: Field, _ layout: PlacementLayout, _ label: String, sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let drawn = field.drawn(layout)
        for city in field.cities where field.states(layout)[city.id] == .ring {
            let dot = field.onScreen(city.x, city.y)
            let own = drawn.filter { $0.city == city.id }
            #expect(own.count <= Tuning.faces, "\(label): \(own.count) faces", sourceLocation: sourceLocation)
            let farthest = own.map { Field.distance($0.centre, dot) }.max() ?? 0
            #expect(abs(farthest - Tuning.radius) < 0.01, "\(label)", sourceLocation: sourceLocation)
            for other in drawn where other.city != city.id {
                let away = Field.distance(other.centre, dot)
                #expect(away > farthest + 1, "\(label): \(other.id) \(away) pt away", sourceLocation: sourceLocation)
            }
        }
        for (number, one) in drawn.enumerated() {
            for other in drawn.dropFirst(number + 1) {
                let gap = Field.gap(one, other)
                #expect(gap > -0.6, "\(label): \(one.id) over \(other.id) by \(-gap)", sourceLocation: sourceLocation)
            }
        }
    }

    /// A ring's faces, two to four, round and square, badged: apart from each
    /// other, from their badges and from the dot.
    @Test(arguments: 2...4)
    func aRingsFacesKeepClearOfEachOther(count: Int) {
        for first in 0..<4 {
            var field = Field(cities: [Field.City(id: "c", x: 300, y: 300, posts: 40, loaded: count, authors: count)])
            field.shape = { Field.badged($0 + first) }
            let drawn = field.drawn(field.layout())
            #expect(drawn.count == count)
            for (number, one) in drawn.enumerated() {
                for other in drawn.dropFirst(number + 1) {
                    #expect(Field.gap(one, other) > 1.5, "\(count) faces: \(Field.gap(one, other)) pt")
                }
                let dot = PlacementFlower.dotGap(
                    one.outline, at: CGVector(dx: one.centre.x - 300, dy: one.centre.y - 300),
                    dot: PlacementFlower.dotDiameter / 2
                )
                #expect(dot >= PlacementFlower.dotClearance - 0.01, "\(dot) pt from the dot")
                if let badge = one.badge {
                    let away = Field.distance(badge.centre, CGPoint(x: 300, y: 300)) - badge.radius
                    #expect(away > PlacementFlower.dotDiameter / 2 + 1, "its badge \(away) pt from the dot's centre")
                }
            }
        }
    }

    /// Paris and Amiens, zooming in slowly: nothing, a small dot, one face,
    /// two rings — each once, never back.
    @Test func zoomingInOpensTheSmallerCityOneStateAtATime() {
        var field = Self.pair(100, degrees: 0)
        var layout: PlacementLayout?
        var seen: [PlacementRings.State] = []
        for step in 0...400 {
            field.scale = 0.3 * pow(1.005, Double(step))
            let next = field.layout(after: layout)
            let state = field.states(next)["amiens"] ?? .hidden
            if seen.last != state { seen.append(state) }
            #expect(field.states(next)["paris"] == .ring)
            layout = next
        }
        #expect(seen == [.hidden, .dot, .face, .ring])
    }

    /// Fingers resting at a limit, the distance trembling by 2 pt: one change
    /// at most, never a blink.
    @Test(arguments: [Tuning.dot, Tuning.movedFace, Tuning.face, Tuning.ownRing])
    func aTremorAtALimitNeverBlinks(limit: Double) {
        for start in [limit - 8, limit + 8] {
            var field = Self.pair(100)
            field.scale = start / 100
            var layout = field.layout()
            var changes = 0
            for step in 0..<40 {
                field.scale = (limit + (step.isMultiple(of: 2) ? 2 : -2)) / 100
                let next = field.layout(after: layout)
                if field.states(next) != field.states(layout) { changes += 1 }
                layout = next
            }
            #expect(changes <= 1, "\(limit) pt from \(start): \(changes) changes")
        }
    }

    /// Moving the map opens and closes no ring, and moves no face of one:
    /// with the bigger city off the screen, the smaller one still gives way.
    @Test func aPanChangesNoRing() throws {
        var field = Self.pair(120, degrees: 90)
        field.cities.append(Field.City(id: "lille", x: 700, y: 380, posts: 60))
        let first = field.layout()
        let states = field.states(first)
        #expect(states == ["paris": .ring, "amiens": .face, "lille": .ring])
        var layout = first
        for step in 1...60 {
            field.origin = CGPoint(x: Double(step) * 12, y: Double(step % 7) * 40)
            layout = field.layout(after: layout)
            #expect(field.states(layout) == states)
            #expect(layout.entries.map(\.id) == first.entries.map(\.id))
            for (now, before) in zip(layout.entries, first.entries) {
                let slid = hypot(now.offset.dx - before.offset.dx, now.offset.dy - before.offset.dy)
                #expect(slid < 1e-6 && now.tier == before.tier, "\(now.id) moved on a pan")
            }
            #expect(field.states(field.layout()) == states, "it depends on where the map came from")
        }
    }

    /// The bigger city keeps its ring wherever either stands.
    @Test func theCityWithFewerPostsGivesWay() {
        var field = Self.pair(110)
        #expect(field.states(field.layout()) == ["paris": .ring, "amiens": .face])
        field.cities[1].posts = 901
        #expect(field.states(field.layout()) == ["paris": .face, "amiens": .ring])
    }

    /// One post an author; the same authors again only when they are too few.
    @Test func aRingShowsOnePostAnAuthor() {
        var field = Field(cities: [Field.City(id: "c", x: 300, y: 300, posts: 40, loaded: 12, authors: 12)])
        func authors() -> [String] {
            let index = PlacementIndex(field.candidates())
            return field.layout().entries.compactMap { index.slot(of: $0.id).flatMap { index.candidates[$0].author } }
        }
        #expect(Set(authors()).count == 4)
        field.cities[0].authors = 5
        #expect(Set(authors()).count == 4)
        field.cities[0].authors = 2
        #expect(authors().count == 4 && Set(authors()).count == 2, "two people fill the ring")
        // The best posts of each, then the best left.
        #expect(PlacementRings.choice([0, 1, 2, 3, 4]) { ["a", "a", "a", "b", "c"][$0] } == [0, 3, 4, 1])
        #expect(PlacementRings.choice([0, 1, 2, 3, 4]) { _ in nil } == [0, 1, 2, 3], "unknown: each their own")
    }

    /// Every post in hand of a city is a tap away: drawn, or behind each of
    /// its faces; a hidden city's are in no other city's (#3142).
    @Test func everyPostOfACityIsBehindItsFaces() {
        for distance in [200.0, 130, 60, 30] {
            var field = Self.pair(distance)
            field.lone["far"] = CGPoint(x: 700, y: 700)
            let layout = field.layout()
            for entry in layout.entries where entry.id != "far" {
                let city = entry.id.split(separator: "-")[0]
                let reached = Set([entry.id] + (layout.groups[entry.id] ?? []))
                let own = Set(field.candidates().filter { $0.place == String(city) }.map(\.id))
                #expect(reached == own, "\(distance) pt, \(entry.id): \(reached.symmetricDifference(own))")
            }
            #expect(layout.groups["far"] == nil)
        }
    }

    /// A post far from any city keeps its own face; one beside a ring stands
    /// no nearer its dot than the ring's faces, and goes to no city.
    @Test func aLonePostStaysAndKeepsOffTheRing() throws {
        var field = Self.pair(300)
        field.lone = ["far": CGPoint(x: 100, y: 700), "near": CGPoint(x: 420, y: 410)]
        let layout = field.layout()
        let far = try #require(layout.entries.first { $0.id == "far" })
        #expect(far.tier == .large && far.offset == .zero)
        let cities = layout.groups.filter { $0.key.hasPrefix("paris") || $0.key.hasPrefix("amiens") }
        #expect(!cities.values.contains { $0.contains("near") }, "in a city's count")
        expectRules(field, layout, "a post in the ring")
    }

    /// The sea on one side: fewer faces, on the land.
    @Test func aRingKeepsToTheLand() {
        var field = Field(cities: [Field.City(id: "brest", x: 134_000_000, y: 92_000_000, posts: 40)])
        field.origin = CGPoint(x: 133_999_600, y: 91_999_600)
        let west = MapPoint(x: 134_000_000 - 5, y: 0).coordinate.longitude
        field.land = { _ in { $0.longitude > west } }
        let drawn = field.drawn(field.layout())
        #expect(drawn.count >= 2 && drawn.count < 4)
        #expect(drawn.allSatisfy { $0.centre.x >= 395 }, "\(drawn.map(\.centre))")
        // On the sea itself, no land to keep to.
        field.land = { _ in nil }
        #expect(field.drawn(field.layout()).count == 4)
    }

    /// A better post that arrives takes no face's place under a finger
    /// (#2890), nor does one that leaves move the others.
    @Test func newPostsMoveNoFace() throws {
        var field = Field(cities: [Field.City(id: "c", x: 300, y: 300, posts: 40, loaded: 4, authors: 4)])
        let first = field.layout()
        field.cities[0].loaded = 9
        field.cities[0].authors = 9
        let more = field.layout(after: first)
        #expect(Set(more.entries.map(\.id)) == Set(first.entries.map(\.id)))
        for entry in more.entries {
            #expect(entry.offset == first.entries.first { $0.id == entry.id }?.offset, "\(entry.id) moved")
        }
        // Three left: the two that stay keep a face.
        field.cities[0].loaded = 2
        #expect(Set(field.layout(after: more).entries.map(\.id)) == ["c-0", "c-1"])
    }

    /// A small dot's tap goes in just far enough for its city to open.
    @Test func aSmallDotSaysHowFarInItsCityOpens() throws {
        for distance in [54.0, 60, 74] {
            var field = Self.pair(distance)
            let layout = field.layout()
            #expect(layout.placeDots.count == 1, "one dot a city")
            let dot = try #require(layout.placeDots.values.first)
            #expect(dot.place == "amiens" && dot.centre == MapPoint(x: field.cities[1].x, y: field.cities[1].y))
            field.scale = dot.opens
            #expect(field.states(field.layout(after: layout))["amiens"] == .ring, "\(distance) pt × \(dot.opens)")
            #expect(MapboxCanvas.zoom(opening: dot, from: 5) == 5 + log2(dot.opens))
        }
    }

    /// Three cities in a row: the middle one gives way to the biggest, and
    /// the last, clear of both, opens.
    @Test func aCityThatGaveWayTakesLittleRoom() {
        let field = Field(cities: [
            Field.City(id: "a", x: 200, y: 300, posts: 100), Field.City(id: "b", x: 260, y: 300, posts: 50),
            Field.City(id: "c", x: 365, y: 300, posts: 20),
        ])
        #expect(field.states(field.layout()) == ["a": .ring, "b": .dot, "c": .ring])
    }

    /// Turned toward the globe's limb, where the ground is foreshortened,
    /// still nothing stands nearer a dot than its own faces.
    @Test func nothingComesNearerADotOnTheGlobe() {
        let cities = [(48.0, 0.0, 90), (52, 4, 20), (41, -4, 40), (42, 14, 30), (60, 10, 8), (30, 2, 12)]
        let places = cities.enumerated().map { number, city in
            PlacementRings.Place(
                id: "p\(number)", centre: MapPoint(CLLocationCoordinate2D(latitude: city.0, longitude: city.1)),
                posts: city.2
            )
        }
        let candidates = places.flatMap { place in
            (0..<5).map { number in
                PlacementCandidate(
                    id: "\(place.id)-\(number)", anchor: place.centre,
                    priority: PlacementPriority(rank: .rest, score: Double(100 - number)), place: place.id
                )
            }
        }
        let index = PlacementIndex(candidates)
        for longitude in stride(from: -60.0, through: 90, by: 5) {
            for perWorld in [2_000.0, 5_000, 9_000] {
                let globe = MapGlobeProjection(center: CLLocationCoordinate2D(latitude: 30, longitude: longitude))
                let projection = PlacementProjection.globe(
                    globe, screenCentre: CGPoint(x: 220, y: 470), pointsPerMapPoint: perWorld / WebMercator.worldSide
                )
                let layout = PlacementEngine.layouts(PlacementSnapshot(
                    index: index, region: .world, projection: projection, config: .map,
                    rings: PlacementRings(places: places)
                )).shown
                expectNearest(layout, index: index, projection: projection, "\(perWorld) at \(longitude)°")
            }
        }
    }

    private func expectNearest(
        _ layout: PlacementLayout, index: PlacementIndex, projection: PlacementProjection, _ label: String
    ) {
        let drawn = layout.entries.compactMap { entry -> (place: String?, at: CGPoint)? in
            guard let slot = index.slot(of: entry.id),
                  let point = projection.screenPoint(index.candidates[slot].anchor) else { return nil }
            let at = CGPoint(x: point.x + entry.offset.dx, y: point.y + entry.offset.dy)
            return (index.candidates[slot].place, at)
        }
        for key in layout.flowers.keys {
            guard let slot = index.slot(of: key),
                  let dot = projection.screenPoint(index.candidates[slot].anchor) else { continue }
            for other in drawn where other.place != index.candidates[slot].place {
                let away = Field.distance(other.at, dot)
                #expect(away > Tuning.radius, "\(label): \(other.place ?? "") \(away) pt from \(key)'s dot")
            }
        }
    }

    /// A heard face of a ring grows; the others stay drawn, and the ring
    /// comes back as it was.
    @Test func hearingAFaceKeepsItsRing() throws {
        let field = Self.pair(200)
        let rest = field.layouts()
        let heard = field.layouts(after: rest.resting, focus: "paris-2")
        let focus = try #require(heard.shown.entries.first)
        #expect(focus.id == "paris-2" && focus.tier == .topFirst)
        #expect(Set(heard.shown.entries.map(\.id)) == Set(rest.shown.entries.map(\.id)))
        #expect(heard.resting.entries == rest.resting.entries && heard.pickable == rest.pickable)
        // A post of the city that has no face there, heard: it takes the last
        // one's seat, only while heard.
        let other = field.layouts(after: rest.resting, focus: "paris-7")
        #expect(other.shown.entries.contains { $0.id == "paris-7" && $0.tier == .topFirst })
        #expect(field.drawn(other.shown).filter { $0.city == "paris" }.count == 4)
        #expect(field.layouts(after: other.resting).shown.entries == rest.shown.entries)
    }
}

/// Without the server's places (#3161): the posts are grouped by how close
/// they stand on the screen, in the same rings and the same free zone.
@MainActor
struct PlacementRingClosenessTests {
    private static func layout(
        _ points: [String: CGPoint], scale: Double = 1, after previous: PlacementLayout? = nil
    ) -> PlacementLayout {
        let candidates = points.sorted { $0.key < $1.key }.enumerated().map { number, post in
            PlacementCandidate(
                id: post.key, anchor: MapPoint(x: post.value.x, y: post.value.y),
                priority: PlacementPriority(rank: .rest, score: Double(1_000 - number))
            )
        }
        return PlacementEngine.layouts(PlacementSnapshot(
            index: PlacementIndex(candidates), region: .world,
            projection: .mercator(origin: MapPoint(x: 0, y: 0), pointsPerMapPoint: scale), previous: previous,
            config: .map, rings: PlacementRings(byCloseness: true, memory: previous?.ringMemory ?? .empty)
        )).shown
    }

    private static let crowd: [String: CGPoint] = {
        var points: [String: CGPoint] = [:]
        for number in 0..<8 {
            let spot = PlacementFlower.spot(degrees: Double(number) * 45, radius: number == 0 ? 0 : 6)
            points["a\(number)"] = CGPoint(x: 300 + spot.dx, y: 300 + spot.dy)
        }
        return points
    }()

    @Test func aCrowdIsOneRingAndAPostAloneOneFace() throws {
        var points = Self.crowd
        points["far"] = CGPoint(x: 600, y: 300)
        points["z-near"] = CGPoint(x: 300, y: 390)
        let layout = Self.layout(points)
        #expect(layout.flowers.count == 1)
        let ring = try #require(layout.flowers["a0"])
        #expect(ring.count == 4)
        for id in ring {
            let entry = try #require(layout.entries.first { $0.id == id })
            let at = try #require(points[id])
            let away = hypot(at.x + entry.offset.dx - 300, at.y + entry.offset.dy - 300)
            #expect(abs(Double(away) - PlacementRingTuning.radius) < 0.01)
        }
        let near = try #require(layout.entries.first { $0.id == "z-near" })
        #expect(near.tier == .large && abs(near.offset.dy - 10) < 0.01, "moved out to 100 pt: \(near.offset)")
        #expect(layout.entries.first { $0.id == "far" }?.offset == .zero)
        #expect(Set(ring + (layout.groups[ring[0]] ?? [])) == Set(Self.crowd.keys))
    }

    /// Zooming slowly changes a group's faces once at a time, and coming back
    /// to a scale from either side never blinks.
    @Test func aTremorSplitsNoCrowd() {
        let points = ["a": CGPoint(x: 100, y: 100), "b": CGPoint(x: 200, y: 100), "c": CGPoint(x: 160, y: 130)]
        for limit in [0.5, 0.52, 0.56, 0.58, 0.76, 1.0, 1.6] {
            var layout = Self.layout(points, scale: limit)
            var changes = 0
            for step in 0..<20 {
                let next = Self.layout(points, scale: limit * (step.isMultiple(of: 2) ? 1.01 : 0.99), after: layout)
                if next.entries.map(\.id) != layout.entries.map(\.id) || next.flowers != layout.flowers { changes += 1 }
                layout = next
            }
            #expect(changes <= 1, "×\(limit): \(changes) changes")
        }
    }
}

/// The distances the plan reads (#3161): the same wherever the camera looks.
struct PlacementMetricTests {
    private static let paris = MapPoint(CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522))
    private static let madrid = MapPoint(CLLocationCoordinate2D(latitude: 40.4168, longitude: -3.7038))

    /// Paris–Madrid is 1,053 km, a sixth of the Earth's radius.
    @Test func theGlobeIsMeasuredAlongTheGround() {
        let metric = PlacementMetric.globe(pointsPerRadian: 1_000)
        let there = metric.position(Self.madrid), here = metric.position(Self.paris)
        #expect(abs(metric.distance(there, here) - 165) < 1.5)
        let moved = metric.moved(there, awayFrom: here, to: 200)
        #expect(abs(metric.distance(moved, here) - 200) < 1)
        #expect(metric.moved(here, awayFrom: here, to: 100) == here)
    }

    /// Mapbox's globe, turned: its ground keeps one scale at the centre.
    @MainActor @Test func aTurnOfTheGlobeKeepsItsScale() {
        func scale(_ latitude: Double, _ longitude: Double) -> Double {
            MapFacesProjectionTests.globeFrame(
                centre: CLLocationCoordinate2D(latitude: latitude, longitude: longitude), distance: 6_000
            ).metric.scale
        }
        let here = scale(48, 2)
        for (latitude, longitude) in [(0.0, 0.0), (30, 90), (-45, 170), (70, -60)] {
            #expect(abs(scale(latitude, longitude) / here - 1) < 1e-3)
        }
    }

    /// The flat map and the globe speak of one scale: crossing from one to
    /// the other keeps a ring's faces.
    @Test func bothSpeakOfOneScale() {
        let world = 512 * exp2(5.5)
        let flat = PlacementMetric.flat(pointsPerMapPoint: world / WebMercator.worldSide)
        #expect(abs(flat.scale - world / (2 * .pi)) < 1e-6)
    }
}
