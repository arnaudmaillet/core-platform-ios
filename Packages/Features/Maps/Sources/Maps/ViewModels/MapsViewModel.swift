import CoreModels
import CoreNetworking
import CoreStorage
import Foundation
import LaunchArguments
import LocalStore

/// Owns the map's pin state and turns each settled viewport into the minimal
/// annotation diff the view controller applies. The view controller stays a
/// thin map dispatcher: it reports viewport changes in and applies diffs out,
/// holding no query or diffing logic of its own.
///
/// Concurrency: a new viewport supersedes any in-flight query (a fast pan fires
/// several), so a slow response that lost the race is dropped rather than
/// clobbering fresher pins. Fail-open by contract — a failed query keeps the
/// current pins and never surfaces as a blocking error. Repeated failures are
/// SAID, once, out of the way (`onRepeatedQueryFailure`, #798).
@MainActor
public final class MapsViewModel {
    private let repository: any GeoDiscoveryProviding
    /// Runs over every tile response before it reaches the diff — the mock
    /// place decoration (`MapMockPlaces.decorate`), when the composition
    /// root turned it on. Identity by default, which is what tests and the
    /// fleet get: pins exactly as the wire sent them.
    private let decorate: ([MapPin]) -> [MapPin]
    /// The pins of the last viewports on the device (#893): what a cold
    /// start puts on the map before the first answer. Nil keeps the map in
    /// memory only (tests, previews).
    private let localCache: MapPinsLocalCache?

    /// The viewer's posts the tiles have yet to hold (#3108): on the map at
    /// once, where they are and when what the map shows would hold them.
    private let justPublished: JustPublishedPosts?
    private var publishedObservation: StoreObservation?
    /// A post was published, before its pin is among the map's.
    var onPublished: (() -> Void)?

    /// Authoritative id → pin state; the diff is computed against this.
    private var pins: [PostID: MapPin] = [:]
    private var queryTask: Task<Void, Never>?
    /// Bumped by every query: an answer for an older one is dropped, even one
    /// that outran its cancellation (#2758).
    private var queryGeneration = 0
    /// The answers had, per zoom band and area: a level already seen shows
    /// at once (#2758). The unfiltered map's only.
    private var answers = MapAnswerCache()
    /// The last settled viewport, so a filter change re-queries in place
    /// without waiting for the next pan.
    private var lastViewport: MapViewport?
    /// The row's selection as a filter (#2703: one person, or `nil` for
    /// everyone). Applied to every query until changed.
    public private(set) var activeFilter: MapFilter?
    /// Everyone's pins as they were when a person was selected: put back at
    /// once on deselection, before the query answers (#2712).
    private var everyonePins: [PostID: MapPin]?
    /// The recent posts the map shows (#2980): its edge set at the visit's
    /// opening (`openWindow`), held till the next.
    public private(set) var window = MapRecentWindow(openedAt: Date())

    /// The period the last answer was for: the window's, or the widening a
    /// quiet view reached.
    private var shownPeriod: TimeInterval?
    /// Whether each country reached as far back as it needed (#3238).
    private(set) var isShownByCountry = false
    /// The earliest publication time of the posts shown now (#3103): what a
    /// place's count covers too.
    public var shownSince: Date {
        window.openedAt.addingTimeInterval(-(shownPeriod ?? MapRecentWindow.length))
    }
    /// An answer landed, its pins applied (#3103).
    var onAnswered: (() -> Void)?
    /// The posts past the screen's edges, for a glide's end (#3213).
    private(set) lazy var ahead: MapAheadPosts = makeAhead()

    /// The annotation mutations to apply. Emitted only when non-empty.
    public var onDiff: ((MapAnnotationDiff) -> Void)?
    /// The tile count for the last successful query — a "viewport too wide"
    /// telemetry/hint signal, not an error.
    public var onTileCount: ((Int) -> Void)?
    /// Fires ONCE when `failureReportThreshold` queries in a row have failed,
    /// and not again until a query succeeds (#798). The screen shows a toast.
    ///
    /// ⚠️ A FAILED QUERY USED TO VANISH. Fail-open is right for one — a pan
    /// keeps the pins it has and the next settle asks again — but a map whose
    /// every query fails looks exactly like a map of a place where nothing
    /// was posted: empty, calm, and lying. One failure is noise (a superseded
    /// request, a dropped packet); two in a row is the network, and the viewer
    /// is told. Once: a toast on every pan of a dead connection would be a
    /// nag, and it says nothing the first one did not.
    ///
    /// Hands over the toast's words (#794): "You’re offline" or "That took
    /// too long" when that is why the last query failed,
    /// `repeatedFailureMessage` otherwise. Toast copy: short, no trailing
    /// period, and no "Try again" — the next pan retries by itself.
    public var onRepeatedQueryFailure: ((String) -> Void)?
    /// What the toast says when the map failed with the device online.
    nonisolated static let repeatedFailureMessage = "Couldn't load the map"
    /// How many failed queries in a row make `onRepeatedQueryFailure` fire.
    nonisolated static let failureReportThreshold = 2
    /// Failed queries since the last success. A CANCELLED query is neither:
    /// a newer viewport superseded it, which says nothing about the network.
    private(set) var consecutiveQueryFailures = 0
    /// Whether this run of failures has been reported already.
    private var reportedFailureRun = false

