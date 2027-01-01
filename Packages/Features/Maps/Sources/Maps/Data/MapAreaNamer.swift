import CoreLocation
import Foundation

/// Names where a point is (#2927): its neighbourhood and city,
/// for the seams' titles. Nil when it cannot tell.
protocol MapAreaNaming: Sendable {
    func area(at coordinate: CLLocationCoordinate2D) async -> MapArea?
}

/// The map's provider names the places (#2927): Mapbox's reverse geocoding,
/// with the map's own public token, so a seam says the names the base map
/// draws (#2921) — "Montmartre", "Lyon".
///
/// ⚠️ A STAND-IN. A pin carries no place on the wire (`BACKEND_GAPS` §18,
/// `MapPin.places` is the mock's); the day it carries its neighbourhood and
/// city, the seams read them there and this goes. Asked only for the points
/// a title may need (the map's centre at rest and, every step, on the move;
/// the reader's next posts),
/// one request per ~300 m cell, its answer kept for the session.
actor MapboxAreaNamer: MapAreaNaming {
    private let token: String?
    private let session: URLSession
    private var answers: [String: MapArea] = [:]
    private var asking: [String: Task<MapArea?, Never>] = [:]
    /// The cell an answer stands for, in degrees: about 300 m.
    static let cell = 0.003

    init(token: String?, session: URLSession = .shared) {
        self.token = token
        self.session = session
    }

    /// The app's Mapbox public token (`MBXAccessToken`), or nil.
    static func bundleToken(_ bundle: Bundle = .main) -> String? {
        let token = bundle.object(forInfoDictionaryKey: "MBXAccessToken") as? String
        return MapFlags.hasPublicToken(token) ? token : nil
    }

    func area(at coordinate: CLLocationCoordinate2D) async -> MapArea? {
        let key = Self.key(of: coordinate)
        if let known = answers[key] { return known }
        if let running = asking[key] { return await running.value }
        guard let token, let url = Self.url(for: coordinate, token: token, language: Self.language) else {
            return nil
        }
        let session = session
        let task = Task<MapArea?, Never> {
            guard let (data, response) = try? await session.data(from: url),
                  (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            return Self.parse(data)
        }
        asking[key] = task
        let found = await task.value
        asking[key] = nil
        if let found { answers[key] = found }
        return found
    }

    /// The cell `coordinate` falls in.
    static func key(of coordinate: CLLocationCoordinate2D) -> String {
        "\(Int((coordinate.latitude / cell).rounded(.down))):\(Int((coordinate.longitude / cell).rounded(.down)))"
    }

    /// The app's language, as the geocoder takes it ("en", "fr").
    static var language: String {
        Locale.preferredLanguages.first.map { String($0.prefix(2)) } ?? "en"
    }

    /// The reverse geocoding request for `coordinate`.
    static func url(for coordinate: CLLocationCoordinate2D, token: String, language: String) -> URL? {
        var parts = URLComponents(string: "https://api.mapbox.com/search/geocode/v6/reverse")
        parts?.queryItems = [
            URLQueryItem(name: "longitude", value: String(format: "%.5f", coordinate.longitude)),
            URLQueryItem(name: "latitude", value: String(format: "%.5f", coordinate.latitude)),
            URLQueryItem(name: "language", value: language),
            URLQueryItem(name: "access_token", value: token)
        ]
        return parts?.url
    }

    /// The area an answer names: the first feature's neighbourhood (else its
    /// locality — Paris's arrondissements) and its place (the city). Pure.
    static func parse(_ data: Data) -> MapArea? {
        struct Answer: Decodable {
            struct Feature: Decodable {
                struct Properties: Decodable {
                    struct Named: Decodable { let name: String? }
                    struct Context: Decodable {
                        let neighborhood: Named?
                        let locality: Named?
                        let place: Named?
                    }
                    let featureType: String?
                    let name: String?
                    let context: Context?

                    enum CodingKeys: String, CodingKey {
                        case featureType = "feature_type", name, context
                    }
                }
                let properties: Properties
            }
            let features: [Feature]
        }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data),
              let properties = answer.features.first?.properties else { return nil }
        let own = { (type: String) in properties.featureType == type ? properties.name : nil }
        let context = properties.context
        let neighbourhood = context?.neighborhood?.name ?? own("neighborhood")
            ?? context?.locality?.name ?? own("locality")
        let city = context?.place?.name ?? own("place")
        guard neighbourhood != nil || city != nil else { return nil }
        return MapArea(neighbourhood: neighbourhood, city: city)
    }
}
