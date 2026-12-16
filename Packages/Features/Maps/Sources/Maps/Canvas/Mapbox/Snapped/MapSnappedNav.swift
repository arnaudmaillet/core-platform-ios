import CoreGraphics
import Foundation

// Snapped navigation on the map (#2803, the owner 2026-12-08): the viewer
// moves post to post. One finger steps the focus — the halo, its sound and its
// live picture — to the next post in that direction; two fingers, a quick
// zoom or a long press then a drag move the map freely. Free lasts while the
// map moves; ~1 s at rest, the halo hops to the post nearest the focus spot in
// the comfort zone, the camera staying where it rested (#2923). This file is
// the pure half: the tunables, the gesture's classifier, the pick and the
// mode's clock. The canvas wires them (`MapboxCanvas+Snapped`).

/// Every number the owner tunes on the device, in one place (#2803).
struct MapSnappedNavTuning: Equatable {
    /// A one-finger swipe is a step at its release when it is at least this
    /// fast (points a second) or this long (points) — no time window: one
    /// finger never pans the map, so nothing waits on a decision (#2803).
    var stepMinSpeed: CGFloat = 250
    var stepMinDistance: CGFloat = 40
    /// The swipe points the way (#2982, the owner 2026-12-16): a swipe left
    /// aims at and steps to the face on the left of the heard one, right to
    /// the right, up to the face above, down to the face below — the corridor
    /// runs the finger's way. False: the drag it replaced (#2803), the step
    /// against the finger, as a list. DEBUG: the dashboard's "Map: swipe
    /// points the way" (`MapSwipeWayPanel`), read at every gesture
    /// (`MapSnappedNavigator.pointsTheWay`).
    var pointsTheWay = true
    /// The cones around the gesture's direction, in degrees: the first, then
    /// the wider ones when it is empty — widening instead of stopping (#2923).
    /// Since #2982, for the faces off the screen only (`MapSnappedAim`).
    var cones: [Double] = [40, 70, 90]
    /// The swipe's corridor (#2982, the owner 2026-12-16: "the first face
    /// the finger points at"): a band this many points either side of the
    /// step's way, from the focused face's drawn centre; a face whose drawn
    /// frame it meets lies on the way. Half a large face (48 pt, the map's
    /// commonest): the band is a face wide. Fixed — not the focused face's
    /// size (the heard face is 88 to 168 pt: a band that wide takes the faces
    /// beside the way) nor the candidate's (its own frame already counts).
    var corridorHalfWidth: CGFloat = 24
    /// The faces on the screen a step may land on lie within this many
    /// degrees of its way (#2982): the corridor's, and when it meets none,
    /// the nearest — the eight directions. Wider, the faces off the screen
    /// (`cones`), then the reach.
    var fallbackCone: Double = 45
    /// The score's angle weight: `distance × (1 + angleWeight × angle)`, the
    /// angle in radians.
    var angleWeight: Double = 2
    /// A post already focused this session weighs this much more.
    var seenWeight: Double = 1.8
    /// The dwell before the focused post's sound and live picture.
    var dwell: TimeInterval = 0.25
    /// After a free release, a new touch this soon stays free.
    var chainWindow: TimeInterval = 1
    /// A zoom past this many levels while free puts the focus back on the
    /// largest face, as on arriving.
    var zoomChange: Double = 0.25
    /// The halo hops back after this long at rest…
    var restDelay: TimeInterval = 1
    /// …or this long, when the finger was already still at its release.
    var stillRestDelay: TimeInterval = 0.5
    /// A finger slower than this at its release was still, in points a second.
    var stillSpeed: CGFloat = 40
    /// Nothing on screen that way: the nearest post off the screen in the
    /// cone, within this many screen sides of the focused one; farther, the
    /// map reaches for it (`MapSnappedReach`).
    var offscreenReach: CGFloat = 1.5
    /// The step's camera glide.
    var stepGlide: TimeInterval = 0.33
    /// Nothing that way within reach (the owner 2026-12-09: a page turned
    /// into nothing left the map free): the map asks for the posts in its
    /// view grown this many times, again and again, then the world
    /// (`MapSnappedReach.probes`), and steps to the nearest one that way at
    /// the zoom it is at (`MapStepMove`). Nothing on the whole map: it
    /// rebounds `reboundDistance` points that way.
    var reachGrowth: Double = 4
    /// A post on the origin's antipode lies every way at once: every swipe
    /// reaches it (the owner 2026-12-09, Paris and its antipode: no swipe
    /// got there). Within this many metres of it — the arithmetic's slack,
    /// not a region: only the antipode itself has two ways (the owner
    /// 2026-12-09); anywhere else lies one way, the shortest.
    var antipodeSlack: Double = 1_000
    var reboundDistance: CGFloat = 18
    /// A step onto a post's landing, at the camera's rest: `landingTries`
    /// looks every `landingRetry` for its face, then the nearest drawn.
    var landingRetry: TimeInterval = 0.08
    var landingTries = 5
    /// Where the focus sits in the free map: its horizontal middle, this far
    /// down (the upper middle).
    var focusSpotHeight: CGFloat = 0.42
    /// The edge zoom centring the focused post (#2808):
    /// it reaches the middle over this many levels zoomed in, on a smoothstep
    /// — slow to leave, slow to arrive (the owner 2026-12-09: two levels on
    /// a decay was too quick); zooming out leaves it where it is.
    var zoomCentringRange: Double = 4
    /// The comfort zone (the owner 2026-12-08: the map moving at every step
    /// tires the eye): the free map less this share of its width and height
    /// on each side. A step whose post lands inside, its crown wholly in the
    /// free map (`crownPillRoom`, `crownRingRoom`), moves only the halo; any
    /// other re-centres the post on the focus spot, in one glide.
    var comfortInset: CGFloat = 0.2
    /// The room a heard face keeps off the free map's edge (#2811).
    var faceMargin: CGFloat = 16
    /// The comfort zone counts the heard face's crown (#2982, r25, the owner
    /// 2026-12-17): a step stays put only when the pill over the new heard
    /// face and a satellite ring round both fit in the free map
    /// (`MapSnappedCamera.crownRoom`). The pill's room over the face: its
    /// height and its gap (`PlacementSatellites.pillFrame`), 40 pt.
    var crownPillRoom: CGFloat = MapHeardPillView.height + PlacementSatellites.pillGap
    /// The ring's depth round the heard face and its pill: a satellite's gap
    /// off the heard face and its diameter (`PlacementConfig`), 68 pt.
    var crownRingRoom = CGFloat(PlacementConfig.default.satelliteCrownGap + PlacementConfig.default.satelliteDiameter)
    /// Aim beats novelty (#2924): within this many degrees of the flick's
    /// way the nearest face wins, seen or not; #2803's score (and its seen
    /// weight) ranks only what lies outside. Since #2982, among the faces off
    /// the screen only: on the screen, the corridor's first, seen or not.
    var aimCone: Double = 20
    /// The step keeps the viewer's zoom (#2923, revision 2): a pan, a bell or
    /// a cut by distance, the globe turning at planet zoom (`MapStepMove`) —
    /// never a zoom out to frame the next post. A flick back retraces the
    /// session's trail (#2924, `MapStepTrail`), and a flick always finds a
    /// post: past the last cone, on the whole map, the post closest to its
    /// way. Only an empty map rebounds, without a word.
    var move = MapStepMoveTuning.standard

