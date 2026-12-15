import CoreGraphics
import Foundation

/// The faces of people the viewer knows show their author (#2925): a small
/// avatar on the face's bottom-leading corner, its rim
/// the faces' rim — the face's own colour round it reads as the cut the
/// shared avatar mark makes (#2756, #2792). ONE mark for a friend and for
/// someone followed: no ring, no badge (the pill and the menu tell them
/// apart). A stranger's face, and the viewer's own, wear none and stay whole.
/// At low zoom, where a face turns into a dot, the mark fades out with it.
/// The heard face (the halo's) wears none either: its pill, right under it,
/// shows the same avatar (the owner 2026-12-15) — and a face growing into the
/// heard look loses it with its growth, getting it back as it shrinks, by
/// what it draws, never by a flag (`MapFacesModel.markShare(of:)`).
///
/// Drawn as a face of its own: one more instance of the faces' pipeline,
/// right after its face's, so a face drawn above covers a neighbour's mark
/// as it covers the neighbour. Its picture is the author's avatar, one atlas
/// cell per author (`key`), shared by every face of theirs.
struct MapFaceAuthorMark: Equatable {
    /// The atlas key of the author's avatar: one per author.
    let key: String

    /// The mark's diameter on a face of `faceDiameter` points: about 16–18
    /// pt on the faces most of the map shows (the issue's), never under 12
    /// on the smallest.
    static func diameter(faceDiameter: Double) -> Double {
        min(18, max(12, faceDiameter * 0.38))
    }

    /// The faces too small to carry one, in points: a 24-pt face would be
    /// half avatar.
    static let minimumFaceDiameter = 24.0


    /// Where the mark's centre sits from its face's centre, in points (y
    /// down): on the outline's bottom-leading corner — a circle's at 45°, a
    /// rounded square's further out in its corner, a top face at its
    /// media's shape (#2785) at its rectangle's. `radius` is the face's
    /// (half its square's side), `corner` the corner its flags carry (1 the
    /// circle), `aspect` its width over its height.
    static func offset(radius: Double, corner: Double, aspect: Double) -> CGVector {
        let n = MapFaceShape.exponent(corner: corner)
        // The super-ellipse |x|^n + |y|^n = 1 meets the diagonal at 2^(-1/n).
        let unit = pow(0.5, 1 / n)
        let halves = aspect == 1 ? (width: 1.0, height: 1.0) : MapFaceAspect.halves(radius: 1, ratio: aspect)
        let short = min(halves.width, halves.height)
        let across = unit * short + (halves.width - short)
        let down = unit * short + (halves.height - short)
        return CGVector(dx: -across * radius, dy: down * radius)
    }

    /// The mark's instance for `face` (its record's instance) at `share` of
    /// its opacity (#2952: fading as its face grows into the heard look), or
    /// nil when the face is too small, not a face, or the mark gone.
    static func instance(for face: MapFaceInstance, cell: UInt32, share: Double = 1) -> MapFaceInstance? {
        guard cell != MapFaceInstance.noCell, face.dot < 0.999, share > 0.001 else { return nil }
        let faceDiameter = Double(face.scale * face.size)
        guard faceDiameter >= minimumFaceDiameter, face.size > 0 else { return nil }
        let corner = Double(MapFaceInstance.Flags.corner(of: face.flags))
        let shift = offset(radius: faceDiameter / 2, corner: corner, aspect: Double(face.aspect))
        let markDiameter = diameter(faceDiameter: faceDiameter)
        let flags: UInt32 = face.flags & MapFaceInstance.Flags.hidden
        return MapFaceInstance(
            mercHi: face.mercHi, mercLo: face.mercLo, ecef: face.ecef,
            offset: face.offset + SIMD2(Float(shift.dx), Float(shift.dy)),
            scale: Float(markDiameter) / face.size, size: face.size,
            // It goes as its face turns into a dot.
            alpha: face.alpha * (1 - face.dot) * Float(min(share, 1)), dot: 0, cell: cell,
            badge: MapFaceInstance.noCell,
            flags: flags, rim: MapFaceRim.width
        )
    }

    /// The picture of an author with no avatar: their initial on the
    /// avatars' light grey ground (#2051). Any thread.
    static func initialPicture(_ initial: String, side: Int = MapFacesAtlas.cell) -> CGImage? {
        MapFacePicture.square(side: side) { context, rect in
            context.setFillColor(CGColor(srgbRed: 0.56, green: 0.56, blue: 0.58, alpha: 1))
            context.fill(rect)
            MapFacePicture.write(initial, in: rect.insetBy(dx: rect.width * 0.1, dy: rect.height * 0.1),
                                 context: context)
        }
    }
}

/// The scene's authors (#2925): each face's mark, and which faces wear each
/// avatar's cell — the scene keeps one, `MapFacesScene+Authors` runs it.
struct MapFaceAuthorsState {
    /// Each face's author mark; none: no mark.
    var marks: [String: MapFaceAuthorMark] = [:]
    /// Each avatar key's picture, kept so a cell evicted draws again.
    var pictures: [String: SendableImage] = [:]
}
