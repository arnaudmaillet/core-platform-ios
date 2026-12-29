import UIKit

/// The rail's and the library's shapes, for their shadows and the unfurl.
enum ReactionRailShape {
    /// The capsule `rect` (its ends half circles), as a path of one
    /// structure whatever its width, so a path animation between two
    /// widths interpolates.
    static func capsule(_ rect: CGRect) -> CGPath {
        rounded(rect, radius: min(rect.width, rect.height) / 2)
    }

    /// `rect` with corners of `radius` at most (a capsule when it is the
    /// half height): the card the rail grows into (#3078).
    static func rounded(_ rect: CGRect, radius: CGFloat) -> CGPath {
        let radius = max(0, min(radius, min(rect.width, rect.height) / 2 - 0.001))
        return CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    }
}
