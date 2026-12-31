import CoreGraphics
import QuartzCore

// Free navigation's heard face on the faces (#2996, the owner's device check
// 2026-12-17: "the latency is horrible"). The moment the map is freed (the
// viewer's gesture begins, `setHaloSuppressed`), the heard face goes back to
// its plain size and true point THIS frame — from the last pass's resting
// layout, not a pass away — on quick springs (`MapFreeNav.unhearResponse`,
// not the faces' 0.4 s), its halo out at once; the pass laying the others
// lands a frame or so later on the same quick springs. Once the halo comes
// back, the pass that lays the new heard face grows it on the faces' own
// springs.
//
// The reticle (the owner 2026-12-17: "a dot at the centre of the screen,
// like a gun sight"): where the pick measures from — the free map's centre
// (`focusSpot`), where the heard face drifts to. Drawn in the flowers' pass:
// under every face at rest, over them while the viewer aims (#3073, a
// second flowers' pass after the faces) — never a view over the map, which
// would lag it by a frame and sit over the chrome. Its ring hands over to
// the heard face (`MapReticleHandover`). Static, taken by no tap, unseen by
// VoiceOver.

/// The reticle: a 4 pt dot and a 1.5 pt ring 18 pt across, white over a
/// soft dark shadow so it reads on the light and the dark maps, at 0.85.
enum MapFreeNavReticle {
    static let dotRadius: Float = 2
    static let ringDiameter: Float = 18
    static let ringWidth: Float = 1.5
    static let opacity: Float = 0.85
    /// The quad's half side: the ring, its shadow's offset and blur.
    static let reach: Float = 14

    /// Its instance in the flowers' pass, centred on `point`, at `share` of
    /// its opacity (its hand-over's fade, #3073); its dot alone while its
    /// `ring` is away, becoming the heard face's halo.
    static func instance(at point: CGPoint, opacity share: Double = 1, ring: Bool = true) -> MapFlowerInstance {
        let x = Float(point.x), y = Float(point.y)
        // A ring whose half width is far under 0 draws nothing, nor its shadow.
        let halfWidth = ring ? ringWidth / 2 : -reach
        return MapFlowerInstance(
            bounds: SIMD4(x - reach, y - reach, x + reach, y + reach),
            shape: SIMD4(x, y, 0, 0),
            extra: SIMD4((ringDiameter - ringWidth) / 2, halfWidth, MapFlowerInstance.reticle, dotRadius),
            colour: SIMD4(0, 0, 0, opacity * Float(min(max(share, 0), 1)))
        )
    }
}

extension MapFacesScene {
    /// The tops the placement lays: the heard face alone — none while the
    /// map is free, the halo out: no face is heard while it moves, so none
    /// grows or drifts; the heard one springs back to its true point at its
    /// plain size (the owner 2026-12-17), and grows again when the halo
    /// comes back (`MapFreeNav.restDelay`). A change runs a pass, or
    /// relenses a held layout (`PlacementSchedule`, `PlacementHold`).
    var placedTops: [String] {
        guard !haloSuppressed else { return [] }
        return Array(topIDs.prefix(1))
    }

    /// The reticle moves to `point`, drawn in the next frame.
    func setReticle(_ point: CGPoint) {
        guard reticle != point else { return }
        reticle = point
        setNeedsFrame()
    }

    /// The reticle leaves while the map goes to a post, and comes back,
    /// `delay` later (#3235).
    func setReticleAway(_ away: Bool, after delay: TimeInterval = 0) {
        var fade = reticleHandover.fade
        fade.set(away: away, at: CACurrentMediaTime(), after: delay)
        guard fade != reticleHandover.fade else { return }
        reticleHandover.fade = fade
        setNeedsFrame()
    }

    /// The halo goes out (the map freed) or comes back.
    func freeNavHaloSuppressed(_ suppressed: Bool) {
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

    /// A pass laid `tops` (the heard face, or none) and landed: the neutral
    /// layout, or the growth of the face heard again.
    func freeNavLaidOut(tops: [String]) {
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

// MARK: - The reticle's hand-over (#3073)

extension MapFacesScene {
    /// One frame of the reticle's hand-over to the heard face: begun once per
    /// new heard face while the reticle shows, out at once as the map moves
    /// again (`MapReticleHandover`). Begun, its halo shows whole: the ring is
    /// its fade-in. Landed, one light tap.
    func stepReticleHandover(_ frame: MapFacesFrame, at now: CFTimeInterval) {
        let slot = haloHandoff == nil ? haloID.flatMap { id in model.slot(of: id, placing: { frame.placed($0) }) } : nil
        let shown = slot.map { !$0.isDot } ?? false
        let event = reticleHandover.step(
            halo: haloID, haloShown: shown, onReticle: slot.map(isOnReticle) ?? false, aiming: haloSuppressed,
            reticle: reticle != nil, reduceMotion: model.reduceMotion, now: now
        )
        switch event {
        case .began(let id):
            // Whole at once, its breath from its cycle's start (#2805).
            haloFade.show()
            heardHalo.reset()
            heardHaloStep = 0
            renderer.haloLevel = heardHalo.level
            MapFreeNavLog.handover(id)
        case .landed:
            onReticleHandedOver?()
        case nil:
            break
        }
    }

    /// Whether `slot`'s face lies on the reticle's ring: what it hands its
    /// ring to (#3067 hears only such a face).
    private func isOnReticle(_ slot: MapFaceSlot) -> Bool {
        guard let reticle else { return false }
        let halves = slot.halves
        let dx = max(abs(Double(reticle.x - slot.centre.x)) - halves.width, 0)
        let dy = max(abs(Double(reticle.y - slot.centre.y)) - halves.height, 0)
        return (dx * dx + dy * dy).squareRoot() <= MapReticleBlend.ringRadius + MapReticleBlend.ringWidth
    }

    /// The reticle as the flowers' pass draws it under the faces: at rest,
    /// faded with its hand-over; nil while it is drawn over them.
    func reticleUnderFaces(at now: CFTimeInterval) -> MapFlowerInstance? {
        guard let reticle, !reticleHandover.reticleAbove(aiming: haloSuppressed, at: now) else { return nil }
        let opacity = reticleHandover.reticleOpacity(at: now)
        return opacity > 0.002 ? MapFreeNavReticle.instance(at: reticle, opacity: opacity) : nil
    }

    /// ⚠️ OVER THE FACES WHILE THE VIEWER AIMS (#3073, the owner
    /// 2026-12-21): drawn under them, the reticle vanished exactly when a
    /// face passed under it — and with snapping gone (#3067) the reticle
    /// alone says which post is heard. In front while the map is free and
    /// while its ring leaves it, under the faces at rest (a ring on the
    /// heard face's picture would double its halo). It changes layer only
    /// faded out, so it never jumps.
    func reticleOverFaces(at now: CFTimeInterval) -> MapFlowerPass {
        guard let reticle, reticleHandover.reticleAbove(aiming: haloSuppressed, at: now) else {
            return MapFlowerPass()
        }
        let opacity = reticleHandover.reticleOpacity(at: now)
        let ring = reticleHandover.blend(at: now) == nil
        return MapFlowerPass(instances: [MapFreeNavReticle.instance(at: reticle, opacity: opacity, ring: ring)])
    }
}
