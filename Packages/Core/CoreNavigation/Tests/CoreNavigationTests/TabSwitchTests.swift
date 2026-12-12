import DesignSystem
import TestSupport
import Testing
import UIKit
@testable import CoreNavigation

/// Swiping between the main tabs (#2821): the neighbours from the tab order,
/// the motion's numbers, an edge strip's start, the pull's forwarding on the
/// swipe contract (#2842), and the transition's stage.
///
/// ⚠️ Each UIKit test hosts its OWN window and takes it down before
/// returning (`visible-window-suite-release-crash`).
@Suite(.serialized)
@MainActor
struct TabSwitchTests {
    // MARK: - Neighbours

    private enum Place: Equatable { case home, messages, profile, settings }

    private static let member: [Place] = [.home, .messages, .profile]
    private static let guest: [Place] = [.home, .settings]

    private static func neighbour(_ tab: Place, _ end: PagerEnd, _ order: [Place]) -> Place? {
        TabNeighbours.neighbour(of: tab, end: end, order: order) { $0 != .settings }
    }

    @Test func aMembersNeighboursComeFromTheBarsOrder() {
        #expect(Self.neighbour(.home, .leading, Self.member) == nil, "nothing before the first tab")
        #expect(Self.neighbour(.home, .trailing, Self.member) == .messages)
        #expect(Self.neighbour(.messages, .leading, Self.member) == .home)
        #expect(Self.neighbour(.messages, .trailing, Self.member) == .profile)
        #expect(Self.neighbour(.profile, .leading, Self.member) == .messages)
        #expect(Self.neighbour(.profile, .trailing, Self.member) == nil, "nothing after the last tab")
    }

    @Test func aTabThatTakesNoPartIsNoNeighbour() {
        #expect(Self.neighbour(.home, .trailing, Self.guest) == nil, "reached by the tab bar only")
        #expect(Self.neighbour(.home, .leading, Self.guest) == nil)
    }

