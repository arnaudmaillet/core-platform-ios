import CoreGraphics
import Foundation

/// The arithmetic of a pinch over the album (#3163): where each level's grid
/// stands, and how much of it shows, for a photo of a given width at a given
/// place.
///
/// Every level is the same album at another size, so one pinched photo is enough
/// to line them all up: each grid is scaled until its copy of that photo has the
/// width the fingers give it, and set down on it. Nothing here keeps a history:
/// the same pose always draws the same picture, which is what lets a gesture be
/// reversed, let go and caught again anywhere between two levels.
struct MediaGridZoomModel {
    /// The pinched photo, as it stands on the screen.
    struct Pose: Equatable {
        /// The natural logarithm of its width: what two fingers scale.
        var logWidth: CGFloat
        var center: CGPoint

        var width: CGFloat { exp(logWidth) }
    }

    /// One level's grid, lined up on the pinched photo.
    struct Placement: Equatable {
        var scale: CGFloat
        /// Where the album's own origin falls, on the screen.
        var origin: CGPoint
        /// The whole album at this level, on the screen.
        var extent: CGRect

        func rect(of frame: CGRect) -> CGRect {
            CGRect(
                x: origin.x + frame.minX * scale, y: origin.y + frame.minY * scale,
                width: frame.width * scale, height: frame.height * scale
            )
        }
    }

    let geometries: [MediaGridLevel: MediaGridGeometry]
    /// The pinched photo's place in the album.
    let anchor: Int
    let viewport: CGSize
    /// What the bars, the notice and the tray cover.
    let top: CGFloat
    let bottom: CGFloat

    /// How far past the last level a pinch can pull, as a share of the width.
    static let give: CGFloat = 0.18

    // MARK: - Widths

    func logWidth(of level: MediaGridLevel) -> CGFloat {
        log(geometries[level]?.side ?? 1)
    }

    var logWidths: [MediaGridLevel: CGFloat] {
        geometries.mapValues { log($0.side) }
    }

    /// The width the fingers ask for, held back past the two ends.
    func resisted(_ asked: CGFloat) -> CGFloat {
        let low = logWidth(of: .five)
        let high = logWidth(of: .one)
        if asked < low { return low - Self.resistance(low - asked) }
        if asked > high { return high + Self.resistance(asked - high) }
        return asked
    }

    /// What the fingers had asked for, from what is drawn: a pinch that catches
    /// the grid past an end carries on from there.
    func unresisted(_ drawn: CGFloat) -> CGFloat {
        let low = logWidth(of: .five)
        let high = logWidth(of: .one)
        if drawn < low { return low - Self.pull(behind: low - drawn) }
        if drawn > high { return high + Self.pull(behind: drawn - high) }
        return drawn
    }

    private static func resistance(_ pull: CGFloat) -> CGFloat { give * pull / (pull + give) }
    private static func pull(behind drawn: CGFloat) -> CGFloat {
        let held = min(drawn, give * 0.95)
        return give * held / (give - held)
    }

    // MARK: - What shows

    /// How far the grid is from one level to the next, eased: the fade between
    /// two grids is quick in its middle and still at both ends.
    private func passage(_ logWidth: CGFloat, from: MediaGridLevel, to: MediaGridLevel) -> CGFloat {
        let start = self.logWidth(of: from)
        let end = self.logWidth(of: to)
        guard end > start else { return 1 }
        let share = min(max((logWidth - start) / (end - start), 0), 1)
        return share * share * (3 - 2 * share)
    }

    /// How much a level's grid shows over the ones under it. The grid of small
    /// photos is always whole, at the bottom.
    func opacity(of level: MediaGridLevel, at logWidth: CGFloat) -> CGFloat {
        guard let under = level.smaller else { return 1 }
        return passage(logWidth, from: under, to: level)
    }

    /// How far a level has come in at the album's two ends. It has more rows
    /// than the grid under it, so they stand above the first one and below the
    /// last: they come in ahead of the rest, for the edge to stay covered, and
    /// are gone once the smaller grid is alone — not dropped as it settles.
    func joining(of level: MediaGridLevel, at logWidth: CGFloat) -> CGFloat {
        min(opacity(of: level, at: logWidth) * 3, 1)
    }

    /// How much a tile shows beside the grid under it: whole, so a side the
    /// smaller grid does not reach is never empty. Under the last level the
    /// grid has nowhere left to go, and only its own margin shows.
    func besideOpacity(of level: MediaGridLevel, at logWidth: CGFloat) -> CGFloat {
        level == .five ? 1 : 1 - pastTheSmallest(logWidth)
    }

    /// How far under five per row the pinch has pulled, from 0 to 1: on the way
    /// there the larger grid leaves the sides, and the small one takes the
    /// middle of the screen.
    private func pastTheSmallest(_ logWidth: CGFloat) -> CGFloat {
        min(max((self.logWidth(of: .five) - logWidth) / 0.1, 0), 1)
    }

