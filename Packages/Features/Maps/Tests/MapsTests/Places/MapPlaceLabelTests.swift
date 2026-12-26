import CoreGraphics
import Metal
import Testing
import UIKit
@testable import Maps

/// Where the places' names go, and how they come and go (#3103).
struct MapPlaceLabelTests {
    private static let screen = CGRect(x: 0, y: 0, width: 393, height: 852)

    private static func face(_ id: String, _ x: CGFloat, _ y: CGFloat, _ side: CGFloat = 48) -> MapPlaceLabelPlan.Face {
        .init(id: id, frame: CGRect(x: x - side / 2, y: y - side / 2, width: side, height: side))
    }

    private static func place(_ id: String, _ weight: Int, _ faces: [String]) -> MapPlaceLabelPlan.Place {
        .init(id: id, weight: weight, size: CGSize(width: 60, height: 16), faces: faces)
    }

    private static func names(
        _ places: [MapPlaceLabelPlan.Place], _ faces: [MapPlaceLabelPlan.Face], taken: [CGRect] = [],
        chrome: [CGRect] = [], disc: PlacementProjection.Disc? = nil
    ) -> [String: String] {
        let names = MapPlaceLabelPlan.names(
            places, in: .init(faces: faces, screen: screen, chrome: chrome, disc: disc, taken: taken)
        )
        return names.faces.filter { names.shown.contains($0.key) }
    }

    @Test func aNameHangsUnderItsFace() {
        let spot = MapPlaceLabelPlan.spot(
            under: Self.face("a", 200, 300).frame, size: CGSize(width: 60, height: 16), gap: 3
        )
        #expect(spot == CGRect(x: 170, y: 327, width: 60, height: 16))
        // Below the badge that hangs under it (30 % of it, #3071), not across it.
        let badged = MapPlaceLabelPlan.frame(centre: CGPoint(x: 200, y: 300), halves: (24, 24), mark: 18)
        #expect(badged.minY == 276 && abs(badged.maxY - (324 + 5.4)) < 0.001 && badged.midX == 200)
    }

