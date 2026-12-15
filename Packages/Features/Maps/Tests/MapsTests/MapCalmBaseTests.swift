import CoreGraphics
import Foundation
import Testing
@testable import Maps

/// The MVP's base map on a diet (#2921, `-map-mvp`): no road or district
/// labels, a palette clear of the halo's hues, the Mapbox marks above the
/// row, the faces clear of the chrome — and the flag off, today's map.
struct MapCalmBaseTests {
    /// Today's base, key by key: the flag off changes none.
    private static let todaysKeys: [String: MapboxBaseStyle.Value] = [
        "theme": .string("faded"),
        "lightPreset": .string("day"),
        "showPointOfInterestLabels": .bool(false),
        "showTransitLabels": .bool(false),
        "show3dObjects": .bool(false),
        "showRoadLabels": .bool(true),
        "showPlaceLabels": .bool(true),
        "showAdminBoundaries": .bool(false),
    ]

    @Test func theFlagOffLeavesTodaysBaseKeyByKey() {
        let style = MapboxBaseStyle.launch(arguments: ["app"], mvp: false)
        #expect(!style.isCalm)
        #expect(style.configuration(dark: false) == Self.todaysKeys)
    }

    @Test func theDietTakesMapboxsRoadAndPlaceLabelsAway() {
        let configs = MapboxBaseStyle.launch(arguments: ["app"], mvp: true).configuration(dark: false)
        #expect(configs["showRoadLabels"] == .bool(false))
        #expect(configs["showPlaceLabels"] == .bool(false))
        // The rest of today's base stays.
        #expect(configs["theme"] == .string("faded"))
        #expect(configs["showAdminBoundaries"] == .bool(false))
        #expect(configs["colorWater"] != nil)
    }

    /// The night preset lights the map in blue: the diet's dark palette is
    /// lit by the day, so its greys stay grey.
    @Test func theDietIsLitByTheDayInDarkModeToo() {
        let style = MapboxBaseStyle.launch(arguments: ["app"], mvp: true)
        #expect(style.configuration(dark: true)["lightPreset"] == .string("day"))
        #expect(style.configuration(dark: true)["colorLand"] != style.configuration(dark: false)["colorLand"])
        #expect(MapboxBaseStyle.launch(arguments: ["app"], mvp: false).configuration(dark: true)["lightPreset"]
            == .string("night"))
    }

    /// The halo's own ends fall in the hues the base keeps clear of: the
    /// range is the halo's.
    @Test func theHalosEndsAreInTheRangeTheBaseKeepsClearOf() {
        #expect(MapboxCalmBase.haloHues.contains(258)) // violet 7235FF
        #expect(MapboxCalmBase.haloHues.contains(184)) // cyan 00E5F5
        #expect(!MapboxCalmBase.isClearOfHalo(.init(hue: 200, saturation: 1, lightness: 0.8))) // Standard's water
        #expect(!MapboxCalmBase.isClearOfHalo(.init(hue: 224, saturation: 0.25, lightness: 0.8))) // its roads
    }

    @Test func noColourOfTheBaseIsInTheHalosHuesLightOrDark() {
        for dark in [false, true] {
            for (key, colour) in MapboxCalmBase.palette(dark: dark) {
                #expect(MapboxCalmBase.isClearOfHalo(colour), "\(key) dark=\(dark): \(colour.css)")
            }
            let configs = MapboxCalmBase.configuration(dark: dark)
            #expect(configs["colorWater"] == .string(MapboxCalmBase.palette(dark: dark)["colorWater"]!.css))
        }
    }

    @Test func everyRoadIsOneWarmGrey() {
        for dark in [false, true] {
            let palette = MapboxCalmBase.palette(dark: dark)
            let roads = ["colorRoads", "colorTrunks", "colorMotorways"].compactMap { palette[$0] }
            #expect(roads.count == 3)
            #expect(Set(roads.map(\.css)).count == 1)
            #expect(roads[0].hue < 60 && roads[0].saturation <= MapboxCalmBase.neutralSaturation)
        }
    }

    @Test func aColourReadsAsTheStylesHSL() {
        #expect(MapboxCalmBase.Colour(hue: 210, saturation: 0.08, lightness: 0.84).css == "hsl(210, 8%, 84%)")
    }

    /// The districts (`suburb`: the arrondissements, the boroughs) are in
    /// no layer; the neighbourhoods show faintly from z12 to z14.
    @Test func theDistrictsNeverShowAndTheNeighbourhoodsShowFaintlyAtZ12To14() {
        #expect(!MapboxCalmBase.neighbourhoodTypes.contains("suburb"))
        #expect(!MapboxCalmBase.cityTypes.contains("suburb"))
        #expect(MapboxCalmBase.neighbourhoodZooms == 12...14)
        #expect(MapboxCalmBase.neighbourhoodOpacity == 0.6)
        #expect(MapboxCalmBase.cityZooms.upperBound <= 10.5)
        let opacity = MapboxCalmBase.opacityJSON(MapboxCalmBase.neighbourhoodZooms, peak: 0.6)
        #expect(opacity.count == 11)
        #expect(opacity[3] as? Double == 11.5 && opacity[4] as? Double == 0)
        #expect(opacity[5] as? Double == 12 && opacity[6] as? Double == 0.6)
        #expect(opacity[9] as? Double == 14.5 && opacity[10] as? Double == 0)
    }

    @Test func theNamesAreInTheViewersLanguageWhenTheTilesHaveIt() {
        #expect(MapboxCalmBase.nameJSON(languageCode: "xx").count == 2)
        let french = MapboxCalmBase.nameJSON(languageCode: "fr")
        #expect(french.first as? String == "coalesce")
        #expect((french[1] as? [Any])?.last as? String == "name_fr")
    }

    @Test func everyLabelLayerIsMadeAndNeverUppercase() {
        let layers = MapboxCalmBase.placeLayers(dark: false, languageCode: "en")
        #expect(layers.map(\.id) == MapboxCalmBase.layerIDs)
        for layer in layers {
            #expect(layer.filter != nil)
            #expect(layer.textField != nil)
            #expect(layer.textOpacity != nil)
            #expect(layer.textTransform == .constant(.none))
            #expect(layer.slot == .top)
        }
    }

    // MARK: The marks

    /// The logo's bottom 4 pt above the row; the (i) after it, centred on it.
    @Test func theMarksSitBottomLeftJustAboveTheRow() {
        let marks = MapCalmChrome.marks(rowTop: 700, safeBottom: 790)
        #expect(marks?.logo == CGPoint(x: 16, y: 94))
        #expect(marks?.info.y == 94 - 11.5)
        #expect((marks?.info.x ?? 0) > 16 + 85 - 22)
        #expect(MapCalmChrome.marks(rowTop: nil, safeBottom: 790) == nil)
    }

    @Test func theChromeKeepsAFaceEightPointsOff() {
        let chrome = MapCalmChrome(frames: [CGRect(x: 0, y: 0, width: 400, height: 100)], rowTop: nil)
        #expect(chrome.keepOut == [CGRect(x: -8, y: -8, width: 416, height: 116)])
    }
}