    /// The pinched photo's height at this width: a square's, becoming its own as
    /// the whole photos come in. A finger on the top of the square stays on the
    /// top of the photo.
    func photoHeight(at logWidth: CGFloat) -> CGFloat {
        guard let geometry = geometries[.one], geometry.count > anchor else { return exp(logWidth) }
        let whole = geometry.frame(at: anchor)
        let own = whole.height / whole.width
        return exp(logWidth) * (1 + (own - 1) * opacity(of: .one, at: logWidth))
    }

    // MARK: - Places

    func placement(of level: MediaGridLevel, at pose: Pose) -> Placement? {
        guard let geometry = geometries[level], geometry.count > anchor else { return nil }
        let scale = pose.width / geometry.side
        let photo = geometry.frame(at: anchor)
        let origin = CGPoint(x: pose.center.x - photo.midX * scale, y: pose.center.y - photo.midY * scale)
        return Placement(
            scale: scale, origin: origin,
            extent: CGRect(
                x: origin.x, y: origin.y, width: geometry.width * scale, height: geometry.contentHeight * scale
            )
        )
    }

    /// The pinched photo in a grid at rest at `level`, scrolled to `offset`.
    func pose(at level: MediaGridLevel, offset: CGFloat) -> Pose {
        guard let geometry = geometries[level], geometry.count > anchor else { return Pose(logWidth: 0, center: .zero) }
        let photo = geometry.frame(at: anchor)
        return Pose(logWidth: log(geometry.side), center: CGPoint(x: photo.midX, y: photo.midY - offset))
    }

    /// Where a grid at rest at `level` scrolls to so the pinched photo stays at
    /// this height, the album's top and bottom never leaving a gap.
    func restingOffset(at level: MediaGridLevel, keepingCenter y: CGFloat) -> CGFloat {
        guard let geometry = geometries[level], geometry.count > anchor else { return -top }
        let wanted = geometry.frame(at: anchor).midY - y
        let last = max(geometry.contentHeight + bottom - viewport.height, -top)
        return min(max(wanted, -top), last)
    }

    /// The pose, kept where the grids drawn there cover the screen between them:
    /// no strip beside the album, no gap over its first row or under its last.
    ///
    /// The photo is where the fingers are except where that would uncover an
    /// edge. The limits move smoothly with the width: a level's join in as it
    /// does, but for the sides of the two small ones, which always go together.
    func clamped(_ pose: Pose) -> Pose {
        let both = limits(for: [.five, .three], at: pose)
        let alone = limits(for: [.five], at: pose)
        var limits = alone.mixed(with: both, by: joining(of: .three, at: pose.logWidth))
        let sides = both.mixed(with: alone, by: pastTheSmallest(pose.logWidth))
        limits.left = sides.left
        limits.right = sides.right
        let entering = joining(of: .one, at: pose.logWidth)
        if entering > 0 {
            limits = limits.mixed(with: self.limits(for: MediaGridLevel.allCases, at: pose), by: entering)
        }
        var clamped = pose
        clamped.center = limits.clamp(pose.center)
        return clamped
    }

    private struct Limits {
        var left: CGFloat
        var right: CGFloat
        var upper: CGFloat
        var lower: CGFloat

        func mixed(with other: Limits, by share: CGFloat) -> Limits {
            func mix(_ from: CGFloat, _ to: CGFloat) -> CGFloat { from + (to - from) * share }
            return Limits(
                left: mix(left, other.left), right: mix(right, other.right),
                upper: mix(upper, other.upper), lower: mix(lower, other.lower)
            )
        }

        func clamp(_ point: CGPoint) -> CGPoint {
            CGPoint(x: Self.clamp(point.x, left, right), y: Self.clamp(point.y, upper, lower))
        }

        /// Limits that cross mean nothing can cover both sides: the middle.
        private static func clamp(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
            low > high ? (low + high) / 2 : min(max(value, low), high)
        }
    }

    private func limits(for levels: [MediaGridLevel], at pose: Pose) -> Limits {
        // How far each grid reaches from the pinched photo's middle.
        var before = CGSize.zero
        var after = CGSize.zero
        var shortestAbove = CGFloat.greatestFiniteMagnitude
        for level in levels {
            guard let geometry = geometries[level], geometry.count > anchor else { continue }
            let scale = pose.width / geometry.side
            let photo = geometry.frame(at: anchor)
            before.width = max(before.width, photo.midX * scale)
            before.height = max(before.height, photo.midY * scale)
            after.width = max(after.width, (geometry.width - photo.midX) * scale)
            after.height = max(after.height, (geometry.contentHeight - photo.midY) * scale)
            shortestAbove = min(shortestAbove, photo.midY * scale)
        }
        // An album shorter than the screen stays hung from the top.
        let upper = min(viewport.height - bottom - after.height, top + shortestAbove)
        return Limits(
            left: viewport.width - after.width, right: before.width,
            upper: upper, lower: top + before.height
        )
    }
}
