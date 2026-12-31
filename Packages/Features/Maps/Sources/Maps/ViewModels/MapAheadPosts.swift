import CoreModels
import Foundation

/// The posts past the screen's edges, for a glide to find where it stops
/// (#3213): a ring round the screen, asked once the map rests, and the screen
/// where a glide will stop, asked as the finger lifts.
///
/// ⚠️ KEPT APART FROM THE MAP'S OWN ANSWERS, never one wider question in their
/// place. The map's answer also says how far back a quiet view reaches
/// (`MapRecentWindow`), what the places' counts cover, where the reader
/// starts and what the device keeps: asked wider, a quiet view holds enough
/// recent posts further off, and loses the older ones it showed. So these are
/// only MORE markers, past what the map asked for, and leave it as it is.
@MainActor
final class MapAheadPosts {
    /// What a question is asked under, as the map's own.
    struct Terms: Equatable {
        var filter: MapFilter?
        var window: MapRecentWindow
        /// How far back the map's last answer reached.
        var shown: TimeInterval?
    }

    private struct Answer {
        let area: MapViewport
        let pins: [MapPin]
        /// How far back it reached.
        var period: TimeInterval?

        /// ⚠️ NO ANSWER SAYS IT WAS CUT (`QueryTileResponse` has its pins and a
        /// tile count, no more). One this full may have been, and does not
        /// tell what it lacks.
        var mayBeCut: Bool { pins.count >= MapAheadPosts.fullAnswer }
    }

    /// The ring's width, a share of the screen on each side.
    static let ring = 0.5
    /// The ring is asked again once less than this is left of it.
    static let least = 0.25

    /// The posts of an answer that may have been cut: the most the mock
    /// server ever sends. The real one caps each tile, at a number no answer
    /// gives: a tile's cut is then the same in the ring, in the stop's own
    /// answer and at rest, so the glide aims at what the rest will show.
    nonisolated static let fullAnswer = 400

    /// Posts arrived, or left.
    var onChange: (() -> Void)?
    private let ask: @MainActor (MapViewport, Terms) async -> [MapPin]?
    /// The map's own last answer.
    private var screen: Answer?
    private var around: Answer?
    private var arrival: Answer?
    private var aroundTask: Task<Void, Never>?
    private var arrivalTask: Task<Bool, Never>?

    init(ask: @escaping @MainActor (MapViewport, Terms) async -> [MapPin]?) {
        self.ask = ask
    }

    /// The posts past the map's own answer. A glide's stay, wherever the map
    /// asks on the way, till its rest is answered: none leaves mid-glide.
    var pins: [MapPin] {
        guard let screen else { return [] }
        let ahead = arrival?.pins ?? []
        guard let around, around.area.zoomLevel == screen.area.zoomLevel else { return ahead }
        let known = Set(ahead.map(\.postID))
        return ahead + around.pins.filter { !screen.area.contains($0) && !known.contains($0.postID) }
    }

    /// The map's own answer for `area` landed; at rest, the ring round it is
    /// asked for, unless the last still holds enough. Whether `pins` changed.
    func answered(_ area: MapViewport, pins found: [MapPin], atRest: Bool, _ terms: Terms) -> Bool {
        let before = pins.map(\.postID)
        screen = Answer(area: area, pins: found, period: terms.shown)
        if atRest {
            arrival = nil
            askAround(area, terms)
        }
        return pins.map(\.postID) != before
    }

    private func askAround(_ area: MapViewport, _ terms: Terms) {
        if let around, around.area.answers(area.grown(by: Self.least)) { return }
        // The window alone, never further back: older posts show in a quiet
        // view only, and which view the next one is, is not known.
        var window = terms.window
        window.widens = false
        let terms = Terms(filter: terms.filter, window: window, shown: terms.shown)
        aroundTask?.cancel()
        aroundTask = Task { [weak self, ask] in
            let ring = area.grown(by: Self.ring)
            guard let pins = await ask(ring, terms), !Task.isCancelled, let self else { return }
            around = Answer(area: ring, pins: pins)
            onChange?()
        }
    }

    /// The map will stop on `view`: whether every post that will stand in
    /// `near` there is known, asked for if need be. False: the server did not
    /// say, or another glide began.
    func arrives(at view: MapViewport, near: MapViewport, _ terms: Terms) async -> Bool {
        if knows(near, at: view) { return true }
        // Quiet here, quiet there likely: every period at once, one after
        // the other would come too late.
        var window = terms.window
        window.asksTogether = (terms.shown ?? 0) > MapRecentWindow.length
        let terms = Terms(filter: terms.filter, window: window, shown: terms.shown)
        arrivalTask?.cancel()
        let task = Task { [weak self, ask] in
            guard let pins = await ask(view, terms), !Task.isCancelled, let self else { return false }
            arrival = Answer(area: view, pins: pins)
            onChange?()
            return true
        }
        arrivalTask = task
        return await task.value
    }

    /// Whether every post that will stand in `near`, the map at rest on
    /// `view`, is on the map already.
    func knows(_ near: MapViewport, at view: MapViewport) -> Bool {
        guard let screen else { return false }
        if screen.area.answers(near) { return !screen.mayBeCut }
        guard let around, around.area.answers(near), !isCut(around, against: screen) else { return false }
        // Nor what a quiet country shows (#3238): each reaches back its own.
        guard !MapRecentWindow.isByCountry(view) else { return false }
        // The ring holds the window's posts. A view with fewer than the floor
        // reaches further back, and shows some the ring does not hold.
        let there = Set((screen.pins + around.pins).filter { view.contains($0) }.map(\.postID))
        return there.count >= MapRecentWindow.floor
    }

    /// Whether the ring was cut, as far as it shows: as full as an answer
    /// gets, or without a post the screen inside it holds. The screen's older
    /// posts say nothing: the ring never asks for them.
    private func isCut(_ ring: Answer, against screen: Answer) -> Bool {
        if ring.mayBeCut { return true }
        guard (screen.period ?? 0) <= MapRecentWindow.length else { return false }
        let held = Set(ring.pins.map(\.postID))
        return screen.pins.contains { ring.area.contains($0) && !held.contains($0.postID) }
    }

    /// The filter or the visit's window changed: what was asked is not what
    /// the map shows any more. Whether posts left: the caller tells
    /// (`onChange`) unless a diff of the map's own does, or their markers stay
    /// drawn past the edges.
    func forget() -> Bool {
        let held = !pins.isEmpty
        aroundTask?.cancel()
        arrivalTask?.cancel()
        aroundTask = nil
        arrivalTask = nil
        screen = nil
        around = nil
        arrival = nil
        return held
    }
}

extension MapViewport {
    /// This area with `share` of its size more on each side, at the same
    /// server zoom. One that would cross the antimeridian takes every
    /// longitude, as `make` does.
    func grown(by share: Double) -> MapViewport {
        let up = (neLat - swLat) * share, out = (neLng - swLng) * share
        let wraps = swLng - out < -180 || neLng + out > 180
        return MapViewport(
            swLat: max(-90, swLat - up), swLng: wraps ? -180 : swLng - out,
            neLat: min(90, neLat + up), neLng: wraps ? 180 : neLng + out, zoomLevel: zoomLevel
        )
    }
}
