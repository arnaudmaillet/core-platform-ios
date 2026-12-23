import Connect
import CoreContracts
import CoreModels
import CoreNetworking
import Foundation

/// The map as the server will keep it (#3101, core-platform-backend#1014):
/// each post at its author's level, under the ceilings of its author's
/// profile, for whoever is reading.
///
/// ⚠️ **ONE ANSWER PER POST, `shown(_:)`, FOR EVERY SURFACE**: the tiles, a
/// place's page, the counts and the placements. A surface that worked out a
/// point of its own would be the one that gives an address away.
extension MockGeoDiscoveryService {
    /// What a profile's owner allows others to see of its posts' places.
    public typealias PlaceRules = @Sendable (_ profileID: String) -> PostPlaceRules

    /// No ceiling: what a profile that never touched its settings has.
    public static let openRules: PlaceRules = { _ in
        PostPlaceRules(isMinor: false, isCityLevel: false, isGhost: false, serverKeepsLevels: true)
    }

    /// A post on the map, or in a place's page, as its reader may see it.
    struct ShownPost {
        let postID: String
        let authorID: String
        let caption: String
        let publishedAtMS: Int64
        /// Empty: a text post, the wire's "no cover".
        let thumbnailURL: String
        let point: PostPlacePoint
    }

    // MARK: - Where a post shows

    /// The seeded post at `index` for `readers`; nil when it is on no map of
    /// theirs. The author sees their own choice, everyone else no finer than
    /// the author's profile allows.
    func shown(
        _ post: MockSocialDataset.PostRecord, at index: Int, to readers: [String]
    ) -> PostPlacePoint? {
        let exact = position(of: post, at: index)
        return shown(
            by: post.authorProfileID, at: levels[post.postID] ?? .standard,
            latitude: exact.lat, longitude: exact.lng, to: readers
        )
    }

    /// A post published this session (#2216, #3101), of any kind. An exact
    /// place held back (#3104) shows around its neighbourhood, to its author
    /// too: their map says what others see.
    func shown(_ record: MockPostStore.DraftRecord, to readers: [String]) -> PostPlacePoint? {
        guard let place = record.place, let level = record.level(at: postStore?.nowMS ?? .max) else { return nil }
        return shown(
            by: record.profileID, at: level, latitude: place.latitude, longitude: place.longitude,
            to: readers
        )
    }

    private func shown(
        by author: String, at level: PostPlacePrecision, latitude: Double, longitude: Double, to readers: [String]
    ) -> PostPlacePoint? {
        let allowed = readers.contains(author) ? level : rules(author).published(level)
        return areas.point(latitude: latitude, longitude: longitude, at: allowed)
    }

    /// Whether a seeded post stands at a spot of its own, rather than for its
    /// whole city or country, or nowhere.
    public func standsAtAPoint(_ postID: String) -> Bool {
        levels[postID] == .precise || levels[postID] == .neighbourhood
    }

    // MARK: - Pins

    /// The posts published this session, inside `viewport` and at its scale
    /// (#2216, #3101): a photo, a clip, words, a voice or a showcase, its pin
    /// wearing its picture or its card.
    func authoredPins(
        in viewport: GeoDiscovery_V1_Viewport, filter: String?, readers: [String]
    ) -> [GeoDiscovery_V1_RadarPin] {
        guard let postStore, !Self.antipodes else { return [] }
        return postStore.publishedRecords.compactMap { record -> GeoDiscovery_V1_RadarPin? in
            guard let point = shown(record, to: readers), Self.shows(point, in: viewport) else { return nil }
            if let filter, filter != "all", filter != "profile:\(record.profileID)" { return nil }
            var pin = Self.pin(record.postID, at: point)
            pin.thumbnailURL = record.coverURL
            if let voice = record.voice { PostVoiceWire.write(voice, to: &pin) }
            if let embed = record.embed { PostEmbedWire.write(hydrateEmbed?(embed) ?? embed, to: &pin) }
            return pin
        }
    }

    /// A pin at `point`, saying its level and the city or country it stands
    /// for (`PostPlaceWire`).
    static func pin(_ postID: String, at point: PostPlacePoint) -> GeoDiscovery_V1_RadarPin {
        var pin = GeoDiscovery_V1_RadarPin()
        pin.postID = postID
        pin.lat = point.latitude
        pin.lng = point.longitude
        PostPlaceWire.write(point.level, area: point.area, to: &pin)
        return pin
    }

