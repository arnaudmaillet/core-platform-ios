import DesignSystem
import Foundation

/// Pure formatting for the grid cells' metadata line: abbreviated counts.
/// A post's age is `TimeText`'s `age` role (#3028), like every list's.
public enum PostMetadata {
    /// 1234 → "1.2K" — one shared abbreviation across every post surface.
    public static func count(_ value: Int64) -> String {
        PostGridCount.abbreviate(value)
    }
}

/// The app's one count abbreviation. Lives here because both the grid cells
/// and the profile header's counter row render the same numbers and must not
/// disagree about how 1234 is spelled; `ProfileDisplayModel.abbreviate`
/// delegates to it.
public enum PostGridCount {
    /// 1234 → "1.2K", 1_500_000 → "1.5M".
    ///
    /// Delegates to `CountFormatter` so a grid cell's counters and the profile
    /// header directly above them cannot disagree about how a number is
    /// spelled. ⚠️ That formatter TRUNCATES — 1,999 is "1.9K" — where this
    /// used to round it to "2K"; a counter must never overstate itself.
    public static func abbreviate(_ value: Int64) -> String {
        CountFormatter.compactString(for: value)
    }
}

