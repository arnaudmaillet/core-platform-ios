import CoreLocation
import CoreNavigation
import DesignSystem
import Testing
import UIKit
@testable import Maps

/// The second tap on Home (#3241): to where the person is, the location
/// button there only while it has something to ask, the toast said once.
@MainActor
struct MapHomeTapTests {
    private static let paris = CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522)

    private final class Phone: CurrentCountryLocating {
        var currentCountry: String?
        var permission: LocationPermission
        var currentPlace: CLLocationCoordinate2D? = MapHomeTapTests.paris
        private(set) var asked = 0
        init(_ permission: LocationPermission) { self.permission = permission }
        func requestPermission() { asked += 1 }
    }

    @MainActor private struct Stage {
        let map: MapsViewController
        let canvas = FakeMapCanvas()
        let phone: Phone
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let stack: UINavigationController
        let defaults: UserDefaults

        init(_ permission: LocationPermission) throws {
            phone = Phone(permission)
            defaults = try #require(UserDefaults(suiteName: "MapHomeTapTests-\(UUID().uuidString)"))
            map = try MapScreenReturnTests.screen(
                canvas, locator: phone, homeTapNotice: MapHomeTapNotice(defaults: defaults)
            )
            stack = UINavigationController(rootViewController: map)
            window.rootViewController = stack
            window.isHidden = false
            window.layoutIfNeeded()
        }

        /// As the shell asks (`MainTabCoordinator`).
        func tapHome(alreadyOn: Bool = true) {
            TabReselect.target(tappedSelectedTab: alreadyOn, stack: stack)?.scrollToTopForTabReselect()
        }

        var knows: Bool { defaults.bool(forKey: MapHomeTapNotice.key) }
    }

    private func isOnParis(_ stage: Stage) -> Bool {
        MapLocateFlight.isThere(stage.canvas.visibleRect, MapAuthorFlight.frame(
            [Self.paris], size: stage.map.view.bounds.size, insets: stage.map.chromeInsets
        ))
    }

    @Test func onTheMapItGoesToThePerson() throws {
        let stage = try Stage(.allowed)
        defer { stage.window.isHidden = true }
        let left = stage.canvas.visibleRect
        stage.tapHome(alreadyOn: false)
        #expect(stage.canvas.visibleRect == left, "from another tab, the map as it was left")
        stage.tapHome()
        #expect(isOnParis(stage) && stage.canvas.visibleRect != left)
        // Already there: nothing moves.
        let there = stage.canvas.visibleRect
        stage.tapHome()
        #expect(stage.canvas.visibleRect == there)
    }

    /// One travel (#3278): a second tap on the way does not start it again.
    @Test func theTripIsATravelStartedOnce() throws {
        let stage = try Stage(.allowed)
        defer { stage.window.isHidden = true }
        var motions: [MapCameraMotion] = []
        let canvas = stage.canvas, left = stage.canvas.visibleRect
        canvas.onVisibleRect = { _, motion in motions.append(motion) }
        stage.tapHome()
        #expect(motions == [.travel])
        // Half-way: not there yet.
        canvas.visibleRect = left
        canvas.isTravelling = true
        stage.tapHome()
        #expect(motions == [.travel], "started again")
        canvas.isTravelling = false
        stage.tapHome()
        #expect(motions == [.travel, .travel])
    }

    /// "View" travels to a post: a tap on Home turns back, once, and the post
    /// is no longer waited for.
    @Test func onTheWayToAPostItTurnsBack() throws {
        let stage = try Stage(.allowed)
        defer { stage.window.isHidden = true }
        var motions: [MapCameraMotion] = []
        let canvas = stage.canvas, left = stage.canvas.visibleRect
        canvas.onVisibleRect = { _, motion in motions.append(motion) }
        canvas.isTravelling = true
        let waiting = Task<Void, Never> { try? await Task.sleep(for: .seconds(60)) }
        stage.map.mvp.postShowing.task = waiting
        stage.tapHome()
        #expect(motions == [.travel] && waiting.isCancelled && stage.map.mvp.postShowing.task == nil)
        canvas.visibleRect = left
        stage.tapHome()
        #expect(motions == [.travel], "started again")
    }

    @Test func underAPushedPageTheMapStays() throws {
        let stage = try Stage(.allowed)
        defer { stage.window.isHidden = true }
        let left = stage.canvas.visibleRect
        stage.stack.pushViewController(UIViewController(), animated: false)
        stage.tapHome()
        #expect(stage.canvas.visibleRect == left)
    }

    /// Never an iOS question nor Settings from a tap on Home.
    @Test(arguments: [LocationPermission.notAsked, .denied])
    func notAllowedItDoesNothing(_ permission: LocationPermission) throws {
        let stage = try Stage(permission)
        defer { stage.window.isHidden = true }
        let left = stage.canvas.visibleRect
        stage.tapHome()
        #expect(stage.canvas.visibleRect == left && stage.phone.asked == 0 && !stage.knows)
        #expect(!stage.map.locatesOnReselect && stage.map.locateBarItem != nil)
    }

    /// The button follows the permission, the same instance back.
    @Test func theButtonIsThereWhileItHasSomethingToAsk() throws {
        let stage = try Stage(.notAsked)
        defer { stage.window.isHidden = true }
        let button = try #require(stage.map.locateBarItem)
        var told = 0
        stage.map.onLocateItemChange = { told += 1 }
        stage.phone.permission = .allowed
        stage.map.updateLocationControls()
        #expect(stage.map.locateBarItem == nil && stage.map.locatesOnReselect && told == 1)
        stage.map.updateLocationControls()
        #expect(told == 1, "nothing changed")
        stage.phone.permission = .denied
        stage.map.updateLocationControls()
        #expect(stage.map.locateBarItem === button && button.accessibilityHint == "Opens Settings" && told == 2)
    }

    /// Said once on the phone, and never to someone who uses the tap.
    @Test func theToastIsSaidOnce() throws {
        let suite = "MapHomeTapTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(MapHomeTapNotice(defaults: defaults).takeIfDue())
        #expect(!MapHomeTapNotice(defaults: defaults).takeIfDue(), "after a relaunch too")

        let stage = try Stage(.notAsked)
        defer { stage.window.isHidden = true }
        stage.map.sayHomeTapIfDue()
        #expect(!stage.knows, "the button is still there")
        stage.phone.permission = .allowed
        stage.tapHome()
        #expect(stage.knows, "they use it: never told")
    }
}
