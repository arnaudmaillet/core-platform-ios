import CoreModels
import DesignSystem
import Foundation
import Testing
import UIKit
@testable import Maps

/// The map's ONE row (#2703, #2712): every item in its own glass bubble,
/// round people and square places, no 🔍 and no separator, and a single
/// selection — a tap selects (the row folds onto it, #2813), a tap on
/// another switches, a second tap returns to everyone.
@MainActor
struct MapRowTests {
    private static let paris = MapFavoritePlace(url: "https://example.test/place/city:paris", name: "Paris")

    private static func person(_ id: String, friend: Bool = false, favorite: Bool = false) -> MapRowContent.Entry {
        .person(MapRowContent.Person(
            favorite: MapFavorite(profileID: ProfileID(id), title: id.capitalized, handle: id),
            isFriend: friend, isFavorite: favorite
        ))
    }

    private static let content = MapRowContent(entries: [
        person("ada", favorite: true), .place(paris), person("bea", friend: true)
    ])

    // MARK: - One selection

    @Test func aTapSelectsAnotherSwitchesTheSameReturnsToEveryone() {
        let ada = MapRowSelection.person(ProfileID("ada"))
        let paris = MapRowSelection.place(Self.paris.url)
        #expect(MapRowSelection.afterTap(ada, current: nil) == ada)
        #expect(MapRowSelection.afterTap(paris, current: ada) == paris)
        #expect(MapRowSelection.afterTap(paris, current: paris) == nil)
    }

    /// The filter the map's query carries: a person's posts, and for a place
    /// everyone's — no place filter exists on the wire.
    @Test func aPersonFiltersAPlaceDoesNot() {
        #expect(MapRowSelection.person(ProfileID("ada")).filter == .profile(ProfileID("ada")))
        #expect(MapRowSelection.place(Self.paris.url).filter == nil)
    }

    // MARK: - The bar

    private func makeBar(_ content: MapRowContent = Self.content) -> MapFilterBarView {
        let bar = MapFilterBarView()
        bar.frame = CGRect(x: 0, y: 0, width: 402, height: MapFilterBarView.barHeight)
        bar.setContent(content)
        bar.layoutIfNeeded()
        return bar
    }

    /// No 🔍 and no separator (#2712): the row is its people and places.
    @Test func theRowIsItsPeopleAndPlacesAlone() {
        let bar = makeBar()
        #expect(bar.debugItems == [.person(ProfileID("ada")), .place(Self.paris.url), .person(ProfileID("bea"))])
    }

    /// A tap selects and says so; another tap switches; the same one again
    /// returns to everyone. Each change is one tick (#1886).
    @Test func theBarHasOneSelection() {
        let bar = makeBar()
        var changes: [MapRowSelection?] = []
        bar.onSelectionChanged = { changes.append($0) }
        let recorder = HapticRecorder()
        var now: TimeInterval = 0
        recorder.clock = { now }
        Haptics.$recorder.withValue(recorder) {
            bar.tap(.person(ProfileID("bea")))
            now += 1
            bar.tap(.place(Self.paris.url))
            now += 1
            bar.tap(.place(Self.paris.url))
        }
        #expect(changes == [.person(ProfileID("bea")), .place(Self.paris.url), nil])
        #expect(bar.selection == nil)
        #expect(recorder.played == [.tick, .tick, .tick], "\(recorder.played)")
    }

