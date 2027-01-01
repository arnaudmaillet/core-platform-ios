import CoreGraphics
import DesignSystem
import Foundation

/// The edge zoom's arithmetic (#2668, part 1): the named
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
    /// A named stop: a selection haptic and the label's word. Its tick looks
    /// like any other.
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

    /// The glyph of the level called `name`, or nil.
    static func symbol(ofLevel name: String) -> AppSymbol? {
        stops.first { $0.name == name }?.symbol
    }

    /// The level's name at `zoom`: the nearest stop.
    static func levelName(at zoom: Double) -> String {
        var best = stops[0]
        for stop in stops where abs(stop.zoom - zoom) < abs(best.zoom - zoom) { best = stop }
        return best.name
    }

    // MARK: - Ticks

    /// From one tick to the next: half a level.
    static let tickPitch = MapEdgeZoomTravel.pointsPerLevel / 2

    /// Every tick's look, whatever its zoom and its distance from the thumb
    /// (#3264, the owner: an even row; to tune on the device).
    static let tickLength: CGFloat = 8
    static let tickWidth: CGFloat = 1.5
    static let tickOpacity: CGFloat = 0.6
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

/// The tape (#2668, the owner's relative model): ticks every half level,
/// laid at touch-down with one under the thumb, and CARRIED BY THE THUMB (the
/// owner on the device, 2027-01-01: "que la reglette bouge avec le doigt"): it
/// moves by what the zoom moves, one level per
/// `MapEdgeZoomTravel.pointsPerLevel`, so a tick stays under the thumb. At a
/// bound the zoom stops, and the tape with it.
///
/// It has no end: the same ticks run over the strip's whole band, wherever the
/// thumb is, fading at the band's ends. Pure, for tests.
struct MapEdgeZoomTape: Equatable {
    /// The ticks fade over this much at the band's ends: short, so that they
    /// read as one even row.
    static let edgeFade: CGFloat = 24

    /// Where the tape was laid: the zoom at touch-down at the thumb's height.
    let originY: CGFloat
    let originZoom: Double
    /// The thumb's height (the last one, after the lift).
    let thumbY: CGFloat
    /// The zoom shown: the camera's (its name is the bubble's).
    let zoom: Double
    /// The strip's band: no tick outside it.
    let band: ClosedRange<CGFloat>

    /// Where the tick laid under the thumb stands now.
    private var laidY: CGFloat { originY - CGFloat(zoom - originZoom) * MapEdgeZoomTravel.pointsPerLevel }

    /// The same tape, the thumb at `thumbY` and the zoom at `zoom`.
    func moved(thumbY: CGFloat, zoom: Double) -> MapEdgeZoomTape {
        MapEdgeZoomTape(originY: originY, originZoom: originZoom, thumbY: thumbY, zoom: zoom, band: band)
    }

    /// A tick in the band: which one, where, how faded at the ends.
    struct Mark: Equatable {
        /// Counted up from the tick laid under the thumb: the same one as it
        /// moves.
        let index: Int
        let y: CGFloat
        /// 1 inside the band, down to 0 at its ends.
        let fade: CGFloat
    }

    /// The band's ticks, bottom first.
    func marks() -> [Mark] {
        let pitch = MapEdgeZoomScale.tickPitch
        let first = Int(((laidY - band.upperBound) / pitch).rounded(.up))
        let last = Int(((laidY - band.lowerBound) / pitch).rounded(.down))
        guard first <= last else { return [] }
        return (first...last).map { index in
            let height = laidY - CGFloat(index) * pitch
            let inside = min(height - band.lowerBound, band.upperBound - height)
            return Mark(index: index, y: height, fade: min(1, max(0, inside / Self.edgeFade)))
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
