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

/// The face menu's source (#2995): a clear strip along the pressed face's
/// edge, on the side with more room, the menu attached away from the face.
@MainActor
struct MapFaceMenuAnchorTests {
    /// Over the middle of the free map the menu opens downward, from the
    /// face's bottom edge; under it, upward, from its top edge.
    @Test func theMenuOpensOnTheSideWithMoreRoom() {
        let free = CGRect(x: 16, y: 100, width: 370, height: 600)
        let high = CGRect(x: 100, y: 180, width: 134, height: 168)
        let low = CGRect(x: 100, y: 460, width: 134, height: 168)
        #expect(!MapFaceMenuAnchor.opensUpward(face: high, free: free))
        #expect(MapFaceMenuAnchor.opensUpward(face: low, free: free))
        let under = MapFaceMenuAnchor.frame(by: high, upward: false)
        #expect(under.minY == high.maxY && under.width == high.width && !under.intersects(high))
        let over = MapFaceMenuAnchor.frame(by: low, upward: true)
        #expect(over.maxY == low.minY && over.minX == low.minX && !over.intersects(low))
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

    /// It takes no touch: the map's gestures stay the map's.
    @Test func itTakesNoTouch() {
        let anchor = MapFaceMenuAnchor()
        anchor.frame = CGRect(x: 0, y: 0, width: 134, height: MapFaceMenuAnchor.thickness)
        #expect(!anchor.point(inside: CGPoint(x: 10, y: 1), with: nil))
        #expect(!anchor.showsMenuAsPrimaryAction)
    }
}
