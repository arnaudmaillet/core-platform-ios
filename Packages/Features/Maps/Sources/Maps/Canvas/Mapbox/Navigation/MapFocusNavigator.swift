import QuartzCore
import UIKit

/// What the focus asks of the map: the faces drawn, the focus spot, and a
/// word when the focus changes. `MapboxCanvas` in the app, a fake in tests.
@MainActor
protocol MapFocusHost: AnyObject {
    /// The post faces drawn now, where the pass laid them on the screen.
    func focusCandidates() -> [MapFocusPick.Candidate]
    /// Where the pick measures from: the free map's centre, under the
    /// reticle.
    var focusSpot: CGPoint { get }
    /// The comfort zone, in the view's points (#2923): nil, none.
    var focusComfortZone: CGRect? { get }
    /// The face focused when nothing was chosen: the largest of the three.
    var defaultFocus: String? { get }
    /// The map went free, or the focus changed: the halo, the three's order
    /// and the heard face follow.
    func focusChanged()
}

#if DEBUG
/// The debug overlay (#2981), told when the map goes free and why a post is
/// heard again.
@MainActor
protocol MapFocusDebugObserving: AnyObject {
    func focusNoted(_ event: MapFocusDebugEvent)
}

/// What the focus did, for the debug overlay.
enum MapFocusDebugEvent: Equatable {
    /// A move of the viewer's freed the map.
    case wentFree
    /// A post is heard again, and why.
    case heardAgain(focus: String?, why: String)
}
#endif

/// The heard focus's live half (#2996, the map's only navigation since
/// #3037): which post is heard, and when the halo goes out and comes back.
///
/// - **Any move of the viewer's** — a pan, a pinch, a rotation, the double
///   tap's, the quick or the edge zoom — frees the map at once: the halo
///   out, no face heard (`viewerMoved`).
/// - **At the pan's lift**, with a glide, the post nearest the focus spot
///   where the glide will stop is heard at once (`hopBackAtLift`); at rest,
///   another clearly nearer takes over (`refocusAtRest`).
/// - **After any other move**, `MapFocusTuning.restDelay` after the rest,
///   the post nearest the focus spot in the comfort zone, the camera staying
///   where it rested (#2923).
@MainActor
final class MapFocusNavigator {
    /// The map; read by the debug overlay too (#2981).
    unowned let host: any MapFocusHost
    var tuning = MapFocusTuning.standard
    private(set) var mode = MapFocusMode()
    /// The post focused (its face); nil: the largest face.
    private(set) var focusID: String?
    private var dwellToken = 0
    #if DEBUG
    /// The debug overlay (#2981): told what the focus does.
    weak var debugObserver: (any MapFocusDebugObserving)?
    #endif

    /// The clock and the scheduler: injected by the tests.
    var now: () -> TimeInterval = { CACurrentMediaTime() }
    var after: (TimeInterval, @escaping @MainActor () -> Void) -> Void = { delay, body in
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { MainActor.assumeIsolated { body() } }
    }

    init(host: any MapFocusHost) {
        self.host = host
    }

    /// The focused face: chosen, else the largest.
    var focusedID: String? { focusID ?? host.defaultFocus }

    // MARK: - Free

    /// A move of the viewer's begins: free, the halo out.
    func viewerMoved() {
        guard !mode.isFree else { return }
        mode.becameFree()
        #if DEBUG
        debugObserver?.focusNoted(.wentFree)
        #endif
        host.focusChanged()
    }

    // MARK: - The map's motion

    func mapMoved() {
        mode.mapMoved()
    }

    /// The map is at rest: a free map's halo comes back after its delay.
    func mapRested() {
        mode.mapRested(at: now())
        guard mode.isFree else { return }
        after(tuning.restDelay + 0.02) { [weak self] in self?.hopBackIfDue() }
    }

    /// The halo comes back after a free move (#2923): to the post nearest
    /// the focus spot in the comfort zone, the camera staying where it came
    /// to rest — a zoom or not.
    private func hopBackIfDue() {
        guard mode.hopsBack(at: now(), delay: tuning.restDelay) else { return }
        mode.heardAgain()
        let nearest = MapFocusPick.nearest(
            to: host.focusSpot, among: host.focusCandidates(), within: host.focusComfortZone
        )
        #if DEBUG
        debugObserver?.focusNoted(.heardAgain(focus: nearest, why: "nearest the focus spot"))
        #endif
        focus(nearest)
    }

    /// The pan let go, its glide still to carry the map `glide` on the
    /// screen (the owner 2026-12-17): the halo comes back now, not at rest,
    /// to the post nearest the focus spot where the glide will leave it.
    /// The post picked, if any.
    func hopBackAtLift(glide: CGVector) -> String? {
        guard mode.isFree else { return nil }
        mode.heardAgain()
        let ahead = host.focusCandidates().map { candidate in
            MapFocusPick.Candidate(
                id: candidate.id, centre: CGPoint(x: candidate.centre.x + glide.dx, y: candidate.centre.y + glide.dy)
            )
        }
        let nearest = MapFocusPick.nearest(to: host.focusSpot, among: ahead, within: host.focusComfortZone)
        #if DEBUG
        debugObserver?.focusNoted(.heardAgain(focus: nearest, why: "nearest the focus spot where the glide stops"))
        #endif
        focus(nearest)
        return nearest
    }

    /// The map rests nearer another post than the one its lift picked:
    /// that one is heard instead.
    func refocusAtRest(_ id: String) {
        guard !mode.isFree, focusID != id else { return }
        #if DEBUG
        debugObserver?.focusNoted(.heardAgain(focus: id, why: "nearer the focus spot at rest than the lift's pick"))
        #endif
        focus(id)
    }

    // MARK: - The focus

    /// A new visit opens (#2938): the opening's pick decides the heard post.
    func forgetFocus() {
        focusID = nil
    }

    /// The focus moves to the face hiding it (`shownFocus`): the host draws
    /// it there already.
    func follow(_ id: String) {
        focusID = id
    }

    #if DEBUG
    /// `id` heard now, whatever the map does (`-map-heard-text`'s captures).
    func hear(_ id: String) {
        mode.heardAgain()
        focus(id)
    }
    #endif

    private func focus(_ id: String?) {
        focusID = id
        host.focusChanged()
    }

    // MARK: - The dwell

    /// `body` after the dwell, unless asked again meanwhile: a run of quick
    /// changes starts no sound but the last one's.
    func afterDwell(_ body: @escaping @MainActor () -> Void) {
        dwellToken += 1
        let token = dwellToken
        after(tuning.dwell) { [weak self] in
            guard let self, dwellToken == token else { return }
            body()
        }
    }
}
