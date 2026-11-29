import UIKit

/// How a `PagedTabBar`'s segments divide the room it has: the host's choice
/// (`SegmentSizing`) and the bar's answer (`RowArrangement`), decided in
/// `PagedTabBar.rowArrangement`. Out of `PagedTabBar.swift`, which may not
/// grow (`FileSizeGuardTests`).
extension PagedTabBar {
    /// How the segments divide the room the bar has.
    ///
    /// ⚠️ **A THIRD AXIS, BECAUSE `fillsWidth` WAS CARRYING TWO ANSWERS.** That
    /// Bool means "the host owns my width now" — it is what makes the bar
    /// report `noIntrinsicMetric` — and it was ALSO deciding that the segments
    /// share the room equally. The two came apart the moment one host wanted
    /// the second answer changed without the first: an accessory's width is
    /// UIKit's in both environments (measured: a required width constraint on
    /// the content view is inert), so the bar must go on spanning while the
    /// segments stop being uniform.
    public enum SegmentSizing: Sendable {
        /// Every segment as wide as the widest — one balanced control, and the
        /// right answer whenever the bar has room to spare.
        case equalSlots
        /// Every segment as wide as its own title — "All" narrower than
        /// "Requests" — **but only when equal slots would not fit**.
        ///
        /// ⚠️ **THE CONDITION IS THE WHOLE POINT, AND IT WAS MISSING.** Natural
        /// widths hug, and a hugged row centres itself in a slot it does not
        /// fill: filmed on For You's inline band, "Discover" and "Following"
        /// want 171pt of a 226pt slot and sat with ~27pt of dead glass at each
        /// end, inside a capsule UIKit keeps 234pt wide whatever the row does.
        /// So this asks first — if the equal-slot arrangement fits, it stays,
        /// because filling the glass is what makes the band read as one
        /// control. Measured against the three real strips at 226pt: For You's
        /// equal slots want ~202 and stay, the inbox's want ~298 and give way,
        /// the profile's five want ~333 and give way.
        case naturalWhenCrowded
    }

    /// Whether the row is pinned to both content edges with its segments
    /// sharing the width equally — the arrangement `fillsWidth` alone used to
    /// imply.
    ///
    /// ⚠️ THE TWO HALVES MUST MOVE TOGETHER. `.fill` with the row pinned at
    /// BOTH ends hands all the slack to one arbitrary segment: measured, "All"
    /// came out 52pt wide where its content needed 36, and its selection read
    /// as an oval instead of a disk. Natural widths therefore centre the row
    /// (`rowHugsConstraints`) rather than stretching it.
    /// How the row is laid across the capsule — decided by what fits.
    enum RowArrangement: Equatable {
        /// Pinned to both edges, every segment the widest's width.
        case equalSlots
        /// Pinned to both edges, every segment its natural width PLUS an equal
        /// share of the slack — the strip fills the glass and the pill keeps
        /// the same air on every segment. ⚠️ Centring the naturals instead
        /// left the slack at the ENDS: on For You's docked accessory the pill
        /// stood 13pt off the left edge and "Following" 23pt off the right,
        /// and the viewer read an uneven margin (asked 2026-09-23).
        case naturalsSpread
        /// Centred at natural widths, scrolling when they out-measure the glass.
        case naturalsHug
    }
}
