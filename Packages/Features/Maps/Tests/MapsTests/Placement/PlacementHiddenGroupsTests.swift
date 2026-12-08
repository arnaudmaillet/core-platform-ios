import CoreGraphics
import CoreModels
import Foundation
import Testing
@testable import Maps

/// A face stands for the posts it hides (#2794, the owner 2026-12-08): since
/// the clusters went, a post the placement hid was on no face and in no feed.
/// Each hidden marker now belongs to the nearest placed face, and a tap opens
/// the face's post, then those.
@MainActor
struct PlacementHiddenGroupsTests {
    private static let region = MapRect(x: -1000, y: -1000, width: 2000, height: 2000)

    private static func candidate(_ id: String, x: Double, y: Double = 0, score: Double = 0) -> PlacementCandidate {
        PlacementCandidate(id: id, anchor: MapPoint(x: x, y: y), priority: PlacementPriority(rank: .rest, score: score))
    }

    private static func layout(_ candidates: [PlacementCandidate], config: PlacementConfig = .default) -> PlacementLayout {
        PlacementEngine.layout(PlacementSnapshot(
            index: PlacementIndex(candidates), region: region,
            projection: .mercator(origin: MapPoint(x: 0, y: 0), pointsPerMapPoint: 1),
            previous: nil, config: config
        ))
    }

    private static func entry(_ id: String, _ tier: PlacementTier, dx: Double = 0) -> PlacementEntry {
        PlacementEntry(id: id, tier: tier, offset: CGVector(dx: dx, dy: 0))
    }

    /// The rule: each hidden marker goes to the nearest placed face (its
    /// anchor plus its offset); a tie to the face placed first; a dot owns
    /// nothing; a face that hides nothing is absent.
    @Test func eachHiddenMarkerGoesToTheNearestFace() {
        let groups = PlacementEngine.hiddenGroups(
            entries: [Self.entry("a", .large), Self.entry("b", .medium, dx: 10), Self.entry("dot", .dot)],
            ids: ["a", "b", "dot", "h1", "h2", "h3", "h4"],
            points: [
                CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0), CGPoint(x: 300, y: 0),
                CGPoint(x: 10, y: 0), CGPoint(x: 105, y: 0), CGPoint(x: 299, y: 0), CGPoint(x: 55, y: 0),
            ]
        )
        // b stands at 110 (100 + its offset of 10): h2 at 105 is nearer b;
        // h3 at 299 sits on the dot but a dot owns nothing — b is the nearest
        // face; h4 at 55 is 55 from a and 55 from b: the first placed wins.
        #expect(groups == ["a": ["h1", "h4"], "b": ["h2", "h3"]])
        let none = PlacementEngine.hiddenGroups(
            entries: [Self.entry("dot", .dot)], ids: ["dot", "h"], points: [.zero, CGPoint(x: 1, y: 0)]
        )
        #expect(none.isEmpty, "with no face on screen, nobody stands for a hidden marker")
    }

    /// The top three's displaced posts belong to them: a top face pushed off
    /// its anchor (its offset) owns what hides round where it is DRAWN — the
    /// posts it displaced — not a smaller face whose anchor is nearer.
    @Test func theTopThreesDisplacedPostsBelongToThem() {
        let groups = PlacementEngine.hiddenGroups(
            entries: [Self.entry("top", .topFirst, dx: 50), Self.entry("rest", .medium)],
            ids: ["top", "rest", "under", "beside"],
            points: [CGPoint(x: 0, y: 0), CGPoint(x: 120, y: 0), CGPoint(x: 45, y: 0), CGPoint(x: 0, y: 0)]
        )
        #expect(PlacementTier.topFirst.isFace)
        #expect(groups == ["top": ["under", "beside"]], "a top face's displaced posts went to another face")
    }

    /// A real pass over a dense pile: every marker it hides is in exactly one
    /// face's group, in the pass's priority order, and no placed marker is.
    @Test func everyHiddenMarkerIsInExactlyOneGroup() {
        var config = PlacementConfig.default
        config.maxFaces = 3
        config.maxDots = 2
        var candidates: [PlacementCandidate] = []
        for index in 0..<12 {
            let x = Double(index % 4) * 6
            let y = Double(index / 4) * 6
            candidates.append(Self.candidate("p\(index)", x: x, y: y, score: Double(20 - index)))
        }
        let layout = Self.layout(candidates, config: config)
        let placed: Set<String> = Set(layout.entries.map { (entry: PlacementEntry) in entry.id })
        let ids: [String] = candidates.map { (candidate: PlacementCandidate) in candidate.id }
        let hidden: [String] = ids.filter { !placed.contains($0) }
        #expect(!hidden.isEmpty, "guard: the pile hides something")
        let grouped: [String] = layout.groups.values.flatMap { $0 }
        #expect(grouped.sorted() == hidden.sorted(), "a hidden marker is lost, doubled, or a placed one grouped")
        let faceEntries: [PlacementEntry] = layout.entries.filter { $0.tier.isFace }
        let faces: Set<String> = Set(faceEntries.map { (entry: PlacementEntry) in entry.id })
        #expect(Set(layout.groups.keys).isSubset(of: faces), "a dot or a hidden marker owns a group")
        for members in layout.groups.values {
            let ranks: [Int] = members.compactMap { ids.firstIndex(of: $0) }
            #expect(ranks == ranks.sorted(), "a group is not in the pass's priority order")
        }
    }

    /// The tap: the face's post first, then its group, no duplicates.
    @Test func aTapOpensTheFacesPostThenTheOnesItHides() {
        func marker(_ id: String) -> MapAnnotation {
            MapAnnotation(pin: MapPin(
                postID: PostID(id), latitude: 48.85, longitude: 2.35,
                thumbnailURL: URL(string: "mock://media/\(id)"), kind: .photo
            ))
        }
        let face = marker("face")
        let ids = MapsViewController.postIDs(of: face, hidden: [marker("h1"), marker("face"), marker("h2"), marker("h1")])
        #expect(ids == [PostID("face"), PostID("h1"), PostID("h2")])
        #expect(MapsViewController.postIDs(of: face, hidden: []) == [PostID("face")], "a lone face opens its post")
    }
}
