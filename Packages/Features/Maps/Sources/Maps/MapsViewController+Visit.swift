import CoreLocation
import CoreModels
import LaunchArguments
import UIKit

// A new window every visit (#2938) on the map screen: a visit opens at the
// launch and back after `MapVisitOpening.newVisitAfter` away; its opening
// is decided once from the visits before (`MapVisits`) — where the map
// opens, the posts the three and the heard post keep out, each face's
// largest tier — and nothing of it moves anything until the next visit.
// Meanwhile the visit keeps what it heard and showed, and where it left
// the map.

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
        guard opening.opensOnOwnArea, !isGuestLocked else { return }
        if let region = opening.region(here: locator?.currentPlace, neighbourhood: Self.defaultRegion.span),
           MapVisitOpening.moves(from: canvas.region, to: region) {
            canvas.setRegion(region, animated: false)
        }
        if locator?.currentPlace == nil { awaitOwnArea() }
    }

    /// A visit begins at `now`: its opening decided once, the faces' tiers
    /// and the pick's posts set, the opening's faces to be read for #2935.
    @discardableResult
    private func beginVisit(at now: Date, isLaunch: Bool) -> MapVisitOpening? {
        guard let visits = mvp.visits else { return nil }
        mvp.visitIsLaunch = isLaunch
        mvp.openingTouches = (canvas as? MapboxCanvas)?.fingerWatch.touches ?? 0
        mvp.openingToRead = true
        return applyOpening(Self.debugAway(visits.begin(at: now), isLaunch: isLaunch))
    }

    /// The viewer became known after the opening, or changed (`MapVisits.reopen`):
    /// the visit is theirs, its opening read again from their own visits —
    /// the pick's posts and the faces' tiers at once; the map moves there
    /// only while no finger has touched it since the opening.
    private func visitViewerChanged() {
        guard let reopened = mvp.visits?.reopen() else { return }
        let opening = applyOpening(Self.debugAway(reopened, isLaunch: mvp.visitIsLaunch))
        let touched = ((canvas as? MapboxCanvas)?.fingerWatch.touches ?? 0) != mvp.openingTouches
        // ⚠️ NO MOVE TO WHERE THE MAP ALREADY IS: an app move holds the
        // faces' layout, and one held before any face was laid kept the map
        // empty (seen on the simulator).
        guard !touched, !isGuestLocked,
              let region = opening.region(here: locator?.currentPlace, neighbourhood: Self.defaultRegion.span),
              MapVisitOpening.moves(from: canvas.region, to: region)
        else { return }
        canvas.setRegion(region, animated: true)
        if opening.opensOnOwnArea, locator?.currentPlace == nil { awaitOwnArea() }
    }

    /// `opening` holds for the visit: the posts the pick keeps out, the
    /// faces' tiers.
    private func applyOpening(_ opening: MapVisitOpening) -> MapVisitOpening {
        mvp.visit = opening
        mvp.ownAreaWait?.cancel()
        (canvas as? MapboxCanvas)?.openVisit(heard: opening.recentlyHeard)
        applyVisitCeilings(atOpening: true)
        #if DEBUG
        let away = opening.away.map { "\(Int($0))s" } ?? "-"
        print("MAPMVP visit opens away=\(away) heard=\(opening.recentlyHeard.count) "
            + "seen=\(opening.seenLastVisit.count) own_area=\(opening.opensOnOwnArea ? 1 : 0)")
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
                canvas.setRegion(MapRegion(center: place, span: Self.defaultRegion.span), animated: true)
                return
            }
        }
    }

    /// How many quarter seconds the opening waits for the viewer's place.
    static let ownAreaLooks = 20

    /// The map leaves the viewer (`usageSessionEnd`): the faces on screen
    /// seen — a visit that never moved has had no rest since the viewer was
    /// known — then when, and where.
    func visitLeft() {
        mvp.ownAreaWait?.cancel()
        mvp.visitSeenDue?.cancel()
        if let mapbox = canvas as? MapboxCanvas { mvp.visits?.saw(mapbox.visitPostsOnScreen) }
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

    /// The map rested (`canvasDidRest`): once its faces have settled, the
    /// ones on screen are seen this visit.
    func visitMapRested() {
        mvp.visitSeenDue?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, let mapbox = canvas as? MapboxCanvas else { return }
            mvp.visits?.saw(mapbox.visitPostsOnScreen)
        }
        mvp.visitSeenDue = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.pillSettle, execute: work)
    }

    /// Each face's largest tier this visit (`MapVisitOpening.ceiling`): at
    /// the opening, every face's; later, only the faces not drawn yet — a
    /// face on screen never resizes for this. A face whose post's author
    /// (who, and when) has not landed waits for it as a dot, at most
    /// `MapVisitAgeWait.limit` (#2938): every visit, an install's first
    /// included, sizes its faces by their age before they show.
    func applyVisitCeilings(atOpening: Bool = false) {
        guard let mapbox = canvas as? MapboxCanvas, let visit = mvp.visit else { return }
        let authors = mvp.postAuthors, visits = mvp.visits, state = mvp, now = CACurrentMediaTime()
        mapbox.setFaceCeilings(atOpening: atOpening) { pin in
            let post = MapPostAuthors.base(of: pin.postID)
            let author = authors?.author(of: post)
            let waits = authors != nil && state.ageWait.waits(post, known: author != nil, now: now)
            let published = author?.publishedAt ?? visits?.publishedAt(post)
            let tier = visit.ceiling(for: pin.postID, publishedAt: published, likes: pin.likeCount)
            return MapFaceCeiling(tier: tier, awaitsAge: waits)
        }
        scheduleAgeWaitEnd(after: now)
    }

    /// The next face's wait for its age runs out: the faces take their size
    /// then, from what is known.
    private func scheduleAgeWaitEnd(after now: TimeInterval) {
        mvp.ageWaitEnd?.cancel()
        guard let end = mvp.ageWait.nextEnd(after: now) else { return }
        let work = DispatchWorkItem { [weak self] in self?.applyVisitCeilings() }
        mvp.ageWaitEnd = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (end - now), execute: work)
    }

    /// Authors landed (`MapPostAuthors.onChange`): their posts' dates kept
    /// for the next visits, and the faces not drawn yet take their age.
    func visitAuthorsLanded(_ posts: [PostID]) {
        guard let authors = mvp.postAuthors else { return }
        var dates: [PostID: Date] = [:]
        for post in posts {
            if let date = authors.author(of: post)?.publishedAt { dates[MapPostAuthors.base(of: post)] = date }
        }
        mvp.visits?.learn(dates)
        applyVisitCeilings()
    }
}

extension LaunchArgument {
    /// `-map-visit-away <hours>` (#2938, Debug): the launch's visit opens as
    /// after that long away — `6` opens on the viewer's own area.
    static let mapVisitAway = LaunchArgument("-map-visit-away")
}
