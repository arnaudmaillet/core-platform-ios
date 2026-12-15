import CoreModels
import CoreStorage
import Foundation
import Testing
import UIKit
@testable import Maps

// A long press on a face (#2928, `-map-mvp`): the corrections kept, what the
// map leaves out, the menu's verbs and the press's timing.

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
