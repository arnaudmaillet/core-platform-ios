import CoreGraphics
import CoreLocation
import CoreModels
import QuartzCore
import Testing
import TestSupport
@testable import Maps

/// The one movement between levels (#3161): the faces go back into their
/// place, and only then does the other level come out. A city and a country
/// never show together.
@MainActor
@Suite(.serialized)
struct MapFacesLevelsTests {
    private static let centre = CLLocationCoordinate2D(latitude: 47, longitude: 3)
    private static let north = CLLocationCoordinate2D(latitude: 48, longitude: 3)
    private static let south = CLLocationCoordinate2D(latitude: 46, longitude: 3)
    private static let zoom = 7.0

    /// Eight posts, half round each of two cities, all in one country.
    private static func rig() throws -> MapLoadRig {
        let posts = MapLoadRig.field("north", around: north, zoom: zoom, rows: 2, columns: 2, spacing: 12)
            + MapLoadRig.field("south", around: south, zoom: zoom, rows: 2, columns: 2, spacing: 12)
        let rig = try MapLoadRig(posts: posts, centre: centre, zoom: zoom)
        rig.scene.levels.home = { [weak scene = rig.scene] id, level in
            guard level == .cities else { return MapFaceHome(id: "country", centre: centre) }
            let isNorth = (scene?.model.records[id]?.coordinate.latitude ?? 0) > centre.latitude
            return isNorth ? MapFaceHome(id: "city-north", centre: north) : MapFaceHome(id: "city-south", centre: south)
        }
        rig.look(at: centre, zoom: zoom)
        return rig
    }

    /// The places of the faces that show anything now.
    private static func shown(_ rig: MapLoadRig) -> Set<String> {
        let model = rig.scene.model
        return Set(model.drawOrder.compactMap { model.records[$0] }.filter { model.isDrawn($0) }.map { $0.place ?? "alone" })
    }

    private static func show(_ level: MapPlaceScale.Naming?, on rig: MapLoadRig) {
        rig.scene.setGrouping(MapFaceGrouping(level: level))
    }

    /// Posts come a few at each frame (#3238): each has its place at once,
    /// and none throws away the layout under way, or a viewful stays empty
    /// till the last has come.
    @Test func aPostThatComesLeavesTheLayoutUnderWay() async throws {
        let rig = try Self.rig()
        Self.show(.cities, on: rig)
        #expect(await rig.rest())
        let known = Set(rig.scene.model.records.keys), anchors = rig.scene.levels.anchors
        rig.addFaces(MapLoadRig.field("late", around: Self.north, zoom: Self.zoom, rows: 1, columns: 3, spacing: 12))
        let late = rig.scene.model.records.filter { !known.contains($0.key) }.values
        #expect(late.count == 3 && late.allSatisfy { $0.place == "city-north" && $0.stands(at: Self.north) })
        #expect(rig.scene.levels.anchors == anchors)
        #expect(await rig.rest())
        #expect(rig.scene.levels.anchors == anchors && Self.shown(rig) == ["city-north", "city-south"])
    }

    @Test func aCityAndACountryNeverShowTogether() async throws {
        let rig = try Self.rig()
        #expect(await rig.rest())
        #expect(Self.shown(rig) == ["alone"], "a street view: each post on its own")

        Self.show(.cities, on: rig)
        #expect(await rig.rest())
        #expect(Self.shown(rig) == ["city-north", "city-south"])
        #expect(rig.scene.lastLayout?.flowers.count == 2)

        for (level, before, after) in [
            (MapPlaceScale.Naming.countries, Set(["city-north", "city-south"]), Set(["country"])),
            (.cities, ["country"], ["city-north", "city-south"]),
        ] {
            Self.show(level, on: rig)
            #expect(rig.scene.levels.isFolding && rig.scene.lastLayout == nil, "nothing is laid while it folds")
            var both = 0
            var folded = false
            _ = await settle {
                rig.frame()
                let shown = Self.shown(rig)
                if !shown.isDisjoint(with: before) && !shown.isDisjoint(with: after) { both += 1 }
                if !rig.scene.levels.isFolding { folded = true }
                return folded && shown == after
            }
            #expect(both == 0, "both levels in \(both) frames")
            #expect(await rig.rest())
            #expect(Self.shown(rig) == after)
            #expect(rig.scene.lastLayout?.flowers.count == after.count)
        }

        Self.show(nil, on: rig)
        #expect(await rig.rest())
        #expect(Self.shown(rig) == ["alone"] && rig.scene.closingFlowers.isEmpty)
    }

