import CoreGraphics
import Foundation
import Testing
@testable import Maps

/// A satellite changing seat stays in its own sector (#2992): on the 3×3
/// grid a way's sector is its cell; a move between two cells sharing a side
/// glides and stays in them, every frame of its spring; any other change —
/// or a face joining across a neighbour's cell — fades out where it stood
/// and in at its seat, never drawn in between; under Reduce Motion every
/// seat change fades.
struct MapCrownSeatMoveTests {
    /// A heard media 134 × 168 round (200, 400), cells of 60 pt, 6 pt apart.
    private static let grid = PlacementSatellites.grid(
        face: CGRect(x: 133, y: 316, width: 134, height: 168), cell: 60, gap: 6
    )

    private static func axis(_ name: String) -> CGVector {
        MapSatellites.ways.first { $0.name == name }?.vector ?? .zero
    }

    private static func seat(_ name: String) -> CGPoint { grid.seat(axis(name)) }

    private static func motion(
        _ from: CGPoint, _ to: CGPoint, owning names: [String], reducesMotion: Bool = false
    ) -> MapCrownSeatMove.Motion {
        MapCrownSeatMove.motion(
            from: from, to: to, side: grid.cell, grid: grid, own: names.map(axis), reducesMotion: reducesMotion
        )
    }

    /// The centres a face's springs draw it at, every 1/120 s for 1.5 s,
    /// moving from `from` to `to` on the faces' own springs.
    private static func springPath(from: CGPoint, to: CGPoint) -> [CGPoint] {
        var motion = MapFaceMotion(
            offset: CGVector(dx: from.x, dy: from.y), scale: 1, opacity: 1, dot: 0, config: .default
        )
        motion.retarget(MapFaceMotion.Sample(dx: Double(to.x), dy: Double(to.y), scale: 1, opacity: 1, dot: 0), at: 0)
        return (0...180).map { frame in
            let sample = motion.sample(at: Double(frame) / 120)
            return CGPoint(x: sample.dx, y: sample.dy)
        }
    }

    /// Two cells sharing a side: the move glides, and no frame of its spring
    /// draws the face in another way's cell or on the heard face.
    @Test func aMoveBetweenCellsSharingASideGlidesAndStaysInThem() {
        let pairs = [("E", "NE"), ("E", "SE"), ("N", "NW"), ("N", "NE"), ("W", "SW"), ("S", "SE"), ("NW", "W")]
        for (old, new) in pairs {
            #expect(Self.motion(Self.seat(old), Self.seat(new), owning: [old, new]) == .glide, "\(old) → \(new)")
            let others = MapCrownSeatMove.forbidden(Self.grid, own: [Self.axis(old), Self.axis(new)])
            let path = Self.springPath(from: Self.seat(old), to: Self.seat(new))
            #expect(!path.contains { MapCrownSeatMove.enters($0, side: Self.grid.cell, others) }, "\(old) → \(new)")
        }
    }

    /// Any other change crosses a third cell or the heard face: it fades.
    @Test func aMoveAcrossAnotherWaysCellOrTheHeardFaceFades() {
        let pairs = [("E", "N"), ("E", "W"), ("E", "S"), ("NE", "SW"), ("NE", "NW"), ("N", "S"), ("SE", "SW")]
        for (old, new) in pairs {
            #expect(Self.motion(Self.seat(old), Self.seat(new), owning: [old, new]) == .fade, "\(old) → \(new)")
        }
    }

    /// A face joining the crown: along its way's row from outside the grid,
    /// it glides; from beyond a neighbour's cell, or from inside one (a dot
    /// the keep-out left there), it fades.
    @Test func aFaceJoiningAcrossANeighboursCellFades() {
        let east = Self.seat("E")
        #expect(Self.motion(CGPoint(x: east.x + 200, y: east.y), east, owning: ["E"]) == .glide)
        #expect(Self.motion(CGPoint(x: east.x + 30, y: east.y - 260), east, owning: ["E"]) == .fade)
        #expect(Self.motion(Self.seat("NE"), east, owning: ["E"]) == .fade, "from inside NE's cell")
        // Leaving the crown the same way: out along its row, a glide.
        #expect(Self.motion(east, CGPoint(x: east.x + 200, y: east.y), owning: ["E"]) == .glide)
    }

    /// Under Reduce Motion every seat change fades; no move is no fade.
    @Test func underReduceMotionEverySeatChangeFades() {
        #expect(Self.motion(Self.seat("E"), Self.seat("NE"), owning: ["E", "NE"], reducesMotion: true) == .fade)
        #expect(Self.motion(Self.seat("E"), Self.seat("E"), owning: ["E"], reducesMotion: true) == .glide)
    }

    /// The fade, frame by frame: at its old seat fading out, then at its new
    /// one fading in — never between them, so no frame draws it in another
    /// way's cell.
    @Test func aFadeIsNeverDrawnBetweenItsTwoSeats() {
        let from = Self.seat("E"), to = Self.seat("N")
        let fade = MapCrownSeatFades.Fade(from: CGVector(dx: from.x, dy: from.y), start: 10)
        let others = MapCrownSeatMove.forbidden(Self.grid, own: [Self.axis("E"), Self.axis("N")])
        let total = MapCrownSeatFades.fadeOut + MapCrownSeatFades.fadeIn
        var alphas: [Double] = []
        for frame in 0...Int(total * 120 + 12) {
            let time = 10 + Double(frame) / 120
            let look = MapCrownSeatFades.look(of: fade, target: CGVector(dx: to.x, dy: to.y), at: time)
            let place = CGPoint(x: look.offset.dx, y: look.offset.dy)
            #expect(place == from || place == to)
            #expect(look.alpha == 0 || !MapCrownSeatMove.enters(place, side: Self.grid.cell, others))
            alphas.append(look.alpha)
        }
        #expect(alphas.first == 1 && alphas.last == 1)
        let lowest = alphas.firstIndex(of: alphas.min() ?? 0) ?? 0
        #expect(alphas[...lowest] == alphas[...lowest].sorted(by: >)[...], "fading out")
        #expect(alphas[lowest...] == alphas[lowest...].sorted()[...], "then in")
        #expect(MapCrownSeatFades.isFadedIn(fade, at: 10 + total))
    }
}
