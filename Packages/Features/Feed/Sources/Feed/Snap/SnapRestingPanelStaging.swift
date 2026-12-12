import CoreModels
import CoreNavigation
import LaunchArguments
import QuartzCore
import UIKit

/// What the staged builds of the text pages' panels ask of the feed's
/// comments (#2855, `SnapCommentsCoordinator`): whether the screen is quiet,
/// which pages still want a panel, and each stage of one.
@MainActor
protocol SnapRestingPanelStagingHost: AnyObject {
    /// Nothing is moving that a stage could stall: no finger on the pager,
    /// no deceleration, no page drive or its settle, no transition, no flight.
    var isQuietForPanelBuilds: Bool { get }
    /// Whether `id` still wants its panel built: a text page next to the
    /// settled one, or one its stand-in stands for, with no panel anywhere.
    func wantsRestingPanel(_ id: PostID) -> Bool
    /// Whether `id`'s panel waits in the warm away from its arrival: a page
    /// the reader left, to be locked again at its top before it is shown.
    func restingPanelNeedsArrival(_ id: PostID) -> Bool
    /// The first stage: the panel made and dressed for its page, its view
    /// not loaded.
    func makeRestingPanel(for id: PostID) -> UIViewController?
    /// Its view loaded (its first comments rendered) at the page's size.
    func loadRestingPanel(_ panel: UIViewController, for id: PostID)
    /// It joins the feed: its room cut, its insets, its caption and count.
    func joinRestingPanel(_ panel: UIViewController, for id: PostID)
    /// Laid out at the size it is mounted at, and arrived (locked, at its
    /// top). The panel is ready: it goes to the warm, or onto its stand-in.
    func finishRestingPanel(_ panel: UIViewController, for id: PostID)
    /// A warm panel the reader left, arrived again.
    func arriveRestingPanel(for id: PostID)
}

/// The text pages' panels, built OFF THE GESTURE (#2855, the owner
/// 2026-12-11: a tap or a swipe never waits on layout).
///
/// A neighbour's panel is built in stages — made, loaded, joined to the feed,
/// laid out — each on its own turn after the current one's commit
/// (`RunLoopTurn.afterCommit`, the media sheet's warm's pattern), and only
/// while the screen is quiet. A stage that finds it moving asks again a
/// little later; the settle that ends the movement asks at once.
///
/// ⚠️ NEVER IN A GESTURE'S TURN: not in `willDisplay`, the release of a
/// drag, the ceiling, a drive's frame or the settle's own turn. Those only
/// ask (`want`); the turns build.
///
/// The pages it stages are the warm planner's window (±1, `keep(only:)`),
/// and the page a stand-in stands for (`RestingCommentsPlaceholderView`),
/// which goes first. One panel is built at a time.
@MainActor
final class SnapRestingPanelStaging {
    /// What has been done to a panel being built.
    enum Stage: String {
        case made, loaded, joined
    }

    /// A page's stand-in: shown where its panel will be, until it is.
    struct StandIn {
        weak var cell: SnapFeedCell?
        let placeholder: RestingCommentsPlaceholderView
    }

    private unowned let host: any SnapRestingPanelStagingHost
    /// Asks for `body` on a later turn: `RunLoopTurn.afterCommit`; a test's
    /// own turns.
    var schedule: (@escaping @MainActor () -> Void) -> Void = { RunLoopTurn.afterCommit($0) }
    /// Whether the screen is quiet: the host's answer; a test's signal.
    lazy var isQuiet: @MainActor () -> Bool = { [unowned self] in
        #if DEBUG
        // ⚠️ `-snap-fling` moves the offset with no finger: it is a gesture
        // all the same, or the stages run inside it and the run measures
        // nothing a device would.
        if debugSimulatedGesture { return false }
        #endif
        return host.isQuietForPanelBuilds
    }
    /// The pages to stage, first first.
    private(set) var queue: [PostID] = []
    /// The panel being built, and how far.
    private var building: (id: PostID, panel: UIViewController, stage: Stage)?
    private(set) var standIns: [PostID: StandIn] = [:]
    /// The settled page whose stand-in wears the bar's engaged chrome.
    var chromeWornFor: PostID?
    /// Where the panels built ahead wait, hidden, in the feed's window
    /// (`SnapCommentsCoordinator.park`).
    weak var parking: UIView?
    private var turnAsked = false
    /// A busy screen is asked again after this, not every turn: it turns
    /// every frame, and asking each one would spin.
    private var busyRetry: Task<Void, Never>?
    private static let busyRetryDelay: Duration = .milliseconds(100)