    /// The other level is laid while the first folds: it comes out in the
    /// very frame the first is gone, not a pass later.
    @Test func theOtherLevelIsReadyWhenTheFirstIsGone() async throws {
        let rig = try Self.rig()
        Self.show(.cities, on: rig)
        #expect(await rig.rest())
        for level in [MapPlaceScale.Naming.countries, .cities] {
            Self.show(level, on: rig)
            #expect(await settle { rig.scene.levels.prepared != nil }, "never laid ahead")
            #expect(rig.scene.levels.prepared?.grouping.level == level && rig.scene.lastLayout == nil)
            _ = await settle {
                rig.frame()
                return !rig.scene.levels.isFolding
            }
            #expect(rig.scene.lastLayout?.flowers.count == (level == .countries ? 1 : 2), "a pass later")
            #expect(rig.scene.levels.prepared == nil)
            #expect(await rig.rest())
        }
    }

    /// The heard face is of both levels: it stays where it is while the
    /// others fold, at its size, and springs to its new place from there.
    @Test func theHeardFaceStaysThroughAFold() throws {
        var model = MapFacesModel()
        for id in ["heard", "other"] {
            model.upsert(
                id: id, coordinate: Self.north, priority: PlacementPriority(rank: .rest, score: 1), isLocked: false
            )
        }
        let entries = [
            PlacementEntry(id: "heard", tier: .topFirst, offset: CGVector(dx: 9, dy: 0)),
            PlacementEntry(id: "other", tier: .large, offset: CGVector(dx: -90, dy: 0)),
        ]
        model.apply(PlacementLayout(entries: entries, region: .world, considered: 2), at: 0)
        model.step(at: 5)
        let before = try #require(model.records["heard"]?.current)
        model.fold(at: 5, to: ["heard": .zero, "other": .zero], staying: "heard")
        model.step(at: 5.1)
        #expect(model.records["heard"]?.current == before && !model.isFoldedAway)
        model.step(at: 6)
        #expect(model.isFoldedAway, "the heard face holds the fold")
        model.finishFold(at: 6)
        #expect(model.drawOrder == ["heard"] && model.records["heard"]?.current == before)
        // Its place's anchor stands elsewhere: nothing drawn moves.
        model.regroup("heard", place: "country", home: Self.centre, moved: CGVector(dx: 30, dy: 0))
        #expect(model.records["heard"]?.current.dx == before.dx - 30)
        // The other level has no room for it: it goes into its place then.
        model.apply(PlacementLayout(entries: [], region: .world, considered: 2), at: 6)
        model.step(at: 8)
        #expect(model.records["heard"].map { !model.isDrawn($0) } == true)
    }

    /// Fingers that come back before it has folded: the level they left opens
    /// again, and the other one never shows.
    @Test func aFoldThatTurnsBackShowsOneLevel() async throws {
        let rig = try Self.rig()
        Self.show(.cities, on: rig)
        #expect(await rig.rest())
        Self.show(.countries, on: rig)
        rig.frame()
        Self.show(.cities, on: rig)
        #expect(rig.scene.levels.isFolding)
        var countries = false
        _ = await settle {
            rig.frame()
            countries = countries || Self.shown(rig).contains("country")
            return !rig.scene.levels.isFolding && !Self.shown(rig).isEmpty
        }
        #expect(await rig.rest())
        #expect(!countries && Self.shown(rig) == ["city-north", "city-south"])
    }

    /// A post drawn with a city from now on stays where it is on the screen:
    /// only its anchor moves, and its next place is a spring away.
    @Test func aNewAnchorMovesNothingDrawn() throws {
        var model = MapFacesModel()
        for id in ["drawn", "waiting"] {
            model.upsert(
                id: id, coordinate: Self.north, priority: PlacementPriority(rank: .rest, score: 1), isLocked: false
            )
        }
        model.apply(
            PlacementLayout(
                entries: [PlacementEntry(id: "drawn", tier: .large, offset: CGVector(dx: 7, dy: 0))], region: .world,
                considered: 2
            ), at: 0
        )
        model.step(at: 5)
        let before = try #require(model.records["drawn"])
        let moved = CGVector(dx: 30, dy: -20)
        for id in ["drawn", "waiting"] {
            let changes = (0..<2).map { _ in model.regroup(id, place: "city", home: Self.centre, moved: moved) }
            #expect(changes == [true, false], "once")
        }
        let after = try #require(model.records["drawn"])
        #expect(after.current.dx == before.current.dx - 30 && after.current.dy == before.current.dy + 20)
        #expect(after.motion.sample(at: 6).dx == after.current.dx, "at rest there")
        #expect(after.drawnCoordinate.latitude == Self.centre.latitude && after.coordinate.latitude == Self.north.latitude)
        // The other comes out of its own point.
        #expect(model.entrances["waiting"] == CGVector(dx: -30, dy: 20))
        // An update of the post leaves its anchor on its city.
        model.upsert(
            id: "drawn", coordinate: Self.south, priority: PlacementPriority(rank: .rest, score: 2), isLocked: false
        )
        #expect(model.records["drawn"]?.anchor == MapFaceAnchor(Self.centre))
    }

