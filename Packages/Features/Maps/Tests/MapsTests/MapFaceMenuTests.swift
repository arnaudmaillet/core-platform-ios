import CoreModels
import CoreStorage
import Foundation
import Testing
import UIKit
@testable import Maps

// A long press on a face (#2928): the corrections kept, what the
// map leaves out, the menu's verbs, the press's timing and where the menu
// opens (#2995: beside the face, its pill gone).

struct MapFaceCorrectionsTests {
    let defaults = UserDefaults(suiteName: "MapFaceCorrectionsTests-\(UUID().uuidString)")!

    /// Hidden for good: the store keeps it across instances; Undo takes it
    /// back.
    @Test func aHiddenPostStaysHiddenUntilUndone() {
        let store = MapFaceCorrections(defaults: defaults, scope: StorageScope())
        store.set("post-1", in: .hidden, true)
        store.set("post-2", in: .showLess, true)
        let again = MapFaceCorrections(defaults: defaults, scope: StorageScope())
        #expect(again.hides(PostID("post-1")) && again.hides(PostID("post-2")))
        #expect(!again.hides(PostID("post-3")))
        again.set("post-1", in: .hidden, false)
        #expect(!again.hides(PostID("post-1")))
    }

    /// Fewer from a person: one face stays, their most liked.
    @Test func fewerFromKeepsTheirMostLikedFaceOnly() {
        func pin(_ id: String, likes: Int64) -> MapPin {
            MapPin(postID: PostID(id), latitude: 0, longitude: 0, thumbnailURL: nil, kind: .photo, likeCount: likes)
        }
        let pins = [pin("a1", likes: 3), pin("a2", likes: 9), pin("a3", likes: 1), pin("b1", likes: 5)]
        let author: (PostID) -> ProfileID? = { $0.rawValue.hasPrefix("a") ? ProfileID("lea") : ProfileID("tom") }
        let leftOut = MapFewerFrom.leftOut(pins, fewer: ["lea"], author: author)
        #expect(leftOut == [PostID("a1"), PostID("a3")])
        #expect(MapFewerFrom.leftOut(pins, fewer: [], author: author).isEmpty)
    }

    /// The press waits longer than the navigator's (0.3 s), and stays still.
    @Test func theMenuPressIsLongerThanTheNavigatorsAndStill() {
        #expect(MapFaceMenuPress.duration > 0.3)
        #expect(MapFaceMenuPress.movement < 12)
    }

    /// The menu says who posted, and a friend from someone followed: the
    /// map's mark does not (#2925).
    @Test func theMenuTellsAFriendFromSomeoneFollowed() {
        #expect(MapsViewController.faceMenuTitle(name: "Léa", relation: .friend) == "Léa · Friend")
        #expect(MapsViewController.faceMenuTitle(name: "Tom", relation: .following) == "Tom · Following")
        #expect(MapsViewController.faceMenuTitle(name: "Sam", relation: nil) == "Sam")
    }
}

/// The face menu's source (#2995, #3064): a clear strip a gap right under
/// the pressed face, on the reticle — over it only when the room under it is
/// too short for the menu — the menu attached away from the face.
@MainActor
struct MapFaceMenuAnchorTests {
    /// An iPhone 17 Pro's safe area, and a heard media face on the reticle
    /// with its speaker's seat.
    private static let room = CGRect(x: 0, y: 62, width: 402, height: 778)
    private static let face = CGRect(x: 157, y: 342, width: 88, height: 104)

    /// The menu opens right under the face, a small gap below it, the
    /// face's width, never over it.
    @Test func theMenuOpensRightUnderTheFace() {
        #expect(!MapFaceMenuAnchor.opensUpward(face: Self.face, room: Self.room, menuHeight: 300))
        let under = MapFaceMenuAnchor.frame(by: Self.face, upward: false)
        #expect(under.minY == Self.face.maxY + MapFaceMenuAnchor.gap)
        #expect(under.minX == Self.face.minX && under.width == Self.face.width && !under.intersects(Self.face))
    }

    /// When the room under the face is shorter than the menu (Dynamic Type,
    /// a small phone), it opens over the face instead — still never on it.
    @Test func whenTheRoomUnderIsShortTheMenuOpensOverTheFace() {
        let low = Self.face.offsetBy(dx: 0, dy: 100)
        let below = Self.room.maxY - low.maxY - MapFaceMenuAnchor.gap
        #expect(!MapFaceMenuAnchor.opensUpward(face: low, room: Self.room, menuHeight: below))
        #expect(MapFaceMenuAnchor.opensUpward(face: low, room: Self.room, menuHeight: below + 1))
        let over = MapFaceMenuAnchor.frame(by: low, upward: true)
        #expect(over.maxY == low.minY - MapFaceMenuAnchor.gap)
        #expect(over.minX == low.minX && !over.intersects(low))
        // An iPhone SE's safe area: the same face on its reticle, the menu
        // at the largest accessibility size.
        let small = CGRect(x: 0, y: 20, width: 375, height: 647)
        let onSE = CGRect(x: 143, y: 300, width: 88, height: 104)
        let large = UITraitCollection(preferredContentSizeCategory: .accessibilityExtraExtraExtraLarge)
        let tall = MapFaceMenuAnchor.menuHeight(rows: 5, sections: 2, titled: true, traits: large)
        #expect(MapFaceMenuAnchor.opensUpward(face: onSE, room: small, menuHeight: tall))
    }