    public convenience init(
        repository: any GeoDiscoveryProviding,
        decorate: @escaping ([MapPin]) -> [MapPin] = { $0 }
    ) {
        self.init(repository: repository, decorate: decorate, localCache: nil)
    }

    init(
        repository: any GeoDiscoveryProviding,
        decorate: @escaping ([MapPin]) -> [MapPin] = { $0 },
        localCache: MapPinsLocalCache?,
        justPublished: JustPublishedPosts? = nil
    ) {
        self.repository = repository
        self.decorate = decorate
        self.localCache = localCache
        self.justPublished = justPublished
        publishedObservation = justPublished?.observe { [weak self] in self?.publishedChanged() }
    }

    // MARK: - The viewer's new posts (#3108)

    /// One was published, or deleted. The answers kept are from before it.
    private func publishedChanged() {
        answers.removeAll()
        if justPublished?.awaited(on: .map).isEmpty == false { onPublished?() }
        // One deleted, or put back, that only `ahead` holds makes no diff of
        // the map's own.
        if !apply(Array(pins.values)), !ahead.pins.isEmpty { ahead.onChange?() }
    }

    /// `incoming` with the viewer's new posts in it, once each: the tile's
    /// own pin when it holds one already. One deleted here goes, whichever
    /// answer holds it.
    private func withPublished(_ incoming: [MapPin]) -> [MapPin] {
        guard let justPublished else { return incoming }
        let held = incoming.filter {
            !justPublished.isWithheld($0.postID) && (!$0.isJustPublished || justPublished.contains($0.postID))
        }
        let known = Set(held.map(\.postID))
        let awaited = justPublished.awaited(on: .map).filter { entry in
            !known.contains(entry.post.id) && activeFilter?.holds(entry.author.id) != false
        }
        let new = decorate(awaited.compactMap(MapPin.init(published:)).filter { lastViewport?.contains($0) == true })
        return (held + new).map { $0.justPublished(justPublished.rank(of: $0.postID)) }
    }

    /// Puts the pins of the last viewports back on the map (#893): what the
    /// map opens on at a cold start, offline included, before its first
    /// query answers. That answer then revalidates them in place: the diff
    /// keeps the pins it confirms, and a failed query keeps them all
    /// (fail-open). Only on an empty, unfiltered map: a stored pin is the
    /// unfiltered map's, and never overrules an answer already shown.
    func restoreStoredPins() {
        guard pins.isEmpty, activeFilter == nil,
              let stored = localCache?.stored(), !stored.isEmpty else { return }
        apply(decorate(stored))
    }

    /// The map settled on a new viewport (debounced by the caller). Cancels any
    /// in-flight query and starts a fresh one.
    public func viewportChanged(_ viewport: MapViewport) { viewportChanged(viewport, atRest: false) }

    func viewportChanged(_ viewport: MapViewport, atRest: Bool) {
        lastViewport = viewport
        query(viewport, atRest: atRest)
    }

    /// The row's selection changed. Re-queries the current viewport under
    /// the new filter; the resulting diff removes the pins that fell out and
    /// adds the ones that qualify. Before the first settle there is no
    /// viewport yet — the pending filter still applies to the first query.
    ///
    /// ⚠️ THE MAP CHANGES AT THE TAP, NOT AT THE ANSWER (the owner,
    /// 2026-12-04, #2712: the sort waited for the flight's end): selecting a
    /// person keeps, at once, the pins standing on their posts (`posts`, the
    /// spots the selection located; a pin carries no author on the wire);
    /// deselecting puts everyone's pins back at once. The query then
    /// refines either.
    public func filterChanged(_ filter: MapFilter?, showing posts: [MapAuthorPost] = []) {
        guard filter != activeFilter else { return }
        if filter != nil, activeFilter == nil { everyonePins = pins }
        activeFilter = filter
        isShownByCountry = false
        let left = ahead.forget()
        var moved = false
        if filter != nil, !posts.isEmpty {
            let spots = Set(posts.map { Self.spot($0.latitude, $0.longitude) })
            moved = apply(pins.values.filter { spots.contains(Self.spot($0.latitude, $0.longitude)) })
        } else if filter == nil, let everyone = everyonePins {
            everyonePins = nil
            moved = apply(Array(everyone.values))
        }
        if left, !moved { ahead.onChange?() }
        guard let viewport = lastViewport else { return }
        query(viewport)
    }