    static let standard = MapSnappedNavTuning()
}

/// What a one-finger swipe is (#2803): a step when quick or long enough at
/// its release; anything less (a touch that barely moved) is nothing.
enum MapSwipeClassifier {
    static func isStep(distance: CGFloat, speed: CGFloat, tuning: MapSnappedNavTuning = .standard) -> Bool {
        speed >= tuning.stepMinSpeed || distance >= tuning.stepMinDistance
    }

    /// The direction the focus steps in for a swipe of `translation` — the
    /// one place the finger becomes the step's way (#2982): pointing, the
    /// finger's own way (a swipe up, the post above); else its opposite (a
    /// swipe up brings the post below, as a list). Everything after it — the
    /// aim, the corridor, the trail's way back, the camera — reads the step's
    /// way, never the finger's.
    static func stepDirection(
        forTranslation translation: CGVector, pointsTheWay: Bool = MapSnappedNavTuning.standard.pointsTheWay
    ) -> CGVector {
        pointsTheWay ? translation : CGVector(dx: -translation.dx, dy: -translation.dy)
    }

    /// The finger's way for a step `direction`: `stepDirection`'s inverse
    /// (the ghost thumb's slide, #2940).
    static func fingerWay(
        forStep direction: CGVector, pointsTheWay: Bool = MapSnappedNavTuning.standard.pointsTheWay
    ) -> CGVector {
        stepDirection(forTranslation: direction, pointsTheWay: pointsTheWay)
    }
}

