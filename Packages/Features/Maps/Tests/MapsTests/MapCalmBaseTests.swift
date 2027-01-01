import CoreGraphics
import Foundation
@preconcurrency import MapboxMaps
import Testing
@testable import Maps

/// The base map on a diet (#2921): no road or district labels,
/// Mapbox's own colours and night (#3269), the Mapbox marks above the row, the faces clear
/// of the chrome.
struct MapCalmBaseTests {
    @Test func theDietTakesMapboxsRoadAndPlaceLabelsAway() {
        let configs = MapboxBaseStyle().configuration(dark: false)
        #expect(configs["showRoadLabels"] == .bool(false))
        #expect(configs["showPlaceLabels"] == .bool(false))
        // The rest of today's base stays.
        #expect(configs["theme"] == .string("faded"))
        #expect(configs["showAdminBoundaries"] == .bool(false))
    }

    /// Mapbox's own colours (#3269): we set none, and its night lights dark
    /// mode.
    @Test func theColoursAreMapboxsAndDarkModeIsItsNight() {
        let style = MapboxBaseStyle()
        for dark in [false, true] {
            let configs = style.configuration(dark: dark)
            #expect(!configs.keys.contains { $0.hasPrefix("color") })
            #expect(configs["lightPreset"] == .string(dark ? "night" : "day"))
        }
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

    /// Under the place's name, in the height of the bar's buttons (#3268): the
    /// logo, drawn smaller about its middle, from the name's own start, the (i)
    /// after it, its glyph on the logo's middle.
    @Test func theMarksStandUnderTheName() {
        let marks = MapCalmChrome.marks(nameLeading: 20)
        let logo = CGRect(origin: marks.logo, size: CGSize(width: 85, height: 21))
        let drawn = logo.insetBy(
            dx: 85 * (1 - MapCalmChrome.logoScale) / 2, dy: 21 * (1 - MapCalmChrome.logoScale) / 2
        )
        #expect(abs(drawn.minX - 20) < 0.01 && abs(drawn.width - 65) < 0.01)
        // The bar's buttons stand from 54 to 10 points over the map's own edge.
        #expect(drawn.minY > -54 && drawn.maxY < -10)
        #expect(abs(marks.info.y + 36 - drawn.midY) < 0.01)
        #expect(marks.info.x + 22 > drawn.maxX)
        // After a leading button, with the name.
        #expect(abs(MapCalmChrome.marks(nameLeading: 90).logo.x - marks.logo.x - 70) < 0.01)
    }

    /// A map with no bar (the "On the map" sheet's preview) keeps both marks
    /// whole inside its own bounds; the map's screen stands them over its edge.
    @Test func theMarksStayInsideAMapThatHasNoBar() {
        let map = CGRect(x: 0, y: 0, width: 343, height: 200)
        func frame(_ position: OrnamentPosition, _ margins: CGPoint, _ size: CGSize) -> CGRect {
            let top = position == .topLeading
            let y: CGFloat = top ? margins.y : map.height - margins.y - size.height
            return CGRect(origin: CGPoint(x: margins.x, y: y), size: size)
        }
        func marks(_ chrome: MapCalmChrome?) -> [CGRect] {
            var options = OrnamentOptions()
            MapCalmChrome.placeMarks(under: chrome, in: &options)
            let logo = options.logo, info = options.attributionButton
            return [
                frame(logo.position, logo.margins, CGSize(width: 85, height: 21)),
                frame(info.position, info.margins, CGSize(width: 44, height: 44)),
            ]
        }
        let bare = marks(nil)
        #expect(bare.allSatisfy { map.contains($0) })
        // The (i)'s glyph, 20 points wide at Mapbox's own size and low in its
        // button, stands after the logo, on its middle.
        let glyph = CGRect(x: bare[1].midX - 10, y: bare[1].minY + 22.5, width: 20, height: 20)
        #expect(glyph.minX > bare[0].maxX && abs(glyph.midY - bare[0].midY) < 1)
        let barred = marks(MapCalmChrome())
        #expect(barred.allSatisfy { $0.minY < map.minY })
    }

    /// The bar keeps the touches in its bounds: its second line takes the
    /// (i)'s, and is as wide as the two marks.
    @MainActor
    @Test func theBarsSecondLineTakesTheInfosTap() {
        var opened = 0
        let line = MapMarksLine { opened += 1 }
        line.sendActions(for: .touchUpInside)
        #expect(opened == 1)
        let info = MapCalmChrome.marks(nameLeading: 0).info.x + 22
        #expect(line.intrinsicContentSize.width > info + MapCalmChrome.infoSide / 2)
    }

    @Test func theChromeKeepsAFaceEightPointsOff() {
        let chrome = MapCalmChrome(frames: [CGRect(x: 0, y: 0, width: 400, height: 100)])
        #expect(chrome.keepOut == [CGRect(x: -8, y: -8, width: 416, height: 116)])
    }
}

/// The faces keep clear of the chrome (#2921): a face collides with the
/// chrome's frames as with another face; with none (the engine's own
/// tests), the layout is the plain pass's to the bit.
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
