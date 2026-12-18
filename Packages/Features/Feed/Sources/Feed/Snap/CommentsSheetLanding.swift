import UIKit

/// The page under the comments sheet, as one value (#2287 § 4): what
/// `SnapCommentsSheetPose.setCommentsSheetLayout` draws — how far the media has gone
/// towards the sheet, the room it shrinks into, its scale-out, its corners'
/// way to the preview's — and how far the page's interface has gone.
struct CommentsSheetPose: Equatable {
    /// 0 the page at rest, 1 the media in `region`.
    var progress: CGFloat
    /// The room the media shrinks into, in the window's coordinates.
    var region: CGRect
    /// The media's scale-out where it stands, 0 in, 1 out.
    var out: CGFloat
    /// How far its corners have gone to the preview's.
    var towardsPreview: CGFloat
    /// The page's interface hidden by this share, 0 shown, 1 hidden: a
    /// function of the progress both ways (`CommentsSheetFollow.interfaceHidden`).
    var interface: CGFloat

    /// The page at rest, the room left to whoever draws it.
    static let restingPose = CommentsSheetPose(progress: 0, region: .zero, out: 0, towardsPreview: 0, interface: 0)

    /// The page at rest: what `SnapCommentsSheetPose.clearCommentsSheetLayout` leaves.
    var isAtRest: Bool { progress <= 0.0005 && out <= 0.0005 && interface <= 0.0005 }

    /// A new opening TURNING AROUND from this pose (#2287 § 4): a sheet
    /// reopened while the media was still on its way back. The rising
    /// sheet's own pose (`sheet`) takes over as it reaches the media — until
    /// then the media holds where it stood, the room it shrinks into going
    /// over to the new sheet's — so nothing jumps. `w` 1, the sheet's pose.
    func turningAround(towards sheet: CommentsSheetPose) -> (pose: CommentsSheetPose, caughtUp: Bool) {
        guard progress > 0.001 else { return (sheet, true) }
        let w = min(1, max(0, sheet.progress / progress))
        guard w < 1 else { return (sheet, true) }
        let blend = { (from: CGFloat, to: CGFloat) in from + (to - from) * w }
        let room = CGRect(
            x: blend(region.minX, sheet.region.minX), y: blend(region.minY, sheet.region.minY),
            width: blend(region.width, sheet.region.width), height: blend(region.height, sheet.region.height)
        )
        let pose = CommentsSheetPose(
            progress: max(progress, sheet.progress), region: room, out: blend(out, sheet.out),
            towardsPreview: blend(towardsPreview, sheet.towardsPreview), interface: blend(interface, sheet.interface)
        )
        return (pose, false)
    }
}

/// THE MEDIA'S WAY BACK TO FULL SCREEN (#2287 § 4, #3017): once the
/// comments sheet leaves with no finger on it (its ✕, a tap above it, a
/// swipe let go), the media lands with the sheet — from the pose it stood in
/// to the page at rest — and the session ends only once it has landed.
///
/// ⚠️ NEVER SNAPPED IN FLIGHT (#2287). The session's end
/// (`clearCommentsSheetLayout`, run as UIKit's dismissal completes) once put
/// the page back at once over whatever the motion had left. The page is
/// cleared only from rest — where clearing it changes nothing on the screen.
///
/// ⚠️ THE SHEET'S POSITION ALONE, NO CLOCK OF ITS OWN (#3017, the owner
/// 2026-12-18). The way back ran on a deadline and, once the sheet could no
/// longer be read, on a tail of its own (0.35 s): the media reached full
/// width while the sheet still covered half the screen, then landed ~0.1 s
/// after it had gone, and the page's interface came back late, all at once.
/// Now each frame is where the sheet's share of its way down says
/// (`advance(to:sheetRemaining:sheetHasGone:)`): a frame that cannot be
/// read holds the last one, and the sheet gone is the media landed — the
/// last frame the sheet drew was already at the screen's edge.
///
/// ⚠️ NO DIMMING ON THE WAY BACK (the owner): a media still scaled out — its
/// preview had it — comes back in at its brightness within the first part
/// of the movement; the page's interface comes back over its last 30 %, on
/// the same share (`CommentsSheetFollow.interfaceHidden`).
///
/// Reduce Motion's cross-fade in place moves nothing, so it follows no sheet:
/// it alone runs on a clock (`isTimed`).
struct CommentsSheetLanding {
    let from: CommentsSheetPose
    let start: CFTimeInterval
    /// When a timed landing (Reduce Motion's cross-fade) has landed.
    let deadline: CFTimeInterval
    /// Whether it runs on its own clock rather than on the sheet.
    let isTimed: Bool
    /// The share of the way still to go, 1 at the start, 0 landed.
    private(set) var remaining: CGFloat = 1

