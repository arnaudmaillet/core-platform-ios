import CoreGraphics

/// What a flight's content shows at one instant (#2984), as a pure function
/// of its relation (`ZoomContentRelation`) and of how far the flight is
/// between its two ends — the content blend's `t`, 1 at the tile, 0 at the
/// page, whichever way the flight goes.
///
/// A content is three kinds of parts:
/// - **shared**: what both ends draw as ONE view, flown continuously and
///   never faded — the whole of a same layout's words, a different layout's
///   anchors (the author's face and name);
/// - **tile end**: what only the tile end draws — a same layout's cut
///   ("… Show more"), a different layout's tile words, a different kind's
///   landing (the row's words, the tile's picture);
/// - **page end**: what only the page end draws — the words the cut hid, a
///   Follow button, the page's words, a different kind's departing content
///   (the page's picture, its text card).
///
/// ⚠️ NEVER TWO TEXTS ABOVE ZERO AT ONCE (the owner, 2026-12-16). For the
/// two relations whose ends are both words, the tile end is gone before the
/// page end begins: out over the first `fadeSpan` of the flight, in over the
/// last, the window's ground and the shared parts alone in between. A
/// different kind has one operand opaque behind and only the other moving:
/// at most one of them is words (#2987: the landing's content behind for the
/// whole flight, the page's fading over it, so what departs fades over what
/// it lands on).
///
/// Measured against the flight's share, not its time, so it is the same
/// curve on a present, a tap-back, a released grab and a caught flight, and
/// it reads the same way both directions: a close fades the page's words out
/// first and the tile's in last.
public struct ZoomContentPose: Equatable, Sendable {
    /// The share of the flight each end's own parts take to fade: out over
    /// the first `fadeSpan`, in over the last. The ~20 % between is the
    /// window's ground and the shared parts alone. The issue's proposal
    /// (#2984), approved by the owner on 2026-12-16, to tune on the device.
    public static let fadeSpan: CGFloat = 0.4

    /// The widest step between two poses an animation is sampled at
    /// (`path(to:)`): under the gap the ground holds alone, so linear
    /// interpolation between neighbours can never draw both ends' words.
    public static let pathStep: CGFloat = 0.05

    public let relation: ZoomContentRelation
    /// 1 at the tile end, 0 at the page end: `setZoomContentBlend`'s `t`.
    public let tileShare: CGFloat
    /// The window's size at this pose: what a content that places itself
    /// (`ZoomContentRelation.flightPlacesContent` false) is posed for — a
    /// different layout's words scaled with it, a same layout's crop.
    public let windowSize: CGSize
    /// The alpha of what both ends share. Always 1: it is never faded.
    public let shared: CGFloat
    /// The alpha of what only the tile end draws.
    public let tileEnd: CGFloat
    /// The alpha of what only the page end draws.
    public let pageEnd: CGFloat

    public init(relation: ZoomContentRelation, tileShare: CGFloat, windowSize: CGSize) {
        let share = min(max(tileShare, 0), 1)
        self.relation = relation
        self.tileShare = share
        self.windowSize = windowSize
        shared = 1
        switch relation {
        case .sameLayout, .differentLayout:
            // Out over the first `fadeSpan` from the tile, in over the last
            // toward the page: each against nothing.
            tileEnd = Self.eased((share - (1 - Self.fadeSpan)) / Self.fadeSpan)
            pageEnd = Self.eased((Self.fadeSpan - share) / Self.fadeSpan)
        case .differentKind:
            // The two-operand blend (#2987): the landing's content opaque
            // behind, the page's fading over it as the flight nears the tile.
            // A picture card draws the same two operands its own way — the
            // page's picture behind, its own rising (`PostGridFlightCard`):
            // two opaque pictures make the same frame either way round.
            tileEnd = 1
            pageEnd = 1 - share
        }
    }

    /// Whether this pose draws both ends' own parts at once. For a same or a
    /// different layout both ends are words, so it must never be true.
    public var drawsBothEnds: Bool { tileEnd > 0 && pageEnd > 0 }

    /// The poses an animation from here to `target` passes through, ending
    /// on `target` and excluding this one: sampled every `pathStep` of the
    /// flight at most, so each consecutive pair, interpolated linearly by a
    /// keyframe animation, keeps the law (`ZoomContentPoser`).
    public func path(to target: ZoomContentPose) -> [ZoomContentPose] {
        let travel = abs(target.tileShare - tileShare)
        let steps = max(1, Int((travel / Self.pathStep).rounded(.up)))
        return (1...steps).map { step in
            // The last one IS the target, to the bit: the model lands on it.
            guard step < steps else { return target }
            let fraction = CGFloat(step) / CGFloat(steps)
            let width = windowSize.width + (target.windowSize.width - windowSize.width) * fraction
            let height = windowSize.height + (target.windowSize.height - windowSize.height) * fraction
            return ZoomContentPose(
                relation: target.relation,
                tileShare: tileShare + (target.tileShare - tileShare) * fraction,
                windowSize: CGSize(width: width, height: height)
            )
        }
    }

    /// Smoothstep of `x` clamped to 0…1: both fades eased, flat at each end.
    static func eased(_ x: CGFloat) -> CGFloat {
        let clamped = min(max(x, 0), 1)
        return clamped * clamped * (3 - 2 * clamped)
    }
}
