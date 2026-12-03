import CoreGraphics
import DesignSystem
import Foundation

/// The edge zoom's arithmetic (#2668, part 1, `-map-edge-zoom`): the named
/// stops, the tape's ticks, the thumb's travel and the release's glide. Pure,
/// for tests: no view, no map.
///
/// The named stops, in Mapbox zoom (512-point tiles, a ~400 pt wide phone):
///
/// | Stop | Zoom | What fills the screen |
/// |---|---|---|
/// | World | 1.5 | the whole globe |
/// | Country | 4.5 | about 12° of longitude: France |
/// | Region | 7 | about 2°: Île-de-France |
/// | City | 10.5 | about 14 km: Paris |
/// | Neighbourhood | 13.5 | about 2 km |
/// | Street | 16.5 | about 200 m |
///
/// Neighbourhood and Street are the issue's own (part 2 tilts the map
/// between them); the others are spaced about three levels apart, so the
/// stops pass under the thumb evenly.
enum MapEdgeZoomScale {
    /// A named stop: a selection haptic and the label's word (its tick looks
    /// like any other unless `markNamedStops`).
    struct Stop: Equatable, Sendable {
        let name: String
        let zoom: Double
        /// The glyph the label shows left of the name (#2693, the owner's
        /// family): nil for a depth the family has no drawing for (Region,
        /// Neighbourhood), whose label is the name alone.
        var symbol: AppSymbol?
    }

    static let stops: [Stop] = [
        Stop(name: "World", zoom: 1.5, symbol: AppSymbol.world),
        Stop(name: "Country", zoom: 4.5, symbol: AppSymbol.country),
        Stop(name: "Region", zoom: 7),
        Stop(name: "City", zoom: 10.5, symbol: AppSymbol.city),
        Stop(name: "Neighbourhood", zoom: 13.5),
        Stop(name: "Street", zoom: 16.5, symbol: AppSymbol.street),
    ]

    /// The glyph of the level a label's words name ("Street 45°" is the
    /// street's), or nil.
    static func symbol(forText text: String) -> AppSymbol? {
        stops.first { text == $0.name || text.hasPrefix($0.name + " ") }?.symbol
    }

    /// The level's name at `zoom`: the nearest stop.
    static func levelName(at zoom: Double) -> String {
        var best = stops[0]
        for stop in stops where abs(stop.zoom - zoom) < abs(best.zoom - zoom) { best = stop }
        return best.name
    }

    /// The bubble's words at `zoom`: the level's name, and once the map tilts
    /// (#2668, part 2) its angle in whole degrees — "Street 45°".
    static func levelText(at zoom: Double, tilt: Double) -> String {
        let name = levelName(at: zoom)
        let degrees = Int(tilt.rounded())
        return degrees >= 1 ? "\(name) \(degrees)°" : name
    }

    // MARK: - Ticks

    enum TickKind: Equatable, Sendable {
        case named
        case whole
        case half
    }

    struct Tick: Equatable, Sendable {
        let zoom: Double
        let kind: TickKind
    }

    /// A tick every half level across `range`, the named stops' ticks among
    /// them (a stop between two half levels gets a tick of its own).
    ///
    /// `named`: where a named stop is drawn long; outside it, a stop is a
    /// plain tick (the tape past the camera's bounds, #2668: a long tick
    /// there would promise a level the zoom cannot reach).
    static func ticks(
        in range: ClosedRange<Double>, named: ClosedRange<Double> = -Double.infinity...Double.infinity
    ) -> [Tick] {
        var ticks: [Tick] = []
        var zoom = (range.lowerBound * 2).rounded(.up) / 2
        while zoom <= range.upperBound + 1e-9 {
            let isWhole = abs(zoom - zoom.rounded()) < 1e-9
            let kind: TickKind = isNamed(zoom) && named.contains(zoom) ? .named : isWhole ? .whole : .half
            ticks.append(Tick(zoom: zoom, kind: kind))
            zoom += 0.5
        }
        let onTicks = { (zoom: Double) in ticks.contains { abs($0.zoom - zoom) < 1e-9 } }
        for stop in stops where range.contains(stop.zoom) && named.contains(stop.zoom) && !onTicks(stop.zoom) {
            ticks.append(Tick(zoom: stop.zoom, kind: .named))
        }
        return ticks.sorted { $0.zoom < $1.zoom }
    }

    static func isNamed(_ zoom: Double) -> Bool {
        stops.contains { abs($0.zoom - zoom) < 1e-9 }
    }

    // MARK: - The magnifier

