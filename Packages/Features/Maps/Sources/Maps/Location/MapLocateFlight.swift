import CoreLocation

/// What a tap on the location button does (#3162), a second tap on Home (#3241),
/// the map's "See posts around
/// you" card and the guest's "Allow location" with it: to where the person is,
/// asking first when they were never asked, waiting when no position is known
/// yet — and never a second move of the map by itself.
@MainActor
final class MapLocateFlight {
    struct Actions {
        var permission: () -> LocationPermission?
        /// The last position the device gave, approximate; nil: none yet.
        var place: () -> CLLocationCoordinate2D?
        /// The system's question, or, once allowed, a fresh position.
        var request: () -> Void
        var openSettings: () -> Void
        var fly: (CLLocationCoordinate2D) -> Void
        /// The arrow's loader; it calls `gaveUp` past its limit.
        var wait: (Bool) -> Void
    }

    private let actions: Actions
    /// A tap waits for the answer to the question, or for a position.
    private(set) var isPending = false
    private var isWaiting = false

    init(actions: Actions) {
        self.actions = actions
    }

    /// Whether the map showing `now` stands where `frame` would take it: a
    /// flight nobody could see.
    static func isThere(_ now: MapRect, _ frame: MapRect) -> Bool {
        abs(now.width / frame.width - 1) < 0.02
            && abs(now.midX - frame.midX) < frame.width * 0.02 && abs(now.midY - frame.midY) < frame.width * 0.02
    }

    func start() {
        switch actions.permission() {
        case nil:
            break
        case .denied:
            actions.openSettings()
        case .notAsked:
            isPending = true
            actions.request()
        case .allowed:
            go()
            // The next tap's position, fresher. It moves nothing now.
            actions.request()
        }
    }

    /// The permission or the position changed.
    func update() {
        guard isPending else { return }
        switch actions.permission() {
        case .allowed: go()
        case .notAsked: break
        case .denied, nil: cancel()
        }
    }

    /// The person moved the map, or something else took it elsewhere: what
    /// they asked for is over.
    func cancel() {
        guard isPending else { return }
        isPending = false
        setWaiting(false)
    }

    private func go() {
        guard let place = actions.place() else {
            isPending = true
            return setWaiting(true)
        }
        isPending = false
        setWaiting(false)
        actions.fly(place)
    }

    private func setWaiting(_ waiting: Bool) {
        guard waiting != isWaiting else { return }
        isWaiting = waiting
        actions.wait(waiting)
    }
}
