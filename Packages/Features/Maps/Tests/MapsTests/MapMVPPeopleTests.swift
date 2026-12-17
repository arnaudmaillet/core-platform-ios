import CoreGraphics
import CoreModels
import Foundation
import TestSupport
import Testing
import UIKit
@testable import Maps

// The faces of people the viewer knows show their author (#2925): who is
// known, the mark's place and instance — the heard face's too since its pill
// went (#2995) — the model's draw order, the bubbles' gap, VoiceOver's words
// and order, the authors' source.

struct MapFaceAuthorMarkTests {
    /// One face `a` at `tier`, its picture on the GPU.
    func model(tier: PlacementTier = .large, shape: MapFaceShape = .circle) -> MapFacesModel {
        var model = MapFacesModel()
        model.upsert(id: "a", coordinate: PlacementFixtures.paris.coordinate, priority: .init(rank: .rest),
                     isLocked: false, shape: shape)
        model.setPicture(cell: 1, for: "a", at: 0)
        model.apply(PlacementLayout(
            entries: [PlacementEntry(id: "a", tier: tier, offset: .zero)], region: .world, considered: 1
        ), at: 0)
        model.step(at: 5)
        return model
    }

    /// A face with no author known: no author cell, no second instance.
    @Test func aFaceWithNoAuthorDrawsOneInstanceAsBefore() {
        let model = model()
        #expect(model.instances().count == 1)
        #expect(((model.instances().first?.flags ?? 0) & MapFaceInstance.Flags.bubble) == 0)
    }

    /// With its author's avatar on the GPU, the mark follows its face, on
    /// its bottom-leading corner, at the mark's size, with the faces' rim and
    /// no flag of its own: one mark for a friend and someone followed.
    @Test func theMarkFollowsItsFaceOnItsBottomLeadingCorner() throws {
        var model = model()
        model.setAuthor(7, for: "a")
        let instances = model.instances()
        #expect(instances.count == 2)
        let face = try #require(instances.first)
        let mark = try #require(instances.last)
        #expect(mark.cell == 7 && mark.badge == MapFaceInstance.noCell)
        #expect(mark.flags == 0 && mark.rim == MapFaceRim.width)
        // Bottom-leading: left of the face's centre and below it (y down).
        #expect(mark.offset.x < face.offset.x && mark.offset.y > face.offset.y)
        let diameter = Double(mark.scale * mark.size)
        #expect(diameter >= 12 && diameter <= 18)
    }

    /// The heard face wears its mark (#2995): its pill, which showed the
    /// same avatar, went from the map. Grown to the heard size, the halo on
    /// it or a text bubble grown into its tile, the mark stays whole.
    @Test func theHeardFaceWearsItsMark() throws {
        var heard = model(tier: .topFirst)
        heard.setAuthor(7, for: "a")
        heard.setHalo("a")
        let marked = heard.instances()
        #expect(marked.count == 2)
        #expect(abs(Double(marked[1].alpha) - Double(marked[0].alpha)) < 1e-6, "whole")
        var text = model(tier: .topSecond)
        text.setAuthor(7, for: "a")
        let tile = PlacementShape.Tile(aspect: 2.8, side: 140, corner: MapFaceShape.squareCorner)
        _ = text.setTile(tile, for: "a", at: 5)
        text.setVisualShape(MapFaceVisualShape(aspect: 2.8, corner: MapFaceShape.squareCorner), of: "a")
        #expect(text.instances().count == 2, "the grown tile wears it")
    }

    /// A circle's corner is at 45° on its outline; a rounded square's
    /// further out, inside its square.
    @Test func theCornerIsOnTheOutline() {
        let circle = MapFaceAuthorMark.offset(radius: 24, corner: 1, aspect: 1)
        #expect(abs(circle.dx + 24 / 2.squareRoot()) < 1e-9 && abs(circle.dy - 24 / 2.squareRoot()) < 1e-9)
        let tile = MapFaceAuthorMark.offset(radius: 24, corner: MapFaceShape.squareCorner, aspect: 1)
        #expect(-tile.dx > -circle.dx && -tile.dx < 24)
        // A 4:5 top face: its bottom corner is lower than its side's.
        let portrait = MapFaceAuthorMark.offset(radius: 40, corner: MapFaceShape.squareCorner, aspect: 0.8)
        #expect(portrait.dy > -portrait.dx)
    }

