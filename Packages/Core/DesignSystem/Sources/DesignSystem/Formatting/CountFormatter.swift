import Foundation

/// The app's one way to spell a count.
///
/// Follower counts, view counts, likes, segment titles and row context all show
/// the same kind of number, often on the same screen — a profile header sits
/// directly above a grid whose cells carry their own counters. Two spellings of
/// 1,999 in that space ("1.9K" and "2K") read as two different numbers, so this
/// is deliberately the only implementation and everything else delegates here.
///
/// **Truncating, not rounding.** 1,999 is "1.9K", never "2K": the abbreviation
/// must never claim more than the count it came from. Rounding up is how a
/// profile ends up advertising a thousand followers it does not have. For
/// negatives the truncation is toward zero, on the same principle — the
/// magnitude shown is never larger than the real one.
///
/// **One decimal under 10 of a unit, none from 10** (the owner, 2026-12-20:
/// « à partir de 9.9K on passe à 10K, à partir de 9.9M à 10M »), and billions
/// as B: "9.9K", "10K", "88K", "999K", "1.2M", "88M", "999M", "1.2B" — never
/// "12.4K", "999.9K" or "8888.8M". Still truncated: 12,900 is "12K". The
/// widest a count can then be is short and known
/// (`SnapFooterActionGroup.worstCountWidth`).
public enum CountFormatter {
    /// 0 → "0", 1_240 → "1.2K", 1_999 → "1.9K", 12_900 → "12K",
    /// 1_000_000 → "1M", 2_400_000_000 → "2.4B".
    public static func compactString(for value: Int64) -> String {
        let magnitude = abs(value)
        switch magnitude {
        case 1_000_000_000...:
            return trimmed(Double(value) / 1_000_000_000) + "B"
        case 1_000_000...:
            return trimmed(Double(value) / 1_000_000) + "M"
        case 1_000...:
            return trimmed(Double(value) / 1_000) + "K"
        default:
            return String(value)
        }
    }

    public static func compactString(for value: Int) -> String {
        compactString(for: Int64(value))
    }

    /// `compactString` in words, for VoiceOver, which spells "74K" as letters:
    /// "74 thousand", "1.2 million", "493".
    public static func spokenString(for value: Int64) -> String {
        let short = compactString(for: value)
        let units: [Character: String] = ["K": "thousand", "M": "million", "B": "billion"]
        guard let last = short.last, let unit = units[last] else { return short }
        return short.dropLast() + " " + unit
    }

    /// One decimal place, truncated, with a trailing ".0" dropped so 1,000
    /// reads "1K" rather than "1.0K" — and none from 10 of the unit up:
    /// 12,900 reads "12K".
    private static func trimmed(_ value: Double) -> String {
        guard abs(value) < 10 else { return String(Int(value.rounded(.towardZero))) }
        let truncated = (value * 10).rounded(.towardZero) / 10
        return truncated == truncated.rounded()
            ? String(Int(truncated))
            : String(format: "%.1f", truncated)
    }
}

public extension BinaryInteger {
    /// `1_240.formattedCompact()` → "1.2K". Sugar over
    /// ``CountFormatter/compactString(for:)-(Int64)`` for call sites that read
    /// better with the number first.
    func formattedCompact() -> String {
        CountFormatter.compactString(for: Int64(self))
    }
}
