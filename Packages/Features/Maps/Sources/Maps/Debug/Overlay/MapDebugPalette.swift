// ⚠️ THE WHOLE FILE: DEBUG only — the map's debug overlay (#2981).
#if DEBUG
import UIKit

/// The overlay's fixed colours (#2981): legible over any map, light or dark,
/// and never the brand's — a debug mark must not read as the app's own.
enum MapDebugPalette {
    /// One colour per step direction, clockwise from up (`MapDebugReach`).
    static let directions: [UIColor] = [
        rgb(255, 69, 58), rgb(255, 159, 10), rgb(255, 214, 10), rgb(48, 209, 88),
        rgb(100, 210, 255), rgb(10, 132, 255), rgb(191, 90, 242), rgb(255, 55, 160),
    ]

    /// What a pass did to a face (#2981's colours).
    static let grew = rgb(48, 209, 88)
    static let shrank = rgb(255, 159, 10)
    static let appeared = rgb(10, 132, 255)
    static let left = rgb(255, 69, 58)

    /// The top three's marks.
    static let top = rgb(255, 214, 10)
    /// The hidden posts and the flowers' tethers.
    static let group = rgb(100, 210, 255)
    /// A face's reserved room.
    static let room = UIColor(white: 1, alpha: 0.45)
    /// The finger's path and the thresholds.
    static let finger = UIColor(white: 1, alpha: 0.95)
    static let threshold = UIColor(white: 1, alpha: 0.5)
    /// The focus spot's line and the comfort zone.
    static let focus = rgb(255, 55, 160)

    /// Labels: white on a dark plate.
    static let text = UIColor.white
    static let dim = UIColor(white: 1, alpha: 0.6)
    static let plate = UIColor(white: 0, alpha: 0.72)

    static func direction(_ octant: Int) -> UIColor {
        directions[((octant % directions.count) + directions.count) % directions.count]
    }

    private static func rgb(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> UIColor {
        UIColor(red: red / 255, green: green / 255, blue: blue / 255, alpha: 1)
    }
}
#endif
