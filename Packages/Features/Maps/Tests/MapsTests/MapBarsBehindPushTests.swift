import CoreModels
import CoreNavigation
import Testing
import Transitions
import UIKit
@testable import Maps

/// The map's bars leave behind the hero's push, not ahead of it (#3206): their
/// work sat between the finger's lift and the first frame that moves.
@MainActor
struct MapBarsBehindPushTests {
    /// Not in the turn that pushes; in the next one, both.
    @Test func theBarsLeaveOnceThePushIsOnItsWay() throws {
        let stage = try Stage()
        defer { stage.window.isHidden = true }
        stage.open()
        #expect(stage.navigation.topViewController is Page, "precondition: the reader is pushed")
        #expect(!stage.tabs.isTabBarHidden, "the tab bar left ahead of the push")
        #expect(stage.map.barsStack.alpha == 1, "the row left ahead of the push")

        RunLoopTurn.runPendingNow()

        #expect(stage.tabs.isTabBarHidden)
        #expect(stage.map.barsStack.alpha == 0)
    }

    /// The opening over before that turn: the bars are the map's, and stay.
    @Test func anOpeningOverBeforeThatTurnLeavesTheBarsUp() throws {
        let stage = try Stage()
        defer { stage.window.isHidden = true }
        stage.open()
        try #require(stage.map.activeSession != nil, "precondition: the opening is under way")
        stage.map.activeSession = nil

        RunLoopTurn.runPendingNow()

        #expect(!stage.tabs.isTabBarHidden)
        #expect(stage.map.barsStack.alpha == 1)
    }

    /// The map on its tab, on screen.
    @MainActor private struct Stage {
        let canvas = FakeMapCanvas()
        let map: MapsViewController
        let navigation: UINavigationController
        let tabs = UITabBarController()
        let window: UIWindow

        init() throws {
            map = try MapScreenReturnTests.screen(canvas, makeReader: { Page() })
            navigation = UINavigationController(rootViewController: map)
            tabs.viewControllers = [navigation]
            window = UIWindow(frame: canvas.view.frame)
            window.rootViewController = tabs
            window.isHidden = false
            window.layoutIfNeeded()
            // The tab bar's own next-turn work, before the push asks for its.
            RunLoopTurn.runPendingNow()
        }

        func open() {
            let face = MapAnnotation(pin: MapPin(
                postID: PostID("p"), latitude: 0, longitude: 0, thumbnailURL: nil, kind: .photo
            ))
            map.presentSnapFeed(postIDs: [PostID("p")], from: .marker(face), thumbnail: nil)
        }
    }

    /// A reader a hero can open.
    private final class Page: UIViewController, ZoomTransitionDestination {
        func zoomTargetFrame(in container: UICoordinateSpace) -> CGRect { container.bounds }
        func zoomFlightChrome() -> UIView? { nil }
        func setZoomContentHidden(_ hidden: Bool) {}
        func zoomTransitionDidEnd() {}
        var isReadyForInteractiveDismissal: Bool { true }
        func setContentScrollEnabled(_ enabled: Bool) {}
    }
}