    /// Whether a map framing `viewport` shows a post standing at `point`:
    /// inside it, and at its level's scale or wider.
    static func shows(_ point: PostPlacePoint, in viewport: GeoDiscovery_V1_Viewport) -> Bool {
        point.level.isShown(latitudeSpan: viewport.neLat - viewport.swLat)
            && contains(viewport: viewport, lat: point.latitude, lng: point.longitude)
    }

    // MARK: - A place's posts

    /// Everything on the map for `readers` published since `since` (every
    /// post when nil), whatever the scale: what a place's page lists and
    /// what the map counts.
    func shownPosts(to readers: [String], since: Int64? = nil) -> [ShownPost] {
        let authored = (postStore?.publishedRecords ?? []).compactMap { record in
            shown(record, to: readers).map { point in
                ShownPost(
                    postID: record.postID, authorID: record.profileID, caption: record.caption,
                    publishedAtMS: record.createdAtMS, thumbnailURL: record.coverURL, point: point
                )
            }
        }
        let seeded = dataset.posts.enumerated().compactMap { index, post in
            shown(post, at: index, to: readers).map { listed(post, at: $0) }
        }
        let tokyo = areas.cities.first { $0.id == MockPlaceCrowd.cityID }
        let spot = tokyo.flatMap { areas.point(latitude: $0.latitude, longitude: $0.longitude, at: .neighbourhood) }
        // Its own name, and `self.`: Xcode 26 cannot type a local named after
        // the property its value is made from.
        var tokyoCrowd: [ShownPost] = []
        if let spot { tokyoCrowd = self.crowd.map { listed($0, at: spot) } }
        let earliest = since ?? .min
        return (authored + seeded + tokyoCrowd).filter { $0.publishedAtMS >= earliest }
    }

    private func listed(_ post: MockSocialDataset.PostRecord, at point: PostPlacePoint) -> ShownPost {
        ShownPost(
            postID: post.postID, authorID: post.authorProfileID, caption: post.caption,
            publishedAtMS: post.publishedAtMS,
            thumbnailURL: post.media.map { Self.pinURL(forMediaURL: $0.url, catalog: dataset.mediaCatalog) } ?? "",
            point: point
        )
    }

    /// Whether a post at `point` is in the city standing at `latitude`,
    /// `longitude`: the reach of the seed's scatter, so central Paris is one
    /// city. A country's post stands for more than any city: it is in none.
    static func isIn(cityAt latitude: Double, _ longitude: Double, _ point: PostPlacePoint) -> Bool {
        point.level != .country
            && abs(point.latitude - latitude) <= PostPlaceAreas.cityReach
            && abs(point.longitude - longitude) <= PostPlaceAreas.cityReach
    }

    /// The country a point belongs to, as the app's borders say.
    func countryCode(at point: PostPlacePoint) -> String? {
        if let countryOf { return countryOf(point.latitude, point.longitude) }
        return areas.country(latitude: point.latitude, longitude: point.longitude)?.countryCode
    }

    // MARK: - Counts

    /// How many posts each city and each country holds on the map (#3101),
    /// the fullest first: what the map's centre label says (#3103), and
    /// always what the place's page lists — both read `shownPosts`. For the
    /// demo account unless `readers` says who. `since`: the map's recent
    /// window (#2980), in milliseconds since 1970, when it asks for one.
    /// Places with no post are left out.
    public func placeCounts(since: Int64? = nil, to readers: [String]? = nil) -> [PostPlaceCount] {
        let account = dataset.profileIDs(inAccount: MockAuthService.accountID)
        let posts = shownPosts(to: readers ?? account, since: since)
        let cities = areas.cities.map { city in
            PostPlaceCount(area: city, posts: posts.count {
                Self.isIn(cityAt: city.latitude, city.longitude, $0.point)
            })
        }
        // The crowd stands at one point, and a venue's posts too: each
        // point is looked up in the borders once.
        let spots = Dictionary(grouping: posts) { "\($0.point.latitude),\($0.point.longitude)" }
        var countries: [String: PostPlaceCount] = [:]
        for spot in spots.values {
            guard let point = spot.first?.point, let code = countryCode(at: point),
                  let area = countries[code]?.area
                      ?? areas.country(latitude: point.latitude, longitude: point.longitude) else { continue }
            countries[code] = PostPlaceCount(area: area, posts: (countries[code]?.posts ?? 0) + spot.count)
        }
        return (cities + countries.values)
            .filter { $0.posts > 0 }
            .sorted { $0.posts != $1.posts ? $0.posts > $1.posts : $0.area.id < $1.area.id }
    }
}