    /// The shell's answer (`SwipeContext.TabSwitchAnswer`): the steps a tab
    /// stands at. A guest's Settings takes part since 0018 Q5.
    @Test func theStepsATabStandsAtComeFromTheBarsOrder() {
        let all: (Place) -> Bool = { _ in true }
        #expect(TabNeighbours.steps(of: Place.home, order: Self.member, participates: all) == [.next])
        #expect(TabNeighbours.steps(of: Place.messages, order: Self.member, participates: all) == [.previous, .next])
        #expect(TabNeighbours.steps(of: Place.profile, order: Self.member, participates: all) == [.previous],
                "nothing after the last tab (Q4: the content's own band)")
        #expect(TabNeighbours.steps(of: Place.home, order: Self.guest, participates: all) == [.next],
                "a guest's map reaches Settings (Q5)")
        #expect(TabNeighbours.steps(of: Place.settings, order: Self.guest, participates: all) == [.previous],
                "and Settings the map")
    }

    @Test func reorderingTheTabsMovesTheNeighboursWithNoScreenTouched() {
        let order: [Place] = [.messages, .home, .profile]
        #expect(Self.neighbour(.home, .leading, order) == .messages)
        #expect(Self.neighbour(.home, .trailing, order) == .profile)
        #expect(Self.neighbour(.settings, .leading, order) == nil, "a tab the bar doesn't hold has none")
    }

    // MARK: - Motion

    @Test func theScreensStandSideBySideAGapApart() {
        let width: CGFloat = 400
        #expect((6...8).contains(TabSwitchMotion.gap))
        let leading = TabSwitchMotion.origins(shift: 100, width: width, end: .leading)
        #expect(leading.current == 100)
        #expect(leading.neighbour == 100 - width - TabSwitchMotion.gap, "the previous tab comes in from the left")
        let trailing = TabSwitchMotion.origins(shift: 100, width: width, end: .trailing)
        #expect(trailing.current == -100)
        #expect(trailing.neighbour == width + TabSwitchMotion.gap - 100, "the next tab comes in from the right")
        let landed = TabSwitchMotion.origins(shift: TabSwitchMotion.travel(width: width), width: width, end: .trailing)
        #expect(landed.neighbour == 0, "landed, the neighbour fills the screen")
    }

    @Test func theScreenFollowsTheFingerOrRubberBandsAlone() {
        let width: CGFloat = 400
        #expect(TabSwitchMotion.shift(distance: 120, width: width, hasNeighbour: true) == 120)
        #expect(TabSwitchMotion.shift(distance: 2000, width: width, hasNeighbour: true) == TabSwitchMotion.travel(width: width))
        let band = TabSwitchMotion.shift(distance: 120, width: width, hasNeighbour: false)
        #expect(band > 0 && band < 120, "damped with nothing beside")
        #expect(TabSwitchMotion.shift(distance: 4000, width: width, hasNeighbour: false) < width)
        #expect(TabSwitchMotion.shift(distance: -30, width: width, hasNeighbour: true) == 0)
    }

    @Test func aReleaseCommitsOnDistanceOrVelocity() {
        let width: CGFloat = 400
        let half = TabSwitchMotion.travel(width: width) / 2
        #expect(TabSwitchMotion.commits(distance: half + 1, width: width, velocity: 0, hasNeighbour: true))
        #expect(!TabSwitchMotion.commits(distance: half - 1, width: width, velocity: 0, hasNeighbour: true))
        #expect(TabSwitchMotion.commits(distance: 40, width: width, velocity: 900, hasNeighbour: true), "a flick")
        #expect(!TabSwitchMotion.commits(distance: 4, width: width, velocity: 900, hasNeighbour: true),
                "a twitch at the start is no switch")
        #expect(!TabSwitchMotion.commits(distance: 300, width: width, velocity: -900, hasNeighbour: true),
                "a flick back cancels")
        #expect(!TabSwitchMotion.commits(distance: 390, width: width, velocity: 900, hasNeighbour: false),
                "nothing to land on")
    }

    // MARK: - Edge strip

    @Test func anEdgeStripsFirstPointsDecide() {
        let start = TabSwitchEdgeStart(origin: CGPoint(x: 390, y: 400), end: .trailing)
        #expect(start.verdict(at: CGPoint(x: 386, y: 402)) == .undecided, "under 8 pt")
        #expect(start.verdict(at: CGPoint(x: 380, y: 404)) == .exit, "leftward from the right edge")
        #expect(start.verdict(at: CGPoint(x: 389, y: 388)) == .fail, "vertical: the edge zoom's")
        #expect(start.verdict(at: CGPoint(x: 400, y: 401)) == .fail, "rightward, off the edge")
        #expect(start.distance(at: CGPoint(x: 340, y: 410)) == 50)
        let leading = TabSwitchEdgeStart(origin: CGPoint(x: 4, y: 400), end: .leading)
        #expect(leading.verdict(at: CGPoint(x: 14, y: 400)) == .exit)
    }

    // MARK: - The pull, on the resolver (#2842)

    /// A root that declares its swipes, the way Messages and Profile do.
    private final class Root: UIViewController, SwipeDeclaring {
        var table = SwipeTable()
        func swipeTable(at origin: CGPoint) -> SwipeTable { table }
    }

    /// The map's adapter: a root that lists its exits (`TabSwitchParticipant`).
    private final class ExitsRoot: UIViewController, TabSwitchParticipant {
        var tabSwitchExits: Set<PagerEnd> = [.trailing]
    }

    private final class Shell: UIViewController, TabSwitching {
        var context = SwipeContext(place: .tabRoot, tabSwitch: .available(neighbours: [.previous, .next]))
        var asked: [PagerEnd] = []
        var target: Recorder?
        func tabSwitchContext(for root: UIViewController) -> SwipeContext { context }
        func tabSwitch(from root: UIViewController, end: PagerEnd) -> (any PagerEndPullTarget)? {
            asked.append(end)
            return target
        }
    }

    private final class Recorder: PagerEndPullTarget {
        var events: [String] = []
        func beginEndPull(_ end: PagerEnd) -> Bool { events.append("begin"); return true }
        func updateEndPull(_ end: PagerEnd, distance: CGFloat) { events.append("update \(Int(distance))") }
        func endEndPull(_ end: PagerEnd, velocity: CGFloat) { events.append("end") }
        func cancelEndPull(_ end: PagerEnd) { events.append("cancel") }
    }

    /// Hosts `root` under a shell in its own window, runs `body`, takes it down.
    private func hosting<R: UIViewController>(_ root: R, _ body: (Shell, R) -> Void) {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let shell = Shell()
        shell.addChild(root)
        shell.view.addSubview(root.view)
        root.didMove(toParent: shell)
        window.rootViewController = shell
        window.makeKeyAndVisible()
        defer {
            window.rootViewController = nil
            window.isHidden = true
        }
        body(shell, root)
    }

    @Test func thePullFindsTheShellAndForwardsToItsSwitch() {
        hosting(Root()) { shell, root in
            let recorder = Recorder()
            shell.target = recorder
            let pull = TabSwitchPull(root: root)
            #expect(pull.beginEndPull(.trailing))
            #expect(pull.isSwitching)
            pull.updateEndPull(.trailing, distance: 42)
            pull.endEndPull(.trailing, velocity: 0)
            #expect(recorder.events == ["begin", "update 42", "end"])
            #expect(!pull.isSwitching)
            shell.target = nil
            #expect(!pull.beginEndPull(.trailing), "the shell answers none: the pager rubber-bands")
        }
    }

    /// The resolver decides before the shell is asked for a switch: a block
    /// in the root's table, a switch the shell says is unavailable (the
    /// swipe off, something presented), no tab that way (Q4).
    @Test func thePullBeginsOnlyWhenTheResolverNamesTheSwitch() {
        hosting(Root()) { shell, root in
            shell.target = Recorder()
            let pull = TabSwitchPull(root: root)
            root.table = SwipeTable([.leftward: .block(reason: "search covers the pager")])
            #expect(!pull.beginEndPull(.trailing), "a block keeps it from the shell")
            #expect(pull.beginEndPull(.leading), "the other way is free")
            pull.cancelEndPull(.leading)
            root.table = SwipeTable()
            shell.context = SwipeContext(place: .tabRoot, tabSwitch: .unavailable)
            #expect(!pull.beginEndPull(.trailing), "-tab-swipe off, or something presented")
            shell.context = SwipeContext(place: .tabRoot, tabSwitch: .available(neighbours: [.previous]))
            #expect(!pull.beginEndPull(.trailing), "no tab after the last: the pager's own band (Q4)")
            #expect(shell.asked == [.leading], "the shell is asked only for the granted switch")
        }
    }

    /// From an edge strip, the edge slot is read first: the map's table has
    /// its exit there and the canvas's block inside.
    @Test func anEdgePullReadsTheEdgeSlot() {
        hosting(Root()) { shell, root in
            shell.target = Recorder()
            let pull = TabSwitchPull(root: root)
            root.table = SwipeTable([
                .fromTrailingEdge: .action(SwipeAction(.switchTab(.next), equivalent: .tabBar)),
                .leftward: .block(reason: "map canvas")
            ])
            #expect(!pull.beginEndPull(.trailing), "from the interior, the canvas's")
            #expect(pull.beginPull(.trailing, slot: .fromTrailingEdge, content: .none, origin: nil))
            pull.cancelEndPull(.trailing)
            #expect(!pull.beginPull(.trailing, slot: .fromTrailingEdge, content: .owns, origin: nil),
                    "content that owns its drag keeps even the edge")
        }
    }

    /// The map's adapter reads as the table its exits stand for: an end that
    /// is not an exit is blocked, the shell never asked.
    @Test func aParticipantsExitsReadAsATable() {
        #expect(SwipeTable.tabSwitchExits([.leading, .trailing]) == SwipeTable())
        let trailingOnly = SwipeTable.tabSwitchExits([.trailing])
        #expect(trailingOnly[.rightward] != .passThrough)
        #expect(trailingOnly[.fromLeadingEdge] != .passThrough)
        #expect(trailingOnly[.leftward] == .passThrough)
        hosting(ExitsRoot()) { shell, root in
            shell.target = Recorder()
            let pull = TabSwitchPull(root: root)
            #expect(!pull.beginEndPull(.leading), "not an exit of this root")
            #expect(pull.beginEndPull(.trailing))
            pull.cancelEndPull(.trailing)
            #expect(shell.asked == [.trailing])
            root.tabSwitchExits = []
            #expect(!TabSwitchRoots.participates(root), "no exit: no part")
        }
        #expect(TabSwitchRoots.participates(Root()), "a root that declares its swipes takes part")
        #expect(!TabSwitchRoots.participates(UIViewController()))
    }

    /// The one way a root joins (`makeTabSwitchPull`): with the swipe off
    /// (`-tab-swipe` not passed), nothing — the gesture stays as it was.
    @Test func withTheSwipeOffARootJoinsNothing() {
        #expect(Root().makeTabSwitchPull() == nil)
        let root = Root()
        root.loadViewIfNeeded()
        #expect(root.installTabSwitchSurface(holding: []).isEmpty, "no surface either")
    }

    @Test func aRootOffScreenNeverPulls() {
        let root = Root()
        root.loadViewIfNeeded()
        #expect(!TabSwitchPull(root: root).beginEndPull(.leading))
    }

    /// A root with no pager joins from its whole surface (a guest's
    /// Settings, Q5): one recogniser per end, the lists waiting on them, and
    /// only while the screen is its stack's root.
    @Test func aSurfaceJoinsOnlyAtItsStacksRoot() {
        let root = Root()
        let list = UIScrollView()
        root.loadViewIfNeeded()
        root.view.addSubview(list)
        let stack = UINavigationController(rootViewController: root)
        let recognizers = root.installTabSwitchSurface(holding: [list], pull: TabSwitchPull(root: root))
        #expect(recognizers.map(\.end) == [.leading, .trailing])
        #expect(recognizers.allSatisfy { $0.view === root.view })
        #expect(recognizers.allSatisfy { $0.inStrip(CGPoint(x: 200, y: 400)) }, "anywhere on the root")
        stack.pushViewController(UIViewController(), animated: false)
        #expect(recognizers.allSatisfy { !$0.inStrip(CGPoint(x: 200, y: 400)) }, "covered: the stack's back")
        let pushed = Root()
        pushed.loadViewIfNeeded()
        stack.pushViewController(pushed, animated: false)
        let pushedRecognizers = pushed.installTabSwitchSurface(holding: [], pull: TabSwitchPull(root: pushed))
        #expect(pushedRecognizers.allSatisfy { !$0.inStrip(CGPoint(x: 200, y: 400)) },
                "pushed (a member's Settings): never, UIKit's back swipe untouched")
    }

    // MARK: - The transition

    @MainActor
    private struct Stage {
        let window: UIWindow
        let host: UIView
        let tabBar: UIView
        let current: UIView
        let neighbour: UIViewController

        // An optional, not a `UIViewController()` default: Xcode 26 rejects a
        // main-actor default value here.
        init(neighbour: UIViewController? = nil) {
            window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
            let controller = UIViewController()
            window.rootViewController = controller
            window.makeKeyAndVisible()
            host = controller.view
            current = UIView(frame: host.bounds)
            current.backgroundColor = .white
            host.addSubview(current)
            tabBar = UIView(frame: CGRect(x: 0, y: 790, width: 402, height: 84))
            host.addSubview(tabBar)
            let neighbour = neighbour ?? UIViewController()
            self.neighbour = neighbour
            neighbour.loadViewIfNeeded()
            window.layoutIfNeeded()
        }

        func close() {
            window.rootViewController = nil
            window.subviews.forEach { $0.removeFromSuperview() }
            window.isHidden = true
        }
    }

    @Test func theStageIsBlackUnderTheTabBarAndLendsTheNeighbour() {
        let stage = Stage()
        defer { stage.close() }
        let transition = TabSwitchTransition(
            host: stage.host, tabBar: stage.tabBar, current: stage.current, neighbour: stage.neighbour,
            reducesMotion: { true }, commit: {}, finish: {}
        )
        #expect(transition.beginEndPull(.trailing))
        let ground = stage.host.subviews.first { $0 !== stage.current && $0 !== stage.tabBar }
        #expect(ground?.backgroundColor == .black, "pure black, in both modes")
        #expect(stage.host.subviews.last === stage.tabBar, "the tab bar stays above, untouched")
        let frame = stage.neighbour.view.superview
        #expect(frame?.superview === ground, "the neighbour's live view, lent, in its frame")
        #expect(!stage.neighbour.view.layer.masksToBounds, "never clipped: the native glass inside would draw black")
        #expect(frame?.layer.masksToBounds == false, "nor its frame")
        transition.updateEndPull(.trailing, distance: 100)
        #expect(frame?.frame.minX == 402 + TabSwitchMotion.gap - 100, "the frame moves")
        #expect(stage.neighbour.view.frame.minX == 0, "the screen keeps its own place in it: its concentric corners hold")
        #expect(!transition.beginEndPull(.trailing), "one switch at a time")
    }

    @Test func aCancelHandsTheNeighbourBackAndSelectsNothing() async throws {
        let stage = Stage()
        defer { stage.close() }
        var committed = false, finished = false
        let transition = TabSwitchTransition(
            host: stage.host, tabBar: stage.tabBar, current: stage.current, neighbour: stage.neighbour,
            reducesMotion: { true }, commit: { committed = true }, finish: { finished = true }
        )
        #expect(transition.beginEndPull(.leading))
        transition.updateEndPull(.leading, distance: 80)
        transition.endEndPull(.leading, velocity: 0)
        // On the settle's completion, never a fixed time (a slow runner).
        #expect(await settle { finished })
        #expect(!committed)
        #expect(stage.neighbour.view.superview == nil, "back where it was")
        #expect(stage.neighbour.view.layer.cornerRadius == 0)
        #expect(stage.host.subviews.count == 2, "the stage is gone")
    }

    /// The owner's device check (2026-12-10): the bar's selection moves at
    /// the release that commits, not once the screens have settled.
    @Test func aFlickSelectsTheNeighboursTabAtTheRelease() async throws {
        let stage = Stage()
        defer { stage.close() }
        var commits = 0, finished = false
        let transition = TabSwitchTransition(
            host: stage.host, tabBar: stage.tabBar, current: stage.current, neighbour: stage.neighbour,
            reducesMotion: { true }, commit: { commits += 1 }, finish: { finished = true }
        )
        #expect(transition.beginEndPull(.trailing))
        transition.updateEndPull(.trailing, distance: 60)
        transition.endEndPull(.trailing, velocity: 1200)
        #expect(commits == 1, "selected at the release")
        #expect(!finished, "while the screens still settle")
        #expect(stage.neighbour.view.superview == nil, "handed back to its tab before the selection")
        #expect(stage.host.subviews.count == 3, "the stage settles on stills")
        #expect(await settle { finished })
        #expect(commits == 1, "selected once")
        #expect(stage.host.subviews.count == 2)
    }

    // MARK: - The status bands (#2827)

    /// A neighbour stating how strong the status band is over it.
    private final class Declaring: UIViewController, StatusBandDeclaring {
        var statusBandStrength: CGFloat { 0.4 }
    }

    /// The bands on the stage, besides the window's.
    private static func stageBands(in view: UIView) -> [StatusBarBlurView] {
        view.subviews.flatMap { sub in (sub as? StatusBarBlurView).map { [$0] } ?? stageBands(in: sub) }
    }

    /// Each moving screen carries a band of its own — the current one at the
    /// window band's strength, the neighbour at its own — and the window's,
    /// which would stay still over the seam, waits faded out.
    @Test func eachScreenOnTheStageCarriesItsOwnBand() {
        let stage = Stage(neighbour: Declaring())
        defer { stage.close() }
        let band = StatusBarBlurView.install(in: stage.window)
        band.strength = 0.7
        let transition = transition(stage)
        #expect(transition.beginEndPull(.trailing))
        let bands = Self.stageBands(in: stage.host)
        #expect(bands.count == 2, "one per screen")
        let strengths: [CGFloat] = bands.map(\.strength).sorted()
        #expect(strengths == [0.4, 0.7], "the neighbour's own, the current one's from the window's")
        #expect(band.alpha == 0, "the window's waits")
        #expect(band.strength == 0.7, "its strength untouched")
        let frame = stage.neighbour.view.superview
        #expect(bands.contains { $0.superview === frame }, "the neighbour's moves with its frame")
    }

    @Test func aCancelledSwipeGivesTheWindowItsBandBack() async throws {
        let stage = Stage()
        defer { stage.close() }
        let band = StatusBarBlurView.install(in: stage.window)
        var finished = false
        let transition = TabSwitchTransition(
            host: stage.host, tabBar: stage.tabBar, current: stage.current, neighbour: stage.neighbour,
            reducesMotion: { true }, commit: {}, finish: { finished = true }
        )
        #expect(transition.beginEndPull(.leading))
        #expect(band.alpha == 0)
        transition.updateEndPull(.leading, distance: 80)
        transition.endEndPull(.leading, velocity: 0)
        #expect(await settle { finished })
        #expect(band.alpha == 1)
        #expect(Self.stageBands(in: stage.host).isEmpty, "gone with the stage")
    }

    @Test func aLandedSwipeGivesTheWindowItsBandBack() async throws {
        let stage = Stage()
        defer { stage.close() }
        let band = StatusBarBlurView.install(in: stage.window)
        var finished = false
        let transition = TabSwitchTransition(
            host: stage.host, tabBar: stage.tabBar, current: stage.current, neighbour: stage.neighbour,
            reducesMotion: { true }, commit: {}, finish: { finished = true }
        )
        #expect(transition.beginEndPull(.trailing))
        transition.updateEndPull(.trailing, distance: 60)
        transition.endEndPull(.trailing, velocity: 1200)
        #expect(band.alpha == 0, "still settling")
        #expect(await settle { finished })
        #expect(band.alpha == 1)
        #expect(Self.stageBands(in: stage.host).isEmpty)
    }

    /// No band in the window (a test host, the launch): the stage still
    /// carries the screens' own, at full strength.
    @Test func withNoWindowBandTheStageStillCarriesBands() {
        let stage = Stage()
        defer { stage.close() }
        let transition = transition(stage)
        #expect(transition.beginEndPull(.trailing))
        let strengths: [CGFloat] = Self.stageBands(in: stage.host).map(\.strength)
        #expect(strengths == [1, 1])
    }

    // MARK: - The haptic (#2830)

    /// The roles played while `body` runs, on this test's own recorder and
    /// clock (never a global: suites run side by side).
    private func haptics(_ body: (_ tick: () -> Void) -> Void) -> [Haptic] {
        var now: TimeInterval = 100
        let recorder = HapticRecorder()
        recorder.clock = { now }
        Haptics.$recorder.withValue(recorder) { body { now += 0.2 } }
        return recorder.played
    }

    private func transition(_ stage: Stage, neighbour: Bool = true) -> TabSwitchTransition {
        TabSwitchTransition(
            host: stage.host, tabBar: stage.tabBar, current: stage.current,
            neighbour: neighbour ? stage.neighbour : nil, reducesMotion: { true }, commit: {}, finish: {}
        )
    }

    /// The landing point is half the way: 0.5 × (402 + the gap).
    private static let past: CGFloat = 0.5 * TabSwitchMotion.travel(width: 402) + 10
    private static let short: CGFloat = 0.5 * TabSwitchMotion.travel(width: 402) - 40

    /// One `step` the instant the pull crosses the landing point, finger
    /// down; none holding past it, none falling back under it, one more
    /// crossing it again; none at a release that lands after a crossing.
    @Test func theSwipePlaysAStepOncePerCrossingOfTheLandingPoint() {
        let stage = Stage()
        defer { stage.close() }
        let played = haptics { tick in
            let transition = transition(stage)
            #expect(transition.beginEndPull(.trailing))
            transition.updateEndPull(.trailing, distance: 60)
            #expect(Haptics.recorder?.played.isEmpty == true, "nothing short of the point")
            transition.updateEndPull(.trailing, distance: Self.past)
            tick()
            transition.updateEndPull(.trailing, distance: Self.past + 40)
            transition.updateEndPull(.trailing, distance: Self.short)
            tick()
            transition.updateEndPull(.trailing, distance: Self.past)
            tick()
            transition.endEndPull(.trailing, velocity: 0)
        }
        #expect(played == [.step, .step], "one per crossing, none at the landing release")
    }

    /// A release that cancels — under the point, or a backward flick after a
    /// crossing — plays nothing more.
    @Test func aCancelPlaysNothing() {
        let under = Stage()
        defer { under.close() }
        let quiet = haptics { _ in
            let transition = transition(under)
            #expect(transition.beginEndPull(.leading))
            transition.updateEndPull(.leading, distance: Self.short)
            transition.endEndPull(.leading, velocity: 0)
        }
        #expect(quiet.isEmpty)
        let back = Stage()
        defer { back.close() }
        let crossed = haptics { tick in
            let transition = transition(back)
            #expect(transition.beginEndPull(.leading))
            transition.updateEndPull(.leading, distance: Self.past)
            tick()
            transition.endEndPull(.leading, velocity: -900)
        }
        #expect(crossed == [.step], "the crossing's, nothing for the cancel")
    }

    /// A flick that commits short of the point plays once, at its release.
    @Test func aFlickThatCommitsShortOfThePointPlaysOnceAtTheRelease() {
        let stage = Stage()
        defer { stage.close() }
        let played = haptics { _ in
            let transition = transition(stage)
            #expect(transition.beginEndPull(.trailing))
            transition.updateEndPull(.trailing, distance: 60)
            transition.endEndPull(.trailing, velocity: 1200)
        }
        #expect(played == [.step])
    }

    /// No neighbour that way: the rubber band alone, silent.
    @Test func aPullWithNoNeighbourIsSilent() {
        let stage = Stage()
        defer { stage.close() }
        let played = haptics { _ in
            let transition = transition(stage, neighbour: false)
            #expect(transition.beginEndPull(.leading))
            transition.updateEndPull(.leading, distance: Self.past + 200)
            transition.endEndPull(.leading, velocity: 1200)
        }
        #expect(played.isEmpty)
    }

    /// Counts the appearance callbacks the incoming tab receives.
    private final class AppearanceProbe: UIViewController {
        var log: [String] = []
        override func viewWillAppear(_ animated: Bool) { super.viewWillAppear(animated); log.append("willAppear") }
        override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); log.append("didAppear") }
        override func viewWillDisappear(_ animated: Bool) { super.viewWillDisappear(animated); log.append("willDisappear") }
        override func viewDidDisappear(_ animated: Bool) { super.viewDidDisappear(animated); log.append("didDisappear") }
    }

    /// A real tab bar controller, as the shell's: the probe is its second,
    /// unselected tab.
    @MainActor
    private struct Tabs {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let bar = UITabBarController()
        let probe = AppearanceProbe()

        init() {
            bar.viewControllers = [UIViewController(), probe]
            bar.selectedIndex = 0
            window.rootViewController = bar
            window.makeKeyAndVisible()
            window.layoutIfNeeded()
            probe.loadViewIfNeeded()
            probe.log = []
        }

        func transition(commit: @escaping () -> Void) -> TabSwitchTransition {
            TabSwitchTransition(
                host: bar.view, tabBar: bar.tabBar, current: bar.selectedViewController?.view ?? bar.view,
                neighbour: probe, reducesMotion: { true }, commit: commit, finish: {}
            )
        }

        func close() {
            window.rootViewController = nil
            window.isHidden = true
        }
    }

    /// The owner's device check (2026-12-10): the incoming tab APPEARS as it
    /// comes in — its navigation bar shows what a return shows (the inbox's
    /// search field) — and a cancel makes it disappear again, in balance.
    @Test func theIncomingTabAppearsAndACancelMakesItDisappear() async throws {
        let tabs = Tabs()
        defer { tabs.close() }
        let transition = tabs.transition(commit: {})
        #expect(transition.beginEndPull(.trailing))
        #expect(tabs.probe.log == ["willAppear", "didAppear"], "it appears as it comes in: \(tabs.probe.log)")
        transition.cancelEndPull(.trailing)
        #expect(await settle { tabs.probe.log.count >= 4 })
        #expect(tabs.probe.log == ["willAppear", "didAppear", "willDisappear", "didDisappear"], "\(tabs.probe.log)")
        #expect(tabs.bar.selectedIndex == 0)
    }

    /// At a committing release it disappears before its tab is selected,
    /// and the selection makes it appear again: balanced, once each.
    @Test func atTheCommitItDisappearsThenTheSelectionMakesItAppear() {
        let tabs = Tabs()
        defer { tabs.close() }
        var logAtCommit: [String] = []
        let transition = tabs.transition {
            logAtCommit = tabs.probe.log
            tabs.bar.selectedIndex = 1
        }
        #expect(transition.beginEndPull(.trailing))
        transition.updateEndPull(.trailing, distance: 300)
        transition.endEndPull(.trailing, velocity: 0)
        #expect(logAtCommit == ["willAppear", "didAppear", "willDisappear", "didDisappear"], "\(logAtCommit)")
        tabs.window.layoutIfNeeded()
        #expect(tabs.probe.log.suffix(2) == ["willAppear", "didAppear"] || tabs.probe.log.last == "willAppear",
                "the selection makes it appear: \(tabs.probe.log)")
    }

    @Test func withNothingBesideItRubberBandsAndNeverCommits() async throws {
        let stage = Stage()
        defer { stage.close() }
        var committed = false, finished = false
        let transition = TabSwitchTransition(
            host: stage.host, tabBar: stage.tabBar, current: stage.current, neighbour: nil,
            reducesMotion: { true }, commit: { committed = true }, finish: { finished = true }
        )
        #expect(transition.beginEndPull(.trailing))
        transition.updateEndPull(.trailing, distance: 300)
        transition.endEndPull(.trailing, velocity: 2000)
        #expect(await settle { finished })
        #expect(!committed)
    }
}