    /// A menu too tall for either side (the accessibility sizes) opens on
    /// the roomier one, under a face on the iPhone 17 Pro's reticle: opened
    /// over it, UIKit pushed it back down on the whole face (#3131).
    @Test func aMenuTooTallForBothSidesOpensOnTheRoomierOne() {
        let above = Self.face.minY - MapFaceMenuAnchor.gap - Self.room.minY
        let below = Self.room.maxY - Self.face.maxY - MapFaceMenuAnchor.gap
        #expect(above < below)
        #expect(!MapFaceMenuAnchor.opensUpward(face: Self.face, room: Self.room, menuHeight: below + 60))
        let low = Self.face.offsetBy(dx: 0, dy: 100)
        #expect(MapFaceMenuAnchor.opensUpward(face: low, room: Self.room, menuHeight: Self.room.height))
    }

    /// The menu's estimated height grows with its rows, its title and the
    /// text size.
    @Test func theMenusHeightGrowsWithItsRowsAndTheTextSize() {
        let standard = UITraitCollection(preferredContentSizeCategory: .large)
        let large = UITraitCollection(preferredContentSizeCategory: .accessibilityExtraLarge)
        let five = MapFaceMenuAnchor.menuHeight(rows: 5, sections: 2, titled: true, traits: standard)
        #expect(five == 5 * MapFaceMenuAnchor.rowHeight + MapFaceMenuAnchor.titleHeight + MapFaceMenuAnchor.sectionGap)
        #expect(MapFaceMenuAnchor.menuHeight(rows: 3, sections: 2, titled: false, traits: standard) < five)
        #expect(MapFaceMenuAnchor.menuHeight(rows: 5, sections: 2, titled: true, traits: large) > five)
        // At the default size, a face on the iPhone 17 Pro's reticle has
        // the room for its menu under it.
        #expect(!MapFaceMenuAnchor.opensUpward(face: Self.face, room: Self.room, menuHeight: five))
    }

    /// The pressed face's glide: none when its true point already stands
    /// on the reticle, else the shift that brings it onto the focus spot.
    @Test func thePressedFaceGlidesOntoTheReticleUnlessItIsOnIt() {
        let spot = CGPoint(x: 201, y: 394)
        #expect(MapPressedFaceGlide.shift(bringing: CGPoint(x: 205, y: 400), onto: spot) == nil, "on the reticle")
        let shift = MapPressedFaceGlide.shift(bringing: CGPoint(x: 101, y: 594), onto: spot)
        #expect(shift == CGVector(dx: -100, dy: 200))
        #expect(MapPressedFaceGlide.duration > 0.2 && MapPressedFaceGlide.duration < 0.4, "about 0.3 s")
    }

    /// ⚠️ UIKit opens a button's menu by the button's half of the screen
    /// (#2948): attached at the strip's bottom edge it opens downward, at
    /// UIKit's own upward point above it, upward.
    @Test func itsMenuIsAttachedAwayFromTheFace() {
        let bounds = CGRect(x: 0, y: 0, width: 134, height: MapFaceMenuAnchor.thickness)
        #expect(MapFaceMenuAnchor.attachment(opensUpward: false, system: -22.5, bounds: bounds) == bounds.maxY)
        #expect(MapFaceMenuAnchor.attachment(opensUpward: true, system: 22.5, bounds: bounds) == -22.5)
        #expect(MapFaceMenuAnchor.attachment(opensUpward: true, system: -22.5, bounds: bounds) == -22.5)
        #expect(MapFaceMenuAnchor.attachment(opensUpward: true, system: 0, bounds: bounds) == -bounds.height)
    }

    /// The first menu after a launch opened in the top-left corner (#3131):
    /// the strip had never been drawn. On an anchor that has never shown a
    /// menu, the strip is on the screen, in its place, when the menu opens —
    /// and again when the next one opens somewhere else.
    @Test func theStripIsOnTheScreenBeforeItsMenuOpens() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.isHidden = false
        defer { window.isHidden = true }
        let anchor = MapFaceMenuAnchor()
        window.addSubview(anchor)
        CATransaction.flush()
        var drawn: [CGRect?] = []
        anchor.presentsMenu = { drawn.append($0.layer.presentation()?.frame) }
        anchor.open(UIMenu(children: []), under: Self.face, room: Self.room, menuHeight: 300)
        let elsewhere = Self.face.offsetBy(dx: 60, dy: -120)
        anchor.open(UIMenu(children: []), under: elsewhere, room: Self.room, menuHeight: 300)
        #expect(drawn == [
            MapFaceMenuAnchor.frame(by: Self.face, upward: false), MapFaceMenuAnchor.frame(by: elsewhere, upward: false)
        ])
    }

    /// A face with no place on the screen (Mapbox answers (−1, −1) for a
    /// point it doesn't show) opens its menu at the finger, never in a
    /// corner; with neither, no menu.
    @Test func aFaceOffTheScreenOpensItsMenuAtTheFinger() {
        let finger = CGPoint(x: 120, y: 500)
        let lost = Self.face.offsetBy(dx: -1 - Self.face.midX, dy: -1 - Self.face.midY)
        #expect(MapFaceMenuAnchor.source(face: Self.face, finger: finger, room: Self.room) == Self.face)
        for face in [nil, lost, .zero] as [CGRect?] {
            #expect(MapFaceMenuAnchor.source(face: face, finger: finger, room: Self.room)?.origin == finger)
            #expect(MapFaceMenuAnchor.source(face: face, finger: nil, room: Self.room) == nil)
        }
    }

    /// It takes no touch: the map's gestures stay the map's.
    @Test func itTakesNoTouch() {
        let anchor = MapFaceMenuAnchor()
        anchor.frame = CGRect(x: 0, y: 0, width: 134, height: MapFaceMenuAnchor.thickness)
        #expect(!anchor.point(inside: CGPoint(x: 10, y: 1), with: nil))
        #expect(!anchor.showsMenuAsPrimaryAction)
    }
}