    /// A visit opens at `date` (#2980, #2938's two clocks): the window's
    /// edge is measured from it till the next opening. The answers had are
    /// another window's: forgotten, and the map asked again where it is.
    public func openWindow(at date: Date) {
        let opened = MapRecentWindow(openedAt: date)
        guard opened != window else { return }
        window = opened
        isShownByCountry = false
        answers.removeAll()
        if ahead.forget() { ahead.onChange?() }
        guard let viewport = lastViewport else { return }
        query(viewport)
    }

    /// `viewport`'s pins, as the map's query reads them, the map left as it
    /// is (#2926: the reader's next ring); nil when they could not be read.
    func pins(in viewport: MapViewport) async -> [MapPin]? {
        guard let result = try? await repository.queryTile(viewport, filter: nil, window: window) else { return nil }
        return decorate(result.pins)
    }

    private func makeAhead() -> MapAheadPosts {
        let repository = self.repository
        return MapAheadPosts { [weak self] area, terms in
            guard let found = try? await repository.queryTile(area, filter: terms.filter, window: terms.window)
            else { return nil }
            return self?.decorate(found.pins)
        }
    }

    /// The posts past the map's own (`ahead`), less those deleted here.
    var aheadPins: [MapPin] {
        ahead.pins.filter { pins[$0.postID] == nil && justPublished?.isWithheld($0.postID) != true }
    }

    /// The map will stop on `view` (#3213): whether the posts to stand in
    /// `near` there are known, asked for if need be.
    func arrives(at view: MapViewport, near: MapViewport) async -> Bool {
        await ahead.arrives(at: view, near: near, aheadTerms)
    }

    private var aheadTerms: MapAheadPosts.Terms {
        MapAheadPosts.Terms(filter: activeFilter, window: window, shown: shownPeriod)
    }

    /// A post's spot, to a micro-degree: a pin and its post share it.
    private static func spot(_ latitude: Double, _ longitude: Double) -> String {
        String(format: "%.6f,%.6f", latitude, longitude)
    }

    /// Asks for `viewport`'s pins, the older query cancelled — while the map
    /// moves too (#2758). The pins land first, with the like counts already
    /// known; the fresh counts follow and only refine the faces' priority.
    private func query(_ viewport: MapViewport, atRest: Bool = false) {
        queryTask?.cancel()
        queryGeneration += 1
        let generation = queryGeneration
        let filter = activeFilter
        let recent = self.window
        // The unfiltered map is what the device keeps (#893), as the viewer
        // here before the query: an answer for someone who left is dropped.
        let writer = filter == nil ? localCache?.viewer : nil
        // A level already seen shows its faces at once; the query refreshes.
        if filter == nil, let seen = answers.pins(for: viewport) {
            let shown = turned(decorate(seen), over: viewport)
            // The map may turn again before the server answers.
            isShownByCountry = MapRecentWindow.isByCountry(viewport)
            apply(shown)
        } else if justPublished?.awaited(on: .map).isEmpty == false {
            // The viewer's new post does not wait for the answer.
            apply(Array(pins.values))
        }
        #if DEBUG
        MapZoomTimeline.mark("query sent", "z=\(viewport.zoomLevel)")
        #endif
        queryTask = Task { [weak self] in
            guard let self else { return }
            let result: TileResult
            #if DEBUG
            let started = ContinuousClock.now
            #endif
            do {
                result = try await self.repository.queryTile(viewport, filter: filter, window: recent)
            } catch {
                // Fail-open (TIER-1): keep the pins we have, drop this attempt.
                // Counted unless it was superseded rather than failed (#798).
                guard !Task.isCancelled, !(error is CancellationError) else { return }
                self.recordQueryFailure(error)
                return
            }
            // A newer query owns the map: this answer is stale, whatever its
            // timing (#2758).
            guard !Task.isCancelled, generation == self.queryGeneration else { return }
            // A query that came back ends the run of failures: the next run
            // is reported afresh.
            self.consecutiveQueryFailures = 0
            self.reportedFailureRun = false
            #if DEBUG
            let answered = ContinuousClock.now
            MapZoomTimeline.mark("tile answered", "pins=\(result.pins.count)")
            #endif
            // The device keeps the answer at once (#893) — and again with the
            // fresh counts (`refineLikes`): a cold start never waits on them.
            if let writer {
                self.localCache?.record(result.pins, in: viewport, as: writer)
            }
            if filter == nil { self.answers.record(result.pins, for: viewport) }
            // Stand-in place tags on the mock corpus, until the wire can
            // carry them (BACKEND_GAPS §18) — identity unless the
            // composition root injected the decoration.
            let pins = self.decorate(result.pins)
            #if DEBUG
            // `-maps-query-log`: what one tile query costs — the round trip
            // (the mock's whole-corpus walk included) and the place
            // decoration, on the main actor — against how many pins came back.
            // To stderr: unbuffered, so a detached `--stderr` sink is live.
            if LaunchArgument.mapsQueryLog.isPassed() {
                let ms = { (duration: Duration) in
                    Double(duration.components.attoseconds) / 1e15 + Double(duration.components.seconds) * 1000
                }
                let line = String(
                    format: "[query] pins=%d rpc_ms=%.2f decorate_ms=%.2f lng_span=%.1f period_h=%.0f\n",
                    result.pins.count, ms(answered - started), ms(ContinuousClock.now - answered),
                    viewport.neLng - viewport.swLng, (result.period ?? 0) / 3600
                )
                FileHandle.standardError.write(Data(line.utf8))
            }
            #endif
            self.justPublished?.answered(result.pins.map(\.postID), on: .map)
            self.shownPeriod = result.period
            let shown = result.isByCountry ? self.turned(pins, over: viewport) : pins
            self.isShownByCountry = result.isByCountry
            let moved = self.ahead.answered(viewport, pins: pins, atRest: atRest, self.aheadTerms)
            if !self.apply(shown), moved { self.ahead.onChange?() }
            self.onTileCount?(result.tileCount)
            self.onAnswered?()
            await self.refineLikes(of: result.pins, for: viewport, writer: writer, generation: generation)
        }
    }

