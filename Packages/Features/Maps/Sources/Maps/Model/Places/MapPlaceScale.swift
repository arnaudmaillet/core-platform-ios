import CoreModels

/// What the map says of places at its scale (#3103): which posts of a whole
/// city or country it shows, and whether the faces are named by city or by
/// country. A street view has neither.
///
/// | The map frames, top to bottom | Posts of a whole place | Names |
/// |---|---|---|
/// | under 0.25° (~28 km) | none | none |
/// | from 0.25° | City | cities |
/// | from 5° (~550 km) | City, Country | cities |
/// | from 25° (~2,800 km) | City, Country | countries |
///
/// The first two are the levels' own (`PostPlacePrecision`), the server's
/// too. The third is the map's: on a phone held upright, France is framed at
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
    private(set) var showsCountryPosts = false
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
        showsCountryPosts = Self.side(of: PostPlacePrecision.countryLatitudeSpan, for: span, now: showsCountryPosts)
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
        case .country: showsCountryPosts
        case .offMap: false
        }
    }

    /// `pins` as the map draws them at this scale: a post at a point as it
    /// is; the City posts of one city, or the Country posts of one country,
    /// as ONE pin — the most liked of them — standing at the place's centre.
    /// Ten City posts in Paris are Paris's one face, never ten faces round
    /// Notre-Dame. The others are in the place's count and its page. `pins`'
    /// order kept. Pure.
    func shown(_ pins: [MapPin]) -> [MapPin] {
        var faceOf: [String: MapPin] = [:]
        for pin in pins {
            guard let area = pin.area, shows(pin.level) else { continue }
            if let face = faceOf[area.id], !Self.leads(pin, face) { continue }
            faceOf[area.id] = pin
        }
        return pins.filter { pin in
            guard shows(pin.level) else { return false }
            return pin.area.map { faceOf[$0.id]?.postID == pin.postID } ?? true
        }
    }

    private static func leads(_ pin: MapPin, _ other: MapPin) -> Bool {
        pin.likeCount != other.likeCount
            ? pin.likeCount > other.likeCount : pin.postID.rawValue < other.postID.rawValue
    }
}
