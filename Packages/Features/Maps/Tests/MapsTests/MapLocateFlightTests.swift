import CoreLocation
import DesignSystem
import Testing
import UIKit
@testable import Maps

/// The location arrow's tap (#3162): where the map goes, the wait for a first
/// position, and the flight the person cancels by moving the map.
@MainActor
struct MapLocateFlightTests {
    private static let paris = CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522)

    /// The phone, and what the map was told.
    @MainActor private final class Phone {
        var permission: LocationPermission? = .allowed
        var place: CLLocationCoordinate2D?
        private(set) var said: [String] = []

        lazy var flight = MapLocateFlight(actions: .init(
            permission: { self.permission }, place: { self.place }, request: { self.said.append("ask") },
            openSettings: { self.said.append("settings") },
            fly: { self.said.append("fly \(Int($0.latitude.rounded()))") },
            wait: { self.said.append($0 ? "wait" : "arrow") }
        ))
    }

    @Test func aKnownPlaceIsFlownToAtOnceAndOnce() {
        let phone = Phone()
        phone.place = Self.paris
        phone.flight.start()
        #expect(phone.said == ["fly 49", "ask"])
        // The fresher position it asked for moves nothing.
        phone.place = CLLocationCoordinate2D(latitude: 45, longitude: 4)
        phone.flight.update()
        #expect(phone.said == ["fly 49", "ask"])
    }

    @Test func withNoPlaceYetItWaitsThenFlies() {
        let phone = Phone()
        phone.flight.start()
        #expect(phone.said == ["wait", "ask"])
        phone.flight.update()
        #expect(phone.said == ["wait", "ask"], "nothing new: still one wait")
        phone.place = Self.paris
        phone.flight.update()
        phone.flight.update()
        #expect(phone.said == ["wait", "ask", "arrow", "fly 49"])
    }

    @Test func neverAskedItAsksThenGoes() {
        let phone = Phone()
        phone.permission = .notAsked
        phone.flight.start()
        #expect(phone.said == ["ask"], "no loader over the system's question")
        phone.permission = .allowed
        phone.flight.update()
        phone.place = Self.paris
        phone.flight.update()
        #expect(phone.said == ["ask", "wait", "arrow", "fly 49"])
    }

    @Test func aRefusalLeavesTheMapThere() {
        let phone = Phone()
        phone.permission = .notAsked
        phone.flight.start()
        phone.permission = .denied
        phone.flight.update()
        // Allowed later in Settings: that tap is long over.
        phone.permission = .allowed
        phone.place = Self.paris
        phone.flight.update()
        #expect(phone.said == ["ask"])
        phone.permission = .denied
        phone.flight.start()
        #expect(phone.said == ["ask", "settings"])
    }

    @Test func movingTheMapWhileItWaitsDropsTheFlight() {
        let phone = Phone()
        phone.flight.start()
        phone.flight.cancel()
        phone.place = Self.paris
        phone.flight.update()
        #expect(phone.said == ["wait", "ask", "arrow"])
        // Before the answer too.
        phone.permission = .notAsked
        phone.flight.start()
        phone.flight.cancel()
        phone.permission = .allowed
        phone.flight.update()
        #expect(!phone.flight.isPending && phone.said.last == "ask")
    }

    @Test func aMapWithNoLocatorDoesNothing() {
        let phone = Phone()
        phone.permission = nil
        phone.flight.start()
        #expect(phone.said.isEmpty)
    }

    /// Where it lands: the place in the middle of what the bars leave, at the
    /// edge zoom's City stop, the same from any camera.
    @Test func theMapLandsOnThePlaceAtTheCityLevel() throws {
        let city = try #require(MapEdgeZoomScale.stops.first { $0.name == "City" })
        let insets = UIEdgeInsets(top: 116, left: 16, bottom: 180, right: 16)
        for size in [CGSize(width: 375, height: 667), CGSize(width: 440, height: 956)] {
            let rect = MapAuthorFlight.frame([Self.paris], size: size, insets: insets)
            let scale = rect.width / size.width
            let zoom = log2(WebMercator.worldSide / (512 * scale))
            #expect(abs(zoom - city.zoom) < 1e-9)
            let place = MapPoint(Self.paris)
            #expect(abs((place.x - rect.x) / scale - size.width / 2) < 1e-6)
            let middle = insets.top + (size.height - insets.top - insets.bottom) / 2
            #expect(abs((place.y - rect.y) / scale - middle) < 1e-6)
        }
    }
}

