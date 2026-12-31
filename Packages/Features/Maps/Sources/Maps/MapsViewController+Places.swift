import CoreModels
import CoreNavigation
import Foundation
import UIKit

// The places on the map screen (#3103): in wide views each city or country is
// named under its face, the one in the reticle shows how many posts it holds
// and opens its page, City and Country posts show at their scale only, and
// the faces are grouped by city or by country (#3161, `MapFacesScene+Levels`).
// The canvas lays and draws the names (`MapboxCanvas+PlaceNames`); the screen
// knows the scale, the pins and the server's counts.

/// What the screen keeps for the places.
struct MapPlacesState {
    var scale = MapPlaceScale()
    var book = MapPlaceBook { CountryAtlas.shared.postArea(latitude: $0, longitude: $1) }
    /// The server's counts; nothing on a server that counts none.
    var counting: any MapPlaceCounting = MapPlaceCountsUnavailable()
    /// The map scale the place scale was read at.
    var zoomScale: Double?
    /// The counts asked for last: from when, by country or not, and at what
    /// time.
    var asked: (since: Date, isByCountry: Bool, at: Date)?
    /// The countries counted as far back as the last widening (#3238).
    var quiet: Set<String> = []
    var ask: Task<Void, Never>?
}

extension MapsViewController {
    /// The counts are asked again with the first answer past this: posts keep
    /// coming, and the place's page is read when it opens.
    static let placeCountsLifetime: TimeInterval = 15