    /// The share still to go under which the media's scale-out has gone.
    static let outGoneBy: CGFloat = 0.6

    init(from: CommentsSheetPose, start: CFTimeInterval, duration: CFTimeInterval = 0, timed: Bool = false) {
        self.from = from
        self.start = start
        deadline = start + max(0, duration)
        isTimed = timed
        if from.isAtRest { remaining = 0 }
    }

    var hasLanded: Bool { remaining <= 0 }

    /// The movement at `now`. `sheetRemaining`: the share of its way down
    /// the sheet still has to go (1 where the movement began, 0 off the
    /// screen), nil when this frame cannot read it; `sheetHasGone`: UIKit's
    /// dismissal has completed.
    mutating func advance(to now: CFTimeInterval, sheetRemaining: CGFloat?, sheetHasGone: Bool) -> CommentsSheetPose {
        guard !hasLanded else { return pose(remaining: 0) }
        var share: CGFloat
        if isTimed {
            let span = deadline - start
            let elapsed = span > 0 ? CGFloat((now - start) / span) : 1
            share = 1 - Self.smoothstep(elapsed)
        } else if let sheet = sheetRemaining {
            share = min(1, max(0, sheet))
        } else {
            share = sheetHasGone ? 0 : remaining
        }
        // Only ever on towards rest.
        share = min(share, remaining)
        if share < 0.0005 { share = 0 }
        remaining = share
        return pose(remaining: share)
    }

    /// The pose with `remaining` of the way still to go.
    func pose(remaining share: CGFloat) -> CommentsSheetPose {
        let r = min(1, max(0, share))
        let outShare = Self.smoothstep((r - Self.outGoneBy) / (1 - Self.outGoneBy))
        let progress = from.progress * r
        return CommentsSheetPose(
            progress: progress,
            region: from.region,
            out: from.out * outShare,
            towardsPreview: from.towardsPreview,
            interface: min(from.interface, CommentsSheetFollow.interfaceHidden(progress: progress))
        )
    }

    static func smoothstep(_ t: CGFloat) -> CGFloat {
        let t = min(max(0, t), 1)
        return t * t * (3 - 2 * t)
    }
}

/// THE SHEET'S SHARE OF ITS WAY DOWN, AS THE WAY BACK READS IT, frame by
/// frame (#3017): `SnapCommentsSheetSession.sheetRemainingShare` reads it
/// off the sheet's presentation layer, and this says which reading the
/// media follows.
///
/// ⚠️ ONE FALSE READING IS KNOWN, AND ONLY IT IS HELD, ONE FRAME (#3017,
/// traced on the simulator, 2026-12-18): a presentation layer read on its
/// model frame's end, far from where it was drawn, for one frame (the trap
/// `follow` names, 2026-11-04). Any jump larger than 0.3 of the way was held
/// until two readings agreed within 0.05 — which a fast sheet never does
/// until it slows down: closed on the app's pace (`SheetPace`), the media
/// stood still at 0.965 for three frames while the sheet fell from 631 to
/// 854 pt, then jumped to 0.04; on UIKit's spring, a step past 0.3 (a frame
/// held by the main thread) left the media mid-way, the page's interface
/// hidden, until the sheet had gone. Every other reading is the sheet's.
struct CommentsSheetShareReading {
    /// The share last followed, nil before the first reading.
    private(set) var share: CGFloat?
    /// The sheet's top as last drawn, and whether the last reading was held.
    private var lastDrawnTop: CGFloat?
    private var held = false
    /// How far from the model's end a drawn top is "far".
    static let endReadFar: CGFloat = 40

    /// The share to follow for a reading of `read`, the sheet drawn at
    /// `drawnTop` on its way to `modelTop` (both in the window).
    mutating func follow(_ read: CGFloat, drawnTop: CGFloat, modelTop: CGFloat) -> CGFloat? {
        defer { lastDrawnTop = drawnTop }
        let landsFromAfar = abs(drawnTop - modelTop) < 0.5
            && abs((lastDrawnTop ?? drawnTop) - modelTop) > Self.endReadFar
        if landsFromAfar, !held, share != nil {
            held = true
            return share
        }
        held = false
        share = read
        return read
    }
}
