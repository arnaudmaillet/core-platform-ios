import DesignSystem
import LaunchArguments
import QuartzCore
import UIKit

/// What the ghost thumb asks of the map (#2940): where it may go, and the
/// scrub it drives. `MapboxCanvas`, a fake in tests.
@MainActor
protocol MapGhostHost: AnyObject {
    /// Where the ghost would go now, in `ghostStage`'s points; nil when it
    /// may not: the map moving or free, a scrub or a zoom under way, no
    /// focused face, no other face drawn.
    func ghostRoute() -> MapGhostRoute?
    /// The ghost finger's translation: the faces scrub under it, through
    /// the finger's own path (`MapSnappedNavigator.ghostScrub`).
    func ghostScrub(translation: CGVector)
    /// The ghost finger lifts: the faces rewind.
    func ghostLift()
    /// The view the thumb rides on.
    var ghostStage: UIView { get }
}

/// Plays the ghost thumb's lesson (#2940, `MapGhostLesson`): once ever,
/// after four seconds without a touch, the viewer not having stepped, a
/// translucent thumb lands on the focused face and slides the way a finger
/// would to step onto its nearest neighbour; the faces scrub under it as
/// under a finger, to just short of the reach (`MapGhostPath`); it lifts
/// and they rewind. It never steps. Any touch stops it at once. Under Reduce
/// Motion a glass line says it instead; with VoiceOver, nothing.
@MainActor
final class MapGhostTeacher: NSObject {
    weak var host: (any MapGhostHost)?
    private let marks: MapTeachingMarks
    private(set) var lesson: MapGhostLesson

    /// The clock and the scheduler: injected by the tests.
    var now: () -> TimeInterval = { CACurrentMediaTime() }
    var after: (TimeInterval, @escaping @MainActor () -> Void) -> Void = { delay, body in
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { MainActor.assumeIsolated { body() } }
    }
    /// How it shows now (`MapGhostForm.choose`).
    var form: () -> MapGhostForm? = {
        MapGhostForm.choose(
            reducesMotion: MotionPreference.reducesMotion, voiceOver: UIAccessibility.isVoiceOverRunning
        )
    }
    /// The screen's say: the map on top and uncovered, the app active
    /// (`MapsViewController.heardFaceMayPlay`).
    var mayShow: () -> Bool = { false }
    /// The caption shown for that long, and taken away (the map's glass
    /// title line, `MapSeamTitleView`).
    var showCaption: (String, TimeInterval) -> Void = { _, _ in }
    var hideCaption: () -> Void = {}
    /// Whether the thumb's frames run on a display link (the tests step
    /// them by hand).
    var drivesItself = true

    /// The map could not take the ghost when it was due (moving, covered,
    /// one face): asked again this much later.
    static let retry: TimeInterval = 1

    private var checkToken = 0
    private var playing: Playing?
    private var thumb: MapGhostThumbView?
    private var link: CADisplayLink?

    /// The thumb under way.
    private struct Playing {
        let form: MapGhostForm
        let route: MapGhostRoute
        let start: TimeInterval
        var slid: CGFloat = 0
        var lifted = false
    }

    init(defaults: UserDefaults = .standard) {
        marks = MapTeachingMarks(defaults: defaults)
        lesson = MapGhostLesson(owed: marks.ghostOwed)
        super.init()
    }

    // MARK: - What the screen says

    /// The map is seen: the idle clock runs.
    func appeared() {
        refreshOwed()
        lesson.shown(at: now())
        scheduleCheck()
    }

    /// The map is left: the clock stops, a ghost playing goes.
    func disappeared() {
        checkToken += 1
        if lesson.hidden() { stop() }
    }

    /// A finger lands anywhere on the map's screen: a ghost playing goes at
    /// once, and the clock waits for the lift.
    func touchDown() {
        checkToken += 1
        if lesson.touchDown() { stop() }
    }

    /// Every finger lifted: the clock runs again.
    func touchUp() {
        refreshOwed()
        lesson.touchUp(at: now())
        scheduleCheck()
    }

    /// The viewer stepped on their own: never a ghost now, nor at a later
    /// launch.
    func stepped() {
        marks.stepped()
        checkToken += 1
        if lesson.stepped() { stop() }
    }

    /// The debug dashboard forgot the marks: owed again.
    private func refreshOwed() {
        guard lesson.phase == .over, marks.ghostOwed else { return }
        lesson.owedAgain(at: now())
    }

    // MARK: - When it comes

    private func scheduleCheck(in delay: TimeInterval? = nil) {
        guard let due = lesson.dueAt else { return }
        checkToken += 1
        let token = checkToken
        after(delay ?? max(due - now(), 0)) { [weak self] in
            guard let self, token == checkToken else { return }
            check()
        }
    }

    /// The idle seconds are up: the ghost comes if the map can take it,
    /// else it is asked again in a moment.
    func check() {
        guard lesson.isDue(at: now()) else { return scheduleCheck() }
        // VoiceOver: nothing, and still owed for a later time without it.
        guard let form = form() else { return }
        guard mayShow(), let route = host?.ghostRoute() else { return scheduleCheck(in: Self.retry) }
        lesson.start()
        marks.ghostShown()
        start(form, route: route)
    }