    /// THE BUBBLES (#2813): no primary fill, at rest or selected — the row
    /// folds onto the selection instead: its own cell hides behind the
    /// fold's avatar, the others leave the row; a switch changes the fold's
    /// subject, a second tap unfolds.
    @Test func theSelectionFoldsTheRowAndFillsNoBubble() throws {
        let bar = makeBar()
        let ada = try #require(bar.debugCell(of: .person(ProfileID("ada"))))
        let paris = try #require(bar.debugCell(of: .place(Self.paris.url)))
        let bea = try #require(bar.debugCell(of: .person(ProfileID("bea"))))
        #expect(![ada, paris, bea].contains { $0.debugWearsPrimaryFill })
        bar.tap(.person(ProfileID("bea")))
        #expect(bar.fold.isOpen && !bar.fold.isHidden)
        #expect(bar.fold.subject?.title == "Bea")
        #expect(bea.isHidden && bea.isChosen && !bea.debugWearsPrimaryFill)
        #expect(!ada.isPresent && !paris.isPresent)
        bar.tap(.place(Self.paris.url))
        #expect(bar.fold.subject?.title == "Paris" && !bea.isHidden && paris.isHidden)
        bar.tap(.place(Self.paris.url))
        #expect(!bar.fold.isOpen && bar.fold.isHidden)
        #expect(ada.isPresent && bea.isPresent && !paris.isHidden)
        #expect(![ada, paris, bea].contains { $0.debugWearsPrimaryFill })
        // The old row's 44 pt photo in a 4 pt rim of glass (the owner,
        // 2026-12-04: "plus grand, comme on avait avant").
        #expect(MapRowCell.faceSide == 44 && MapRowCell.side == 52 && MapFilterBarView.barHeight == 56)
    }

    /// The friend's oval is one flattened image drawn as is: in the glass's
    /// content view a background colour and a template glyph turned black
    /// on the device (#2712). Opaque, resting on the face's bottom, with
    /// its own rounded ends (#2726).
    @Test func theFriendsDomeIsABitmapTheGlassLeavesAlone() throws {
        let image = MapRowCell.domeImage()
        #expect(image.renderingMode == .alwaysOriginal)
        #expect(image.size == CGSize(width: MapRowCell.faceSide, height: MapRowCell.faceSide))
        let side = MapRowCell.faceSide
        let oval = MapRowCell.domeRect()
        let alpha = try #require(Self.alphas(of: image))
        // Opaque in the oval, clear above it (the initials' room) and past
        // its rounded ends, where a dome met the circle in a corner.
        #expect(alpha(oval.minX + 3, oval.midY) == 1)
        #expect(alpha(side / 2, oval.minY - 2) == 0)
        #expect(alpha(oval.minX + 0.5, oval.maxY - 0.5) == 0 && alpha(oval.maxX - 0.5, oval.maxY - 0.5) == 0)
        // The friends disc's dark grey, #48484A, in either appearance.
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, opacity: CGFloat = 0
        AvatarMarkCut.markColor.getRed(&red, green: &green, blue: &blue, alpha: &opacity)
        #expect(abs(red - 0x48 / 255) < 0.01 && abs(green - 0x48 / 255) < 0.01 && abs(blue - 0x4A / 255) < 0.01)
        #expect(opacity == 1)
    }

    /// The oval sits in a cut-out of the face, not over the photo (the
    /// owner, 2026-12-05): a ring of glass between them, the rest of the
    /// round face whole.
    @Test func theFaceIsCutOutAroundTheOval() {
        let cut = AvatarMarkCut.cutPath(side: MapRowCell.faceSide)
        let oval = MapRowCell.domeRect()
        let side = MapRowCell.faceSide
        #expect(!cut.contains(CGPoint(x: oval.midX, y: oval.midY)))
        #expect(!cut.contains(CGPoint(x: oval.midX, y: oval.minY - AvatarMarkCut.gap / 2)))
        #expect(cut.contains(CGPoint(x: oval.midX, y: oval.minY - AvatarMarkCut.gap - 1)))
        #expect(cut.contains(CGPoint(x: side / 2, y: 1)) && cut.contains(CGPoint(x: 1, y: side / 2)))
        #expect(!cut.contains(CGPoint(x: 1, y: 1)))
    }

