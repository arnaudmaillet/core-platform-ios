import Testing
import UIKit
@testable import CoreNavigation

/// The side drawer container's state machine: opening and closing, the
/// tracking path the gestures drive, which gestures are live when, and the
/// appearance callbacks the drawer child is promised.
///
/// Settles run unanimated (`animated: false`), so each state is reached in the
/// same turn and read straight back; the spring itself is UIKit's.
///
/// ⚠️ Each test hosts its OWN window and takes it down before returning — a
/// visible window released with a per-test suite instance crashes the next CA
/// flush (`visible-window-suite-release-crash`).
@Suite(.serialized)
@MainActor
struct SideDrawerContainerTests {
    /// Counts the appearance callbacks a child receives.
    private final class AppearanceProbe: UIViewController {
        var willAppear = 0, didAppear = 0, willDisappear = 0, didDisappear = 0
        override func viewWillAppear(_ animated: Bool) { super.viewWillAppear(animated); willAppear += 1 }
        override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); didAppear += 1 }
        override func viewWillDisappear(_ animated: Bool) { super.viewWillDisappear(animated); willDisappear += 1 }
        override func viewDidDisappear(_ animated: Bool) { super.viewDidDisappear(animated); didDisappear += 1 }
    }

    private func hosting(
        _ body: (SideDrawerContainerViewController, AppearanceProbe, AppearanceProbe) throws -> Void
    ) rethrows {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let main = AppearanceProbe()
        let drawer = AppearanceProbe()
        let container = SideDrawerContainerViewController(main: main, drawer: drawer)
        window.rootViewController = container
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        defer {
            window.rootViewController = nil
            window.isHidden = true
            window.layoutIfNeeded()
        }
        try body(container, main, drawer)
    }

    @Test func startsClosedWithTheMainScreenCoveringEverything() {
        hosting { container, main, drawer in
            #expect(container.phase == .closed)
            #expect(container.progress == 0)
            #expect(container.mainScreenOffset == 0)
            #expect(!container.drawerIsRevealed)
            #expect(!container.mainScreenIsAccessibilityHidden)
            // The drawer's view is not even loaded until it is first revealed.
            #expect(!drawer.isViewLoaded)
            // The main screen's appearance is forwarded by hand.
            #expect(main.willAppear == 1)
        }
    }

    @Test func openSlidesTheMainScreenByTheDrawerWidth() {
        hosting { container, _, drawer in
            container.open(animated: false)
            #expect(container.phase == .open)
            #expect(container.isOpen)
            #expect(container.progress == 1)
            #expect(container.mainScreenOffset == container.drawerWidth)
            #expect(container.drawerWidth == 338)
            #expect(container.drawerIsRevealed)
            // VoiceOver reads the drawer, not the covered screen.
            #expect(container.mainScreenIsAccessibilityHidden)
            #expect(drawer.willAppear == 1)
            #expect(drawer.didAppear == 1)
        }
    }

    @Test func closeRestoresTheMainScreenAndRunsItsCompletion() {
        hosting { container, _, drawer in
            container.open(animated: false)
            var completed = 0
            container.close(animated: false) { completed += 1 }
            #expect(container.phase == .closed)
            #expect(container.mainScreenOffset == 0)
            #expect(!container.drawerIsRevealed)
            #expect(!container.mainScreenIsAccessibilityHidden)
            #expect(completed == 1)
            #expect(drawer.willDisappear == 1)
            #expect(drawer.didDisappear == 1)
            // Closing a closed drawer still answers.
            container.close(animated: false) { completed += 1 }
            #expect(completed == 2)
        }
    }

    /// The share of the main screen still showing (#1914), told as the drawer
    /// moves: a drag frame by frame, and the landing.
    @Test func theMainScreensShareIsToldAsTheDrawerMoves() {
        hosting { container, _, _ in
            var told: [CGFloat] = []
            container.onMainShareChange = { told.append($0) }
            let width = container.drawerWidth
            let screen = container.view.bounds.width
            container.beginTracking()
            container.updateTracking(translation: width * 0.3)
            let peek = SideDrawerContainerViewController.mainShare(slide: width * 0.3, width: screen)
            #expect(abs((told.last ?? 1) - peek) < 0.001, "a drag frame was not told")
            container.endTracking(velocity: 0, animated: false)
            #expect(told.last == 1, "closed, the main screen is not whole again")
            container.open(animated: false)
            let open = SideDrawerContainerViewController.mainShare(slide: width, width: screen)
            #expect(abs((told.last ?? 1) - open) < 0.001)
            #expect(open < 0.5, "an open drawer leaves the main screen more than half")
        }
    }

    @Test func theMainShareIsWhatTheSlideLeaves() {
        #expect(SideDrawerContainerViewController.mainShare(slide: 0, width: 400) == 1)
        #expect(SideDrawerContainerViewController.mainShare(slide: 200, width: 400) == 0.5)
        #expect(SideDrawerContainerViewController.mainShare(slide: 500, width: 400) == 0)
        #expect(SideDrawerContainerViewController.mainShare(slide: 100, width: 0) == 1)
    }

    @Test func aDragFollowsTheFingerAndAShortReleaseFallsBack() {
        hosting { container, _, drawer in
            let width = container.drawerWidth
            container.beginTracking()
            #expect(container.phase == .tracking)
            // A peek starts the drawer's appearance but does not finish it.
            #expect(drawer.willAppear == 1)
            #expect(drawer.didAppear == 0)

            container.updateTracking(translation: width * 0.3)
            #expect(abs(container.progress - 0.3) < 0.0001)
            #expect(abs(container.mainScreenOffset - width * 0.3) < 0.01)

            container.endTracking(velocity: 0, animated: false)
            #expect(container.phase == .closed)
            // A peek that never settled open never "appeared".
            #expect(drawer.didAppear == 0)
            #expect(drawer.didDisappear == 1)
        }
    }

    @Test func aFlickOpensFromAShortDragAndClosesFromALongOne() {
        hosting { container, _, _ in
            let width = container.drawerWidth
            container.beginTracking()
            container.updateTracking(translation: width * 0.2)
            container.endTracking(velocity: 900, animated: false)
            #expect(container.phase == .open)

            container.beginTracking()
            container.updateTracking(translation: -width * 0.2)
            #expect(abs(container.progress - 0.8) < 0.0001)
            container.endTracking(velocity: -900, animated: false)
            #expect(container.phase == .closed)
        }
    }

    @Test func draggingPastOpenRubberBandsAndSettlesBackToOpen() {
        hosting { container, _, _ in
            container.open(animated: false)
            let width = container.drawerWidth
            container.beginTracking()
            container.updateTracking(translation: 300)
            #expect(container.progress > 1)
            #expect(container.progress < 1 + SideDrawerMotion.overshootLimit)
            #expect(container.mainScreenOffset > width)
            container.endTracking(velocity: 0, animated: false)
            #expect(container.phase == .open)
            #expect(container.mainScreenOffset == width)
        }
    }

    // MARK: - Blur (#561)

    /// The main screen blurs with its slide: none at rest, half at half, full
    /// open — and it shrinks back with the finger.
    @Test func theMainScreenBlursWithItsSlide() {
        hosting { container, _, _ in
            let width = container.drawerWidth
            #expect(container.mainScreenBlurStrength == 0, "none at rest")
            container.beginTracking()
            container.updateTracking(translation: width * 0.5)
            let half = SideDrawerContainerViewController.blurStrength(forProgress: 0.5)
            #expect(abs(container.mainScreenBlurStrength - half) < 0.0001)
            container.updateTracking(translation: width)
            #expect(abs(container.mainScreenBlurStrength - SideDrawerContainerViewController.blurStrength(forProgress: 1)) < 0.0001)
            container.updateTracking(translation: width * 0.2)
            #expect(abs(container.mainScreenBlurStrength - SideDrawerContainerViewController.blurStrength(forProgress: 0.2)) < 0.0001,
                    "dragged back, it shrinks")
            container.endTracking(velocity: 0, animated: false)
            #expect(container.mainScreenBlurStrength == 0, "closed: none")
        }
    }

    /// ⚠️ A LAYOUT PASS DURING A SETTLE LEAVES THE BLUR ALONE (#1570, the
    /// owner's recording): a close sets `progress` to 0 before its spring, and
    /// a layout pass mid-close used to drop the blur to none for a frame.
    @Test func aLayoutPassDuringACloseKeepsTheBlur() {
        hosting { container, _, _ in
            container.open(animated: false)
            #expect(container.mainScreenBlurStrength == 1)
            container.close(animated: true)
            container.view.setNeedsLayout()
            container.view.layoutIfNeeded()
            #expect(container.mainScreenBlurStrength > 0.5, "the blur dropped out mid-close")
        }
    }

    /// The lightest native material (#1570).
    @Test func theBlurIsTheLightestMaterial() {
        #expect(SideDrawerContainerViewController.blurStyle == .systemUltraThinMaterial)
    }

    /// The strength is the reveal, clamped: full past open (the rubber band),
    /// none at all with Reduce Transparency.
    @Test func theBlurStaysFullPastOpenAndOffWithReduceTransparency() {
        #expect(SideDrawerContainerViewController.blurStrength(forProgress: 0, reducesTransparency: false) == 0)
        #expect(SideDrawerContainerViewController.blurStrength(forProgress: 0.5, reducesTransparency: false) == 0.5)
        #expect(SideDrawerContainerViewController.blurStrength(forProgress: 1, reducesTransparency: false) == 1)
        #expect(SideDrawerContainerViewController.blurStrength(forProgress: 1.08, reducesTransparency: false) == 1)
        #expect(SideDrawerContainerViewController.blurStrength(forProgress: 0.7, reducesTransparency: true) == 0)
        hosting { container, _, _ in
            container.open(animated: false)
            container.beginTracking()
            container.updateTracking(translation: 300) // the rubber band
            #expect(container.progress > 1)
            #expect(container.mainScreenBlurStrength == SideDrawerContainerViewController.blurStrength(forProgress: 1))
            container.endTracking(velocity: 0, animated: false)
        }
    }

    /// Rapid opens and closes, animated, interrupting each other: the blur
    /// lands where the drawer does and nothing throws on the way.
    @Test func rapidOpenAndCloseLandsTheBlurWithTheDrawer() async throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let container = SideDrawerContainerViewController(main: UIViewController(), drawer: UIViewController())
        window.rootViewController = container
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        defer {
            window.rootViewController = nil
            window.isHidden = true
            window.layoutIfNeeded()
        }
        for _ in 0..<5 {
            container.open()
            try await Task.sleep(for: .milliseconds(60))
            container.close()
            try await Task.sleep(for: .milliseconds(60))
        }
        container.open()
        for _ in 0..<60 where container.phase != .open { try await Task.sleep(for: .milliseconds(25)) }
        #expect(container.phase == .open)
        #expect(container.mainScreenBlurStrength == SideDrawerContainerViewController.blurStrength(forProgress: 1),
                "landed with the spring, no pop")
    }

    @Test func aCancelledDragReturnsWhereItBegan() {
        hosting { container, _, _ in
            container.open(animated: false)
            container.beginTracking()
            container.updateTracking(translation: -container.drawerWidth * 0.7)
            container.cancelTracking(animated: false)
            #expect(container.phase == .open)
        }
    }

    /// The close gestures are live only while the drawer is open; no swipe
    /// opens it (#2842, the owner's decision 11): only the host does.
    @Test func theCloseGesturesAreGatedByPhaseAndNoSwipeOpens() {
        hosting { container, _, _ in
            #expect(!container.closeGesturesAreArmed)
            #expect(!container.gestureRecognizerShouldBegin(container.closePan))
            let pans = container.view.gestureRecognizers?.filter { $0 is UIPanGestureRecognizer } ?? []
            #expect(pans.count == 1 && pans.first === container.closePan, "the drag back alone: no edge pan")
            container.open(animated: false)
            #expect(container.closeGesturesAreArmed)
            container.close(animated: false)
            #expect(!container.isOpen, "only the host opens and closes it without a finger")
        }
    }

    /// Drags in the drawer wait for the drag back; the main screen's do not,
    /// and taps and presses are never made to wait.
    @Test func drawerDragsWaitForTheDragBack() {
        hosting { container, main, drawer in
            container.open(animated: false)
            let mainPager = UIPanGestureRecognizer()
            main.view.addGestureRecognizer(mainPager)
            let drawerScroll = UIPanGestureRecognizer()
            drawer.view.addGestureRecognizer(drawerScroll)
            let press = UILongPressGestureRecognizer()
            drawer.view.addGestureRecognizer(press)
            #expect(container.gestureRecognizer(container.closePan, shouldBeRequiredToFailBy: drawerScroll))
            #expect(!container.gestureRecognizer(container.closePan, shouldBeRequiredToFailBy: mainPager))
            #expect(!container.gestureRecognizer(container.closePan, shouldBeRequiredToFailBy: press))
        }
    }

    /// The drag back's begin decision is the resolver's, as the drawer
    /// container: ← and → close from the sliver and the drawer, a vertical
    /// drag is the list's.
    @Test func theDragBackClosesSidewaysOnly() {
        hosting { container, _, _ in
            container.open(animated: false)
            let inDrawer = CGPoint(x: 100, y: 400)
            let onSliver = CGPoint(x: container.drawerWidth + 20, y: 400)
            let close = SwipeResolution.Winner.action(.close)
            for origin in [inDrawer, onSliver] {
                #expect(container.closeResolution(origin: origin, velocity: CGPoint(x: -600, y: 40))?.winner == close)
                #expect(container.closeResolution(origin: origin, velocity: CGPoint(x: 600, y: -40))?.winner == close,
                        "the rightward overshoot is the drag back's own band past open")
                #expect(container.closeResolution(origin: origin, velocity: CGPoint(x: 40, y: 600))?.winner != close)
            }
            let fromStrip = container.closeResolution(origin: CGPoint(x: 10, y: 400), velocity: CGPoint(x: 600, y: 0))
            #expect(fromStrip?.winner == close, "→ from the leading strip: the drawer's, as before")
            let still: SwipeResolution? = container.closeResolution(origin: inDrawer, velocity: .zero)
            #expect(still == nil, "no direction yet")
        }
    }

    /// The containers in the drawer: ← and → close it; once a screen is
    /// pushed on its own stack (decision 3), → is that stack's back.
    @Test func aScreenPushedInTheDrawerTakesTheRightwardDragForBack() {
        typealias Container = SideDrawerContainerViewController
        #expect(Container.closeContext(slot: .rightward, showsPushedScreen: false) == SwipeContext(place: .drawer))
        #expect(Container.closeContext(slot: .fromLeadingEdge, showsPushedScreen: true)
            == SwipeContext(place: .pushed, back: .available(.native)))
        #expect(Container.closeContext(slot: .leftward, showsPushedScreen: true) == SwipeContext(place: .drawer),
                "← still closes the drawer")
        let pushedRight = SwipeResolver.resolve(
            .rightward, content: .none, screen: SwipeTable(),
            context: Container.closeContext(slot: .rightward, showsPushedScreen: true)
        )
        #expect(pushedRight.winner == .action(.back), "the drag back steps aside for UIKit's pop")
    }

    /// A drawer screen claiming a row's swipe (#2730), as content that owns
    /// its drag: the drag back leaves the touches it claims, and keeps every
    /// other one.
    @Test func aDrawerScreenClaimingADragKeepsItFromTheDragBack() {
        final class Claimer: UIViewController, SwipeContentClaiming {
            var claimed: CGRect = .zero
            func claimsSwipe(_ slot: SwipeSlot, at point: CGPoint, in space: UIView) -> Bool {
                slot.isHorizontal && claimed.contains(space.convert(point, to: view))
            }
        }
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let claimer = Claimer()
        claimer.claimed = CGRect(x: 0, y: 100, width: 300, height: 60)
        let container = SideDrawerContainerViewController(
            main: UIViewController(), drawer: UINavigationController(rootViewController: claimer)
        )
        window.rootViewController = container
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        defer {
            window.rootViewController = nil
            window.isHidden = true
        }
        container.open(animated: false)
        window.layoutIfNeeded()
        let onRow = claimer.view.convert(CGPoint(x: 150, y: 130), to: container.view)
        let offRow = claimer.view.convert(CGPoint(x: 150, y: 400), to: container.view)
        #expect(container.closePanLeavesDrag(at: onRow))
        #expect(!container.closePanLeavesDrag(at: offRow))
        #expect(container.closeResolution(origin: onRow, velocity: CGPoint(x: -600, y: 0))?.winner == .content)
        #expect(container.closeResolution(origin: offRow, velocity: CGPoint(x: -600, y: 0))?.winner == .action(.close))
    }

    /// #2821: the bell is the notifications drawer's only way in — the host
    /// opens it, and its closing gestures still work.
    @Test func onlyTheHostOpensIt() {
        hosting { container, _, _ in
            #expect(!container.isOpen)
            container.open(animated: false)
            #expect(container.isOpen, "the bell's open was refused")
            container.close(animated: false)
            #expect(!container.isOpen)
        }
    }

    @Test func openIsIdempotentAndTheStatusBarFollowsTheDrawer() {
        hosting { container, main, drawer in
            #expect(container.childForStatusBarStyle === main)
            container.open(animated: false)
            container.open(animated: false)
            #expect(drawer.didAppear == 1)
            #expect(container.childForStatusBarStyle === drawer)
            container.close(animated: false)
            #expect(container.childForStatusBarStyle === main)
        }
    }

    // MARK: - The screen contract (#3042's audit)

    /// ⚠️ THE SCREEN LEFT TAKES NO TOUCH WHILE THE DRAWER COMES IN (#3042):
    /// from the first frame of an animated open, a touch over the main
    /// screen stops at the dim, and a gesture the main screen was tracking
    /// is cancelled.
    @Test func anOpeningDrawerHoldsTheMainScreen() {
        hosting { container, main, _ in
            let pan = CountingPan()
            let list = UIView(frame: main.view.bounds)
            list.addGestureRecognizer(pan)
            main.view.addSubview(list)
            let window = container.view.window
            let point = CGPoint(x: container.view.bounds.maxX - 20, y: container.view.bounds.midY)

            container.open()

            let hit = window?.hitTest(point, with: nil)
            #expect(hit.map { !$0.isDescendant(of: main.view) } ?? false,
                    "a touch reached the main screen as the drawer came in")
            #expect(pan.cycles > 0, "the main screen's gesture in flight was not cancelled")
            #expect(pan.isEnabled, "the main screen's recogniser stayed off")
            container.close(animated: false)
        }
    }

    /// A pan that counts the times it was turned off: a cancellation.
    private final class CountingPan: UIPanGestureRecognizer {
        private(set) var cycles = 0
        override var isEnabled: Bool {
            didSet { if !isEnabled { cycles += 1 } }
        }
    }
}
