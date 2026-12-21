import Foundation

/// What a time is FOR on a screen (#3028). A site declares a role and never a
/// format, a template or a style: `TimeText` turns the role into words, and
/// the device's region decides the order, the separators and the 12- or
/// 24-hour clock. The same idea as the list contract's kinds (#2902).
///
/// The six roles, then the variants a role keeps for one register:
///
/// | Role | Reads | For |
/// |---|---|---|
/// | `age` | `now` · `5m` · `3h` · `2d`, then `18/12`, `18/12/2025` | a list's age: conversations, comments, notifications, a feed's meta line, a grid tile, the map's rows |
/// | `spokenAge` | `just now` · `5 minutes ago` · `2 days ago`, then `on 18 December` | sentences, and the VoiceOver label of every `age` |
/// | `clock` | `17:06` · `5:06 PM` | a message in a conversation |
/// | `day` | `Today` · `Yesterday` · `Monday` · `18 December` · `18 December 2025` | a day pill, a section's title |
/// | `date` | `18 Dec 2025` | Settings' dates |
/// | `dateTime` | `Thu 18 Dec at 17:06` | a deadline: "Paused until…", "Muted until…" |
///
/// Variants: `longDate` (`18 December 2025`), `fullDateTime` (`Thursday 18
/// December 2025 at 17:06`, a message's long-press title), `month` (`July`,
/// `September 2025` another year: History's older groups) and
/// `weekdayInitial` (`T`, spoken `Thursday`: the activity chart's columns).
///
/// Durations (a voice's `30″`, screen time, "for 1 hour") are not a role:
/// they have their own rules (#2294).
public enum TimeRole: Hashable, Sendable, CaseIterable {
    /// A short age, a numeric date past a week.
    case age
    /// An age as a phrase, a spelled-out date past a week.
    case spokenAge
    /// The hour alone.
    case clock
    /// A day's name: today, yesterday, a weekday within the week, a date.
    case day
    /// A date, medium length.
    case date
    /// A date, the month spelled out.
    case longDate
    /// A day and its hour, short.
    case dateTime
    /// A day and its hour, every word spelled out.
    case fullDateTime
    /// A month's name, its year when it is another year's.
    case month
    /// A weekday's initial.
    case weekdayInitial
}

/// A time inside a phrase the contract owns whole (#3028): no site glues
/// "ago", "Last used", "Saved", "Added" or "until" to a time, so there is one
/// place to translate.
public enum TimePhrase: Hashable, Sendable, CaseIterable {
    /// "Last used 5 minutes ago", "Last used just now", "Last used on 18 December".
    case lastUsed
    /// "Saved 2 hours ago".
    case saved
    /// "Added 18 Dec 2025".
    case added
    /// "Sent 18 Dec 2025".
    case sent
    /// "Since 18 Dec 2025".
    case since
    /// "Until 18 Dec 2025": a state that ends on a day.
    case untilDate
    /// "until 17:06" today, "until Thu 18 Dec at 17:06" on another day: a
    /// state that ends at a moment, after the state's own word ("Muted until…").
    case until
}