/// The next post in a direction (#2803): the tvOS focus engine's rule, with a
/// tolerant cone (a flick's angle is imprecise).
enum MapSnappedPick {
    struct Candidate: Equatable {
        let id: String
        /// Where the pass laid its face on the screen (#2863): what a step's
        /// camera centres and the nearest to a spot are measured on.
        let centre: CGPoint
        /// Its frame as drawn (#2982): the springs and the lens's push
        /// included — what the swipe's aim reads, as the faces stood when
        /// it began. Nil: a point at `centre` (a face off the screen).
        var drawn: Frame?

        /// Where the aim sees it: its drawn centre, else `centre`.
        var aimCentre: CGPoint { drawn?.centre ?? centre }
        /// What the corridor meets: its drawn frame, else a point.
        var aimFrame: Frame { drawn ?? Frame(centre: centre, halves: .zero, corner: 0) }
    }

    /// A face's frame on the screen (#2982): a rectangle with rounded
    /// corners, a circle when they are its halves.
    struct Frame: Equatable {
        let centre: CGPoint
        /// Half its width and half its height, in points.
        let halves: CGSize
        /// Its corners' radius, in points: at most its shorter half.
        let corner: CGFloat
    }

    /// The candidate to focus from `origin` (the post focused when the
    /// gesture began) in `direction`: within the first cone, else the wider
    /// one, the lowest `distance × (1 + w × angle)`, a seen post weighing
    /// more. Nil when every cone is empty.
    static func next(
        from origin: CGPoint, direction: CGVector, among candidates: [Candidate], excluding focused: String?,
        seen: Set<String>, tuning: MapSnappedNavTuning = .standard
    ) -> String? {
        let length = hypot(direction.dx, direction.dy)
        guard length > 0 else { return nil }
        for cone in tuning.cones {
            let half = cone * .pi / 180
            var best: (id: String, score: Double)?
            for candidate in candidates where candidate.id != focused {
                let dx = Double(candidate.centre.x - origin.x), dy = Double(candidate.centre.y - origin.y)
                let distance = hypot(dx, dy)
                guard distance > 0.5 else { continue }
                let cosine = (dx * Double(direction.dx) + dy * Double(direction.dy)) / (distance * Double(length))
                let angle = acos(max(-1, min(1, cosine)))
                guard angle <= half else { continue }
                var score = distance * (1 + tuning.angleWeight * angle)
                if seen.contains(candidate.id) { score *= tuning.seenWeight }
                if best.map({ score < $0.score }) ?? true { best = (candidate.id, score) }
            }
            if let best { return best.id }
        }
        return nil
    }

    /// The candidate nearest `spot` inside `zone` (#2923, the comfort
    /// zone); none there, or no zone, the nearest anywhere.
    static func nearest(to spot: CGPoint, among candidates: [Candidate], within zone: CGRect?) -> String? {
        guard let zone else { return nearest(to: spot, among: candidates) }
        let inside = candidates.filter { zone.contains($0.centre) }
        return nearest(to: spot, among: inside.isEmpty ? candidates : inside)
    }

    /// The candidate nearest `spot`.
    static func nearest(to spot: CGPoint, among candidates: [Candidate]) -> String? {
        candidates.min { lhs, rhs in
            hypot(lhs.centre.x - spot.x, lhs.centre.y - spot.y) < hypot(rhs.centre.x - spot.x, rhs.centre.y - spot.y)
        }?.id
    }
}

/// The mode's clock (#2803): snapped, or free while the map moves and for a
/// moment after, till the halo hops back (#2923). Pure: the canvas tells it
/// what happens, with the time.
struct MapSnappedNavMode: Equatable {
    /// Free: the halo is out.
    private(set) var isFree = false
    /// When a free gesture let go, and whether the finger was still then.
    private var freeReleasedAt: TimeInterval?
    private var releasedStill = false
    /// When the map came to rest while free.
    private var restedAt: TimeInterval?
    /// A finger is down, or the map moves.
    private var isBusy = false

    /// A one-finger pan begins: free at once if the map is still gliding
    /// from a free gesture, or a free one let go within the chain window.
    mutating func panBegan(at now: TimeInterval, mapMoving: Bool, tuning: MapSnappedNavTuning = .standard) {
        isBusy = true
        restedAt = nil
        guard isFree else { return }
        let chained = freeReleasedAt.map { now - $0 <= tuning.chainWindow } ?? false
        if !(mapMoving || chained) {
            // A fresh gesture well after the last: it is classified anew.
            isFree = false
        }
    }

    /// The gesture switched to free (held, or gone far), or another free
    /// gesture began (two fingers, a pinch, the edge zoom).
    mutating func becameFree() {
        isFree = true
        isBusy = true
        restedAt = nil
    }