    init(host: any SnapRestingPanelStagingHost) {
        self.host = host
        #if DEBUG
        // `-panel-stage-hold S`: no stage for S seconds after the feed first
        // stages, so a page swiped onto shows its stand-in — the captures of
        // it and of the panel that replaces it.
        if let hold = LaunchArgument.panelStageHold.doubleValue() {
            let until = Date().addingTimeInterval(hold)
            isQuiet = { [unowned self] in
                Date() >= until && !debugSimulatedGesture && host.isQuietForPanelBuilds
            }
        }
        #endif
    }

    /// Stages `ids`, after the pages already asked — or before them, for a
    /// page whose stand-in is on screen.
    func want(_ ids: [PostID], urgent: Bool = false) {
        let fresh = ids.filter { !queue.contains($0) }
        if urgent {
            queue.removeAll { ids.contains($0) }
            queue.insert(contentsOf: ids, at: 0)
        } else {
            queue.append(contentsOf: fresh)
        }
        askTurn()
    }

    /// Lets go of every page outside `window` that no stand-in stands for,
    /// the panel half built included.
    func keep(only window: Set<PostID>) {
        queue.removeAll { !window.contains($0) && standIns[$0] == nil }
        if let building, !window.contains(building.id), standIns[building.id] == nil {
            self.building = nil
        }
    }

    /// Stops, stand-ins down: a repoint, whose pages are another feed's.
    func cancelAll() {
        queue.removeAll()
        building = nil
        busyRetry?.cancel()
        busyRetry = nil
        standIns.values.forEach { $0.placeholder.removeFromSuperview() }
        standIns.removeAll()
        parking?.subviews.forEach { $0.removeFromSuperview() }
    }

    /// `body` on the first quiet turn after this one: asked again a little
    /// later while the screen moves, and run anyway past `attempts` (3 s).
    func whenQuiet(attempts: Int = 30, _ body: @escaping @MainActor () -> Void) {
        schedule { [weak self] in
            guard let self else { return }
            guard isQuiet() || attempts <= 0 else {
                Task { [weak self] in
                    try? await Task.sleep(for: Self.busyRetryDelay)
                    self?.whenQuiet(attempts: attempts - 1, body)
                }
                return
            }
            body()
        }
    }

    // MARK: - Stand-ins

    func setStandIn(_ standIn: StandIn, for id: PostID) {
        standIns[id] = standIn
    }

    @discardableResult
    func takeStandIn(for id: PostID) -> StandIn? {
        standIns.removeValue(forKey: id)
    }

    /// The page whose stand-in `cell` shows, if any.
    func standIn(on cell: SnapFeedCell) -> (id: PostID, standIn: StandIn)? {
        standIns.first { $0.value.cell === cell }.map { ($0.key, $0.value) }
    }

    // MARK: - What a panel was laid out for

    /// The screen's geometry a panel's insets were set against: compared at
    /// its mount, which applies them again only when it changed.
    struct Geometry: Equatable {
        var safeAreaTop: CGFloat
        var safeAreaBottom: CGFloat
        var homeIndicator: CGFloat
    }

    /// A panel joined to the feed: for which page, against which geometry,
    /// and whether it still stands at its arrival (locked, at its top).
    struct Prepared {
        weak var panel: UIViewController?
        let id: PostID
        var geometry: Geometry
        var isAtArrival: Bool
    }

    /// Weak, and swept: a few panels at a time.
    private var prepared: [Prepared] = []

    func markPrepared(_ panel: UIViewController, for id: PostID, geometry: Geometry) {
        prepared.removeAll { $0.panel == nil || $0.panel === panel }
        prepared.append(Prepared(panel: panel, id: id, geometry: geometry, isAtArrival: false))
    }

