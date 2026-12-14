import CoreLocation
import CoreModels
import DesignSystem
import FeedInterface
@preconcurrency import MapboxMaps
import UIKit

// "Next" in the reader (#2926, `-map-mvp`): a post opened from the map goes
// on through the posts around it, then ring by ring (`MapReaderTrail`), a
// place title at each seam (#2927). No counter, no "last one", no end card:
// for adults it goes on; for 13–17 it ends in the city, its last post titled
// "That's all around here", a swipe up there only rebounding. A close lands
// the map on the post watched last — a cut there when it is far, never a
// flight.

/// A reader opened from the map (#2926): its trail, the posts it fetched,
/// their places, its seams' clock, the post in front, and where it ended.
/// Opened from a row face (#2934), its queue across the row's people
/// instead of a trail.
@MainActor
final class MapReaderSession {
    /// A face's reader: the posts around it, ring by ring.
    var trail: MapReaderTrail?
    /// A row face's reader: that person's posts, then the next people's.
    var stories: MapRowStoryQueue?
    /// The post it opened on.
    let opened: PostID
    let isMinor: Bool
    /// The posts the trail may serve, by id: the map's and the rings'.
    var pins: [PostID: MapPin]
    /// Each post's place, once named.
    var areas: [PostID: MapArea] = [:]
    var clock = MapSeamClock()
    weak var title: MapSeamTitleView?
    /// The post in front now: what a close lands on.
    var front: PostID?
    /// The trail's last post, once it ended.
    var end: PostID?
    var pendingTitle: DispatchWorkItem?
    /// The reader's screen, which a close's picture is read from.
    weak var screen: UIViewController?

    init(trail: MapReaderTrail, isMinor: Bool, pins: [PostID: MapPin]) {
        self.trail = trail
        opened = trail.opened.id
        self.isMinor = isMinor
        self.pins = pins
    }

    init?(stories: MapRowStoryQueue, isMinor: Bool) {
        guard let first = stories.firstPage.first else { return nil }
        self.stories = stories
        opened = first
        self.isMinor = isMinor
        pins = [:]
    }

    /// Every post served so far, in order.
    var served: [PostID] { trail?.served.map(\.id) ?? stories?.served.map(\.id) ?? [] }
}

extension MapsViewController {
    /// The posts on the reader's first page, after the face's own.
    static let readerFirstPage = 4
    /// The posts asked at a time as the viewer nears the end.
    static let readerBatch = 3
    /// What a minor's last post says.
    static let readerEndTitle = "That's all around here"
    /// Where the reader's title rides: on its top bar's line, between the
    /// back chevron and the bar's trailing items, as a screen's title would.
    static let readerTitleTop: CGFloat = 6
    static let readerTitleSide: CGFloat = 64

    /// The posts a face opens (`openAnnotation`): with the flag on, the
    /// face's post, the ones it hides, then the first posts around it — the
    /// reader asks for the rest (`readerOnward`); off, the face's posts.
    func readerPostIDs(opening ids: [PostID]) -> [PostID] {
        mvp.reader = nil
        guard MapFlags.mvp, let first = ids.first, let opened = pins[first] else { return ids }
        // Less what the viewer corrected away (#2928).
        let around = correctedPins(Array(pins.values)).filter(isInUnlockedCountry)
        let minor = mvp.isMinor()
        var trail = MapReaderTrail(
            opened: readerCandidate(opened), hidden: ids.dropFirst().compactMap { pins[$0] }.map(readerCandidate),
            around: around.map(readerCandidate), start: MapReaderTrail.area(around: canvas.visibleRect),
            limits: minor ? .minor : .adult
        )
        let page = trail.served.map(\.id) + trail.next(count: Self.readerFirstPage)
        mvp.reader = MapReaderSession(trail: trail, isMinor: minor, pins: pins)
        return page
    }

    /// How the reader goes on past its first page: nil without one. The
    /// row's stories end with a rebound (#2934), as a minor's trail does.
    func readerOnward() -> SnapFeedOnward? {
        guard let session = mvp.reader else { return nil }
        return SnapFeedOnward(
            next: { [weak self] _ in await self?.readerNext() }, endRebounds: session.isMinor || session.stories != nil
        )
    }

