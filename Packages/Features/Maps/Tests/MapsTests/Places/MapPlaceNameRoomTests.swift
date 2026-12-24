import CoreGraphics
import Testing
@testable import Maps

/// The names beside the tight rings (#3161): each measured against every
/// face, badge and dot drawn, whatever the ring holds and however near the
/// next city stands.
struct MapPlaceNameRoomTests {
    private static let size = CGSize(width: 62, height: 16)

    /// Two cities, `loaded` posts in the first, the other `away` points from
    /// it toward `angle`.
    private static func field(_ loaded: Int, shape: @escaping (Int) -> PlacementShape, away: Double, angle: Double)
        -> PlacementRingField {
        PlacementRingField(
            cities: [
                .init(id: "paris", x: 220, y: 400, posts: 40, loaded: loaded),
                .init(id: "amiens", x: 220 + away * cos(angle), y: 400 + away * sin(angle), posts: 9),
            ],
            shape: shape
        )
    }

    /// What the canvas hands the plan for `drawn`.
    private static func room(_ drawn: [PlacementRingField.Drawn], _ field: PlacementRingField, screen: CGRect? = nil)
        -> (places: [MapPlaceLabelPlan.Place], room: MapPlaceLabelPlan.Room) {
        var places: [MapPlaceLabelPlan.Place] = []
        var dots: [CGRect] = []
        for city in field.cities {
            let own = drawn.filter { $0.city == city.id && !$0.isDot }
            guard !own.isEmpty else { continue }
            places.append(.init(id: city.id, weight: city.posts, size: size, faces: own.map(\.id)))
            if own.count > 1 { dots.append(MapPlaceLabelPlan.dot(at: field.onScreen(city.x, city.y))) }
        }
        let faces = drawn.map { face in
            MapPlaceLabelPlan.Face(id: face.id, frame: MapPlaceLabelPlan.frame(
                centre: face.centre, halves: (face.outline.halfWidth, face.outline.halfHeight),
                mark: 2 * (face.badge?.radius ?? 0)
            ))
        }
        return (places, .init(faces: faces, dots: dots, screen: screen))
    }

    /// The name of `place` as it is drawn.
    private static func label(_ place: String, _ names: MapPlaceLabelPlan.Names, _ room: MapPlaceLabelPlan.Room)
        -> CGRect? {
        guard names.shown.contains(place), let id = names.faces[place],
              let face = room.faces.first(where: { $0.id == id }) else { return nil }
        return MapPlaceLabelPlan.spot(under: face.frame, size: size, gap: MapPlaceLabelPlan.gap)
    }

    /// The air between `label` and what `face` draws, its badge included.
    private static func air(_ label: CGRect, _ face: PlacementRingField.Drawn) -> Double {
        let box = PlacementFlower.Outline(
            halfWidth: Double(label.width) / 2, halfHeight: Double(label.height) / 2, corner: 0
        )
        let words = PlacementRingField.Drawn(
            id: "words", city: nil, centre: CGPoint(x: label.midX, y: label.midY), outline: box, badge: nil, isDot: false
        )
        return PlacementRingField.gap(words, face)
    }

    @Test func noNameCoversAFaceNorIsCovered() {
        let round: (Int) -> PlacementShape = { _ in .circle }
        let square: (Int) -> PlacementShape = { _ in MapFaceShape.square.outline }
        let badged: (Int) -> PlacementShape = { PlacementRingField.badged($0) }
        var named = 0
        for (kind, shape) in [("round", round), ("square", square), ("badged", badged)] {
            for loaded in 1...4 {
                for away in [60.0, 90, 130, 161, 200, 400] {
                    for step in 0..<12 {
                        let field = Self.field(loaded, shape: shape, away: away, angle: Double(step) * .pi / 6)
                        let drawn = field.drawn(field.layout())
                        let (places, room) = Self.room(drawn, field)
                        let names = MapPlaceLabelPlan.names(places, in: room)
                        let what = "\(kind) \(loaded) at \(away), step \(step)"
                        for place in places {
                            guard let label = Self.label(place.id, names, room) else { continue }
                            named += 1
                            let least = drawn.map { Self.air(label, $0) }.min() ?? 0
                            #expect(least > 1, "\(place.id) \(least) pt from a face: \(what)")
                            #expect(!room.dots.contains { $0.intersects(label) }, "\(place.id) on a dot: \(what)")
                        }
                        if let one = Self.label("paris", names, room), let other = Self.label("amiens", names, room) {
                            #expect(!one.intersects(other), "one name on the other: \(what)")
                        }
                        #expect(away < 400 || names.shown.count == places.count, "room for both: \(what)")
                    }
                }
            }
        }
        #expect(named > 1_000, "\(named) names measured")
    }

    /// Alone, a ring is named under its lowest face: under the ring, never in
    /// it.
    @Test func aRingIsNamedUnderItsLowestFace() throws {
        for loaded in 1...4 {
            let field = Self.field(loaded, shape: { PlacementRingField.badged($0) }, away: 600, angle: 0)
            let drawn = field.drawn(field.layout())
            let (places, room) = Self.room(drawn, field)
            let label = try #require(Self.label("paris", MapPlaceLabelPlan.names(places, in: room), room))
            let own = room.faces.filter { $0.id.hasPrefix("paris") }
            #expect(own.allSatisfy { $0.frame.maxY < label.minY }, "\(loaded) faces")
        }
    }

    /// A pan at rest: the bars, the edges and the reticle hide a name, and
    /// give it back under the same face. None ever changes face.
    @Test func aPanMovesNoNameToAnotherFace() {
        var field = Self.field(4, shape: { PlacementRingField.badged($0) }, away: 170, angle: 1)
        let screen = CGRect(x: 0, y: 0, width: 393, height: 852)
        var kept: [String: String] = [:]
        var shown: Set<Int> = []
        var layout: PlacementLayout?
        for step in 0..<60 {
            field.origin = CGPoint(x: Double(step) * 9 - 250, y: Double(step) * 14 - 430)
            let next = field.layout(after: layout)
            layout = next
            var (places, room) = Self.room(field.drawn(next), field, screen: screen)
            room.chrome = [CGRect(x: 0, y: 0, width: 393, height: 116), CGRect(x: 0, y: 700, width: 393, height: 152)]
            room.taken = [CGRect(x: 187, y: 374, width: 19, height: 19)]
            let names = MapPlaceLabelPlan.names(places, keeping: kept, in: room)
            #expect(kept.isEmpty || names.faces == kept, "a name changed face at step \(step)")
            kept = names.faces
            shown.insert(names.shown.count)
        }
        #expect(kept.count == 2 && shown.contains(0) && shown.contains(2), "names went and came: \(shown)")
    }
}