    func prepared(_ panel: UIViewController) -> Prepared? {
        prepared.first { $0.panel === panel }
    }

    func update(_ panel: UIViewController, _ change: (inout Prepared) -> Void) {
        guard let index = prepared.firstIndex(where: { $0.panel === panel }) else { return }
        change(&prepared[index])
    }

    // MARK: - The turns

    private func askTurn() {
        guard !turnAsked, !queue.isEmpty else { return }
        turnAsked = true
        schedule { [weak self] in self?.takeTurn() }
    }

    /// One stage, if the screen is quiet; then the next turn.
    private func takeTurn() {
        turnAsked = false
        guard !queue.isEmpty else { return }
        guard isQuiet() else { return retryWhenQuiet() }
        step()
        askTurn()
    }

    private func retryWhenQuiet() {
        guard busyRetry == nil else { return }
        busyRetry = Task { [weak self] in
            try? await Task.sleep(for: Self.busyRetryDelay)
            guard let self, !Task.isCancelled else { return }
            busyRetry = nil
            askTurn()
        }
    }

    /// The next stage of the first page that has one; a page with nothing
    /// left to do leaves the queue without spending the turn.
    private func step() {
        while let id = queue.first {
            // A page that got its panel another way meanwhile (the opening's
            // cold mount) lets the half-built one go.
            if let current = building, current.id == id, host.wantsRestingPanel(id) {
                advance(current)
                return
            }
            if building?.id == id { building = nil }
            if host.restingPanelNeedsArrival(id) {
                queue.removeFirst()
                timed("arrive", id) { host.arriveRestingPanel(for: id) }
                return
            }
            if host.wantsRestingPanel(id), let panel = timed("make", id, { host.makeRestingPanel(for: id) }) {
                building = (id, panel, .made)
                return
            }
            queue.removeFirst()
        }
    }

    private func advance(_ current: (id: PostID, panel: UIViewController, stage: Stage)) {
        switch current.stage {
        case .made:
            timed("load", current.id) { host.loadRestingPanel(current.panel, for: current.id) }
            building?.stage = .loaded
        case .loaded:
            timed("join", current.id) { host.joinRestingPanel(current.panel, for: current.id) }
            building?.stage = .joined
        case .joined:
            building = nil
            queue.removeAll { $0 == current.id }
            timed("finish", current.id) { host.finishRestingPanel(current.panel, for: current.id) }
        }
    }

    // MARK: - What a test reads

    /// `body`, one stage, recorded — and timed under `-panel-stage-log`.
    private func timed<T>(_ stage: String, _ id: PostID, _ body: () -> T) -> T {
        #if DEBUG
        let started = CACurrentMediaTime()
        let result = body()
        debugStages.append("\(stage) \(id.rawValue)")
        if Self.traces {
            let elapsed = (CACurrentMediaTime() - started) * 1000
            print(String(format: "[stage] %@ %@ ms=%.1f", stage, id.rawValue, elapsed))
        }
        return result
        #else
        return body()
        #endif
    }

    #if DEBUG
    /// A scripted fling under way (`debugFlingPages`): no finger, a gesture.
    var debugSimulatedGesture = false
    /// `-panel-stage-log`: every stage and every mount, timed.
    static let traces = LaunchArgument.panelStageLog.isPassed()
    /// Every mount: the page, and whether it was built ahead (a re-parent).
    var debugMounts: [(id: PostID, prebuilt: Bool)] = []
    /// Every stage taken, in order: "make p1", "load p1", "join p1",
    /// "finish p1", "arrive p0".
    private(set) var debugStages: [String] = []
    /// The page being built, and how far.
    var debugBuilding: (id: PostID, stage: Stage)? { building.map { ($0.id, $0.stage) } }

    /// The turns this stager would take, now, for as long as there is work
    /// and the screen is quiet: a test's end of the turn, without letting
    /// the other tests run in between.
    func debugRunTurns() {
        while !queue.isEmpty, isQuiet() { step() }
        askTurn()
    }
    #endif
}