    /// The places, once (`configureMapView`).
    func installPlaces() {
        guard let mapbox = canvas as? MapboxCanvas else { return }
        mapbox.placeNames.placeOf = { [weak self] marker in self?.place(of: marker) }
        mapbox.placeNames.onOpen = { [weak self] area in self?.openCounted(area) }
        mapbox.faces.heardLabelSize = { [weak mapbox] id in mapbox?.heardLabelSize(id) }
        mapbox.faces.levels.home = { [weak self, weak mapbox] id, level in
            guard let pin = (mapbox?.store.entry(id)?.marker as? MapAnnotation)?.pin,
                  let home = self?.mvp.places.book.home(of: pin, naming: level) else { return nil }
            return MapFaceHome(id: home.id, centre: home.centre.coordinate)
        }
        mapbox.faces.levels.author = { [weak self, weak mapbox] id in
            guard let pin = (mapbox?.store.entry(id)?.marker as? MapAnnotation)?.pin else { return nil }
            return self?.authorID(of: pin)
        }
        mapbox.faces.levels.onNamesStale = { [weak mapbox] in mapbox?.layPlaceNames() }
        viewModel.onAnswered = { [weak self] in self?.refreshPlaceCounts() }
        // The viewer's new post (#3108): its place counts it.
        viewModel.onPublished = { [weak self] in self?.refreshPlaceCounts(force: true) }
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (self: Self, _) in
            (self.canvas as? MapboxCanvas)?.layPlaceNames()
        }
    }

    // MARK: - The scale

    /// The map's scale changed under the camera: the City and Country posts
    /// come or go, and the names turn from cities to countries. A pan
    /// changes neither, however far north it goes: read on a zoom only.
    func placesFollowCamera() {
        let before = mvp.places.scale
        guard readPlaceScale(), before != mvp.places.scale else { return }
        reconcileMarkers()
        if before.naming != mvp.places.scale.naming { (canvas as? MapboxCanvas)?.layPlaceNames() }
    }

    /// Reads the place scale off the camera if it zoomed since. Whether it
    /// did.
    @discardableResult
    func readPlaceScale() -> Bool {
        let zoomScale = canvas.zoomScale
        guard zoomScale > 0 else { return false }
        if let last = mvp.places.zoomScale, abs(zoomScale / last - 1) < 0.005 { return false }
        mvp.places.zoomScale = zoomScale
        mvp.places.scale.follow(latitudeSpan: canvas.region.span.latitudeDelta)
        return true
    }

    // MARK: - Rings (#3161)

    /// The faces grouped by city, by country or not at all, as the scale
    /// says: before the markers follow it, so the level that goes folds with
    /// its own posts.
    func groupFaces() {
        guard let mapbox = canvas as? MapboxCanvas else { return }
        var grouping = MapFaceGrouping(level: mvp.places.scale.naming)
        if let level = grouping.level {
            grouping.byCloseness = level == .cities && !mvp.places.book.knowsCities
            // One person's posts: the server's counts are everyone's.
            if !grouping.byCloseness, viewModel.activeFilter == nil {
                grouping.places = mvp.places.book.counted(level)
            }
        }
        mapbox.faces.setGrouping(grouping)
    }

    /// Who published `pin`, once known.
    func authorID(of pin: MapPin) -> String? {
        mvp.postAuthors?.author(of: pin.postID)?.profileID.rawValue
    }

    /// Who posted what arrived: a ring shows one post an author.
    func ringAuthorsChanged() {
        guard mvp.places.scale.naming != nil else { return }
        if pins.values.contains(where: { $0.area != nil }) { reconcileMarkers() }
        (canvas as? MapboxCanvas)?.faces.dataChanged()
    }

    // MARK: - Names and counts

    /// The place `marker`'s post belongs to at this scale; nil in a street
    /// view, and in no named place. With one person's posts shown, the
    /// number is left out: it counts everyone's.
    func place(of marker: any MapMarker) -> MapPlaceBook.Place? {
        guard let naming = mvp.places.scale.naming, let pin = (marker as? MapAnnotation)?.pin,
              let place = mvp.places.book.place(of: pin, naming: naming) else { return nil }
        guard viewModel.activeFilter == nil else {
            return MapPlaceBook.Place(area: place.area, name: place.name, posts: nil)
        }
        return place
    }

    /// The counts for the period the map shows (#2980), asked again when it
    /// changed or they are old; `force`: now.
    func refreshPlaceCounts(force: Bool = false) {
        // By country, the window's counts and the last widening's: which
        // one a country says, `MapRecentWindow.byCountry` tells.
        let window = viewModel.window, isByCountry = viewModel.isShownByCountry
        let since = isByCountry ? window.since(step: 0) : viewModel.shownSince
        if !force, let asked = mvp.places.asked, asked.since == since, asked.isByCountry == isByCountry,
           Date().timeIntervalSince(asked.at) < Self.placeCountsLifetime { return }
        mvp.places.asked = (since, isByCountry, Date())
        mvp.places.ask?.cancel()
        mvp.places.ask = Task { [weak self, counting = mvp.places.counting] in
            var quiet: Set<String> = []
            var counts: [PostPlaceCount]?
            if isByCountry {
                async let inWindow = counting.placeCounts(since: since)
                async let further = counting.placeCounts(since: window.furthestSince)
                if let recent = await inWindow, let older = await further {
                    (counts, quiet) = MapRecentWindow.byCountry(recent: recent, older: older)
                }
            } else {
                counts = await counting.placeCounts(since: since)
            }
            guard let counts, !Task.isCancelled, let self else { return }
            mvp.places.quiet = quiet
            mvp.places.book.take(counts)
            groupFaces()
            guard let mapbox = canvas as? MapboxCanvas else { return }
            mapbox.faces.refreshHeardLabel()
            mapbox.layPlaceNames()
        }
    }

    /// The count's tap: its place's page, on the posts it counted.
    func openCounted(_ area: PostPlaceArea) {
        guard openGate.canOpen, offerSheet == nil, let link = Self.placeLink(of: area) else { return }
        let places = mvp.places
        let since = places.quiet.contains(area.id) ? viewModel.window.furthestSince : places.asked?.since
        openPlace(link, since)
    }

    /// `area`'s page: a country by its code, a city by its centre.
    nonisolated static func placeLink(of area: PostPlaceArea) -> PlaceLink? {
        switch area.kind {
        case .country:
            return area.countryCode.map { .country(code: $0) }
        case .city:
            guard let name = area.name else { return nil }
            return .city(
                latitude: area.latitude, longitude: area.longitude, name: name, countryCode: area.countryCode
            )
        }
    }

    /// Whether `marker`'s place is the one the count names: VoiceOver reads
    /// a place once.
    func isCounted(_ marker: any MapMarker) -> Bool {
        guard let counted = (canvas as? MapboxCanvas)?.placeNames.counted else { return false }
        return place(of: marker)?.area.id == counted.area.id
    }
}
