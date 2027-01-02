import QuartzCore

// The faces stand aside while the map travels to where the viewer is (#3278):
// the map crosses the levels one after the other, and the faces of each would
// come and go in a blink. They leave as it starts, and come back where it rests.

/// How much of the faces shows. Pure.
struct MapFacesAside: Equatable {
    /// How long they take to leave, then to come back.
    static let out: CFTimeInterval = 0.15
    static let back: CFTimeInterval = 0.25

    private(set) var isAside = false
    private var since: CFTimeInterval = 0
    /// What showed as it turned: a turn half-way goes on from there.
    private var from: Double = 1

    init() {}

    mutating func turn(_ aside: Bool, at now: CFTimeInterval) {
        guard aside != isAside else { return }
        from = share(at: now)
        isAside = aside
        since = now
    }

    func share(at now: CFTimeInterval) -> Double {
        let target: Double = isAside ? 0 : 1
        let travelled = min(max((now - since) / (isAside ? Self.out : Self.back), 0), 1)
        return from + (target - from) * travelled
    }

    func isMoving(at now: CFTimeInterval) -> Bool { share(at: now) != (isAside ? 0 : 1) }
}

extension MapFacesScene {
    /// The faces leave, or come back, with what goes with them.
    func standAside(_ isAside: Bool) {
        guard isAside != aside.isAside else { return }
        aside.turn(isAside, at: CACurrentMediaTime())
        setNeedsFrame()
    }
}

extension MapFacesDrawList {
    /// The faces, their halos, their flowers and the places' names at `share`
    /// of themselves. The reticle over the faces is the viewer's: it stays.
    mutating func show(_ share: Float) {
        guard share < 1 else { return }
        for index in instances.indices { instances[index].alpha *= share }
        for index in halos.indices { halos[index].view.z *= share }
        for index in halosOver.indices { halosOver[index].view.z *= share }
        for index in flowers.instances.indices { flowers.instances[index].colour.w *= share }
        for index in flowers.branches.indices { flowers.branches[index].leaf.w *= share }
        placeNames = placeNames.map { Self.dimmed($0, share) }
        placeCount = placeCount.map { Self.dimmed($0, share) }
    }

    private static func dimmed(_ name: MapPlaceLabelQuad, _ share: Float) -> MapPlaceLabelQuad {
        MapPlaceLabelQuad(key: name.key, rect: name.rect, opacity: name.opacity * share)
    }
}
