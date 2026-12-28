import Instrumentation
import LaunchArguments
import ObjectiveC
import QuartzCore
import UIKit

// ⚠️ THE WHOLE FILE: a DEBUG measure, dead unless `-hero-split` is on.
#if DEBUG

/// `-hero-split`, at launch or in the debug dashboard (#3206): where the time
/// between the finger's lift and the hero's first MOVING frame goes, one line
/// per opening.
///
///     [hero-split] #3 first=no kind=map-clip total=171.4 = delivery 3.1 + tap 6.0 + … | held=82 seen=… …
///
/// The steps (`HeroOpeningTimeline.Step`) touch, so they add up to `total`.
/// `-interaction-latency` is installed with it, for the finger, the turn's
/// end and the display's phase. `harness` is its own reading of the same tap:
/// it takes the turn's end for the commit's, so it is this total or a little
/// more, by `tail` and the frame that can cost.
///
/// - `kind`: `map` (a still face), `map-clip` (the face heard, its clip
///   playing), `map-song` (the face heard, a still with a track), or the
///   screen the post was opened from.
/// - `first=yes`: no hero has opened since the launch.
/// - `held`: how long the finger was down before the lift the count starts at.
/// - `seen`: the refresh whose display link first found the card moved: the
///   check on `total`, which counts on the slower of the two frames a commit
///   can be shown in and so may be a frame over. Far after `total`, the main
///   thread hung behind the commit while the card flew.
/// - `begin`: when the card's animation began, against the commit's end; a
///   flight begun before its first frame is shown starts part way, `gone` of
///   its travel.
/// - `tail`: from the commit to the end of its turn; `catch`: the longest turn
///   of the 150 ms after it. A finger that catches the card waits that long
///   at worst.
///
/// Cheap on purpose: a clock read per mark, no sampling, and the line is
/// written a second after the card left. The lines also go to
/// `Documents/hero-split.log`, which launches add to.
@MainActor
public enum HeroOpeningSplit {
    public typealias Kind = @MainActor () -> String

    private static var isInstalled = false
    /// The last lift, until an opening claims it.
    private static var lift: (at: TimeInterval, held: TimeInterval, delivered: TimeInterval)?
    private static var current: Opening?
    private static var count = 0
    private static var seenClock: SeenClock?
    private static var watched: Set<ObjectIdentifier> = []
    nonisolated private static let queue = DispatchQueue(label: "hero-split-log", qos: .utility)
    nonisolated public static let log = URL.documentsDirectory.appendingPathComponent("hero-split.log")

    fileprivate struct Opening {
        var timeline: HeroOpeningTimeline
        var held: TimeInterval
        var kind: String
        var readerMade = false
        weak var card: UIView?
        var endpoints: (start: CGRect, end: CGRect) = (.zero, .zero)
        /// Core Animation's commit done, the tree sent.
        var sent: TimeInterval?
    }

    public static func installIfRequested() {
        guard DebugFlags.isOn("-hero-split"), !isInstalled else { return }
        isInstalled = true
        InteractionLatency.install(log: true, hud: false)
        InteractionLatency.onFingerUp = { at, held in
            lift = (at, held, CACurrentMediaTime())
            current = nil
        }
        InteractionLatency.onTurnCommitted = { committed($0, vsync: $1, period: $2) }
        // Whether THIS package was optimised, said by its own code.
        let build = _isDebugAssertConfiguration() ? "-Onone" : "-O"
        write("[hero-split] LAUNCH \(Date().formatted(.iso8601)) swift=\(build) os=\(UIDevice.current.systemVersion)")
    }

    // MARK: - The marks, in the order an opening meets them

    /// The app's own code has the tap. Without a finger behind it (a script,
    /// a route), there is nothing to measure.
    public static func began() {
        guard isInstalled, let lift, current == nil else { return }
        let now = CACurrentMediaTime()
        self.lift = nil
        guard now - lift.at < 2 else { return }
        var timeline = HeroOpeningTimeline(lift: lift.at)
        timeline.reach(.delivery, at: lift.delivered)
        timeline.reach(.tap, at: now)
        current = Opening(timeline: timeline, held: lift.held, kind: "?")
    }

    /// The presenter asks for its reader now.
    public static func asksReader(_ kind: Kind) {
        guard current != nil else { return }
        reach(.lookup)
        current?.kind = kind()
    }

