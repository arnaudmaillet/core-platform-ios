import QuartzCore
import UIKit

/// What the focus asks of the map: the faces drawn, the focus spot, and a
/// word when the focus changes. `MapboxCanvas` in the app, a fake in tests.
@MainActor
protocol MapFocusHost: AnyObject {
    /// The post faces drawn now, where the pass laid them on the screen,
    /// with their plain outlines.
    func focusCandidates() -> [MapFocusPick.Candidate]
    /// Where the pick measures from: the free map's centre, under the
    /// reticle.
    var focusSpot: CGPoint { get }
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
///   out, no face heard (`viewerMoved`). The edge zoom about the heard face
///   does not (#3066, `MapEdgeZoomAnchor.freesTheMap`): it stays heard.
/// - **At the pan's lift**, with a glide, the post in the viewfinder where
///   the glide will stop is heard at once (`hopBackAtLift`); at rest, the
///   viewfinder is checked again (`checkAtRest`).
/// - **After any other move**, `MapFocusTuning.restDelay` after the rest,
///   the post in the viewfinder, the camera staying where it rested (#2923).
/// - **Only in the viewfinder** (#3067, the owner's device check
///   2026-12-21): a post is heard only when its plain face overlaps the
///   reticle's ring (`MapFocusViewfinder`); none there, nothing is heard —
///   the map stays free, the halo and the sound out — until a rest finds
///   one.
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

    /// A look under the finger (#3249, `MapLivePreview`): the post in the
    /// viewfinder heard once the map is slow, kept a little past the reticle,
    /// left when the map goes fast — or another takes over, the map slow.
    func looked(_ speed: MapLivePace.Speed) {
        guard speed != .fast else { return viewerMoved() }
        if mode.isFree, speed != .slow { return }
        var viewfinder = tuning.viewfinder
        viewfinder.keepMargin = MapFreeNav.liveKeepMargin
        let current = mode.isFree ? nil : focusID
        let picked = MapFocusPick.inViewfinder(
            viewfinder, spot: host.focusSpot, among: host.focusCandidates(), keeping: current
        )
        if picked == current, picked != nil { return }
        // None, or another with the map not slow: this one stays while it is
        // in reach.
        guard let picked, speed == .slow else {
            if !isInReach(current, of: viewfinder) { viewerMoved() }
            return
        }
        mode.heardAgain()
        #if DEBUG
        debugObserver?.focusNoted(.heardAgain(focus: picked, why: "in the viewfinder, the map slow under the finger"))
        #endif
        focus(picked)
    }

    /// Where the glide goes is not decided yet (#3249): a post left open stays
    /// only if the free glide leaves it on the reticle. Another is never heard
    /// here: the decision may take the map elsewhere.
    func keepThroughUndecidedLift(glide: CGVector) {
        guard !mode.isFree, !isInReach(focusID, of: tuning.viewfinder, after: glide) else { return }
        viewerMoved()
    }