    /// Lyon's dot on the reticle, measured on the simulator (#3142): a face
    /// of the next flower stands a few points in the way. The count steps
    /// beside it, no farther than it must; a name, which is one of many, is
    /// left out.
    @Test func aDotsCountStepsBesideANeighbour() throws {
        let lyon = Self.face("lyon", 188, 463), next = Self.face("next", 248, 537)
        let size = CGSize(width: 80, height: 28)
        let room = MapPlaceLabelPlan.Room(faces: [lyon, next], screen: Self.screen)
        let gap = MapPlaceLabelPlan.countGap
        #expect(MapPlaceLabelPlan.face(for: size, among: ["lyon"], gap: gap, in: room) == nil)
        let found = try #require(MapPlaceLabelPlan.face(
            for: size, among: ["lyon"], gap: gap, nudges: MapPlaceLabelPlan.countNudges, in: room
        ))
        #expect(found.id == "lyon" && found.nudge == -12)
        #expect(room.holds(found.label, under: "lyon"))
        // With room, it stays centred.
        let alone = try #require(MapPlaceLabelPlan.face(
            for: size, among: ["lyon"], gap: gap, nudges: MapPlaceLabelPlan.countNudges,
            in: .init(faces: [lyon], screen: Self.screen)
        ))
        #expect(alone.nudge == 0)
    }

    /// The places holding the most first, eight at most.
    @Test func theFullestEightAreNamed() {
        let faces = (0..<12).map { index -> MapPlaceLabelPlan.Face in
            let x = CGFloat(60 + 130 * (index % 3)), y = CGFloat(100 + 120 * (index / 3))
            return Self.face("f\(index)", x, y)
        }
        let places = (0..<12).map { Self.place("p\($0)", $0, ["f\($0)"]) }
        let chosen = Self.names(places, faces)
        #expect(Set(chosen.keys) == Set((4..<12).map { "p\($0)" }))
        #expect(chosen["p11"] == "f11")
    }

    /// No name touches another face, a dot included, another name, the
    /// count, the chrome or the screen's edge: it goes under another of its
    /// place's faces, or is left out.
    @Test func aNameWithNoRoomIsLeftOut() {
        let paris = Self.place("paris", 9, ["a", "b"])
        let alone = [Self.face("a", 200, 300)]
        #expect(Self.names([paris], alone) == ["paris": "a"])
        #expect(Self.names([paris], alone + [Self.face("dot", 180, 336, 8)]).isEmpty)
        let two = alone + [Self.face("b", 100, 500)]
        #expect(Self.names([paris], two) == ["paris": "b"], "the lowest")
        #expect(Self.names([paris], two + [Self.face("dot", 90, 536, 8)]) == ["paris": "a"])
        #expect(Self.names([paris], alone, taken: [CGRect(x: 150, y: 330, width: 100, height: 28)]).isEmpty)
        #expect(Self.names([paris], alone, chrome: [CGRect(x: 0, y: 330, width: 393, height: 200)]).isEmpty)
        #expect(Self.names([paris], [Self.face("a", 20, 300)]).isEmpty, "cut by the edge")
        #expect(Self.names([paris], [Self.face("a", 200, 830)]).isEmpty, "cut by the bottom")
        // Two names side by side: the fuller city keeps its own.
        let side = [Self.face("a", 200, 300), Self.face("l", 255, 300)]
        #expect(Self.names([Self.place("lyon", 2, ["l"]), Self.place("paris", 9, ["a"])], side) == ["paris": "a"])
    }

    /// A city is named under its lowest face, where the room is (#3161).
    @Test func aCrowdedCityIsNamedUnderItsLowestFace() {
        let ring = [
            Self.face("best", 200, 300), Self.face("under", 200, 350), Self.face("left", 150, 330),
            Self.face("low", 210, 400),
        ]
        #expect(Self.names([Self.place("paris", 9, ["best", "left", "under", "low"])], ring) == ["paris": "low"])
    }

    /// On the globe no name stands past its edge, in space.
    @Test func noNameFallsOffTheGlobe() {
        let disc = PlacementProjection.Disc(centre: CGPoint(x: 196, y: 400), radius: 150)
        let inside = [Self.face("a", 196, 400)], low = [Self.face("a", 196, 525)]
        #expect(Self.names([Self.place("france", 1, ["a"])], inside, disc: disc) == ["france": "a"])
        #expect(Self.names([Self.place("france", 1, ["a"])], low, disc: disc).isEmpty)
        #expect(Self.names([Self.place("france", 1, ["a"])], low) == ["france": "a"], "precondition: room on a flat map")
    }

    // MARK: - Coming and going

    private static func label(_ place: String, _ face: String, count: String? = nil) -> MapPlaceLabels.Label {
        .init(place: place, face: face, art: .init(name: place, count: count, isDark: false, fontSize: 13, scale: 3))
    }

    /// Lyon leaves the reticle for Marseille: one count at a time, each a
    /// short fade where it stands, and nothing left at the end.
    @Test func theOneCountPassesToTheNextPlace() {
        var labels = MapPlaceLabels()
        labels.show([Self.label("Lyon", "l", count: "214"), Self.label("Marseille", "m")])
        #expect(labels.count?.place == "Lyon" && labels.isMoving)
        labels.step(at: 10)
        #expect(labels.labels.allSatisfy { $0.share == 0 }, "the fade starts at the first frame")
        labels.step(at: 10 + MapPlaceLabels.fade / 2)
        #expect(labels.labels.allSatisfy { abs($0.share - 0.5) < 1e-9 })
        labels.step(at: 11)
        #expect(!labels.isMoving && labels.labels.allSatisfy { $0.share == 1 })

        labels.show([Self.label("Marseille", "m", count: "386"), Self.label("Lyon", "l")])
        #expect(labels.count?.place == "Marseille" && labels.labels.count == 4, "each fades where it stands")
        labels.step(at: 12)
        labels.step(at: 13)
        #expect(labels.labels.filter(\.isCount).map(\.place) == ["Marseille"])
        #expect(labels.labels.count == 2 && !labels.isMoving)
        // The number refreshed: the same label, no fade.
        labels.show([Self.label("Marseille", "m", count: "387"), Self.label("Lyon", "l")])
        #expect(!labels.isMoving && labels.count?.art.count == "387")
        labels.show([])
        labels.step(at: 14)
        labels.step(at: 15)
        #expect(labels.labels.isEmpty)
    }

    // MARK: - Their picture

    @Test func theBubbleHoldsItsWordsAndTheNameIsBare() throws {
        let name = MapPlaceLabelArt(name: "Lyon", isDark: false, fontSize: 13, scale: 2)
        let bubble = MapPlaceLabelArt(name: "Lyon", count: "214", isDark: false, fontSize: 13, scale: 2)
        #expect(bubble.size.width > name.size.width + 2 * MapPlaceLabelArt.padding.width)
        #expect(name.key != bubble.key)
        let picture = try #require(bubble.draw())
        #expect(picture.width == Int(((bubble.size.width + 2 * MapPlaceLabelArt.margin) * 2).rounded(.up)))
        let long = MapPlaceLabelArt(name: "Saint-Quentin-en-Yvelines-sur-Mer", count: "1.2K", isDark: true,
                                    fontSize: 20, scale: 3)
        #expect(long.size.width < 375, "wider than the smallest screen: \(long.size.width)")
        let largest = UITraitCollection(preferredContentSizeCategory: .accessibilityExtraExtraExtraLarge)
        #expect(MapPlaceLabelArt.fontSize(for: largest) == MapPlaceLabelArt.largestSize)
        #expect(MapPlaceLabelArt.fontSize(for: UITraitCollection(preferredContentSizeCategory: .large)) == 13)
    }

    /// The names' program is in the faces' library and makes a pipeline.
    @Test func theNamesPipelineIsMade() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        #expect(MemoryLayout<MapPlaceLabelUniforms>.stride == 32)
        let key = MapFacesShaderCache.Key(color: .bgra8Unorm, depth: .depth32Float_stencil8, samples: 1)
        #expect(MapFacesShaderCache.shared.pipeline(device: device, key: key, program: .placeLabel) != nil)
    }

    // MARK: - The base map and VoiceOver

    /// The base map leaves out exactly the places a face names.
    @Test func theBaseMapLeavesOutTheNamedPlaces() throws {
        let plain = MapboxCalmBase.placeFilters(hiding: [])
        #expect(plain.map(\.layer) == [MapboxCalmBase.countryLayerID, MapboxCalmBase.cityLayerID])
        #expect(plain[0].filter.first as? String == "==" && plain[1].filter.first as? String == "all")
        for (_, filter) in MapboxCalmBase.placeFilters(hiding: ["Paris", "Lyon"]) {
            #expect(filter.first as? String == "all" && filter.count == 4)
            #expect(String(describing: filter).contains("Lyon") && String(describing: filter).contains("Paris"))
            #expect(MapboxCalmBase.expression(filter) != nil, "not an expression Mapbox reads")
        }
    }

    @Test func voiceOverReadsThePlaceOnceWithItsNumber() {
        let item = MapboxAccessibilitySpec.placeItem(
            name: "Lyon", posts: 214, frame: CGRect(x: 100, y: 400, width: 110, height: 28)
        )
        #expect(item.label == "Lyon, 214 posts" && item.target == .place("Lyon"))
        #expect(item.size == CGSize(width: 110, height: 44) && item.center == CGPoint(x: 155, y: 414))
        #expect(MapboxAccessibilitySpec.placeItem(name: "Brest", posts: 1, frame: .zero).label == "Brest, 1 post")
    }
}
