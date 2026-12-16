import CoreGraphics
import Foundation

// The step keeps the viewer's zoom (#2923, revision 2, the owner in chat
// 2026-12-15: "oui, les trois mouvements + la pile"). Zooming out to frame
// the next post lost the viewer's landmarks on the device — every change of
// zoom re-lays the faces — so with the MVP the camera goes to a step's post
// at the zoom it is at, in one of three moves by distance, and at planet zoom
// the globe turns the way of the flick. This file is the pure half: the
// choice and its numbers. The canvas runs it (`MapboxCanvas+StepMove`), the
// navigator replays it backwards (`MapStepTrail`, #2924).

/// How the camera goes to a step's post (#2923, revision 2). Pure.
enum MapStepMove: Equatable {
    /// The post lands in the comfort zone: the camera stays.
    case stay
    /// Near: a straight pan at the same zoom, no overshoot. The faces slide
    /// with the map; nothing is re-laid.
    case pan(duration: TimeInterval)
    /// Farther within the region: out `levels` zoom levels, across and back
    /// in, over `duration` — the faces frozen on the way out, swapped once
    /// at the top (`MapFacesBell`).
    case bell(levels: Double, duration: TimeInterval)
    /// Very far: a cut (the calm camera's dip, #2923), the place's title at
    /// its rest (#2927).
    case cut
    /// At planet zoom: the globe turns at the same zoom, east or west as the
    /// flick went (nil: the short way — a flick north or south).
    case turn(duration: TimeInterval, eastward: Bool?)

    /// Whether the faces drawn now stay what they are through it (no zoom,
    /// no cut): a face drawn now can take the focus at once.
    var keepsFaces: Bool {
        switch self {
        case .stay, .pan: true
        case .bell, .cut, .turn: false
        }
    }

    /// How long it lasts: a cut's dip and settle (`MapCalmCamera`).
    var duration: TimeInterval {
        switch self {
        case .stay: 0
        case .pan(let duration), .bell(_, let duration), .turn(let duration, _): duration
        case .cut: MapCalmCamera.dipOut + MapCalmCamera.dipSettle
        }
    }

    /// The cause the usage measure gives it (#2935): the viewer's flick —
    /// a step, the finger's in the review's numbers — but a cut, which stays
    /// a cut whoever asked for it.
    var usageCause: MapUsageEvent.CameraCause { self == .cut ? .cut : .step }

    /// The same move the other way (#2924's way back): the same pan, bell
    /// or cut; a turn the other way round.
    var reversed: MapStepMove {
        guard case .turn(let duration, let eastward) = self else { return self }
        return .turn(duration: duration, eastward: eastward.map { !$0 })
    }
}

/// Every number of the step's move, tuned on the device.
struct MapStepMoveTuning: Equatable {
    /// A pan up to this many screens (along the move: `screens`).
    var panScreens = 3.0
    /// The pan's length, by distance: the shortest at none, the longest at
    /// `panScreens`.
    var panDurations: ClosedRange<TimeInterval> = 0.25...0.6
    /// The bell goes out at most this many zoom levels, at least
    /// `bellMinLevels`, and lasts at most `bellLongest` in all.
    var bellLevels = 3.0
    var bellMinLevels = 1.0
    var bellBase: TimeInterval = 0.7
    var bellPerLevel: TimeInterval = 0.1
    var bellLongest: TimeInterval = 1
    /// The bell's top frames both ends: their distance there, in screens.
    var bellFrame = 1.0
    /// The region a bell stays within, in metres between the two centres:
    /// farther is another city or country — a cut.
    var regionMetres = 50_000.0
    /// Below this zoom the globe is on the screen (Mapbox's globe gives way
    /// to the flat map between 5 and 6): a step turns it.
    var planetZoom = 5.5
    /// The globe's turn: from the shortest at none to the longest at
    /// `turnFullArc` degrees of arc and beyond.
    var turnDurations: ClosedRange<TimeInterval> = 0.4...1
    var turnFullArc = 90.0
    /// A flick within this many degrees of north or south turns the globe
    /// the short way; any other goes east or west as it went.
    var turnMeridianSlack = 10.0