    private func isInReach(_ id: String?, of viewfinder: MapFocusViewfinder, after glide: CGVector = .zero) -> Bool {
        let spot = CGPoint(x: host.focusSpot.x - glide.dx, y: host.focusSpot.y - glide.dy)
        return host.focusCandidates().contains { $0.id == id && viewfinder.reaches($0, from: spot, keeping: true) }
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

    /// The halo comes back after a free move (#2923): to the post in the
    /// viewfinder, the camera staying where it came to rest — a zoom or not.
    /// The face heard before the move keeps its place within the keep margin
    /// (#3067); none there, nothing is heard.
    private func hopBackIfDue() {
        guard mode.hopsBack(at: now(), delay: tuning.restDelay) else { return }
        guard let picked = viewfinderPick(keeping: focusID) else {
            mode.heardNothing()
            focusID = nil
            #if DEBUG
            debugObserver?.focusNoted(.heardAgain(focus: nil, why: "nothing in the viewfinder"))
            #endif
            return
        }
        mode.heardAgain()
        #if DEBUG
        debugObserver?.focusNoted(.heardAgain(focus: picked, why: "in the viewfinder"))
        #endif
        focus(picked)
    }

    /// The pan let go, its glide still to carry the map `glide` on the
    /// screen (the owner 2026-12-17): the halo comes back now, not at rest,
    /// to the post in the viewfinder where the glide will leave it (#3067);
    /// none there, the map stays free and its rest looks again. The post
    /// picked, if any.
    func hopBackAtLift(glide: CGVector) -> String? {
        guard mode.isFree else { return nil }
        return hearWhereItStops(glide: glide, keeping: nil)
    }

    /// The same with a post still heard at the lift (#3249): it keeps its
    /// place if the glide leaves it on the reticle, else gives it up.
    func carryThroughLift(glide: CGVector) -> String? {
        hearWhereItStops(glide: glide, keeping: mode.isFree ? nil : focusID)
    }

    private func hearWhereItStops(glide: CGVector, keeping current: String?) -> String? {
        let ahead = host.focusCandidates().map { candidate in
            MapFocusPick.Candidate(
                id: candidate.id, centre: CGPoint(x: candidate.centre.x + glide.dx, y: candidate.centre.y + glide.dy),
                outline: candidate.outline
            )
        }
        let picked = MapFocusPick.inViewfinder(
            tuning.viewfinder, spot: host.focusSpot, among: ahead, keeping: current
        )
        #if DEBUG
        debugObserver?.focusNoted(.heardAgain(focus: picked, why: "in the viewfinder where the glide stops"))
        #endif
        guard let picked else {
            viewerMoved()
            return nil
        }
        guard picked != current else { return picked }
        mode.heardAgain()
        focus(picked)
        return picked
    }

    /// At rest after a lift's pick (#3067): the viewfinder looked at again —
    /// the lift's pick kept while it stays within the keep margin, another
    /// clearly nearer heard instead, none there and nothing is heard.
    func checkAtRest() {
        guard !mode.isFree else { return }
        let picked = viewfinderPick(keeping: focusID)
        guard picked != focusID else { return }
        guard let picked else { return heardNothing() }
        refocusAtRest(picked)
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

    /// The three's pick at rest (`pickTopThree`: the opening, a new visit,
    /// a rest, what the faces show changing). No post chosen yet, the map
    /// not free (#2938's new visit): the post in the viewfinder is heard —
    /// never the largest face off it (#3067) — or none. Nothing heard at
    /// rest: a face that came onto the reticle since (its picture arrived)
    /// is heard.
    func pickAtRest() {
        if mode.isFree {
            guard mode.hearsNothingAtRest, let picked = viewfinderPick(keeping: nil) else { return }
            mode.heardAgain()
            #if DEBUG
            debugObserver?.focusNoted(.heardAgain(focus: picked, why: "in the viewfinder at rest"))
            #endif
            return focus(picked)
        }
        guard focusID == nil else { return }
        guard let picked = viewfinderPick(keeping: nil) else { return heardNothing() }
        #if DEBUG
        debugObserver?.focusNoted(.heardAgain(focus: picked, why: "in the viewfinder at the opening"))
        #endif
        focus(picked)
    }

    /// Nothing in the viewfinder (#3067): the halo and the sound out, the
    /// map free until a rest finds a face on the reticle.
    private func heardNothing() {
        mode.heardNothing()
        #if DEBUG
        debugObserver?.focusNoted(.heardAgain(focus: nil, why: "nothing in the viewfinder"))
        #endif
        focus(nil)
    }

    /// The post in the viewfinder now, `current` kept within its margin.
    private func viewfinderPick(keeping current: String?) -> String? {
        MapFocusPick.inViewfinder(
            tuning.viewfinder, spot: host.focusSpot, among: host.focusCandidates(), keeping: current
        )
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

    /// `id` heard now, whatever the map does: a long-pressed face brought
    /// onto the reticle (#3064), `-map-heard-text`'s captures.
    func hear(_ id: String) {
        mode.heardAgain()
        focus(id)
    }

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
