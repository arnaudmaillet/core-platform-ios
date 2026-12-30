import Foundation

// A face's ONE round badge (#3046, `MapFaceMark`): the cut's size, what shows
// in it, and the heard face's speaker's seat — read from what each face
// draws, never from a flag.

/// The cut's values that follow time rather than the face's size (#3046):
/// the speaker's seat opening once the heard face's post is known to sound,
/// and, under Reduce Motion — where a face's size jumps — the badge → speaker
/// cross-fade.
struct MapFaceMarkEase: Equatable {
    /// How far the seat is open, 0…1.
    var open = 0.0
    /// The cross-fade's growth shown under Reduce Motion (nil: none moving).
    var growth: Double?
    /// When it was last stepped.
    var time: Double?

    /// The seat opens or closes over this, in seconds: the cut never jumps.
    static let seatDuration = 0.2
    /// Reduce Motion's plain cross-fade, in seconds.
    static let fadeDuration = 0.25

    /// `value` moved toward `target` by `elapsed` over `duration`.
    static func approach(_ value: Double, _ target: Double, elapsed: Double, duration: Double) -> Double {
        let step = duration > 0 ? max(elapsed, 0) / duration : 1
        return value < target ? min(value + step, target) : max(value - step, target)
    }
}

extension MapFacesModel {
    /// How much of `record`'s badge picture shows in its cut, 0…1: 1 − its
    /// growth into the heard look. Out as a face grows into the heard look —
    /// the speaker in its place — back as it shrinks out of it.
    ///
    /// ⚠️ WHAT THE FACE DRAWS, NEVER A FLAG (the owner's device check
    /// 2026-12-15 on #2952: "the avatar badge blinks at the end of the
    /// annotation's resize animation"). Gated by the halo's flag, the badge
    /// changed in one frame wherever the flag moved apart from the face's
    /// size. Measured on what the face draws, it follows the face whatever
    /// drives it — the finger, the springs, a step — and whenever the halo
    /// moves. Under Reduce Motion, where the size jumps, a plain cross-fade
    /// (`MapFaceMarkEase.fadeDuration`).
    func markShare(of record: MapFaceRecord) -> Double {
        1 - shownGrowth(of: record)
    }

    /// How much of the heard face's speaker shows in `record`'s cut, 0…1
    /// (#3070): its growth into the heard look as the face draws it, by how
    /// far its seat is open — the seat's share of the cut. The glyph fades
    /// with its face to the end, in the cut it shares with it, whatever
    /// drives the face: never a flag, never a clock of its own.
    func speakerShare(of record: MapFaceRecord) -> Double {
        guard record.tier?.isFace == true, record.hasPicture else { return 0 }
        return min(max(record.markEase.open, 0), 1) * shownGrowth(of: record)
    }

    /// `record`'s growth into the heard look as its badge shows it: what it
    /// draws, or under Reduce Motion the plain cross-fade's.
    func shownGrowth(of record: MapFaceRecord) -> Double {
        let growth = reduceMotion ? record.markEase.growth ?? heardGrowth(of: record) : heardGrowth(of: record)
        return min(max(growth, 0), 1)
    }

    /// How far `record` has grown into the heard look now, 0…1, by what it
    /// draws (#2952): its size from the second of the three's to the heard
    /// face's — both its shape's (`PlacementConfig.radius(of:shape:)`), so a
    /// media's heard size (#2811) and a text post's tile — and on a text
    /// bubble its widening into its tile (`MapTextTileFade.growth`); the
    /// further of the two. 0 at the second's size and under, 1 at the heard
    /// face's. Pure.
    func heardGrowth(of record: MapFaceRecord) -> Double {
        let shape = record.placementShape
        let side = record.drawn.scale * largestDiameter
        var growth = Self.growth(
            of: side, from: placement.radius(of: .topSecond, shape: shape) * 2,
            to: placement.radius(of: .topFirst, shape: shape) * 2
        )
        if let tile = record.tile {
            growth = max(growth, MapTextTileFade.growth(aspect: record.drawn.aspect, ratio: tile.aspect))
        }
        return growth
    }

    /// How far `side` has gone from `rest` to `heard`, 0…1; none when the
    /// heard size is not larger (a short text's tile: its shape says). Pure.
    static func growth(of side: Double, from rest: Double, to heard: Double) -> Double {
        guard heard - rest >= 1 else { return 0 }
        return min(max((side - rest) / (heard - rest), 0), 1)
    }

    /// `record`'s cut, in points (`MapFaceMark.cutDiameter`): its badge's
    /// once its picture is on the GPU, the speaker's seat as it grows into
    /// the heard look; 0 on a dot's way or with neither. At its square's
    /// drawn side (a face at its media's shape too, #2785).
    func markDiameter(of record: MapFaceRecord) -> Double {
        guard record.tier?.isFace == true, record.hasPicture else { return 0 }
        // ⚠️ A SEAT CLOSES, IT NEVER GOES (#3070): a face that lost the
        // sound keeps its seat in its cut while it closes (`open`), so the
        // speaker fading there always has its cut; gated by the flag, the
        // seat left the cut on the first frame. Under Reduce Motion the cut
        // follows the cross-fade, as the badge and the speaker in it do: the
        // same disc, faded in place.
        return MapFaceMark.cutDiameter(
            faceDiameter: record.drawn.scale * largestDiameter, badged: record.badge != MapFaceInstance.noCell,
            seats: record.seats || record.markEase.open > 0, growth: shownGrowth(of: record),
            open: record.markEase.open
        )
    }

    /// Where `record`'s icon is drawn on its face now, over the face's square,
    /// from its top left (#3071): whole, or making room for its cut. The
    /// shader's own read (`MapFaceIconRoom`), for a picture drawn off it.
    func iconRoom(of record: MapFaceRecord) -> CGRect {
        let whole = CGRect(x: 0, y: 0, width: 1, height: 1)
        let half = record.drawn.scale * largestDiameter / 2
        let cut = markDiameter(of: record)
        guard cut > 0, half > 0 else { return whole }
        let scale = MapFaceIconRoom.scale(
            cutTop: MapFaceIconRoom.cutTop(diameter: cut, half: half, halfHeight: half)
        )
        let centre = 0.5 + MapFaceIconRoom.shift(scale: scale) / 2
        return CGRect(x: 0.5 - scale / 2, y: centre - scale / 2, width: scale, height: scale)
    }
}
