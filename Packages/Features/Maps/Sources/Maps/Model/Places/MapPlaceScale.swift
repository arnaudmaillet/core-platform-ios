import CoreModels

/// What the map says of places at its scale (#3103): which posts of a whole
/// city or country it shows, and whether the faces are named by city or by
/// country — and grouped by them (#3161, `PlacementRings`): one level at a
/// time. A street view has neither.
///
/// | The map frames, top to bottom | Posts of a whole place | Named and grouped by |
/// |---|---|---|
/// | under 0.25° (~28 km) | none | none |
/// | from 0.25° | City | cities |
/// | from 25° (~2,800 km) | City, Country | countries |
///
/// The first is the levels' own (`PostPlacePrecision`), the server's too.
/// The second is the map's: on a phone held upright, France is framed at
/// about 14° and western Europe at about 22°, where cities still tell more
/// than two or three country names would.
///
/// ⚠️ **A THRESHOLD IS LEFT 10 % BELOW WHERE IT IS TAKEN**: fingers resting on
/// a pinch never blink the names. Pure.
struct MapPlaceScale: Equatable, Sendable {
    /// What the faces are named by.
    enum Naming: Equatable, Sendable {
        case cities
        case countries
    }

    private(set) var showsCityPosts = false
    private(set) var namesCountries = false

    /// Nil in a street or a neighbourhood: no name of ours.
    var naming: Naming? {
        guard showsCityPosts else { return nil }
        return namesCountries ? .countries : .cities
    }

    /// The least a map frames, in degrees of latitude, to name countries
    /// rather than cities.
    static let countryNamesSpan = 25.0
    /// How far under a threshold its side is left, a share of it.
    static let hold = 0.1

    /// The map frames `latitudeSpan` degrees from top to bottom now.
    mutating func follow(latitudeSpan span: Double) {
        showsCityPosts = Self.side(of: PostPlacePrecision.cityLatitudeSpan, for: span, now: showsCityPosts)
        namesCountries = Self.side(of: Self.countryNamesSpan, for: span, now: namesCountries)
    }

    private static func side(of threshold: Double, for span: Double, now: Bool) -> Bool {
        span >= (now ? threshold * (1 - hold) : threshold)
    }

    /// Whether a post at `level` is on the map at this scale. A server that
    /// keeps no level places every post at a point.
    func shows(_ level: PostPlacePrecision?) -> Bool {
        switch level {
        case nil, .precise, .neighbourhood: true
        case .city: showsCityPosts
        case .country: namesCountries && showsCityPosts
        case .offMap: false
        }
    }

    /// `pins` as the map draws them at this scale: a post at a point as it
    /// is; of the City posts of one city, or the Country posts of one
    /// country, the last one the viewer has just published (#3108) then the
    /// most liked, one an author (`author`, nil when unknown),
    /// as many as a ring holds (`PlacementRingTuning.faces`): they all stand
    /// at the place's centre. The others are in the place's count and its
    /// page. `pins`' order kept. Pure.
    ///
    /// `country`, given: where countries are named, every post of one stands
    /// in its one ring too, so only its first `perCountry` are kept (#3238).
    /// The globe held 220 markers for the 25 faces it showed.
    func shown(
        _ pins: [MapPin], author: (MapPin) -> String? = { _ in nil }, country: ((MapPin) -> String?)? = nil
    ) -> [MapPin] {
        var standing: [String: [MapPin]] = [:]
        for pin in pins {
            guard let area = pin.area, shows(pin.level) else { continue }
            standing[area.id, default: []].append(pin)
        }
        var left: Set<PostID> = []
        func keep(_ count: Int, of posts: [MapPin]) {
            guard posts.count > count else { return }
            let ranked = posts.sorted(by: Self.leads)
            let kept = Set(PlacementRings.choice(Array(ranked.indices), count: count) { author(ranked[$0]) })
            for index in ranked.indices where !kept.contains(index) { left.insert(ranked[index].postID) }
        }
        for posts in standing.values { keep(PlacementRingTuning.faces, of: posts) }
        let shown = pins.filter { shows($0.level) && !left.contains($0.postID) }
        guard naming == .countries, let country else { return shown }
        var held: [String: [MapPin]] = [:]
        for pin in shown {
            if let country = country(pin) { held[country, default: []].append(pin) }
        }
        for posts in held.values { keep(Self.perCountry, of: posts) }
        return shown.filter { !left.contains($0.postID) }
    }

    /// The posts kept of a country: its ring's, and as many to take a free
    /// seat, so that a post drawn stays when a better one comes (#2890).
    static let perCountry = PlacementRingTuning.faces * 2

    private static func leads(_ pin: MapPin, _ other: MapPin) -> Bool {
        if pin.publishedRank != other.publishedRank { return pin.publishedRank ?? 0 > other.publishedRank ?? 0 }
        return pin.likeCount != other.likeCount
            ? pin.likeCount > other.likeCount : pin.postID.rawValue < other.postID.rawValue
    }
}