    static let standard = MapStepMoveTuning()
}

extension MapStepMove {
    /// The move to a post `screens` screens away (`screens(offset:in:)`),
    /// `metres` from the camera's centre: at planet zoom a turn; near, a pan;
    /// farther within the region and framed by a bell of at most
    /// `bellLevels`, a bell (`allowsBell`: not after the viewer's own move,
    /// #2924); else a cut. `arc`: the turn's angle in degrees; `eastward`:
    /// which way it goes. Under Reduce Motion, a cut instead of a bell or a
    /// turn ("fades instead of arcs").
    static func choose(
        screens: Double, metres: Double, planet: Bool, arc: Double = 0, eastward: Bool? = nil,
        allowsBell: Bool = true, reducesMotion: Bool, tuning: MapStepMoveTuning = .standard
    ) -> MapStepMove {
        if planet {
            return reducesMotion ? .cut : .turn(duration: turnDuration(arc: arc, tuning: tuning), eastward: eastward)
        }
        if screens <= tuning.panScreens { return .pan(duration: panDuration(screens: screens, tuning: tuning)) }
        let levels = bellLevels(screens: screens, tuning: tuning)
        guard allowsBell, !reducesMotion, metres <= tuning.regionMetres, levels <= tuning.bellLevels else {
            return .cut
        }
        return .bell(levels: levels, duration: bellDuration(levels: levels, tuning: tuning))
    }

    /// How many screens away `offset` (points, on the screen's axes) is,
    /// along the move: a vertical move of one screen's height is one screen,
    /// as a horizontal one of its width.
    static func screens(offset: CGVector, in size: CGSize) -> Double {
        guard size.width > 0, size.height > 0 else { return 0 }
        return max(abs(Double(offset.dx / size.width)), abs(Double(offset.dy / size.height)))
    }

    /// The pan's length: longer as it goes farther, within `panDurations`.
    static func panDuration(screens: Double, tuning: MapStepMoveTuning = .standard) -> TimeInterval {
        let range = tuning.panDurations
        let share = tuning.panScreens > 0 ? min(1, max(0, screens / tuning.panScreens)) : 1
        return range.lowerBound + (range.upperBound - range.lowerBound) * share
    }

    /// How far out the bell goes for `screens`: enough that both ends fit
    /// at its top (`bellFrame` screens apart there), at least `bellMinLevels`.
    /// Past `bellLevels`, no bell frames it.
    static func bellLevels(screens: Double, tuning: MapStepMoveTuning = .standard) -> Double {
        max(tuning.bellMinLevels, log2(max(screens, 1) / tuning.bellFrame))
    }

    /// The bell's length: a little longer the farther out, never past
    /// `bellLongest`.
    static func bellDuration(levels: Double, tuning: MapStepMoveTuning = .standard) -> TimeInterval {
        min(tuning.bellLongest, tuning.bellBase + tuning.bellPerLevel * levels)
    }

    /// The globe's turn's length for `arc` degrees.
    static func turnDuration(arc: Double, tuning: MapStepMoveTuning = .standard) -> TimeInterval {
        let range = tuning.turnDurations
        let share = tuning.turnFullArc > 0 ? min(1, max(0, arc / tuning.turnFullArc)) : 1
        return range.lowerBound + (range.upperBound - range.lowerBound) * share
    }

    /// Which way the globe turns for a flick on compass `bearing` (0 north,
    /// clockwise): east or west as it went; nil within `turnMeridianSlack`
    /// of north or south — the short way.
    static func turnsEastward(bearing: Double, tuning: MapStepMoveTuning = .standard) -> Bool? {
        let normalised = (bearing.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        let slack = tuning.turnMeridianSlack
        if normalised < slack || normalised > 360 - slack || abs(normalised - 180) < slack { return nil }
        return normalised < 180
    }
}
