import Foundation
import Synchronization

/// Where and how a time is read (#3028): the calendar, the locale and the
/// time zone `TimeText` formats in. `current` follows the device; a test or a
/// QA clock injects its own, so a case reads the same on any machine.
///
/// The locale's REGION decides the order and the separators (`18/12` in
/// France, `12/18` in the United States) and its hour cycle decides 12 or 24
/// hours. ⚠️ THE APP SHIPS ENGLISH ALONE, so on a French phone the device
/// locale is `en_FR`: English words, the French order and clock. Never build
/// a locale from a hand-picked identifier for production.
public struct TimeContext: Hashable, Sendable {
    public let calendar: Calendar
    public let locale: Locale
    public let timeZone: TimeZone
    /// Whether this is the device's own context: its formatters are cached
    /// apart, without hashing a locale on every call.
    let isDevice: Bool

    /// A fixed context. The calendar takes `locale` and `timeZone`.
    public init(locale: Locale, timeZone: TimeZone, calendar: Calendar = Calendar(identifier: .gregorian)) {
        var calendar = calendar
        calendar.locale = locale
        calendar.timeZone = timeZone
        self.calendar = calendar
        self.locale = locale
        self.timeZone = timeZone
        isDevice = false
    }

    private init(device: Void) {
        calendar = .autoupdatingCurrent
        locale = .autoupdatingCurrent
        timeZone = .autoupdatingCurrent
        isDevice = true
    }

    /// The device's calendar, region and time zone, following their changes.
    public static let current = TimeContext(device: ())
}

/// The formatters one context needs, built once and shared (#3028: no
/// formatter per cell configure). `DateFormatter` formats from any thread
/// once configured; nothing here is mutated after `init`.
final class TimeFormatters: @unchecked Sendable {
    /// "18/12" — a short age past a week, this year.
    let numericDayMonth: DateFormatter
    /// "18/12/2025" — a short age past a week, another year.
    let numericDate: DateFormatter
    /// "18 December" — a day this year.
    let dayMonth: DateFormatter
    /// "18 December 2025" — a day another year, and `longDate`.
    let dayMonthYear: DateFormatter
    /// "Thursday".
    let weekday: DateFormatter
    /// "T".
    let weekdayInitial: DateFormatter
    /// "17:06" / "5:06 PM".
    let clock: DateFormatter
    /// "18 Dec 2025".
    let mediumDate: DateFormatter
    /// "Thu 18 Dec at 17:06".
    let dateTime: DateFormatter
    /// "Thursday 18 December 2025 at 17:06".
    let fullDateTime: DateFormatter
    /// "July".
    let month: DateFormatter
    /// "September 2025".
    let monthYear: DateFormatter

    init(_ context: TimeContext) {
        func make(template: String? = nil, date: DateFormatter.Style = .none, time: DateFormatter.Style = .none) -> DateFormatter {
            let formatter = DateFormatter()
            formatter.calendar = context.calendar
            formatter.locale = context.locale
            formatter.timeZone = context.timeZone
            if let template {
                formatter.setLocalizedDateFormatFromTemplate(template)
            } else {
                formatter.dateStyle = date
                formatter.timeStyle = time
            }
            return formatter
        }
        numericDayMonth = make(template: "dM")
        numericDate = make(template: "dMyyyy")
        dayMonth = make(template: "MMMMd")
        dayMonthYear = make(template: "MMMMdyyyy")
        weekday = make(template: "EEEE")
        weekdayInitial = make(template: "EEEEE")
        clock = make(time: .short)
        mediumDate = make(date: .medium)
        dateTime = make(template: "EEEdMMMjmm")
        fullDateTime = make(date: .full, time: .short)
        month = make(template: "LLLL")
        monthYear = make(template: "MMMMyyyy")
    }

    private static let device = Mutex<TimeFormatters?>(nil)
    private static let fixed = Mutex<[TimeContext: TimeFormatters]>([:])

    /// The formatters for `context`, built on first use.
    static func of(_ context: TimeContext) -> TimeFormatters {
        if context.isDevice {
            return device.withLock { cached in
                if let cached { return cached }
                let made = TimeFormatters(context)
                cached = made
                return made
            }
        }
        return fixed.withLock { cache in
            if let cached = cache[context] { return cached }
            let made = TimeFormatters(context)
            cache[context] = made
            return made
        }
    }

    /// Drops every cached formatter: the device's locale, time zone or clock
    /// setting changed (`MinuteClock` calls it).
    static func reset() {
        device.withLock { $0 = nil }
        fixed.withLock { $0.removeAll() }
    }
}