    /// No mark on a dot, or on a face too small to carry one.
    @Test func noMarkOnADotOrATinyFace() {
        var dot = MapFaceInstance(
            mercHi: .zero, mercLo: .zero, ecef: .zero, offset: .zero, scale: 1, size: 48, alpha: 1, dot: 1,
            cell: 1, badge: MapFaceInstance.noCell, flags: 0, rim: 1.5
        )
        #expect(MapFaceAuthorMark.instance(for: dot, cell: 3) == nil)
        dot.dot = 0
        dot.scale = 0.4
        #expect(MapFaceAuthorMark.instance(for: dot, cell: 3) == nil)
        dot.scale = 1
        #expect(MapFaceAuthorMark.instance(for: dot, cell: 3) != nil)
        #expect(MapFaceAuthorMark.instance(for: dot, cell: MapFaceInstance.noCell) == nil)
    }

    /// A text post's icon sits in its bubble: the flag reaches the shader.
    @Test func aBubbleIsFlagged() throws {
        var model = model()
        model.setBubble(true, for: "a")
        let face = try #require(model.instances().first)
        #expect(face.flags & MapFaceInstance.Flags.bubble != 0)
    }

    /// The flags' bits stay clear of the corner's (16–31).
    @Test func theNewFlagsStayBelowTheCornerBits() {
        #expect(MapFaceInstance.Flags.bubble < 1 << MapFaceInstance.Flags.cornerShift)
    }

    /// The map's placement keeps the bubbles 12 pt clear of the media faces
    /// (#2925): 10 pt more than the spacing; the engine's default none.
    @Test func theMapsPlacementKeepsTheBubbleGap() {
        #expect(PlacementConfig.map.bubbleGap == PlacementConfig.mapBubbleGap)
        #expect(PlacementConfig.mapBubbleGap + PlacementConfig.map.spacing == 12)
        #expect(PlacementConfig.default.bubbleGap == 0)
    }
}

/// Whom the viewer knows (#2925): only their posts wear a mark.
struct MapKnownPeopleTests {
    @Test func theFollowedAndTheFriendsAreKnownStrangersAndTheViewerNot() {
        var people = MapKnownPeople()
        people.read(MapFollowGraph(following: [ProfileID("lea"), ProfileID("sam")], followers: [ProfileID("lea"),
                                                                                                ProfileID("zoe")]))
        #expect(people.relation(of: ProfileID("lea")) == .friend)
        #expect(people.relation(of: ProfileID("sam")) == .following)
        // A follower the viewer does not follow back is a stranger here.
        #expect(people.relation(of: ProfileID("zoe")) == nil)
        #expect(people.relation(of: ProfileID("me")) == nil)
    }

    @Test func aFollowHeardIsKnownAtOnceAndAnUnfollowForgotten() {
        var people = MapKnownPeople()
        people.heard(FollowChange(profileID: ProfileID("tom"), isFollowing: true))
        #expect(people.relation(of: ProfileID("tom")) == .following)
        people.heard(FollowChange(profileID: ProfileID("tom"), isFollowing: false))
        #expect(people.relation(of: ProfileID("tom")) == nil)
    }
}

/// A text post's bubble keeps 12 pt from the media faces (#2925): a circle
/// and a square keep the cross gap on top of the spacing.
struct MapBubbleGapTests {
    @Test func aCircleKeepsTheCrossGapFromASquareOnly() {
        var grid = PlacementCollisionGrid(minX: 0, minY: 0, maxX: 400, maxY: 400, cell: 24)
        // A media face: a rounded square of half side 20 at (100, 100).
        grid.insert(x: 100, y: 100, radius: 20, corner: 6)
        // A bubble of radius 15, 8 pt to its right (centre at 143): free
        // without the gap, not with it.
        let eightAway: Double = 143
        #expect(grid.isFree(x: eightAway, y: 100, radius: 15, clearance: 2))
        #expect(!grid.isFree(x: eightAway, y: 100, radius: 15, clearance: 2, crossGap: 10))
        // 12 pt away: free with it.
        let twelveAway: Double = 147
        #expect(grid.isFree(x: twelveAway, y: 100, radius: 15, clearance: 2, crossGap: 10))
        // Two circles keep the spacing only: 4 pt apart is free.
        grid.insert(x: 300, y: 300, radius: 15)
        let circleNear: Double = 334
        #expect(grid.isFree(x: circleNear, y: 300, radius: 15, clearance: 2, crossGap: 10))
    }
}