    func readerCandidate(_ pin: MapPin) -> MapReaderTrail.Candidate {
        MapReaderTrail.Candidate(
            id: pin.postID, author: mvp.postAuthors?.author(of: pin.postID)?.profileID, kind: pin.kind,
            score: Double(pin.likeCount), isUnseen: mvp.seenPosts?.isSeen(pin.postID) != true,
            watchedRecently: mvp.seenPosts?.wasWatched(pin.postID) == true,
            point: MapPoint(CLLocationCoordinate2D(latitude: pin.latitude, longitude: pin.longitude)),
            city: pin.place?.name
        )
    }

    /// The next posts: the ring's, else the next ring's — fetched as the map
    /// fetches its tiles — while the trail may widen; nil once it ended.
    func readerNext() async -> [PostID]? {
        guard let session = mvp.reader else { return nil }
        if session.stories != nil { return await storiesNext(session) }
        guard var trail = session.trail else { return nil }
        var batch = trail.next(count: Self.readerBatch)
        session.trail = trail
        while batch.isEmpty, trail.canWiden {
            let box = MapReaderTrail.box(ring: trail.ring + 1, around: trail.start)
            // Not read: the feed asks again on its next approach.
            guard let found = await viewModel.pins(in: Self.viewport(of: box)) else { return [] }
            guard mvp.reader === session else { return nil }
            let open = correctedPins(found).filter(isInUnlockedCountry)
            for pin in open where session.pins[pin.postID] == nil { session.pins[pin.postID] = pin }
            trail = session.trail ?? trail
            trail.widen(with: open.map(readerCandidate))
            batch = trail.next(count: Self.readerBatch)
            session.trail = trail
        }
        guard !batch.isEmpty else {
            readerEnded(session)
            return nil
        }
        // The places of what comes next, before it shows.
        Task { [weak self] in
            for post in batch { _ = await self?.readerArea(of: post, in: session) }
        }
        return batch
    }

    /// The flat map's `box` as the tiles' query asks it.
    static func viewport(of box: MapRect) -> MapViewport {
        let northWest = MapPoint(x: box.minX, y: box.minY).coordinate
        let southEast = MapPoint(x: box.maxX, y: box.maxY).coordinate
        return MapViewport.make(
            centerLat: (northWest.latitude + southEast.latitude) / 2,
            centerLng: MapPoint(x: box.midX, y: box.midY).coordinate.longitude,
            latitudeSpan: northWest.latitude - southEast.latitude,
            longitudeSpan: box.width / WebMercator.worldSide * 360
        )
    }

    /// The trail ended: a minor's last post wears the end's title.
    func readerEnded(_ session: MapReaderSession) {
        session.end = session.served.last
        // The row's stories end with a rebound, and no title (#2934).
        guard session.stories == nil else { return }
        if session.isMinor, let end = session.end, session.front == end { session.title?.show(Self.readerEndTitle) }
    }

    /// The reader opened: its title over it, and the post in front followed.
    /// Nothing with the flag off.
    func attachReader(to reader: UIViewController?) {
        guard MapFlags.mvp, let reader, let session = mvp.reader else { return }
        session.screen = reader
        let title = MapSeamTitleView()
        title.pin(in: reader.view, top: Self.readerTitleTop, side: Self.readerTitleSide)
        session.title = title
        // The opened post is watched from the start.
        readerShows(session.opened)
        (reader as? any SnapFeedActivePostReporting)?.onActivePostChange = { [weak self] post in
            self?.readerShows(post)
        }
    }