    /// The cut's outline turns smoothly everywhere: the two tips where it
    /// met the circle are rounded off (the owner, 2026-12-05: "eviter les
    /// coins pointus"). A sharp tip turns the outline by far more.
    @Test func theCutHasNoSharpTip() {
        var tangents: [(incoming: CGVector, outgoing: CGVector)] = []
        var current = CGPoint.zero
        var lastIncoming: CGVector?
        var firstOutgoing: CGVector?
        func vector(_ from: CGPoint, _ to: CGPoint) -> CGVector? {
            let vector = CGVector(dx: to.x - from.x, dy: to.y - from.y)
            return hypot(vector.dx, vector.dy) < 1e-6 ? nil : vector
        }
        func add(outgoing: CGVector?, incoming: CGVector?, end: CGPoint) {
            if let outgoing {
                if let lastIncoming { tangents.append((lastIncoming, outgoing)) } else { firstOutgoing = outgoing }
            }
            if let incoming { lastIncoming = incoming }
            current = end
        }
        AvatarMarkCut.cutPath(side: MapRowCell.faceSide).cgPath.applyWithBlock { element in
            let points = element.pointee.points
            switch element.pointee.type {
            case .moveToPoint: current = points[0]
            case .addLineToPoint:
                let line = vector(current, points[0])
                add(outgoing: line, incoming: line, end: points[0])
            case .addCurveToPoint:
                add(
                    outgoing: vector(current, points[0]) ?? vector(current, points[2]),
                    incoming: vector(points[1], points[2]) ?? vector(current, points[2]), end: points[2]
                )
            case .addQuadCurveToPoint:
                add(outgoing: vector(current, points[0]), incoming: vector(points[0], points[1]), end: points[1])
            default: break
            }
        }
        if let lastIncoming, let firstOutgoing { tangents.append((lastIncoming, firstOutgoing)) }
        #expect(tangents.count > 50)
        let sharpest = tangents.map { pair in
            abs(atan2(pair.incoming.dx * pair.outgoing.dy - pair.incoming.dy * pair.outgoing.dx,
                      pair.incoming.dx * pair.outgoing.dx + pair.incoming.dy * pair.outgoing.dy))
        }.max() ?? .pi
        #expect(sharpest < .pi / 18, "the outline turns by \(sharpest * 180 / .pi)° at one point")
    }

    /// A friend wears the dome, a one-way follow nothing.
    @Test func aFriendWearsTheDomeAOneWayFollowNothing() throws {
        let bar = makeBar()
        let bea = try #require(bar.debugCell(of: .person(ProfileID("bea"))))
        #expect(bea.showsFriendDome && bea.isCutForFriendDome)
        let ada = try #require(bar.debugCell(of: .person(ProfileID("ada"))))
        #expect(!ada.showsFriendDome && !ada.isCutForFriendDome)
        let paris = try #require(bar.debugCell(of: .place(Self.paris.url)))
        #expect(!paris.showsFriendDome && !paris.isCutForFriendDome)
        // Selected, the dome stays on the face.
        bar.tap(.person(ProfileID("bea")))
        #expect(try #require(bar.debugCell(of: .person(ProfileID("bea")))).showsFriendDome)
    }

