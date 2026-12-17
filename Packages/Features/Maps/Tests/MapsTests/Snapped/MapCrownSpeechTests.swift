import CoreGraphics
import DesignSystem
import Foundation
import Testing
@testable import Maps

/// The crown's satellites as VoiceOver actions on the heard face (#2990):
/// one per satellite, N, NE, E, SE, S, SW, W, NW, named "<way>: <author>",
/// empty ways left out, the list following the crown; each steps to its
/// satellite as the swipe toward its way does.
@MainActor
struct MapCrownSpeechTests {
    private static let origin = CGPoint(x: 200, y: 400)

    /// A face 100 pt from the heard one at a screen bearing of `degrees`
    /// (0 east, 90 south: y down).
    private static func face(_ id: String, at degrees: Double) -> MapSnappedPick.Candidate {
        let radians = degrees * Double.pi / 180
        let x = Double(origin.x) + 100 * cos(radians)
        let y = Double(origin.y) + 100 * sin(radians)
        return MapSnappedPick.Candidate(id: id, centre: CGPoint(x: x, y: y))
    }

    private static let heard = MapSnappedPick.Candidate(id: "heard", centre: origin)

    private static func crown(_ faces: [MapSnappedPick.Candidate]) throws -> MapSatellites {
        try #require(MapSatellites.freeze(heard: "heard", among: [heard] + faces, zoom: 14))
    }

    /// The authors of the faces, by the way they lie.
    private static let authors = [
        "east": "Eli", "southEast": "Sana", "south": "Sam", "southWest": "Soren",
        "west": "Wen", "northWest": "Nora", "north": "Nina", "northEast": "Kenji",
    ]

    private static let full = [
        face("east", at: 0), face("southEast", at: 45), face("south", at: 90), face("southWest", at: 135),
        face("west", at: 180), face("northWest", at: 225), face("north", at: 270), face("northEast", at: 315),
    ]

    /// Eight satellites: eight actions, clockwise from the north, each named
    /// by its way and its author.
    @Test func theActionsListTheCrownFromTheNorthClockwise() throws {
        let actions = MapCrownSpeech.actions(in: try Self.crown(Self.full)) { Self.authors[$0] ?? "?" }
        #expect(actions.map(\.id) == [
            "north", "northEast", "east", "southEast", "south", "southWest", "west", "northWest",
        ])
        #expect(actions.map(\.name) == [
            "North: Nina", "North-east: Kenji", "East: Eli", "South-east: Sana", "South: Sam", "South-west: Soren",
            "West: Wen", "North-west: Nora",
        ])
    }

    /// Empty ways are not listed; the order stays the compass's.
    @Test func emptyWaysAreNotListed() throws {
        let crown = try Self.crown([Self.face("west", at: 180), Self.face("northEast", at: 315)])
        let actions = MapCrownSpeech.actions(in: crown) { Self.authors[$0] ?? "?" }
        #expect(actions.map(\.name) == ["North-east: Kenji", "West: Wen"])
    }

    /// The list follows the crown: a satellite replaced, its way names the
    /// new face; a satellite gone, its action goes.
    @Test func theListFollowsTheCrown() throws {
        let crown = try Self.crown([Self.face("east", at: 0), Self.face("north", at: 270)])
        let replaced = crown.replacing(
            ["east"], among: [Self.heard, Self.face("north", at: 270), Self.face("other", at: 10)],
            shown: ["north", "other"]
        )
        let names = MapCrownSpeech.actions(in: replaced) { $0 == "other" ? "Ola" : Self.authors[$0] ?? "?" }
            .map(\.name)
        #expect(names == ["North: Nina", "East: Ola"])
        let gone = crown.replacing(["east"], among: [Self.heard, Self.face("north", at: 270)], shown: ["north"])
        #expect(MapCrownSpeech.actions(in: gone) { _ in "?" }.map(\.id) == ["north"])
    }

    // MARK: - The step

    /// An action steps to its satellite as the swipe toward its way does;
    /// a face that is no satellite, or a free map, steps nowhere.
    @Test func anActionStepsToItsSatelliteAsTheSwipeDoes() throws {
        let host = Host()
        host.candidates = [Self.heard] + Self.full
        host.snappedDefaultFocus = "heard"
        host.snappedSatellites = try Self.crown(Self.full)
        let nav = MapSnappedNavigator(host: host)
        nav.playHaptic = { _ in }
        nav.after = { _, _ in }
        #expect(!nav.stepToSatellite("nobody"))
        #expect(nav.stepToSatellite("northEast"))
        #expect(host.glides == ["northEast"] && nav.focusedID == "northEast")
        let freed = Host()
        freed.candidates = host.candidates
        freed.snappedDefaultFocus = "heard"
        freed.snappedSatellites = host.snappedSatellites
        let free = MapSnappedNavigator(host: freed)
        free.zoomGestureBegan()
        #expect(!free.stepToSatellite("east") && freed.glides.isEmpty, "a free map has no crown to step through")
    }

    private final class Host: MapSnappedNavHost {
        var candidates: [MapSnappedPick.Candidate] = []
        var snappedViewSide: CGFloat = 800
        var snappedFocusSpot = CGPoint(x: 200, y: 300)
        var snappedDefaultFocus: String?
        var snappedZoom = 14.0
        var snappedSatellites: MapSatellites?
        private(set) var glides: [String] = []
        func snappedCandidates() -> [MapSnappedPick.Candidate] { candidates }
        func snappedOffscreenCandidates() -> [MapSnappedPick.Candidate] { [] }
        func snappedChanged() {}
        func snappedGlide(to target: MapSnappedPick.Candidate) { glides.append(target.id) }
        func snappedReachField(_ direction: CGVector) -> MapSnappedReach.Field? { nil }
        func snappedFetch(_ viewport: MapViewport, done: @escaping @MainActor ([MapSnappedReach.Post]) -> Void) {
            done([])
        }
        func snappedIsOnScreen(_ post: MapSnappedReach.Post) -> Bool { false }
        func snappedFaceID(of post: MapSnappedReach.Post) -> String? { nil }
        func snappedScreenPoint(of post: MapSnappedReach.Post) -> CGPoint? { nil }
        func snappedRebound(_ direction: CGVector) {}
        func snappedPanBegan() {}
        func snappedPan(by delta: CGVector) {}
        func snappedPanEnded(velocity: CGVector) {}
    }
}
