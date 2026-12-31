#if DEBUG || LOAD_SUITE
import CoreGraphics
import CoreLocation

/// The endurance journey's laps (#3128): one a minute, each the same, so a
/// minute can be read against the first. Pure: `MapLoadRun` plays it.
///
/// A lap pans and zooms over Paris, rests on a clip that plays, on a post
/// that has no moving picture, and with nothing touched; opens and closes
/// posts; then visits one of ten cities and comes home. The cities change
/// from lap to lap so the map meets new faces for ten minutes, then the same
/// ones again: what is held after the eleventh lap was held for nothing.
enum MapLoadJourney {
    static let home = CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522)
    static let homeZoom = 13.0

    static let cities: [CLLocationCoordinate2D] = [
        CLLocationCoordinate2D(latitude: 45.7640, longitude: 4.8357), // Lyon
        CLLocationCoordinate2D(latitude: 51.5072, longitude: -0.1276), // London
        CLLocationCoordinate2D(latitude: 40.4168, longitude: -3.7038), // Madrid
        CLLocationCoordinate2D(latitude: 41.9028, longitude: 12.4964), // Rome
        CLLocationCoordinate2D(latitude: 52.5200, longitude: 13.4050), // Berlin
        CLLocationCoordinate2D(latitude: 40.7128, longitude: -74.0060), // New York
        CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503), // Tokyo
        CLLocationCoordinate2D(latitude: -23.5505, longitude: -46.6333), // São Paulo
        CLLocationCoordinate2D(latitude: 30.0444, longitude: 31.2357), // Cairo
        CLLocationCoordinate2D(latitude: -33.8688, longitude: 151.2093), // Sydney
    ]

    enum Still: Equatable {
        /// On a clip that is heard: its picture moves.
        case clip
        /// On a post heard with no moving picture: a track, a voice, a text.
        case quiet
        /// Nobody has touched the app for `IdleCalm.after`.
        case calm
    }

    enum Step {
        /// One finger drags the map by `offset` points over `seconds`.
        case drag(CGVector, seconds: Double)
        /// Two fingers change the zoom by `delta` over `seconds`.
        case zoom(Double, seconds: Double)
        /// Nothing moves for `seconds`: the map's own frames are counted.
        case still(Still, seconds: Double)
        /// A post near the reticle is opened, read for `seconds`, closed.
        case open(seconds: Double)
        /// The map jumps there.
        case visit(CLLocationCoordinate2D, zoom: Double)
        /// Time for a pick, a query and its faces.
        case settle(seconds: Double)
    }

    /// Lap `index` (from 0): the same steps each time, but for the city.
    static func lap(_ index: Int) -> [Step] {
        [.visit(home, zoom: homeZoom), .settle(seconds: 1)]
            + drags + zooms
            + [.still(.clip, seconds: 6), .still(.quiet, seconds: 4), .still(.calm, seconds: 4)]
            + [.open(seconds: 4), .settle(seconds: 0.5), .open(seconds: 4), .settle(seconds: 0.5)]
            + [.visit(cities[index % cities.count], zoom: 11), .settle(seconds: 1)] + drags
            + [.zoom(-7, seconds: 1.5), .settle(seconds: 1), .visit(home, zoom: homeZoom), .settle(seconds: 1.5)]
    }

    /// A lap over a view full of posts (`-map-load-crowd`): panned and
    /// zoomed only, nothing opened.
    static let crowd: [Step] = [.visit(home, zoom: 11), .settle(seconds: 3)]
        + drags + zooms + drags + zooms + [.still(.quiet, seconds: 4)]

    /// A lap round the globe (`-map-load-globe`, #3238): the globe filling
    /// the screen, turned half-way round and back, with the time a viewful of
    /// posts takes to come at each stop — then turned again WHILE they come.
    /// The other laps never bring a viewful at once.
    ///
    /// ⚠️ NEITHER RIGHT OUT NOR FROM EUROPE: there the map asks for the whole
    /// world at every stop, whose posts come once and never leave.
    static let globe: [Step] = [.visit(globeStart, zoom: globeZoom), .settle(seconds: 2)]
        + (0..<3).flatMap { _ in turn(-1) + turn(1) }
    static let globeZoom = 2.2
    static let globeStart = CLLocationCoordinate2D(latitude: 5, longitude: 20)

    /// Half-way round, a rest, and the drags that meet the posts arriving.
    private static func turn(_ way: Double) -> [Step] {
        Array(repeating: .drag(CGVector(dx: way * 330, dy: 0), seconds: 0.4), count: 3) + [
            .settle(seconds: 0.4), .drag(CGVector(dx: 0, dy: 60), seconds: 0.6), .settle(seconds: 1.5),
            .drag(CGVector(dx: 0, dy: -60), seconds: 0.6), .settle(seconds: 1),
        ]
    }

    /// Four drags that come back where they began.
    static let drags: [Step] = [
        CGVector(dx: -220, dy: 60), CGVector(dx: 220, dy: -60), CGVector(dx: 80, dy: 300), CGVector(dx: -80, dy: -300),
    ].flatMap { [.drag($0, seconds: 0.6), .settle(seconds: 0.5)] }

    /// In and out, back where it began.
    static let zooms: [Step] = [
        .zoom(1.5, seconds: 0.7), .settle(seconds: 0.4), .zoom(-3, seconds: 1), .settle(seconds: 0.4),
        .zoom(1.5, seconds: 0.7), .settle(seconds: 0.6),
    ]
}
#endif