    private func start(_ form: MapGhostForm, route: MapGhostRoute) {
        #if DEBUG
        print("MAPTEACH ghost \(form) from=\(Int(route.origin.x)),\(Int(route.origin.y)) "
            + "way=\(String(format: "%.2f,%.2f", route.way.dx, route.way.dy)) toward=\(route.neighbour)")
        #endif
        playing = Playing(form: form, route: route, start: now())
        switch form {
        case .caption:
            showCaption(MapGhostForm.words, MapGhostForm.captionShowing)
            let token = checkToken
            after(MapGhostForm.captionShowing) { [weak self] in
                guard let self, token == checkToken, playing?.form == .caption else { return }
                finish()
            }
        case .thumb:
            guard let stage = host?.ghostStage else { return finish() }
            let thumb = thumb ?? MapGhostThumbView()
            self.thumb = thumb
            stage.addSubview(thumb)
            frame(at: 0)
            guard drivesItself else { return }
            let link = CADisplayLink(target: self, selector: #selector(linkFired))
            link.add(to: .main, forMode: .common)
            self.link = link
        }
    }

    // MARK: - The thumb's frames

    @objc private func linkFired() {
        guard let playing else { return stopLink() }
        frame(at: now() - playing.start)
    }

    /// The thumb `time` seconds in: where it is, how it looks, and the
    /// scrub it drives — the slide while it slides, the lift once.
    func frame(at time: TimeInterval) {
        guard var current = playing, current.form == .thumb else { return }
        let stage = MapGhostPath.stage(at: time)
        if stage == .done { return finish() }
        let distance = MapGhostPath.distance(at: time)
        if stage == .lifting, !current.lifted {
            current.lifted = true
            #if DEBUG
            print("MAPTEACH ghost lifts at \(Int(current.slid)) pt")
            #endif
            host?.ghostLift()
        } else if !current.lifted, distance != current.slid {
            // A finger held still scrubs nothing new: only a slide does.
            current.slid = distance
            host?.ghostScrub(translation: current.route.translation(distance))
        }
        playing = current
        guard let thumb else { return }
        let look = MapGhostPath.look(at: time)
        let travel = current.route.translation(current.slid)
        thumb.center = CGPoint(x: current.route.origin.x + travel.dx, y: current.route.origin.y + travel.dy)
        thumb.alpha = CGFloat(look.alpha)
        thumb.transform = CGAffineTransform(scaleX: CGFloat(look.scale), y: CGFloat(look.scale))
    }

    /// Stopped short (a touch, a step, the map left): the faces rewind at
    /// once, the thumb and the caption go.
    private func stop() {
        if let current = playing {
            if current.form == .thumb, !current.lifted { host?.ghostLift() }
            if current.form == .caption { hideCaption() }
        }
        clear()
    }

    private func finish() {
        lesson.finished()
        clear()
    }

    private func clear() {
        playing = nil
        stopLink()
        thumb?.alpha = 0
        thumb?.removeFromSuperview()
    }

    private func stopLink() {
        link?.invalidate()
        link = nil
    }

    #if DEBUG
    // MARK: - Captures

    /// `-map-ghost <seconds>[,caption]`: the ghost plays that long after the
    /// map is made, owed or not — the thumb, or the Reduce Motion caption —
    /// for captures; tried again each second while the map cannot take it.
    func playIfAsked(arguments: [String] = ProcessInfo.processInfo.arguments) {
        guard let value = LaunchArgument.mapGhost.value(in: arguments) else { return }
        let parts = value.split(separator: ",")
        let delay = parts.first.flatMap { Double($0) } ?? 10
        let form: MapGhostForm = parts.contains("caption") ? .caption : .thumb
        after(delay) { [weak self] in self?.playNow(form, tries: 15) }
    }

    private func playNow(_ form: MapGhostForm, tries: Int) {
        guard playing == nil else { return }
        guard let route = host?.ghostRoute() else {
            print("MAPTEACH ghost asked: the map cannot take it yet")
            guard tries > 0 else { return }
            return after(Self.retry) { [weak self] in self?.playNow(form, tries: tries - 1) }
        }
        lesson.start()
        start(form, route: route)
    }
    #endif
}

/// The ghost's thumb (#2940): a translucent fingertip — a grey veil on a
/// light map, a pale one on a dark map, a white rim and a soft shadow, so it
/// reads on either (a white disc alone vanished on the light ground). It
/// takes no touch and VoiceOver never meets it.
final class MapGhostThumbView: UIView {
    private static let veil = UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.32) : UIColor(white: 0, alpha: 0.2)
    }

    init() {
        let side = MapGhostPath.side
        super.init(frame: CGRect(x: 0, y: 0, width: side, height: side))
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        accessibilityElementsHidden = true
        backgroundColor = Self.veil
        layer.cornerRadius = side / 2
        layer.borderColor = UIColor.white.withAlphaComponent(0.95).cgColor
        layer.borderWidth = 2
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.3
        layer.shadowRadius = 8
        layer.shadowOffset = CGSize(width: 0, height: 2)
        alpha = 0
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}
