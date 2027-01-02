import CoreModels
import Testing
import UIKit
@testable import Maps

/// What stands behind the names at the foot of the screen (#3137).
struct MapSpaceTests {
    private static let globe = MapSpace.World.globe(.init(centre: CGPoint(x: 200, y: 400), radius: 200))

    private func side(_ y: Double, of world: MapSpace.World = globe, last: MapSpace.Side? = nil) -> MapSpace.Side {
        MapSpace.side(at: CGPoint(x: 200, y: y), of: world, last: last)
    }

    /// Inside the globe's disc: the map; outside: space, whatever it was.
    @Test(arguments: [nil, MapSpace.Side.map, .space])
    func aPointIsOnTheMapInsideTheDiscAndOnSpaceOutside(last: MapSpace.Side?) {
        #expect(side(590, last: last) == .map)
        #expect(side(610, last: last) == .space)
    }

    /// Within the margin it keeps its side: no flicker at the limit.
    @Test func aPointAtTheEdgeKeepsItsSide() {
        for y in [600 - MapSpace.margin, 600, 600 + MapSpace.margin] {
            #expect(side(y, last: .map) == .map)
            #expect(side(y, last: .space) == .space)
        }
        // One that has just arrived has no side to keep.
        #expect(side(599.5) == .map && side(600.5) == .space)
        // A finger that trembles by half a point at the limit changes nothing.
        var last = MapSpace.Side.map
        var changes = 0
        for step in 0..<40 {
            let now = side(600 + (step.isMultiple(of: 2) ? 0.5 : -0.5), last: last)
            if now != last { changes += 1 }
            last = now
        }
        #expect(changes == 0)
    }

    /// The edge isn't known while the map turns into the globe: the last
    /// side stays. The flat map fills the screen.
    @Test func theSideStaysUntilTheEdgeIsKnown() {
        #expect(side(610, of: .turning, last: .space) == .space)
        #expect(side(610, of: .turning, last: .map) == .map)
        #expect(side(610, of: .turning) == .map)
        #expect(side(610, of: .flat, last: .space) == .map)
    }

    /// The edge follows its curve: at one height, the sides are on space
    /// before the middle.
    @Test func theSidesTurnBeforeTheMiddle() {
        let sides = [20.0, 200, 380].map {
            MapSpace.side(at: CGPoint(x: $0, y: 560), of: Self.globe, last: .map)
        }
        #expect(sides == [.space, .map, .space])
    }

    /// The edge about a name: how far past it, and which way space lies.
    /// Unknown, it stays where it was.
    @Test func theEdgeIsToldFromTheDisc() {
        let foot = MapSpace.edge(at: CGPoint(x: 200, y: 605), of: Self.globe, last: nil)
        #expect(foot == MapSpace.Edge(past: 5, outward: CGVector(dx: 0, dy: 1)))
        let corner = MapSpace.edge(at: CGPoint(x: 320, y: 560), of: Self.globe, last: nil)
        #expect(corner == MapSpace.Edge(past: 0, outward: CGVector(dx: 0.6, dy: 0.8)))
        #expect(MapSpace.edge(at: .zero, of: .turning, last: corner) == corner)
        #expect(MapSpace.edge(at: .zero, of: .turning, last: nil) == .onMap)
        #expect(MapSpace.edge(at: .zero, of: .flat, last: corner) == .onMap)
    }

    @MainActor
    private func name(_ style: UIUserInterfaceStyle = .light) -> MapRowNameView {
        let view = MapRowNameView(font: MapRowCell.nameFont)
        view.overrideUserInterfaceStyle = style
        // Off screen nothing else applies it, and the simulator may be dark.
        view.updateTraitsIfNeeded()
        view.text = "Camille"
        view.frame = CGRect(x: 0, y: 0, width: 60, height: 14)
        view.layoutIfNeeded()
        return view
    }

    /// The name is in the appearance's ink over the map, white over space,
    /// and in both while the edge is on it: never one ink between the two.
    @MainActor
    @Test func theNameHasTheInkOfWhatIsBehindIt() {
        let view = name()
        func ink(_ past: Double) -> MapRowNameView.DebugInk {
            view.setEdge(MapSpace.Edge(past: past, outward: CGVector(dx: 0, dy: 1)), animated: false)
            #expect(view.debugIsMasked == (view.debugInk == .both))
            return view.debugInk
        }
        #expect(ink(-20) == .appearance)
        #expect(ink(-3) == .both && ink(3) == .both)
        #expect(ink(20) == .white)
        #expect(ink(0) == .both && ink(-20) == .appearance)
        // A name in white already has nothing to change.
        let dark = name(.dark)
        dark.setEdge(MapSpace.Edge(past: 0, outward: CGVector(dx: 0, dy: 1)), animated: false)
        #expect(dark.debugInk == .appearance && !dark.debugIsMasked)
    }

    /// The row stands on UIKit's bottom edge, which turns it light over the lit
    /// globe (#3269): in a dark app the name stays white, whatever it is told.
    @MainActor
    @Test func aDarkAppsNameStaysWhiteOnARowTurnedLight() async {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.overrideUserInterfaceStyle = .dark
        window.isHidden = false
        defer { window.isHidden = true }
        let view = name(.light)
        window.addSubview(view)
        window.layoutIfNeeded()
        for past in [-20.0, 0, 20, 0, -20] {
            view.setEdge(MapSpace.Edge(past: past, outward: CGVector(dx: 0, dy: 1)), animated: false)
            #expect(view.debugInk == .appearance && view.debugInkColor == .white)
        }
        // The app turned light under it, then dark again.
        window.overrideUserInterfaceStyle = .light
        for _ in 0..<100 where view.debugInkColor != .label { try? await Task.sleep(for: .milliseconds(20)) }
        #expect(view.debugInkColor == .label)
        window.overrideUserInterfaceStyle = .dark
        for _ in 0..<100 where view.debugInkColor != .white { try? await Task.sleep(for: .milliseconds(20)) }
        #expect(view.debugInkColor == .white)
    }