/// The arrow itself (#3162), out of the row above the avatars: one item, its
/// four states set in place.
@MainActor
struct MapLocateBarItemTests {
    @Test func eachStateSaysWhatATapDoes() {
        let arrow = MapLocateBarItem {}
        let item = arrow.item
        #expect(item.identifier == "map.locate" && item.accessibilityIdentifier == "map.locate")
        arrow.apply(.notAsked)
        let outline = item.image
        #expect(item.accessibilityLabel == "Use your location" && item.accessibilityHint == nil)
        arrow.apply(.denied)
        #expect(item.accessibilityLabel == "Use your location" && item.accessibilityHint == "Opens Settings")
        #expect(item.image == outline)
        arrow.apply(.allowed)
        #expect(item.accessibilityLabel == "Go to where you are" && item.accessibilityHint == nil)
        #expect(item.image == outline, "the outline, allowed or not (the owner, 2026-12-27)")
        #expect(arrow.item === item)
    }

    /// Past the loader's grace, the loader in the arrow's place, kept through
    /// a change of permission; a tap does nothing meanwhile.
    @Test func theLoaderTakesTheArrowsPlaceUntilThePosition() {
        var taps = 0
        let arrow = MapLocateBarItem { taps += 1 }
        arrow.apply(.notAsked)
        arrow.debugTap()
        #expect(taps == 1)
        arrow.setWaiting(true)
        #expect(arrow.isWaiting && !arrow.isShowingLoader, "a loader before the grace")
        arrow.debugElapseGrace()
        #expect(arrow.isShowingLoader && arrow.item.customView != nil)
        arrow.apply(.allowed)
        #expect(arrow.isShowingLoader && arrow.item.customView != nil, "a redraw put the arrow back over the wait")
        arrow.debugTap()
        #expect(taps == 1)
    }

    /// A tap plays the arrow's own animation on the same item (#3179), an
    /// outline whatever the permission; the loader ends it.
    @Test func aTapPlaysTheArrowAndTheLoaderEndsIt() {
        var taps = 0
        let arrow = MapLocateBarItem { taps += 1 }
        let item = arrow.item
        arrow.apply(.allowed)
        #expect(!arrow.debugArrowMoves)
        arrow.debugTap()
        #expect(arrow.debugArrowMoves && taps == 1 && arrow.item === item)
        #expect(item.image?.renderingMode == .alwaysTemplate, "the bar's own ink")
        arrow.apply(.denied)
        #expect(arrow.debugArrowMoves, "a permission changes the words alone")
        arrow.setWaiting(true)
        arrow.debugElapseGrace()
        #expect(!arrow.debugArrowMoves && item.customView != nil)
    }

    /// No position past `takingLonger`: the wait ends and the person is told,
    /// once. A position in time tells nothing.
    @Test func aPositionThatNeverComesEndsTheWaitAndSaysSo() {
        let time = ManualLoadingClock()
        let arrow = MapLocateBarItem {}
        arrow.clock = time.clock
        arrow.apply(.allowed)
        var toldGaveUp = 0
        arrow.setWaiting(true) { toldGaveUp += 1 }
        time.advance(LoadingTiming.takingLonger - 1)
        #expect(arrow.isWaiting && toldGaveUp == 0)
        time.advance(1)
        #expect(toldGaveUp == 1)
        // The loader has its minimum, then goes.
        time.advance(LoadingTiming.minimum)
        #expect(!arrow.isWaiting && !arrow.isShowingLoader && arrow.item.customView == nil)

        arrow.setWaiting(true) { toldGaveUp += 1 }
        time.advance(1)
        arrow.setWaiting(false)
        time.advance(LoadingTiming.takingLonger)
        #expect(toldGaveUp == 1, "a position in time still gave up")
    }
}