    /// `post` is in front in the reader: watched, the close's landing, and a
    /// seam's title when it comes from a new place.
    private func readerShows(_ post: PostID) {
        mvp.seenPosts?.markWatched(post)
        guard let session = mvp.reader, session.front != post else { return }
        let before = session.front
        session.front = post
        session.pendingTitle?.cancel()
        session.clock.withdraw()
        // The row's stories (#2934): the ring shortens, a person's seam says
        // their name; no place titles.
        if session.stories != nil { return storiesShows(post, in: session) }
        if session.isMinor, post == session.end {
            session.title?.show(Self.readerEndTitle)
            return
        }
        guard let before else { return }
        Task { [weak self] in
            guard let self, let from = await readerArea(of: before, in: session),
                  let to = await readerArea(of: post, in: session), session.front == post,
                  let title = MapSeam.readerTitle(from: from, to: to, metres: readerMetres(before, post, in: session))
            else { return }
            readerSeam(title, on: post, in: session)
        }
    }

    /// A seam's title on `post`: now, or once the clock allows if the viewer
    /// is still on it.
    private func readerSeam(_ title: String, on post: PostID, in session: MapReaderSession) {
        switch session.clock.offer(title, now: Date()) {
        case .show:
            session.title?.show(title)
        case .wait(let until):
            let work = DispatchWorkItem { [weak session] in
                guard let session, session.front == post, let due = session.clock.due(now: Date()) else { return }
                session.title?.show(due)
            }
            session.pendingTitle = work
            DispatchQueue.main.asyncAfter(deadline: .now() + max(0, until.timeIntervalSinceNow), execute: work)
        }
    }

    /// `post`'s place: named once, its city the pin's when the namer has none.
    private func readerArea(of post: PostID, in session: MapReaderSession) async -> MapArea? {
        if let known = session.areas[post] { return known }
        guard let pin = session.pins[post] else { return nil }
        let coordinate = CLLocationCoordinate2D(latitude: pin.latitude, longitude: pin.longitude)
        let named = await mvp.areaNamer?.area(at: coordinate)
        let city = named?.city ?? pin.place?.name
        guard named?.neighbourhood != nil || city != nil else { return nil }
        let area = MapArea(neighbourhood: named?.neighbourhood, city: city)
        session.areas[post] = area
        return area
    }

    private func readerMetres(_ from: PostID, _ to: PostID, in session: MapReaderSession) -> Double {
        guard let one = session.pins[from], let other = session.pins[to] else { return 0 }
        return CLLocation(latitude: one.latitude, longitude: one.longitude)
            .distance(from: CLLocation(latitude: other.latitude, longitude: other.longitude))
    }

    /// Where a close lands (#2926): the face of the post watched last, when
    /// it is drawn as a face now; nil, the face that opened the reader. The
    /// row's stories (#2934): the row face of the person in front.
    func readerLanding() -> MapHeroAnchor? {
        guard MapFlags.mvp, let session = mvp.reader else { return nil }
        if session.stories != nil { return storiesLanding(session) }
        guard let post = session.front, let mapbox = canvas as? MapboxCanvas,
              let marker = displayed[Self.singleIdentity(post)], mapbox.markerFrame(for: marker) != nil
        else { return nil }
        return .marker(marker)
    }

    /// The map is back from the reader (`viewDidAppear`): it rests on the
    /// post watched last. Off the screen, the map CUTS there (#2923's cut,
    /// never a flight) and the seam at its rest names the place (#2927);
    /// the centre's weight in the top three's pick (#2766) hands it the halo
    /// and the sound (#2793).
    func readerDidClose() {
        guard MapFlags.mvp, let session = mvp.reader else { return }
        mvp.reader = nil
        session.pendingTitle?.cancel()
        session.title?.clear()
        if session.stories != nil { return storiesDidClose(session) }
        guard let last = session.front, last != session.opened, readerLanding()?.marker == nil,
              let pin = session.pins[last] else { return }
        let centre = CLLocationCoordinate2D(latitude: pin.latitude, longitude: pin.longitude)
        guard !canvas.visibleRect.contains(MapPoint(centre)) else { return }
        if let mapbox = canvas as? MapboxCanvas, mapbox.style.isCalm {
            mapbox.calmCut(to: CameraOptions(center: centre, zoom: mapbox.map.cameraState.zoom))
        } else {
            var camera = canvas.camera
            camera.centerCoordinate = centre
            canvas.setCamera(camera, motion: .instant)
        }
    }
}
