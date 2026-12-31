import Foundation

// The reticle hands over to the heard face (#3073, the owner 2026-12-21:
// "the reticle's ring becomes the heard face's halo"). Nothing linked what
// the viewer aims at with what they hear: the reticle stayed put and the
// heard face lit its halo apart from it. Now, when a face becomes heard
// under the reticle (#3067: only the face in it is heard), the reticle's
// ring leaves it and morphs IN PLACE into that face's halo — its shape from
// the circle to the face's outline, its size from 18 pt to the halo's round
// the growing face, its colour from white to the signature gradient, its
// width from the reticle's to the halo's — and ends as the halo itself, on
// one frame; the reticle fades out as its ring leaves, and back in at the
// focus spot once the morph has ended.
//
// Drawn in the map's own Metal frame, never a view: the morph is the halo's
// own pass (`MapHaloHandoffUniforms.wave`, the shader's `reticleMorph`), a
// blend of two distances, and the reticle is drawn above the faces while the
// viewer aims (the map free) and while it fades out, under them at rest
// (`MapFacesScene+FreeNav`).

/// One hand-over: the face receiving the ring and when it began. Pure.
struct MapReticleMorph: Equatable {
    /// The morph, in seconds: the owner's 0.35–0.4 s, tuned on device. It
    /// runs beside the face's growth, never before it.
    static let duration = 0.38
    /// The reticle fades out over this share of the morph, as its ring
    /// leaves it; it is drawn above the faces till then.
    static let fadeOutShare = 0.35
    /// It fades back in at the focus spot over this, once the morph ended.
    static let returnDuration = 0.15

    let faceID: String
    let start: Double

    /// How far the ring has become the halo at `now`, 0…1: eased out
    /// (cubic) — 0 the reticle's ring, 1 the face's halo.
    func blend(at now: Double) -> Double {
        let linear = min(max((now - start) / Self.duration, 0), 1)
        return 1 - pow(1 - linear, 3)
    }

    /// The ring IS the halo from then on.
    func hasLanded(at now: Double) -> Bool { now - start >= Self.duration }

    /// The reticle back at the focus spot: nothing left to draw.
    func isOver(at now: Double) -> Bool { now - start >= Self.duration + Self.returnDuration }

    /// The reticle's own opacity at `now`, 0…1: out as the ring leaves it,
    /// back once the morph has ended.
    func reticleOpacity(at now: Double) -> Double {
        let elapsed = now - start
        if elapsed < Self.duration {
            return 1 - Self.smooth(elapsed / (Self.duration * Self.fadeOutShare))
        }
        return Self.smooth((elapsed - Self.duration) / Self.returnDuration)
    }

    /// Whether the reticle is still drawn above the faces: till it has
    /// faded out, so it never jumps under the face it lies on.
    func reticleAbove(at now: Double) -> Bool { now - start < Self.duration * Self.fadeOutShare }

    static func smooth(_ value: Double) -> Double {
        let t = min(max(value, 0), 1)
        return t * t * (3 - 2 * t)
    }
}

/// The reticle out while the map goes to a post (#3235, the owner 2026-12-31:
/// it stood in front of the face coming under it), and back at the rest. Pure.
struct MapReticleFade: Equatable {
    static let duration = 0.12
    /// At rest under a post, it waits this long before it comes back: the face
    /// is still settling there, and showed the ring's edge.
    static let settling = 0.4

    private(set) var isAway = false
    private var from = 1.0
    private var start = -Double.infinity

    /// From where it stands: turned round half way, it never jumps. A return
    /// waiting for its `delay` gives way to a sooner one.
    mutating func set(away: Bool, at now: Double, after delay: Double = 0) {
        guard away != isAway || now + delay < start else { return }
        from = opacity(at: now)
        start = now + delay
        isAway = away
    }

    func opacity(at now: Double) -> Double {
        let end = isAway ? 0.0 : 1.0
        guard isMoving(at: now) else { return end }
        return from + (end - from) * MapReticleMorph.smooth((now - start) / Self.duration)
    }

    func isMoving(at now: Double) -> Bool { now - start < Self.duration }
}

