import CoreLocation
import CoreModels
import LaunchArguments
import UIKit

// A new window every visit (#2938) on the map screen: a visit opens at the
// launch and back after `MapVisitOpening.newVisitAfter` away; its opening
// is decided once from the visits before (`MapVisits`) — where the map
// opens, the posts the three and the heard post keep out — and nothing of
// it moves anything until the next visit. Meanwhile the visit keeps what it
// heard, and where it left the map. No face's size comes from a visit, nor
// from its post's age: the map shows the recent posts only, their window
// opened with the visit (#2980, `MapRecentWindow`).

extension MapsViewController {
    /// The launch's visit opens as the screen loads: the region the map
    /// opens on — the viewer's own area after a long absence, else where it
    /// was left, else the default.
    func openLaunchVisit() -> MapRegion {
        mvp.visits?.onViewerChange = { [weak self] in self?.visitViewerChanged() }
        guard let opening = beginVisit(at: Date(), isLaunch: true) else { return Self.defaultRegion }
        if opening.opensOnOwnArea, locator?.currentPlace == nil { awaitOwnArea() }
        return opening.region(here: locator?.currentPlace, neighbourhood: Self.defaultRegion.span)
            ?? Self.defaultRegion
    }

    /// Back on the map (`usageSessionStart`): a new visit after
    /// `newVisitAfter` away — #2922's too, so the row's rings say "new since
    /// your last visit" of this one — and, after a long absence, the map on
    /// the viewer's own area.
    func beginVisitIfAway() {
        let now = Date()
        guard let visits = mvp.visits, MapVisitOpening.startsNewVisit(away: visits.away(at: now)),
              let opening = beginVisit(at: now, isLaunch: false) else { return }
        if let seenPeople { rowFeed.lastVisit = seenPeople.startVisit(at: now) }
        // Come for a post (#3108): the map is on its way to it.
        guard opening.opensOnOwnArea, !isGuestLocked, mvp.postShowing.task == nil else { return }
        if let region = opening.region(here: locator?.currentPlace, neighbourhood: Self.defaultRegion.span),
           MapVisitOpening.moves(from: canvas.region, to: region) {
            canvas.setRegion(region, animated: false)
        }
        if locator?.currentPlace == nil { awaitOwnArea() }
    }

    /// A visit begins at `now`: its opening decided once, the pick's posts
    /// set, the recent posts' window opened (#2980), the opening's faces to
    /// be read for #2935.
    @discardableResult
    private func beginVisit(at now: Date, isLaunch: Bool) -> MapVisitOpening? {
        viewModel.openWindow(at: now)
        guard let visits = mvp.visits else { return nil }
        mvp.visitIsLaunch = isLaunch
        mvp.openingTouches = (canvas as? MapboxCanvas)?.fingerWatch.touches ?? 0
        mvp.openingToRead = true
        return applyOpening(Self.debugAway(visits.begin(at: now), isLaunch: isLaunch))
    }

    /// The viewer became known after the opening, or changed (`MapVisits.reopen`):
    /// the visit is theirs, its opening read again from their own visits —
    /// the pick's posts at once; the map moves there only while no finger
    /// has touched it since the opening.
    private func visitViewerChanged() {
        guard let reopened = mvp.visits?.reopen() else { return }
        let opening = applyOpening(Self.debugAway(reopened, isLaunch: mvp.visitIsLaunch))
        let touched = ((canvas as? MapboxCanvas)?.fingerWatch.touches ?? 0) != mvp.openingTouches
        guard !touched, !isGuestLocked else { return }
        if opening.opensOnOwnArea, locator?.currentPlace == nil { awaitOwnArea() }
        // ⚠️ NO MOVE TO WHERE THE MAP ALREADY IS: an app move holds the
        // faces' layout, and one held before any face was laid kept the map
        // empty (seen on the simulator).
        guard let region = opening.region(here: locator?.currentPlace, neighbourhood: Self.defaultRegion.span),
              MapVisitOpening.moves(from: canvas.region, to: region)
        else { return }
        // Not seen yet: placed there, no move (#3196).
        canvas.setRegion(region, animated: !launchArrival.isWaiting)
    }

    /// `opening` holds for the visit: the posts the pick keeps out.
    private func applyOpening(_ opening: MapVisitOpening) -> MapVisitOpening {
        mvp.ownAreaWait?.cancel()
        (canvas as? MapboxCanvas)?.openVisit(heard: opening.recentlyHeard)
        #if DEBUG
        let away = opening.away.map { "\(Int($0))s" } ?? "-"
        print("MAPMVP visit opens away=\(away) heard=\(opening.recentlyHeard.count) "
            + "own_area=\(opening.opensOnOwnArea ? 1 : 0)")
        #endif
        return opening
    }

    /// `-map-visit-away <hours>` (Debug): the launch's visit as after that
    /// long away — the 6 h rule without waiting 6 hours.
    private static func debugAway(_ opening: MapVisitOpening, isLaunch: Bool) -> MapVisitOpening {
        #if DEBUG
        guard isLaunch, let hours = LaunchArgument.mapVisitAway.value().flatMap(Double.init) else { return opening }
        var adjusted = opening
        adjusted.away = hours * 3600
        return adjusted
        #else
        return opening
        #endif
    }

    /// The viewer's place may come a moment after the opening (the first
    /// fix): the map goes there once it does, within `ownAreaLooks`, unless
    /// a finger touched the map meanwhile — it stays where the viewer took it.
    private func awaitOwnArea() {
        guard locator?.permission == .allowed else { return }
        let touches = mvp.openingTouches
        mvp.ownAreaWait = Task { [weak self] in
            for _ in 0..<Self.ownAreaLooks {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self, !Task.isCancelled,
                      ((canvas as? MapboxCanvas)?.fingerWatch.touches ?? 0) == touches else { return }
                guard let place = locator?.currentPlace else { continue }
                canvas.setRegion(
                    MapRegion(center: place, span: Self.defaultRegion.span), animated: !launchArrival.isWaiting
                )
                return
            }
        }
    }

    /// How many quarter seconds the opening waits for the viewer's place.
    static let ownAreaLooks = 20

    /// The map leaves the viewer (`usageSessionEnd`): when, and where.
    func visitLeft() {
        mvp.ownAreaWait?.cancel()
        mvp.visits?.left(region: canvas.region, at: Date())
    }

    /// `post` was the heard post for `seconds` of the map's time (#2935's
    /// clock): heard for the visit once it reached `heardSeconds`.
    func visitHeard(_ post: PostID, seconds: TimeInterval) {
        guard seconds >= MapVisitOpening.heardSeconds else { return }
        mvp.visits?.heard(post)
    }

    /// `post` was opened from the map, or shown in its reader: heard.
    func visitOpened(_ post: PostID) {
        mvp.visits?.heard(post)
    }
}

extension LaunchArgument {
    /// `-map-visit-away <hours>` (#2938, Debug): the launch's visit opens as
    /// after that long away — `6` opens on the viewer's own area.
    static let mapVisitAway = LaunchArgument("-map-visit-away")
}
