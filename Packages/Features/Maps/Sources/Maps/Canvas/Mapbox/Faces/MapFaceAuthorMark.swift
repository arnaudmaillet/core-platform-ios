import CoreGraphics
import DesignSystem
import Foundation

/// The faces of people the viewer knows show their author (#2925): their
/// avatar in the face's ONE round badge (#3046, `MapFaceBadgeArt`) — a
/// friend and someone followed alike (VoiceOver and the menu tell them
/// apart). A stranger's face, and the viewer's own, show none. Its picture is
/// the author's avatar, one atlas cell per author (`key`), shared by every
/// face of theirs.
struct MapFaceAuthorMark: Hashable {
    /// The atlas key of the author's avatar: one per author.
    let key: String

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

/// The ONE round badge's size and seat on a face (#3046): perfectly round,
/// seated on the face's bottom edge, about 30 % of it below
/// (`AvatarMarkCut.roundOutward`), the face cut round it. The heard face's
/// speaker (`MapSoundToggle`) seats in the same cut. Pure.
enum MapFaceMark {
    /// The badge's diameter on a face of `faceDiameter` points: 38 % of it,
    /// between 12 and 18 pt.
    static func diameter(faceDiameter: Double) -> Double {
        min(18, max(12, faceDiameter * 0.38))
    }

    /// The faces too small to carry one, in points: a 24-pt face would be
    /// half badge.
    static let minimumFaceDiameter = 24.0

    /// The speaker's seat on the heard face: 38 % of it, from 12 pt and
    /// capped (a 134-pt heard face would otherwise get a 51-pt badge). Its
    /// touch target is 44 pt (`MapSoundToggleView.target`).
    static let seatCap = 29.0

    static func seatDiameter(faceDiameter: Double) -> Double {
        min(seatCap, max(12, faceDiameter * 0.38))
    }

    /// The cut's diameter, in points, on a face of `faceDiameter` (its
    /// square's side) that wears a badge (`badged`) and, grown into the heard
    /// look, a speaker's seat (`seats`, opened by `open`, 0…1): the badge's
    /// at rest, the seat's at the heard size, `growth` (0…1, by what the face
    /// draws: `MapFacesModel.heardGrowth(of:)`) between — the cut never
    /// jumps. 0: none — and none under `smallestCut` (#3072): a heard face a
    /// hair short of its heard size (its springs settling, the lens) kept a
    /// badge of a fraction of a point, and its whole bottom edge was cut.
    static func cutDiameter(
        faceDiameter: Double, badged: Bool, seats: Bool, growth: Double, open: Double
    ) -> Double {
        guard faceDiameter >= minimumFaceDiameter else { return 0 }
        let badge = badged ? diameter(faceDiameter: faceDiameter) : 0
        let seat = seats ? seatDiameter(faceDiameter: faceDiameter) * open : 0
        let grown = min(max(growth, 0), 1)
        let cut = badge * (1 - grown) + seat * grown
        return cut < smallestCut ? 0 : cut
    }

    /// A cut under this, in points, is none (#3072): its disc, three pixels
    /// at most, reads as nothing — its going, too.
    static let smallestCut = 1.0

    /// The badge's centre, from its face's centre (y down): centred,
    /// `AvatarMarkCut.roundOutward` of its `diameter` from the face's bottom
    /// edge, `halfHeight` points under its centre (negative: above it). The same on a circle,
    /// a rounded tile and a face at its media's shape.
    static func centreOffset(halfHeight: Double, diameter: Double) -> Double {
        halfHeight + Double(AvatarMarkCut.roundOutward) * diameter
    }
}

/// The room an emoji (or the grey bubble glyph) makes for its face's badge
/// (#3071): the cut reaches into it, so it is drawn smaller and higher, by the
/// cut the face draws NOW. It follows the badge coming, going and growing
/// into the speaker's seat, and a face without a cut draws it as ever. In half
/// the face's short side, from its centre, y down: the same at every size.
/// Pure: the shader's `iconRoom` is its twin.
enum MapFaceIconRoom {
    /// The line above the icon it shrinks toward.
    static let top = 0.772
    /// The lowest point of an icon at its own size: the lowest the app's
    /// emoji reach in their square (`MapFaceIconRoomTests` measures them).
    static let bottom = 0.64
    /// The least it shrinks to: a cut never takes it whole.
    static let least = 0.5

    /// The icon's scale under a cut whose top is at `cutTop`: whole when the
    /// cut stops short of it, else down to touching the cut's edge, which the
    /// gap keeps off the badge.
    static func scale(cutTop: Double) -> Double {
        min(max((cutTop + top) / (bottom + top), least), 1)
    }

    /// How far its centre moves for `scale`: up, 0 at its own size.
    static func shift(scale: Double) -> Double { top * (scale - 1) }

    /// The top of the cut round a badge `diameter` wide, on a face whose
    /// short side is half `half` and whose bottom is `halfHeight` below its
    /// centre, all in one unit.
    static func cutTop(diameter: Double, half: Double, halfHeight: Double) -> Double {
        let mark = AvatarMarkCut.roundMark(diameter: diameter, halfHeight: halfHeight)
        return (mark.centreY - mark.radiusY - mark.gap) / half
    }
}

/// What a face's ONE badge shows (#3046): its author's avatar, its kind's
/// glyph on the mark's grey ground, or the kind's glyph over the author's
/// avatar darkened — never two badges. Each is one atlas cell (`key`).
enum MapFaceBadgeArt: Equatable, Hashable {
    case author(MapFaceAuthorMark)
    case kind(MapFaceBadge)
    case kindOverAuthor(MapFaceBadge, MapFaceAuthorMark)

    /// The badge for a face of `kind` (nil: none) by `author` (nil: a
    /// stranger's or the viewer's own); nil with neither: the face whole.
    static func of(kind: MapFaceBadge?, author: MapFaceAuthorMark?) -> MapFaceBadgeArt? {
        switch (kind, author) {
        case (let kind?, let author?): .kindOverAuthor(kind, author)
        case (let kind?, nil): .kind(kind)
        case (nil, let author?): .author(author)
        case (nil, nil): nil
        }
    }

    var key: String {
        switch self {
        case .author(let author): author.key
        case .kind(let kind): kind.key
        case .kindOverAuthor(let kind, let author): kind.key + "|" + author.key
        }
    }

    /// The author whose avatar it shows, if any.
    var author: MapFaceAuthorMark? {
        switch self {
        case .author(let author), .kindOverAuthor(_, let author): author
        case .kind: nil
        }
    }

    /// The black veil over the author's avatar under a kind's glyph: about
    /// half, so the white glyph reads at 3:1 or more on the lightest avatar
    /// (white under it: #808080, 3.9:1).
    static let veil = 0.5

    /// The glyph over the avatar `avatar`, darkened by `veil`, square. Any
    /// thread: `glyph` is drawn already (`MapFaceBadge.glyph`).
    static func darkened(_ avatar: CGImage, glyph: CGImage?, side: Int = MapFacesAtlas.cell) -> CGImage? {
        MapFacePicture.square(side: side) { context, rect in
            context.draw(avatar, in: rect)
            context.setFillColor(CGColor(gray: 0, alpha: veil))
            context.fill(rect)
            if let glyph {
                let inset = rect.width * MapFaceBadge.glyphInset
                context.draw(glyph, in: MapFacePicture.aspectFit(glyph, in: rect.insetBy(dx: inset, dy: inset)))
            }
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
    /// The names wait to be laid round a badge that changed.
    var namesAreStale = false
}