    /// The magnifier's falloff: a gaussian over the distance from the
    /// thumb, `sigma` 26 pt — 0.16 at 50 pt, nothing past 80 (the
    /// prototype's).
    static let magnifierSigma: CGFloat = 26

    /// How magnified a tick `distance` points from the thumb is, 0…1.
    static func magnification(distance: CGFloat) -> CGFloat {
        exp(-(distance * distance) / (2 * magnifierSigma * magnifierSigma))
    }

    /// A tick's look at `magnification`: longer, thicker, darker.
    struct TickLook: Equatable {
        let length: CGFloat
        let width: CGFloat
        let opacity: CGFloat
    }

    /// Every tick's look at rest (the owner on the device, part 2: uniform
    /// ticks): half levels, whole levels and named stops alike — the stops
    /// are carried by the glass label and the haptic. The magnifier is the
    /// only variation.
    static let restingTick = TickLook(length: 6, width: 1.5, opacity: 0.45)
    /// A subtle marker on the named stops, off by default: the same length,
    /// the ink this much darker when on.
    static let markNamedStops = false
    static let namedStopInk: CGFloat = 0.25

    static func look(_ kind: TickKind, magnification: CGFloat, marksStops: Bool = markNamedStops) -> TickLook {
        let rest = restingTick
        let ink = rest.opacity + (marksStops && kind == .named ? namedStopInk : 0)
        return TickLook(
            length: rest.length + 16 * magnification, width: rest.width + 1.2 * magnification,
            opacity: min(1, ink + 0.45 * magnification)
        )
    }
}

/// The thumb's travel, relative to the grab (#2668, the owner on the device,
/// 2026-12-02: "comme Snapchat"): the zoom moves by the distance the thumb
/// travels, one level per `pointsPerLevel`, the same from any grab height —
/// up zooms in. The zoom at touch-down is unchanged by construction.
///
/// FROZEN AT THE BOUNDS (the owner, 2026-12-02: "rendre le rail infini"):
/// the zoom stops at the camera's bound, no rubber band; the thumb slides on
/// past it and the travel re-anchors on the bound at every step, so the
/// thumb's first move back zooms again, with no dead zone.
struct MapEdgeZoomTravel: Equatable {
    /// One level per this many points of thumb travel.
    static let pointsPerLevel: CGFloat = 40

    /// The bounds the gesture keeps to: the camera's, widened to hold the
    /// zoom at touch-down (the grab never pulls it back).
    let limits: ClosedRange<Double>
    /// Where the travel is measured from: the touch-down, then the last
    /// step taken at a bound.
    private(set) var anchorZoom: Double
    private(set) var anchorY: CGFloat

    init(startZoom: Double, startY: CGFloat, bounds: ClosedRange<Double>) {
        anchorZoom = startZoom
        anchorY = startY
        limits = min(bounds.lowerBound, startZoom)...max(bounds.upperBound, startZoom)
    }

    /// The zoom with the thumb at `y`, held at a bound past it (and the
    /// travel re-anchored there).
    mutating func move(toY y: CGFloat) -> Double {
        let raw = anchorZoom + Double((anchorY - y) / Self.pointsPerLevel)
        let zoom = min(max(raw, limits.lowerBound), limits.upperBound)
        if zoom != raw {
            anchorZoom = zoom
            anchorY = y
        }
        return zoom
    }

    // MARK: - The release

    /// The glide after the release, seconds.
    static let glideDuration: TimeInterval = 0.25
    /// How far a flick carries: the zoom's speed over this long.
    static let glideCarry: TimeInterval = 0.12
    /// The most a flick adds, in levels.
    static let glideReach = 1.5

    /// Where the zoom settles after a release at `zoom`, moving at
    /// `velocity` levels per second: carried a little, at most
    /// `glideReach`, inside the limits.
    /// Reduce Motion: no carry.
    func settleZoom(from zoom: Double, velocity: Double, reducesMotion: Bool) -> Double {
        let carry = reducesMotion ? 0 : max(-Self.glideReach, min(Self.glideReach, velocity * Self.glideCarry))
        return min(max(zoom + carry, limits.lowerBound), limits.upperBound)
    }
}