    /// The camera's going in and out never waits for the fold: it ends, with
    /// nothing drawn, even with a face that cannot fold in time.
    @Test func theFoldEndsWithNothingDrawn() {
        for reducesMotion in [false, true] {
            var model = MapFacesModel(reduceMotion: reducesMotion)
            model.upsert(
                id: "a", coordinate: Self.north, priority: PlacementPriority(rank: .rest, score: 1), isLocked: false
            )
            model.apply(
                PlacementLayout(
                    entries: [PlacementEntry(id: "a", tier: .large, offset: CGVector(dx: 40, dy: 0))], region: .world,
                    considered: 1
                ), at: 0
            )
            model.step(at: 5)
            model.quickSprings = MapFaceQuickSprings(response: MapFacesLevels.response, until: 6)
            model.fold(at: 5, to: ["a": .zero])
            #expect(!model.isFoldedAway)
            var time = 5.0
            while !model.isFoldedAway, time < 6 {
                time += 1.0 / 60
                model.step(at: time)
            }
            #expect(time - 5 < MapFacesLevels.longest, "\(time - 5) s, Reduce Motion \(reducesMotion)")
            model.finishFold(at: time)
            #expect(model.drawOrder.isEmpty && model.active.isEmpty && model.instances().isEmpty)
            #expect(model.records["a"]?.tier == nil && model.records["a"]?.foldsTo == nil)
        }
    }

    /// A face that had just lost its place when the level folds, on its own
    /// slower spring, never holds the fold: the other level comes as soon.
    @Test func aFaceAlreadyLeavingHoldsNoFold() {
        func foldTime(leaving: Bool) -> Double {
            var model = MapFacesModel()
            for id in ["a", "b"] {
                model.upsert(
                    id: id, coordinate: Self.north, priority: PlacementPriority(rank: .rest, score: 1), isLocked: false
                )
            }
            let entries = ["a", "b"].map { PlacementEntry(id: $0, tier: .large, offset: CGVector(dx: 40, dy: 0)) }
            model.apply(PlacementLayout(entries: entries, region: .world, considered: 2), at: 0)
            model.step(at: 5)
            let kept = leaving ? [entries[0]] : entries
            model.apply(PlacementLayout(entries: kept, region: .world, considered: 2), at: 5)
            model.quickSprings = MapFaceQuickSprings(response: MapFacesLevels.response, until: 6)
            model.fold(at: 5, to: ["a": .zero, "b": .zero])
            var time = 5.0
            while !model.isFoldedAway, time < 6 {
                time += 1.0 / 120
                model.step(at: time)
            }
            return time - 5
        }
        #expect(abs(foldTime(leaving: true) - foldTime(leaving: false)) < 0.02)
    }

    /// VoiceOver reads a place's small dot by its name and count, on its own.
    @Test func aPlacesSmallDotReadsItsName() {
        func dot(_ id: String, _ x: CGFloat) -> MapFaceSlot {
            MapFaceSlot(id: id, centre: CGPoint(x: x, y: 40), radius: 4, isDot: true, tier: .dot, corner: 4)
        }
        let items = MapFacesAccessibility.items(
            slots: [dot("a", 10), dot("b", 20), dot("amiens", 30)],
            place: { $0 == "amiens" ? MapboxCanvas.placeDotLabel(name: "Amiens", posts: 8) : nil }, describe: { _ in nil }
        )
        #expect(items.map(\.label) == ["Amiens, 8 posts", "2 more posts here"])
        #expect(items.first?.hint == "Zooms in on them" && items.first?.target == .dots(["amiens"]))
        #expect(MapboxCanvas.placeDotLabel(name: nil, posts: 1) == "1 post here")
    }
}