/// The faces keep clear of the chrome (#2921): a face collides with the
/// chrome's frames as with another face; with none (the flag off), the
/// layout is today's to the bit.
struct PlacementChromeTests {
    private static let camera = PlacementTestCamera(centre: MapPoint(x: 0.5, y: 0.5), zoom: 12)
    /// The top bar and the row, in the camera's screen (393 × 852).
    private static let chrome = [
        CGRect(x: -8, y: -8, width: 409, height: 120),
        CGRect(x: -8, y: 700, width: 409, height: 160),
    ]

    /// Posts spread over the whole screen, the bars included.
    private static let candidates: [PlacementCandidate] = {
        var generator = PlacementSeededGenerator(seed: 2921)
        let visible = camera.visible
        return (0..<160).map { index in
            PlacementCandidate(
                id: "p\(index)",
                anchor: MapPoint(
                    x: visible.minX + generator.unit() * visible.width,
                    y: visible.minY + generator.unit() * visible.height
                ),
                priority: PlacementPriority(rank: .rest, score: generator.unit() * 1_000)
            )
        }
    }()

    private static func layout(keepOut: [CGRect]) -> PlacementLayout {
        var projection = camera.projection
        projection.keepOut = keepOut
        return PlacementEngine.layout(PlacementSnapshot(
            index: PlacementIndex(candidates), region: camera.region(), projection: projection
        ))
    }

    @Test func noFaceStandsOnTheChrome() {
        let layout = Self.layout(keepOut: Self.chrome)
        let points = Dictionary(uniqueKeysWithValues: Self.candidates.map {
            ($0.id, Self.camera.projection.screenPoint($0.anchor) ?? .zero)
        })
        var faces = 0
        for entry in layout.entries where entry.tier.isFace {
            faces += 1
            let radius = PlacementConfig.default.radius(of: entry.tier)
            let centre = CGPoint(x: points[entry.id]!.x + entry.offset.dx, y: points[entry.id]!.y + entry.offset.dy)
            let box = CGRect(x: centre.x - radius, y: centre.y - radius, width: 2 * radius, height: 2 * radius)
            #expect(!Self.chrome.contains { $0.intersects(box) }, "\(entry.id) at \(centre)")
        }
        #expect(faces > 20)
        // The posts under the bars are still there, as dots (or in a face's
        // group): nothing is lost.
        #expect(layout.entries.contains { $0.tier == .dot })
    }

    @Test func noChromeIsTodaysLayoutToTheBit() {
        let today = PlacementEngine.layout(PlacementSnapshot(
            index: PlacementIndex(Self.candidates), region: Self.camera.region(), projection: Self.camera.projection
        ))
        #expect(Self.layout(keepOut: []) == today)
    }

    @Test func aPanAtRestIsLaidAgainOnlyWhenTheFacesKeepClearOfTheChrome() {
        let before = Self.camera
        let last = PlacementRun(
            camera: PlacementCamera(
                zoom: before.zoom, visible: before.visible, isGlobe: false, isMoving: false, time: 0
            ),
            region: before.region(), dataVersion: 1
        )
        let panned = before.moved(by: CGVector(dx: 30, dy: 60))
        let rest = PlacementCamera(zoom: panned.zoom, visible: panned.visible, isGlobe: false, isMoving: false, time: 1)
        // Today: the pan reuses the layout, translated.
        #expect(PlacementSchedule.decide(last: last, camera: rest, dataVersion: 1) == .reuse)
        // The MVP: once at rest, one pass where it rests…
        #expect(PlacementSchedule.decide(last: last, camera: rest, dataVersion: 1, clearsChrome: true) == .run(.atRest))
        // …never while it moves, and none where the last pass ran.
        var moving = rest
        moving.isMoving = true
        #expect(PlacementSchedule.decide(last: last, camera: moving, dataVersion: 1, clearsChrome: true) == .reuse)
        let still = PlacementCamera(
            zoom: before.zoom, visible: before.visible, isGlobe: false, isMoving: false, time: 2
        )
        #expect(PlacementSchedule.decide(last: last, camera: still, dataVersion: 1, clearsChrome: true) == .reuse)
    }
}