/// The tape (#2668, the owner's relative model; "rendre le rail infini"):
/// ticks every half level `MapEdgeZoomTravel.pointsPerLevel` apart, still on
/// the screen through the whole grab — laid at touch-down with the zoom's
/// tick under the thumb — so the thumb slides along it and the named stops
/// pass beneath it. It is INFINITE: it runs on past the camera's bounds with
/// the same ticks (the named stops there drawn as plain ticks), so it never
/// shows an end; at a bound the zoom stops and the tape does not move. Only
/// a window around the thumb shows, fading at its ends, inside the strip's
/// band. The magnifier is centred on the thumb. Pure, for tests.
struct MapEdgeZoomTape: Equatable {
    /// The window's half height around the thumb.
    static let windowHalfHeight: CGFloat = 120
    /// The window's ends fade over this much.
    static let edgeFade: CGFloat = 36

    /// Where the tape was laid: the zoom at touch-down at the thumb's height.
    let originY: CGFloat
    let originZoom: Double
    /// The thumb's height (the last one, after the lift).
    let thumbY: CGFloat
    /// The zoom shown: the camera's (its name is the bubble's).
    let zoom: Double
    /// The camera's bounds: the named stops are long only inside them.
    let limits: ClosedRange<Double>
    /// The strip's band: no tick outside it.
    let band: ClosedRange<CGFloat>

    /// Where the tick at `tickZoom` stands.
    func y(of tickZoom: Double) -> CGFloat {
        originY - CGFloat(tickZoom - originZoom) * MapEdgeZoomTravel.pointsPerLevel
    }

    /// The tape's value under the thumb (past the bounds too).
    var valueUnderThumb: Double {
        originZoom + Double((originY - thumbY) / MapEdgeZoomTravel.pointsPerLevel)
    }

    /// The same tape, the thumb at `thumbY` and the zoom at `zoom`.
    func moved(thumbY: CGFloat, zoom: Double) -> MapEdgeZoomTape {
        MapEdgeZoomTape(
            originY: originY, originZoom: originZoom, thumbY: thumbY, zoom: zoom, limits: limits, band: band
        )
    }

    /// A tick in the window: where, how magnified, how faded at the ends.
    struct Mark: Equatable {
        let tick: MapEdgeZoomScale.Tick
        let y: CGFloat
        let magnification: CGFloat
        /// 1 inside the window, down to 0 at its ends.
        let fade: CGFloat
    }

    /// The ticks the window shows, bottom (low zoom) first.
    func marks() -> [Mark] {
        let span = Double(Self.windowHalfHeight / MapEdgeZoomTravel.pointsPerLevel)
        let centre = valueUnderThumb
        return MapEdgeZoomScale.ticks(in: (centre - span)...(centre + span), named: limits).compactMap { tick in
            let height = self.y(of: tick.zoom)
            let distance = height - thumbY
            guard band.contains(height), abs(distance) <= Self.windowHalfHeight else { return nil }
            let fade = min(1, max(0, (Self.windowHalfHeight - abs(distance)) / Self.edgeFade))
            return Mark(
                tick: tick, y: height, magnification: MapEdgeZoomScale.magnification(distance: distance), fade: fade
            )
        }
    }
}

/// The edge zoom's haptics (#2668), as moments: a selection tick each time
/// the zoom crosses a named stop, a firmer one when it reaches either end of
/// its limits — once, until it comes back inside. Pure, for tests: the
/// controller plays them (`Haptic.tick`, `Haptic.boundary`).
struct MapEdgeZoomDetents: Equatable {
    enum Moment: Equatable {
        case stop(String)
        case end
    }

    /// How far back inside a bound the zoom must come before that end plays
    /// again: a thumb hovering at the bound plays it once.
    static let endRearm = 0.05

    private let limits: ClosedRange<Double>
    private var last: Double
    private var isAtEnd: Bool

    init(zoom: Double, limits: ClosedRange<Double>) {
        self.limits = limits
        last = zoom
        isAtEnd = false
    }

    /// The moments the zoom's move to `zoom` crosses: at most one stop (the
    /// last crossed: two in one frame are one tick) and the end.
    mutating func moments(to zoom: Double) -> [Moment] {
        var moments: [Moment] = []
        let crossed = MapEdgeZoomScale.stops.filter { stop in
            (last < stop.zoom && zoom >= stop.zoom) || (last > stop.zoom && zoom <= stop.zoom)
        }
        if let stop = zoom >= last ? crossed.last : crossed.first { moments.append(.stop(stop.name)) }
        let atEnd = zoom >= limits.upperBound || zoom <= limits.lowerBound
        if atEnd, !isAtEnd {
            moments.append(.end)
            isAtEnd = true
        } else if isAtEnd,
                  zoom < limits.upperBound - Self.endRearm, zoom > limits.lowerBound + Self.endRearm {
            isAtEnd = false
        }
        last = zoom
        return moments
    }
}