    /// In a light app nothing is held (the owner, 2027-01-02): black over the
    /// map, white over space, and the ink follows the row's own traits at once.
    @MainActor
    @Test func aLightAppsNameKeepsItsTwoInks() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.overrideUserInterfaceStyle = .light
        window.isHidden = false
        defer { window.isHidden = true }
        let view = name(.light)
        window.addSubview(view)
        window.layoutIfNeeded()
        func ink(_ past: Double) -> MapRowNameView.DebugInk {
            view.setEdge(MapSpace.Edge(past: past, outward: CGVector(dx: 0, dy: 1)), animated: false)
            return view.debugInk
        }
        #expect(ink(-20) == .appearance && ink(0) == .both && ink(20) == .white && ink(-20) == .appearance)
        view.overrideUserInterfaceStyle = .dark
        view.updateTraitsIfNeeded()
        #expect(view.debugInkColor == .label, "white is never kept from a row turned dark for a moment")
    }

    /// Drawn with the edge on its middle, the foot of the name is white and
    /// its head black: the colours are the two inks, not their mean.
    @MainActor
    @Test func theEdgeCutsTheNameWhereItPasses() throws {
        let view = name()
        view.text = "IIIIII"
        view.layoutIfNeeded()
        view.setEdge(MapSpace.Edge(past: 0, outward: CGVector(dx: 1, dy: 0)), animated: false)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        let image = UIGraphicsImageRenderer(bounds: view.bounds, format: format).image { context in
            UIColor(red: 0, green: 0, blue: 1, alpha: 1).setFill()
            context.fill(view.bounds)
            view.layer.render(in: context.cgContext)
        }
        let picture = try #require(image.cgImage)
        let width = picture.width, height = picture.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let bitmap = try #require(CGContext(
            data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        bitmap.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
        /// The brightest red and the darkest blue of a half: white has red,
        /// black takes the ground's blue away.
        func inks(_ columns: Range<Int>) -> (red: UInt8, blue: UInt8) {
            var red: UInt8 = 0, blue: UInt8 = 255
            for y in 0..<height {
                for x in columns {
                    red = max(red, pixels[(y * width + x) * 4])
                    blue = min(blue, pixels[(y * width + x) * 4 + 2])
                }
            }
            return (red, blue)
        }
        let soft = Int(MapRowNameView.softness * 3)
        let map = inks(0..<(width / 2 - soft)), space = inks((width / 2 + soft)..<width)
        #expect(map.red < 20 && map.blue < 90)
        #expect(space.red > 160)
    }

    /// The (i) changes in light mode only.
    @MainActor
    @Test func theInfoInkOverSpace() {
        let light = UITraitCollection(userInterfaceStyle: .light), dark = UITraitCollection(userInterfaceStyle: .dark)
        func ink(_ side: MapSpace.Side, _ traits: UITraitCollection) -> UIColor {
            MapboxCanvas.infoInk(on: side).resolvedColor(with: traits)
        }
        #expect(ink(.space, light) == UIColor.white.withAlphaComponent(0.75))
        #expect(ink(.space, dark) == ink(.map, dark))
    }

    /// A row on space: every name on show is white, and one that scrolls in
    /// is white as it arrives.
    @MainActor
    @Test func theRowsNamesFollowTheEdge() async {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.isHidden = false
        defer { window.isHidden = true }
        // The map's view, as the canvas hands it: a window has no window.
        let map = UIView(frame: window.bounds)
        window.addSubview(map)
        let row = MapFilterBarView()
        row.frame = CGRect(x: 0, y: 700, width: 402, height: MapFilterBarView.barHeight)
        row.overrideUserInterfaceStyle = .light
        window.addSubview(row)
        row.setContent(MapRowContent(entries: (0..<20).map { number in
            .person(MapRowContent.Person(
                favorite: MapFavorite(profileID: ProfileID("p\(number)"), title: "P\(number)", handle: "p\(number)"),
                isFriend: false, isFavorite: false
            ))
        }))
        row.layoutIfNeeded()
        func inks() -> Set<MapRowNameView.DebugInk> {
            row.updateTraitsIfNeeded()
            return Set(row.debugScrollView.visibleCells.compactMap { ($0 as? MapRowCell)?.debugNameView.debugInk })
        }
        /// The sweep's end leaves one ink.
        func settled(_ ink: MapRowNameView.DebugInk) async -> Bool {
            for _ in 0..<100 where inks() != [ink] { try? await Task.sleep(for: .milliseconds(20)) }
            return inks() == [ink]
        }
        row.follow(.flat, in: map)
        #expect(inks() == [.appearance])
        row.follow(Self.globe, in: map)
        #expect(await settled(.white))
        row.debugScrollView.setContentOffset(CGPoint(x: 500, y: 0), animated: false)
        row.layoutIfNeeded()
        #expect(inks() == [.white])
        row.follow(.flat, in: map)
        #expect(await settled(.appearance))
    }
}