    /// The fresh like counts, after the pins (#2758): applied as updates of
    /// the pins they change — a count already known changes nothing, so the
    /// faces don't reshuffle when the counts land. The device keeps the
    /// refined answer over the first one (#893).
    private func refineLikes(
        of pins: [MapPin], for viewport: MapViewport, writer: LocalStoreViewer?, generation: Int
    ) async {
        let refined = await repository.refineLikes(pins)
        guard !Task.isCancelled, generation == queryGeneration else { return }
        #if DEBUG
        MapZoomTimeline.mark("likes answered", "pins=\(refined.count)")
        #endif
        if let writer { localCache?.record(refined, in: viewport, as: writer) }
        if activeFilter == nil { answers.record(refined, for: viewport) }
        apply(turned(decorate(refined), over: viewport))
    }

    /// `found` over `viewport`, and in a country view the posts already there
    /// outside it (#3238).
    ///
    /// ⚠️ A GLOBE THAT TURNS SENDS NO POST AWAY. The areas it asks for go from
    /// a third of the world to all of it and back: the same posts left and
    /// came at each swipe, about 1,200 cards a minute built again. What a
    /// country shows no longer depends on the view (`MapRecentWindow
    /// .byCountry`), so they are still right, and there when it comes back.
    private func turned(_ found: [MapPin], over viewport: MapViewport) -> [MapPin] {
        guard isShownByCountry, MapRecentWindow.isByCountry(viewport) else { return found }
        let known = Set(found.map(\.postID))
        return found + pins.values.filter { !viewport.contains($0) && !known.contains($0.postID) }
    }

    /// One more failed query in a row; reported when the run reaches the
    /// threshold, and only the first time it does.
    private func recordQueryFailure(_ error: any Error) {
        consecutiveQueryFailures += 1
        guard consecutiveQueryFailures >= Self.failureReportThreshold, !reportedFailureRun else { return }
        reportedFailureRun = true
        onRepeatedQueryFailure?(FailureCopy.title(for: error, fallback: Self.repeatedFailureMessage))
    }

    /// Reconciles the authoritative state with `incoming` and emits the diff.
    /// Whether anything changed.
    @discardableResult
    private func apply(_ incoming: [MapPin]) -> Bool {
        let diff = MapAnnotationDiffer.diff(from: pins, to: withPublished(incoming))
        guard !diff.isEmpty else { return false }
        for pin in diff.removed { pins[pin.postID] = nil }
        for pin in diff.added { pins[pin.postID] = pin }
        for pin in diff.updated { pins[pin.postID] = pin }
        onDiff?(diff)
        return true
    }

    #if DEBUG
    var pinCount: Int { pins.count }
    #endif
}
