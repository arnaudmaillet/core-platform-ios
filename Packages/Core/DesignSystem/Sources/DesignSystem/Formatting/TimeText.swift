import Foundation

/// The app's one time contract (#3028): a time's words for its `TimeRole`,
/// what VoiceOver says for it, and the phrases a time sits in.
///
/// ```swift
/// timeLabel.text = TimeText.string(conversation.lastActivityAt, as: .age)
/// timeLabel.accessibilityLabel = TimeText.spoken(conversation.lastActivityAt, as: .age)
/// footer = "Paused \(TimeText.phrase(.until, deadline))."
/// ```
///
/// Rules every role keeps:
/// - **The device decides the order and the separators** (`TimeContext`): no
///   site writes `dd/MM`, `MM/dd` or a template of its own.
/// - **A day pill spells the month out** (`18 December 2025`, read once and
///   never ambiguous); **a list uses digits** past a week (`18/12`), where
///   room is short (the owner, 2026-12-18).
/// - **Every wording lives here**: "now", "ago", "Today", "Last used"…
///   Nothing in the app is localized yet; this is the one place to translate.
/// - **No cost in a cell**: the formatters are built once per context and
///   cached (`TimeFormatters`); a call allocates the string it returns.
///
/// Boundaries: an age's rung truncates and the boundary belongs to the next
/// rung (59.9 s is "now", 60 s is "1m"; 604,799 s is "6d", 604,800 s is a
/// date). A day counts whole calendar days (23:59 yesterday is "Yesterday" at
/// 00:00). A time ahead of `now` — a clock running ahead of the server's —
/// reads "now" and "Today".
///
/// `RelativeAgeFormatter` and `DayTitleFormatter` folded into this; the guard
/// `TimeTextGuardTests` keeps formatters and day words out of every other
/// production file.
public enum TimeText {
    /// The day of `now`, as a title ("Today's screen time").
    public static let today = "Today"
    /// The day before, as a title (a section of a list).
    public static let yesterday = "Yesterday"

    /// What `date` reads as, for `role`.
    public static func string(
        _ date: Date, as role: TimeRole, now: Date = Date(), in context: TimeContext = .current
    ) -> String {
        let formatters = TimeFormatters.of(context)
        switch role {
        case .age: return age(date, now: now, context: context, formatters: formatters)
        case .spokenAge: return spokenAge(date, now: now, context: context, formatters: formatters)
        case .clock: return formatters.clock.string(from: date)
        case .day: return day(date, now: now, context: context, formatters: formatters)
        case .date: return formatters.mediumDate.string(from: date)
        case .longDate: return formatters.dayMonthYear.string(from: date)
        case .dateTime: return formatters.dateTime.string(from: date)
        case .fullDateTime: return formatters.fullDateTime.string(from: date)
        case .weekdayInitial: return formatters.weekdayInitial.string(from: date)
        case .month:
            let sameYear = context.calendar.isDate(date, equalTo: now, toGranularity: .year)
            return (sameYear ? formatters.month : formatters.monthYear).string(from: date)
        }
    }

    /// What VoiceOver says for `date` shown as `role`: a short age as its
    /// phrase ("5 minutes ago"), a numeric or short date spelled out, an
    /// initial as its weekday. Every short age gets this as its label.
    public static func spoken(
        _ date: Date, as role: TimeRole, now: Date = Date(), in context: TimeContext = .current
    ) -> String {
        switch role {
        case .age, .spokenAge: return string(date, as: .spokenAge, now: now, in: context)
        case .date, .longDate: return string(date, as: .longDate, now: now, in: context)
        case .dateTime, .fullDateTime: return string(date, as: .fullDateTime, now: now, in: context)
        case .weekdayInitial: return TimeFormatters.of(context).weekday.string(from: date)
        case .clock, .day, .month: return string(date, as: role, now: now, in: context)
        }
    }

    /// `date` inside the phrase that carries it, whole.
    public static func phrase(
        _ phrase: TimePhrase, _ date: Date, now: Date = Date(), in context: TimeContext = .current
    ) -> String {
        switch phrase {
        case .lastUsed: return "Last used " + string(date, as: .spokenAge, now: now, in: context)
        case .saved: return "Saved " + string(date, as: .spokenAge, now: now, in: context)
        case .added: return "Added " + string(date, as: .date, now: now, in: context)
        case .sent: return "Sent " + string(date, as: .date, now: now, in: context)
        case .since: return "Since " + string(date, as: .date, now: now, in: context)
        case .untilDate: return "Until " + string(date, as: .date, now: now, in: context)
        case .until:
            let sameDay = context.calendar.isDate(date, inSameDayAs: now)
            return "until " + string(date, as: sameDay ? .clock : .dateTime, now: now, in: context)
        }
    }

    /// Drops the cached formatters: the device's region, time zone or clock
    /// setting changed. `MinuteClock` calls it; nothing else needs to.
    public static func resetCaches() {
        TimeFormatters.reset()
    }

    // MARK: - The roles

    private static func age(_ date: Date, now: Date, context: TimeContext, formatters: TimeFormatters) -> String {
        let seconds = now.timeIntervalSince(date)
        switch seconds {
        case ..<60: return "now"
        case ..<3600: return "\(Int(seconds / 60))m"
        case ..<86_400: return "\(Int(seconds / 3600))h"
        case ..<604_800: return "\(Int(seconds / 86_400))d"
        default:
            let sameYear = context.calendar.isDate(date, equalTo: now, toGranularity: .year)
            return (sameYear ? formatters.numericDayMonth : formatters.numericDate).string(from: date)
        }
    }

    private static func spokenAge(_ date: Date, now: Date, context: TimeContext, formatters: TimeFormatters) -> String {
        let seconds = now.timeIntervalSince(date)
        func ago(_ count: Int, _ unit: String) -> String { count == 1 ? "1 \(unit) ago" : "\(count) \(unit)s ago" }
        switch seconds {
        case ..<60: return "just now"
        case ..<3600: return ago(Int(seconds / 60), "minute")
        case ..<86_400: return ago(Int(seconds / 3600), "hour")
        case ..<604_800: return ago(Int(seconds / 86_400), "day")
        default:
            let sameYear = context.calendar.isDate(date, equalTo: now, toGranularity: .year)
            return "on " + (sameYear ? formatters.dayMonth : formatters.dayMonthYear).string(from: date)
        }
    }

    private static func day(_ date: Date, now: Date, context: TimeContext, formatters: TimeFormatters) -> String {
        let calendar = context.calendar
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)
        ).day ?? 0
        switch days {
        case ...0: return today
        case 1: return yesterday
        case 2...6: return formatters.weekday.string(from: date)
        default:
            let sameYear = calendar.isDate(date, equalTo: now, toGranularity: .year)
            return (sameYear ? formatters.dayMonth : formatters.dayMonthYear).string(from: date)
        }
    }
}