    public static func readerMade() {
        reach(.reader)
        current?.readerMade = true
    }

    /// The source, the session and the grab are wired.
    public static func wired() { reach(.wiring) }

    /// `pushViewController` returned. UIKit starts the transition later in
    /// the turn, or in the commit's own layout.
    public static func pushReturned() {
        guard current != nil else { return }
        reach(current?.card == nil ? .push : .uikit)
        inCommit(.beforeLayout) { reach(current?.card == nil ? .turn : .uikit) }
    }

    static func flightAsked() { reach(.start) }

    static func laidOut() { reach(.layout) }

    static func flightBuilt(card: (any ZoomFlightCard)?, ends: (start: CGRect, end: CGRect, arrival: CGFloat)?) {
        guard current != nil, let card, let ends else { return }
        reach(.flight)
        current?.card = card
        current?.endpoints = (ends.start, ends.end)
        inCommit(.afterLayout) { reach(.uikit) }
        inCommit(.sent) {
            reach(.commit)
            let sent = current?.timeline.last
            current?.sent = sent
        }
    }

    /// Times `viewDidLoad` of the reader's class, wherever the opening loads
    /// it. Asked before a reader is made; hooks the class once.
    public static func watchViewLoad(of reader: UIViewController.Type) {
        guard isInstalled, watched.insert(ObjectIdentifier(reader)).inserted else { return }
        let selector = #selector(UIViewController.viewDidLoad)
        guard let method = class_getInstanceMethod(reader, selector) else { return }
        typealias ViewDidLoad = @convention(c) (UIViewController, Selector) -> Void
        let original = unsafeBitCast(method_getImplementation(method), to: ViewDidLoad.self)
        let block: @convention(block) (UIViewController) -> Void = { controller in
            MainActor.assumeIsolated { reach(current?.readerMade == true ? .wiring : .reader) }
            original(controller, selector)
            MainActor.assumeIsolated { reach(.view) }
        }
        let implementation = imp_implementationWithBlock(block)
        if !class_addMethod(reader, selector, implementation, method_getTypeEncoding(method)) {
            method_setImplementation(method, implementation)
        }
    }

    private static func reach(_ step: HeroOpeningTimeline.Step) {
        guard current != nil else { return }
        current?.timeline.reach(step, at: CACurrentMediaTime())
    }

    /// The phases of the transaction being built, in Core Animation's order.
    private enum CommitPhase: UInt32 { case beforeLayout, afterLayout, sent }

    /// Runs `body` at `phase` of the current transaction's commit
    /// (`+[CATransaction addCommitHandler:forPhase:]`, not public: this file
    /// is DEBUG's). Without it the commit is one step, up to the turn's end.
    private static func inCommit(_ phase: CommitPhase, _ body: @escaping @MainActor () -> Void) {
        let selector = NSSelectorFromString("addCommitHandler:forPhase:")
        guard let method = class_getClassMethod(CATransaction.self, selector) else { return }
        // The block as an object: it is kept until the commit.
        typealias Add = @convention(c) (AnyClass, Selector, AnyObject, UInt32) -> Void
        let add = unsafeBitCast(method_getImplementation(method), to: Add.self)
        let block: @convention(block) () -> Void = { MainActor.assumeIsolated(body) }
        add(CATransaction.self, selector, unsafeBitCast(block, to: AnyObject.self), phase.rawValue)
    }

    // MARK: - The frames