    /// A friendship that changes on a bubble on show fades the dome in or
    /// out, and never pops.
    @Test func aFriendshipChangedOnShowFadesTheDome() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let cell = MapRowCell(frame: CGRect(x: 0, y: 0, width: 56, height: 56))
        window.addSubview(cell)
        let bea = MapFavorite(profileID: ProfileID("bea"), title: "Bea", handle: "bea")
        cell.configure(.person(bea, isFriend: false), selected: false, pipeline: nil)
        #expect(!cell.showsFriendDome && !cell.isFadingFriendDome)
        cell.configure(.person(bea, isFriend: true), selected: false, pipeline: nil)
        #expect(cell.showsFriendDome && cell.isFadingFriendDome)
        cell.layer.removeAllAnimations()
        cell.configure(.person(bea, isFriend: false), selected: false, pipeline: nil)
        #expect(!cell.showsFriendDome && cell.isFadingFriendDome)
    }

    /// `image`'s alpha at a point (in points), from its pixels.
    private static func alphas(of image: UIImage) -> ((CGFloat, CGFloat) -> CGFloat)? {
        guard let cgImage = image.cgImage else { return nil }
        let width = cgImage.width
        let height = cgImage.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(
            data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        let scale = CGFloat(width) / image.size.width
        return { x, y in
            let column = min(width - 1, Int(x * scale))
            let row = min(height - 1, Int(y * scale))
            return CGFloat(pixels[(row * width + column) * 4 + 3]) / 255
        }
    }

    /// The glass materialises on a window only (#46), one per bubble.
    @Test func eachBubbleIsGlassOnAWindow() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let bar = makeBar()
        window.addSubview(bar)
        bar.layoutIfNeeded()
        let cell = try #require(bar.debugCell(of: .person(ProfileID("ada"))))
        #expect(cell.hasGlass)
        #expect(cell.stretchesWithContent, "the glass is not interactive, or the face and fill don't ride in it")
        let offWindow = MapRowCell(frame: CGRect(x: 0, y: 0, width: 44, height: 44))
        #expect(!offWindow.hasGlass)
    }

    /// A selection can't outlive its item: when it leaves the row, the map
    /// returns to everyone.
    @Test func aSelectionWhoseItemLeftReturnsToEveryone() {
        let bar = makeBar()
        var changes: [MapRowSelection?] = []
        bar.onSelectionChanged = { changes.append($0) }
        bar.tap(.place(Self.paris.url))
        bar.setContent(MapRowContent(entries: [Self.person("bea")]))
        #expect(bar.selection == nil)
        #expect(changes == [.place(Self.paris.url), nil])
    }

    /// NO JUMP: the next page is added after the items on show — the offset
    /// the finger left stays, and the scroll nearing the end asks for it.
    @Test func aNextPageKeepsTheOffset() {
        let first = MapRowContent(entries: (0..<10).map { Self.person("p\($0)") })
        let bar = makeBar(first)
        var nearEnd = 0
        bar.onNearEnd = { nearEnd += 1 }
        let scroller = bar.debugScrollView
        scroller.setContentOffset(CGPoint(x: 100, y: 0), animated: false)
        bar.layoutIfNeeded()
        #expect(nearEnd > 0, "the last items on screen ask for the next page")
        bar.setContent(MapRowContent(entries: (0..<20).map { Self.person("p\($0)") }))
        bar.layoutIfNeeded()
        #expect(scroller.contentOffset.x == 100)
        #expect(Array(bar.debugItems.prefix(10)) == first.items)
    }

    /// The long press: a person's name and handle, then Profile, the
    /// favourite's toggle and Mute; a place's name, Open Place and Remove —
    /// how favourites are managed from the row now the sheet is gone.
    @Test func theLongPressMenus() throws {
        let bar = makeBar()
        let person = try #require(bar.menu(for: .person(ProfileID("bea"))))
        #expect(person.title == "Bea\n@bea")
        #expect(person.children.map(\.title) == ["Profile", "Add to Favourites", "Mute"])
        let favorite = try #require(bar.menu(for: .person(ProfileID("ada"))))
        #expect(favorite.children.map(\.title) == ["Profile", "Remove from Favourites", "Mute"])
        let place = try #require(bar.menu(for: .place(Self.paris.url)))
        #expect(place.title == "Paris")
        #expect(place.children.map(\.title) == ["Open Place", "Remove from Favourites"])
    }

    /// The long press's toggle reaches the map with the right item.
    @Test func theLongPressTogglesTheFavourite() throws {
        let bar = makeBar()
        var toggled: [MapFavoriteItem] = []
        bar.onToggleFavorite = { toggled.append($0) }
        let menu = try #require(bar.menu(for: .person(ProfileID("ada"))))
        let remove = try #require(menu.children[1] as? UIAction)
        remove.performWithSender(nil, target: nil)
        #expect(toggled == [.person(ProfileID("ada"))])
    }
}