/// When the ring hands over (#3073): once per new heard face, while the
/// reticle shows; cancelled at once when the map moves again or the face
/// stops being heard; none under Reduce Motion (the halo cross-fades in,
/// the reticle stays), nor while the reticle is away (#3235): it has no ring
/// to give. Pure, stepped each frame.
struct MapReticleHandover: Equatable {
    /// The hand-over running, if one is.
    private(set) var morph: MapReticleMorph?
    /// The face the ring last went to: nothing plays again while it stays
    /// heard.
    private(set) var handedTo: String?
    /// The reticle away while the map goes to a post.
    var fade = MapReticleFade()
    private var landedNoted = false

    /// What a frame's step asks of the scene.
    enum Event: Equatable {
        /// A morph begins on `faceID`: its halo shows whole at once — the
        /// ring is its fade-in, no second halo fading in on top.
        case began(String)
        /// The ring has become the halo: one light tap.
        case landed
    }

    /// One frame at `now`: `halo` the face wearing the halo (nil: none),
    /// shown at rest on the screen (`haloShown`) and lying on the reticle
    /// (`onReticle`: the face under it, #3067 — a face heard away from it,
    /// a debug pick's, takes its halo as usual); `aiming` the map free (the
    /// finger down, the glide before anything is heard); `reticle` whether
    /// the reticle shows.
    mutating func step(
        halo: String?, haloShown: Bool, onReticle: Bool = true, aiming: Bool, reticle: Bool, reduceMotion: Bool,
        now: Double
    ) -> Event? {
        guard !aiming, reticle, let halo else {
            // The map moves again, or nothing is heard: out at once, and the
            // next face heard receives the ring anew.
            morph = nil
            handedTo = nil
            return nil
        }
        if let running = morph {
            guard running.faceID == halo else {
                // The pick changed mid-way: the new state on the next frame,
                // no ring left over — the new face's halo as usual.
                morph = nil
                handedTo = halo
                return nil
            }
            if running.isOver(at: now) {
                morph = nil
            } else if running.hasLanded(at: now), !landedNoted {
                landedNoted = true
                return .landed
            }
            return nil
        }
        guard halo != handedTo, haloShown else { return nil }
        handedTo = halo
        guard !reduceMotion, onReticle, fade.opacity(at: now) == 1 else { return nil }
        morph = MapReticleMorph(faceID: halo, start: now)
        landedNoted = false
        return .began(halo)
    }

    /// The ring's blend at `now` while it morphs; nil once it is the halo.
    func blend(at now: Double) -> Double? {
        guard let morph, !morph.hasLanded(at: now) else { return nil }
        return morph.blend(at: now)
    }

    /// The reticle's opacity at `now`, 0…1.
    func reticleOpacity(at now: Double) -> Double {
        (morph?.reticleOpacity(at: now) ?? 1) * fade.opacity(at: now)
    }

    /// Whether it still changes: frames to draw.
    func isMoving(at now: Double) -> Bool { morph != nil || fade.isMoving(at: now) }

    /// Whether the reticle is drawn above the faces at `now`: while the
    /// viewer aims, and while a hand-over's reticle fades out.
    func reticleAbove(aiming: Bool, at now: Double) -> Bool {
        aiming || morph?.reticleAbove(at: now) == true
    }
}

/// The blend's numbers (#3073): the shader's `reticleMorph` twin, line for
/// line — at 0 the reticle's ring, at 1 the face's halo. Pure.
enum MapReticleBlend {
    /// The ring's centre line's radius and its width (`MapFreeNavReticle`).
    static let ringRadius = Double(MapFreeNavReticle.ringDiameter - MapFreeNavReticle.ringWidth) / 2
    static let ringWidth = Double(MapFreeNavReticle.ringWidth)
    static let opacity = Double(MapFreeNavReticle.opacity)

    /// The morphing shape's signed distance (points): the reticle's ring's
    /// centre line, `ring` off it, blended toward the halo's shape, `halo`
    /// off the face's edge.
    static func distance(ring: Double, halo: Double, blend: Double) -> Double {
        ring + (halo - ring) * blend
    }

    /// The band's width (points): the reticle's 1.5 pt to the halo's reach
    /// at rest.
    static func width(blend: Double) -> Double {
        ringWidth + (Double(MapFaceHalo.restReach) - ringWidth) * blend
    }
}