    /// A main-thread turn ended, Core Animation's commit included.
    private static func committed(_ turnEnd: TimeInterval, vsync: TimeInterval, period: TimeInterval) {
        guard var opening = current, let card = opening.card else { return }
        current = nil
        count += 1
        let commit = opening.sent ?? turnEnd
        if opening.sent == nil { opening.timeline.reach(.commit, at: commit) }
        let shown = InteractionLatencyTracker.presented(commit: commit, vsync: vsync, period: period)
        opening.timeline.reach(.frame, at: shown)
        let shownIn = opening.timeline.total
        let own = beginTime(of: card)
        let begin = own ?? commit
        let harness = InteractionLatencyTracker.presented(commit: turnEnd, vsync: vsync, period: period)
        if let moving = HeroOpeningTimeline.firstMovingFrame(
            shown: shown, period: period, begin: begin,
            from: opening.endpoints.start, to: opening.endpoints.end, duration: HeroTiming.duration
        ) {
            opening.timeline.reach(.still, at: moving)
        }
        let lift = opening.timeline.lift
        let gone = HeroOpeningTimeline.progress(at: opening.timeline.last, begin: begin, duration: HeroTiming.duration)
        let line = "[hero-split] #\(count) first=\(count == 1 ? "yes" : "no") kind=\(opening.kind)"
            + " total=\(HeroOpeningTimeline.ms(opening.timeline.total)) = \(opening.timeline.steps)"
            + " | held=\(HeroOpeningTimeline.ms(opening.held))"
            + " shown=\(HeroOpeningTimeline.ms(shownIn)) period=\(HeroOpeningTimeline.ms(period))"
            + " begin=\(own.map { HeroOpeningTimeline.ms($0 - commit) } ?? "unknown")"
            + " gone=\(Int((gone * 100).rounded()))% tail=\(HeroOpeningTimeline.ms(turnEnd - commit))"
            + " harness=\(HeroOpeningTimeline.ms(harness - lift))"
        seenClock?.stop()
        seenClock = SeenClock(card: card, from: opening.endpoints.start, commit: commit) { seen, longestTurn in
            let line = line + " catch=\(HeroOpeningTimeline.ms(longestTurn))"
            let seen = seen.map { HeroOpeningTimeline.ms($0 - lift) } ?? "never"
            // Well after the flight: its frames owe this measure nothing.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                MainActor.assumeIsolated { write(line + " seen=\(seen)") }
            }
        }
    }

    /// When the card's own animation began, once committed.
    private static func beginTime(of card: UIView) -> TimeInterval? {
        card.layer.animationKeys()?
            .compactMap { card.layer.animation(forKey: $0)?.beginTime }
            .filter { $0 > 0 }
            .min()
            .map { card.layer.convertTime($0, to: nil) }
    }

    nonisolated private static func write(_ line: String) {
        print(line)
        queue.async {
            let data = Data((line + "\n").utf8)
            guard let handle = try? FileHandle(forWritingTo: log) else {
                try? data.write(to: log)
                return
            }
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        }
    }
}

/// Watches the first 150 ms of the flight: the refresh the card is first seen
/// off its mark at (looked for half a second at most), and the longest turn
/// the main thread takes.
@MainActor
private final class SeenClock: NSObject {
    typealias Report = @MainActor (_ seen: TimeInterval?, _ longestTurn: TimeInterval) -> Void

    private static let watched: TimeInterval = 0.15
    private var link: CADisplayLink?
    private var turns: CFRunLoopObserver?
    private var turnBegan: TimeInterval?
    private var longestTurn: TimeInterval = 0
    private var seen: TimeInterval?
    private weak var card: UIView?
    private let start: CGRect
    private let commit: TimeInterval
    private let report: Report

    init(card: UIView, from start: CGRect, commit: TimeInterval, report: @escaping Report) {
        self.card = card
        self.start = start
        self.commit = commit
        self.report = report
        super.init()
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
        let activities: CFRunLoopActivity = [.afterWaiting, .beforeWaiting]
        // The last of a turn's observers: Core Animation's commit is inside it.
        let turns = CFRunLoopObserverCreateWithHandler(nil, activities.rawValue, true, .max) { [weak self] _, activity in
            MainActor.assumeIsolated { self?.turn(ends: activity == .beforeWaiting) }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), turns, .commonModes)
        self.turns = turns
    }

    func stop() {
        link?.invalidate()
        link = nil
        if let turns { CFRunLoopRemoveObserver(CFRunLoopGetMain(), turns, .commonModes) }
        turns = nil
    }

    private func turn(ends: Bool) {
        let now = CACurrentMediaTime()
        if ends, let turnBegan, turnBegan - commit < Self.watched {
            longestTurn = max(longestTurn, now - turnBegan)
        }
        turnBegan = ends ? nil : now
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard link.timestamp >= commit else { return }
        if seen == nil, let shown = card?.layer.presentation()?.frame,
           HeroOpeningTimeline.displacement(from: start, to: shown) >= 1 {
            seen = link.targetTimestamp
        }
        let watchedFor = link.timestamp - commit
        guard watchedFor > Self.watched, seen != nil || card == nil || watchedFor > 0.5 else { return }
        stop()
        report(seen, longestTurn)
    }
}

#endif