struct MapMVPSpokenTests {
    /// Every face names its author, a stranger's too; a friend and someone
    /// followed say so.
    @Test func voiceOverSaysWhoWhenWhatWhereNewAndPlaying() {
        let words = MapFacesAccessibility.spokenLabel(
            name: "Léa", relation: .friend, age: "2 hours ago", kind: .video, place: "Belleville", isNew: true,
            isHeard: true
        )
        #expect(words == "Léa, friend, 2 hours ago, video, Belleville, new, playing")
        let stranger = MapFacesAccessibility.spokenLabel(
            name: "Sam", relation: nil, age: "5 hours ago", kind: .photo, place: "Montmartre", isNew: false,
            isHeard: false
        )
        #expect(stranger == "Sam, 5 hours ago, photo, Montmartre")
        let followed = MapFacesAccessibility.spokenLabel(
            name: "Tom", relation: .following, age: nil, kind: .text, place: nil, isNew: false, isHeard: false
        )
        #expect(followed == "Tom, following, text")
    }

    /// New to VoiceOver: published in the last day; no date, not new.
    @Test func aPostIsNewForADay() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        #expect(MapFacesAccessibility.isNew(publishedAt: now.addingTimeInterval(-3600), now: now))
        #expect(!MapFacesAccessibility.isNew(publishedAt: now.addingTimeInterval(-2 * 86_400), now: now))
        #expect(!MapFacesAccessibility.isNew(publishedAt: nil, now: now))
    }

    /// The order read stays while the camera does: an arrival goes last,
    /// a departure goes.
    @Test func theReadingOrderStaysFrozen() {
        func item(_ id: String, x: CGFloat) -> MapboxAccessibilitySpec.Item {
            .init(target: .marker(id), center: CGPoint(x: x, y: 0), size: CGSize(width: 44, height: 44), label: id)
        }
        let previous: [MapboxAccessibilitySpec.Target] = [.marker("b"), .marker("a"), .marker("c")]
        let now = [item("a", x: 0), item("d", x: 1), item("b", x: 2)]
        let kept = MapboxAccessibilitySpec.keepingOrder(now, previous: previous)
        #expect(kept.map(\.label) == ["b", "a", "d"])
        #expect(MapboxAccessibilitySpec.keepingOrder(now, previous: []).map(\.label) == ["a", "d", "b"])
    }
}

@MainActor
struct MapPostAuthorsTests {
    @Test func aFirstNameIsTheNamesFirstWordElseTheHandle() {
        let lea = MapPostAuthor(profileID: ProfileID("p1"), name: "Léa Martin", handle: "lea", avatarURL: nil,
                                publishedAt: nil)
        #expect(lea.firstName == "Léa" && lea.initial == "L")
        let bare = MapPostAuthor(profileID: ProfileID("p2"), name: " ", handle: "@sam", avatarURL: nil,
                                 publishedAt: nil)
        #expect(bare.firstName == "sam")
        #expect(lea.avatarKey.hasPrefix(MapFaceAuthorMark.keyPrefix))
    }

    /// The posts' authors are asked for once, a density copy as its post.
    @Test func authorsAreAskedForOnceAndArrive() async throws {
        var asked: [[PostID]] = []
        let author = MapPostAuthor(profileID: ProfileID("p1"), name: "Léa", handle: nil, avatarURL: nil,
                                   publishedAt: nil)
        let authors = MapPostAuthors(load: { ids in
            asked.append(ids)
            return Dictionary(uniqueKeysWithValues: ids.map { ($0, author) })
        })
        var changed = 0
        authors.onChange = { _ in changed += 1 }
        authors.want([PostID("post-1"), PostID("post-1#2"), PostID("post-2")])
        authors.want([PostID("post-1")])
        #expect(await settle { changed > 0 })
        #expect(asked == [[PostID("post-1"), PostID("post-2")]])
        #expect(authors.author(of: PostID("post-1#3")) == author)
    }
}
