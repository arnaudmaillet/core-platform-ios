import CoreModels
import CoreNavigation
import DesignSystem
import MapsInterface
import Testing
import UIKit
@testable import Search

@MainActor
private final class SpyRouter: Router {
    private(set) var routes: [AppRoute] = []
    func route(to route: AppRoute) { routes.append(route) }
}

/// The map's answer, held until a test releases it.
private actor Presence: MapPresenceChecking {
    private let onMap: Set<ProfileID>
    private var held: [CheckedContinuation<Void, Never>] = []
    private let holds: Bool

    init(onMap: Set<ProfileID>, holds: Bool = false) {
        self.onMap = onMap
        self.holds = holds
    }

    func hasPostsOnMap(_ person: ProfileID) async -> Bool {
        if holds { await withCheckedContinuation { held.append($0) } }
        return onMap.contains(person)
    }

    func release() {
        held.forEach { $0.resume() }
        held = []
    }

    var waiting: Int { held.count }
}

/// "View on map" beside each person result (#2713): asked before leaving,
/// the map's route for a person with posts there, the row's message (and no
/// route) for one with none, and a spinner past the loading kit's grace.
@MainActor
struct SearchMapActionTests {
    private let ana = ProfileID("ana")
    private let ben = ProfileID("ben")

    private func settle(until condition: () async -> Bool) async {
        for _ in 0..<500 {
            if await condition() { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test func aPersonWithPostsOnTheMapOpensTheMapOnThem() async {
        let router = SpyRouter()
        let action = SearchMapAction(presence: Presence(onMap: [ana]), router: router)
        await action.showOnMap(ana, from: UIViewController())?.value
        await settle { !router.routes.isEmpty }
        #expect(router.routes == [.personOnMap(ana)])
        #expect(action.pending == nil)
    }

    @Test func aPersonWithNoPostOnTheMapStaysInTheSearch() async {
        let router = SpyRouter()
        let action = SearchMapAction(presence: Presence(onMap: []), router: router)
        await action.showOnMap(ben, from: UIViewController())?.value
        await settle { action.pending == nil }
        #expect(router.routes.isEmpty)
        #expect(action.pending == nil)
    }

    @Test func theRowsMessageIsTheMapRowsOwn() {
        #expect(MapPresenceMessage.noPosts == "No posts on the map yet")
    }

    @Test func aSecondTapOnThePersonBeingAskedDoesNothing() async {
        let presence = Presence(onMap: [ana], holds: true)
        let router = SpyRouter()
        let action = SearchMapAction(presence: presence, router: router)
        let first = action.showOnMap(ana, from: UIViewController())
        #expect(action.showOnMap(ana, from: UIViewController()) == nil)
        await settle { await presence.waiting == 1 }
        await presence.release()
        await first?.value
        await settle { !router.routes.isEmpty }
        #expect(router.routes == [.personOnMap(ana)])
    }

    @Test func aTapOnAnotherPersonSupersedesTheFirst() async {
        let presence = Presence(onMap: [ana, ben], holds: true)
        let router = SpyRouter()
        let action = SearchMapAction(presence: presence, router: router)
        let first = action.showOnMap(ana, from: UIViewController())
        let second = action.showOnMap(ben, from: UIViewController())
        await settle { await presence.waiting == 2 }
        await presence.release()
        await first?.value
        await second?.value
        await settle { !router.routes.isEmpty }
        #expect(router.routes == [.personOnMap(ben)])
    }

    @Test func theButtonSpinsOnlyPastTheGraceAndTheRowsAreTold() async {
        let time = ManualLoadingClock()
        let presence = Presence(onMap: [ana], holds: true)
        let router = SpyRouter()
        let action = SearchMapAction(presence: presence, router: router, clock: time.clock)
        let owner = NSObject()
        var told: [[ProfileID]] = []
        action.observe(owner) { told.append($0) }
        let source = UIViewController()

        let check = action.showOnMap(ana, from: source)
        #expect(action.spinning == nil)
        #expect(action.trailing(for: ana, from: source).isBusy == false)
        time.advance(LoadingTiming.loaderGrace)
        #expect(action.spinning == ana)
        #expect(action.trailing(for: ana, from: source).isBusy)
        #expect(action.trailing(for: ben, from: source).isBusy == false)
        #expect(told == [[ana]])

        await settle { await presence.waiting == 1 }
        await presence.release()
        await check?.value
        // Held its minimum, then down, then the route.
        time.advance(LoadingTiming.minimum)
        await settle { !router.routes.isEmpty }
        #expect(action.spinning == nil)
        #expect(told == [[ana], [ana]])
        #expect(router.routes == [.personOnMap(ana)])
    }

    @Test func theButtonIsTheMapGlyphNamedViewOnMap() {
        let action = SearchMapAction(presence: Presence(onMap: []), router: SpyRouter())
        let button = action.trailing(for: ana, from: UIViewController())
        #expect(button.accessibilityLabel == "View on map")
        #expect(button.image != nil)
    }
}