    /// A free gesture let go (its glide may follow).
    mutating func freeReleased(at now: TimeInterval, speed: CGFloat, tuning: MapSnappedNavTuning = .standard) {
        freeReleasedAt = now
        releasedStill = speed < tuning.stillSpeed
    }

    /// A step let go: snapped, nothing pending.
    mutating func stepped() {
        isFree = false
        isBusy = false
        restedAt = nil
        freeReleasedAt = nil
    }

    /// The map is at rest (every gesture and glide over).
    mutating func mapRested(at now: TimeInterval) {
        isBusy = false
        if isFree, restedAt == nil { restedAt = now }
    }

    /// The map moves again (a glide, an animation).
    mutating func mapMoved() {
        isBusy = true
        restedAt = nil
    }

    /// Whether the halo hops back now: free, at rest for its delay.
    func hopsBack(at now: TimeInterval, tuning: MapSnappedNavTuning = .standard) -> Bool {
        guard isFree, !isBusy, let restedAt else { return false }
        return now - restedAt >= delay(tuning)
    }

    /// How long after the rest the halo hops back.
    func delay(_ tuning: MapSnappedNavTuning = .standard) -> TimeInterval {
        releasedStill ? tuning.stillRestDelay : tuning.restDelay
    }

    /// Snapped again (on the post nearest the spot).
    mutating func snappedAgain() {
        isFree = false
        restedAt = nil
        freeReleasedAt = nil
    }
}

/// Where the camera goes for a step (#2803, the owner 2026-12-08: the map
/// moving at every step tires the eye): nowhere when the post lands in the
/// comfort zone with room for its crown (#2982, r25), else the post
/// re-centred on the focus spot. Pure: the
/// camera's new centre in the view, nil to stay.
enum MapSnappedCamera {
    /// How far along its centring an edge zoom is (#2808), 0 to 1: the
    /// levels zoomed in since it began over `zoomCentringRange`. Zooming out
    /// takes nothing back.
    static func centringProgress(
        _ progress: Double, zoomGain: Double, tuning: MapSnappedNavTuning = .standard
    ) -> Double {
        guard zoomGain > 0, tuning.zoomCentringRange > 0 else { return progress }
        return min(1, progress + zoomGain / tuning.zoomCentringRange)
    }

    /// Where the focused post goes as the centring moves from `progress` to
    /// `next` (#2808): the gap to `middle` follows `1 − smoothstep`, so a
    /// zoom split in frames lands where one zoom would.
    static func centring(_ point: CGPoint, towards middle: CGPoint, from progress: Double, to next: Double) -> CGPoint {
        guard next > progress else { return point }
        let left = 1 - smoothstep(progress)
        let keep = left > 1e-9 ? CGFloat((1 - smoothstep(next)) / left) : 0
        return CGPoint(x: middle.x + (point.x - middle.x) * keep, y: middle.y + (point.y - middle.y) * keep)
    }

    private static func smoothstep(_ value: Double) -> Double {
        let t = min(1, max(0, value))
        return t * t * (3 - 2 * t)
    }

    /// `face`: the focused face's half width and height once it is heard
    /// (#2811: a media a third of the screen wide) — the comfort zone keeps
    /// it, with its crown, wholly inside the free map (`crownRoom`).
    static func centre(
        target: CGPoint, spot: CGPoint, free: CGRect, viewCentre: CGPoint, face: CGSize = .zero,
        tuning: MapSnappedNavTuning = .standard
    ) -> CGPoint? {
        let comfort = free.insetBy(dx: free.width * tuning.comfortInset, dy: free.height * tuning.comfortInset)
        guard !(comfort.contains(target) && free.contains(crownRoom(at: target, face: face, tuning: tuning))) else {
            return nil
        }
        return CGPoint(x: viewCentre.x + target.x - spot.x, y: viewCentre.y + target.y - spot.y)
    }

    /// The room a heard face of half size `face` round `target` takes with
    /// its crown (#2982, r25, the owner 2026-12-17): its outline, the pill
    /// over it, and a ring a satellite deep round both — `ring` the larger
    /// of `crownRingRoom` (crown gap + satellite diameter, 68 pt) and
    /// `faceMargin` (16 pt, the owner's recording 2026-12-10: the heard face
    /// landed against the edge), `pill` = `crownPillRoom` (pill height + its
    /// gap, 40 pt):
    ///
    ///     x: target.x ± (face.width + ring)
    ///     y: target.y − (face.height + pill + ring) … target.y + face.height + ring
    ///
    /// For a 134 × 168 heard media: 270 × 344 pt, its centre 192 pt below
    /// the top. A step inside the comfort zone whose crown does not fit
    /// recentres: in r24 a heard face that stayed ~84 pt above the focus
    /// spot, near the top left, left its pill no room and its N and NW
    /// satellites were refused (`pill→edge`, `edge→edge`).
    static func crownRoom(at target: CGPoint, face: CGSize, tuning: MapSnappedNavTuning = .standard) -> CGRect {
        let ring = max(tuning.crownRingRoom, tuning.faceMargin)
        let above = face.height + tuning.crownPillRoom + ring
        return CGRect(
            x: target.x - face.width - ring, y: target.y - above,
            width: 2 * (face.width + ring), height: above + face.height + ring
        )
    }
}

