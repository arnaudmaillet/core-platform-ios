import CoreGraphics
import Foundation

/// How many photos the picker's grid shows per row (#3163): the levels a pinch
/// moves between, as in Photos. In the order a photo grows.
enum MediaGridLevel: Int, CaseIterable, Comparable {
    /// Finding an older photo.
    case five
    /// The default.
    case three
    /// The whole photo, in its own shape: looking before choosing.
    case one

    static let initial = MediaGridLevel.three

    var columns: Int {
        switch self {
        case .five: 5
        case .three: 3
        case .one: 1
        }
    }

    init?(columns: Int) {
        guard let level = Self.allCases.first(where: { $0.columns == columns }) else { return nil }
        self = level
    }

    /// Whether a tile wears the photo's own shape rather than a square.
    var showsWholePhotos: Bool { self == .one }

    /// The selection circle: smaller at five per row, where 24 pt would hide too
    /// much of each photo.
    var badgeSize: CGFloat { self == .five ? 20 : 24 }

    /// The next level up, where photos are larger; nil at the last.
    var larger: MediaGridLevel? { MediaGridLevel(rawValue: rawValue + 1) }
    /// The next level down; nil at the first.
    var smaller: MediaGridLevel? { MediaGridLevel(rawValue: rawValue - 1) }

    static func < (lhs: MediaGridLevel, rhs: MediaGridLevel) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// The level the picker was left at, kept for its next opening.
@MainActor
struct MediaGridLevelStore {
    static let key = "upload.picker.photosPerRow"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var level: MediaGridLevel {
        get { MediaGridLevel(columns: defaults.integer(forKey: Self.key)) ?? .initial }
        nonmutating set { defaults.set(newValue.columns, forKey: Self.key) }
    }
}

/// Where a pinch lands: the level it was heading for.
///
/// Everything is measured on the LOGARITHM of the photo's width, which is what
/// two fingers scale: doubling a small photo and doubling a large one are the
/// same gesture.
enum MediaGridLanding {
    /// How far ahead the release looks: the seconds its speed is carried on for.
    static let lookahead: CGFloat = 0.1
    /// Under this speed (log width per second) the fingers were at rest, and the
    /// nearest level takes it.
    static let movingSpeed: CGFloat = 0.4
    /// A level the gesture reached and overshot by less than this share of the
    /// gap to the next one is still the one it was going to. Never the level it
    /// left, nor one it is going back from.
    static let overshoot: CGFloat = 0.25

    /// Fingers still for this long before they lift were at rest. The recogniser
    /// goes on giving the speed they had when they last moved.
    static let restingTime: TimeInterval = 0.08

    static func velocity(_ last: CGFloat, afterResting rest: TimeInterval) -> CGFloat {
        rest > restingTime ? 0 : last
    }

    /// - Parameters:
    ///   - logWidth: the pinched photo's width at the release.
    ///   - velocity: its speed, per second, positive while it grows.
    ///   - origin: the level the gesture left.
    ///   - widths: each level's log width.
    static func level(
        logWidth: CGFloat, velocity: CGFloat, from origin: MediaGridLevel, widths: [MediaGridLevel: CGFloat]
    ) -> MediaGridLevel {
        let levels = MediaGridLevel.allCases.filter { widths[$0] != nil }
        let nearest = nearestLevel(to: logWidth + velocity * lookahead, in: levels, widths: widths)
        guard abs(velocity) > movingSpeed else { return nearest }
        let isGrowing = velocity > 0
        let ordered = isGrowing ? levels : levels.reversed()
        // The first level in the gesture's direction, one just overshot included.
        let ahead = ordered.first { level in
            let width = widths[level] ?? 0
            let next = isGrowing ? level.larger : level.smaller
            // Nothing lies past the last level: it takes all that is left.
            guard let next, let nextWidth = widths[next] else { return true }
            let wasReached = isGrowing ? level > origin : level < origin
            let slack = wasReached ? abs(nextWidth - width) * overshoot : 0
            return isGrowing ? logWidth <= width + slack : logWidth >= width - slack
        } ?? nearest
        return isGrowing ? max(ahead, nearest) : min(ahead, nearest)
    }

    private static func nearestLevel(
        to logWidth: CGFloat, in levels: [MediaGridLevel], widths: [MediaGridLevel: CGFloat]
    ) -> MediaGridLevel {
        levels.min { abs((widths[$0] ?? 0) - logWidth) < abs((widths[$1] ?? 0) - logWidth) } ?? .initial
    }
}
