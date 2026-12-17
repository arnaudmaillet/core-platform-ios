import CoreGraphics
import QuartzCore

// The free map's heard face on the faces (DEBUG `-map-free-nav`, the owner's
// device check 2026-12-17: "the latency is horrible"). The moment the map is
// freed (the viewer's gesture begins, `setHaloSuppressed`), the heard face
// goes back to its plain size and true point THIS frame — from the last
// pass's resting layout, not a pass away — on quick springs
// (`MapFreeNav.unhearResponse`, not the faces' 0.4 s), its halo out at once;
// the pass laying the others lands a frame or so later on the same quick
// springs. Once the halo hops back, the pass that lays the new heard face
// grows it on the faces' own springs.
//
// The reticle (the owner 2026-12-17: "a dot at the centre of the screen,
// like a gun sight"): where the pick measures from — the free map's centre
// (`snappedFocusSpot`), where the heard face drifts to. Drawn in the
// flowers' pass, so above the map and under every face, which covers it
// (a view over the map would sit over the faces too: they are drawn in the
// map's own Metal layer). Static, taken by no tap, unseen by VoiceOver.

/// The free map's reticle (DEBUG `-map-free-nav`): a 4 pt dot and a 1.5 pt
/// ring 18 pt across, white over a soft dark shadow so it reads on the light
/// and the dark maps, at 0.85.
enum MapFreeNavReticle {
    static let dotRadius: Float = 2
    static let ringDiameter: Float = 18
    static let ringWidth: Float = 1.5
    static let opacity: Float = 0.85
    /// The quad's half side: the ring, its shadow's offset and blur.
    static let reach: Float = 14

    /// Its instance in the flowers' pass, centred on `point`.
    static func instance(at point: CGPoint) -> MapFlowerInstance {
        let x = Float(point.x), y = Float(point.y)
        return MapFlowerInstance(
            bounds: SIMD4(x - reach, y - reach, x + reach, y + reach),
            shape: SIMD4(x, y, 0, 0),
            extra: SIMD4((ringDiameter - ringWidth) / 2, ringWidth / 2, MapFlowerInstance.reticle, dotRadius),
            colour: SIMD4(0, 0, 0, opacity)
        )
    }
}

extension MapFacesScene {
    /// The reticle moves to `point` (DEBUG `-map-free-nav`), drawn in the
    /// next frame.
    func setReticle(_ point: CGPoint) {
        guard reticle != point else { return }
        reticle = point
        setNeedsFrame()
    }

    /// The halo goes out (the map freed) or comes back (the hop), on the
    /// free map; nothing otherwise.
    func freeNavHaloSuppressed(_ suppressed: Bool) {
        guard MapFlags.freeNav else { return }
        guard suppressed else {
            // Heard again: the growth on the faces' own springs.
            model.quickSprings = nil
            return
        }
        let now = CACurrentMediaTime()
        // The halo out now, not over its fade (`MapFaceHaloFade.fadeOut`).
        haloFade.restart()
        model.quickSprings = MapFaceQuickSprings(
            response: MapFreeNav.unhearResponse, until: now + MapFreeNav.unhearWindow
        )
        // The heard face where the last pass would rest it, now.
        guard let id = topIDs.first, model.records[id]?.tier == .topFirst,
              let entry = restingLayout?.entries.first(where: { $0.id == id }) else { return }
        model.apply(entry, at: now)
        freeNavNeutral = true
        MapFreeNavLog.neutralApplied(id, how: "resting slot, this frame")
    }

    /// A pass laid `tops` (the heard face, or none) and landed: on the free
    /// map, the neutral layout, or the growth of the face heard again.
    func freeNavLaidOut(tops: [String]) {
        guard MapFlags.freeNav else { return }
        if tops.isEmpty {
            guard haloSuppressed, !freeNavNeutral else { return }
            freeNavNeutral = true
            MapFreeNavLog.neutralApplied(nil, how: "pass")
        } else if freeNavNeutral, let id = tops.first {
            freeNavNeutral = false
            MapFreeNavLog.heard(id)
        }
    }
}