extension MapSnappedCamera {
    /// How far the view moves (in screen points) so a heard face of half
    /// size `face` round `target` sits `margin` inside `free`; nil when it
    /// already does (#2811, the owner 2026-12-10: a face chosen at rest after
    /// a zoom out landed against the screen's edge). The least move, not a
    /// recentring; too large to fit, it is centred.
    static func nudge(target: CGPoint, face: CGSize, free: CGRect, margin: CGFloat) -> CGVector? {
        guard face != .zero, free.width > 0, free.height > 0 else { return nil }
        func axis(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat, _ mid: CGFloat) -> CGFloat {
            guard low <= high else { return value - mid }
            return value < low ? value - low : value > high ? value - high : 0
        }
        let dx = axis(target.x, free.minX + face.width + margin, free.maxX - face.width - margin, free.midX)
        let dy = axis(target.y, free.minY + face.height + margin, free.maxY - face.height - margin, free.midY)
        return dx == 0 && dy == 0 ? nil : CGVector(dx: dx, dy: dy)
    }
}

/// Which face the focus is shown on (#2803). Pure.
enum MapSnappedFocus {
    /// `focus` when it is drawn, or hidden by the first of the three — the
    /// heard face — itself; else the face hiding it, if any.
    ///
    /// ⚠️ HIDDEN BY THE HEARD FACE ITSELF (#2811): a step past the large face
    /// reached a post it covers; it comes forward as the first and is drawn.
    /// Sent back to the hider, the step went nowhere and the map was stuck on
    /// the large face (the owner's recording, 2026-12-10).
    static func shown(_ focus: String, drawn: Set<String>, hider: String?, first: String?) -> String? {
        if drawn.contains(focus) { return focus }
        if let hider, hider == first { return focus }
        return hider
    }
}

/// The three with the focus first (#2803): the focused post takes the rank-1
/// size, the halo and the sound while it is focused; popularity orders the
/// rest. Nil focus: the three by popularity, as today. Pure.
enum MapSnappedOrder {
    static func three(focus: String?, ranked: [String]) -> [String] {
        guard let focus else { return ranked }
        return Array(([focus] + ranked.filter { $0 != focus }).prefix(3))
    }
}

/// What VoiceOver says of a step (#2803): how far and which way the new post
/// is from the one focused before — "2 km south". Pure.
enum MapSnappedSpeech {
    /// `distance` metres on `bearing` degrees (0 north, clockwise), spoken.
    static func whereabouts(distance: Double, bearing: Double) -> String {
        let length: String
        if distance < 950 {
            length = "\(max(10, Int((distance / 10).rounded()) * 10)) m"
        } else if distance < 9_500 {
            length = String(format: "%.1f km", distance / 1000).replacingOccurrences(of: ".0 km", with: " km")
        } else {
            length = "\(Int((distance / 1000).rounded())) km"
        }
        return "\(length) \(compass(bearing))"
    }

    /// The eight points of the compass, spoken.
    static func compass(_ bearing: Double) -> String {
        let names = ["north", "northeast", "east", "southeast", "south", "southwest", "west", "northwest"]
        let normalised = (bearing.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        return names[Int((normalised / 45).rounded()) % 8]
    }

    /// The posts in the rotor's order: by distance from the focused one, a
    /// post already focused weighing `seenWeight` more; the focused first.
    static func rotorOrder(
        from focused: String?, among candidates: [MapSnappedPick.Candidate], seen: Set<String>,
        tuning: MapSnappedNavTuning = .standard
    ) -> [String] {
        guard let origin = candidates.first(where: { $0.id == focused })?.centre else {
            return candidates.map(\.id)
        }
        func score(_ candidate: MapSnappedPick.Candidate) -> Double {
            guard candidate.id != focused else { return -1 }
            let distance = Double(hypot(candidate.centre.x - origin.x, candidate.centre.y - origin.y))
            return seen.contains(candidate.id) ? distance * tuning.seenWeight : distance
        }
        return candidates.sorted { score($0) < score($1) }.map(\.id)
    }
}
