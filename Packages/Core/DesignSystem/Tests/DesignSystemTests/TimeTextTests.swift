import Foundation
import Testing
@testable import DesignSystem

/// The time contract's roles at their boundaries (#3028): 59 / 60 s, 23:59 /
/// 00:00, 6 / 7 days, 31 Dec / 1 Jan, in fr_FR, en_US and en_GB, on a 12-
/// and a 24-hour clock. Every case pins its locale, zone and now, so it reads
/// the same on any machine and at any hour.
@Suite("Time text")
struct TimeTextTests {
    private static let utc = TimeZone(identifier: "UTC")!
    private static let us = TimeContext(locale: Locale(identifier: "en_US"), timeZone: utc)
    private static let gb = TimeContext(locale: Locale(identifier: "en_GB"), timeZone: utc)
    private static let fr = TimeContext(locale: Locale(identifier: "fr_FR"), timeZone: utc)

    /// Thursday 2025-12-18 17:06:00 UTC.
    private static let now = date(2025, 12, 18, 17, 6)

    private static func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0, _ second: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second))!
    }

    /// `text` with the narrow and no-break spaces the region puts before
    /// "PM" read as plain spaces: the case holds the words, not the glyph.
    private func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{00A0}", with: " ")
    }

    private func age(_ seconds: TimeInterval, _ context: TimeContext = gb) -> String {
        TimeText.string(Self.now.addingTimeInterval(-seconds), as: .age, now: Self.now, in: context)
    }

    private func spoken(_ seconds: TimeInterval, _ context: TimeContext = gb) -> String {
        TimeText.string(Self.now.addingTimeInterval(-seconds), as: .spokenAge, now: Self.now, in: context)
    }

    // MARK: - age

    @Test("A short age: now under a minute, then minutes, hours and days, each truncated")
    func ageRungs() {
        #expect(age(0) == "now")
        #expect(age(59) == "now")
        #expect(age(59.9) == "now")
        #expect(age(60) == "1m")
        #expect(age(3_599) == "59m")
        #expect(age(3_600) == "1h")
        #expect(age(86_399) == "23h")
        #expect(age(86_400) == "1d")
        #expect(age(604_799) == "6d")
    }

    @Test("Past a week, an age is a numeric date in the region's order, never weeks")
    func ageBecomesANumericDate() {
        #expect(age(604_800, Self.gb) == "11/12")
        #expect(age(604_800, Self.fr) == "11/12")
        #expect(age(604_800, Self.us) == "12/11")
        // A year ago: the year joins.
        #expect(age(365 * 86_400, Self.gb) == "18/12/2024")
        #expect(age(365 * 86_400, Self.fr) == "18/12/2024")
        #expect(age(365 * 86_400, Self.us) == "12/18/2024")
        for context in [Self.gb, Self.fr, Self.us] {
            #expect(!age(52 * 7 * 86_400, context).hasSuffix("w"), "no 52w")
            #expect(!age(52 * 86_400, context).hasSuffix("d"), "no 52d")
        }
    }

    @Test("31 Dec to 1 Jan: last year's dates carry their year from the first minute")
    func ageAcrossTheNewYear() {
        let newYear = Self.date(2026, 1, 1, 0, 0, 30)
        let lastMinute = Self.date(2025, 12, 31, 23, 59, 30)
        #expect(TimeText.string(lastMinute, as: .age, now: newYear, in: Self.gb) == "1m")
        let christmasEve = Self.date(2025, 12, 24)
        #expect(TimeText.string(christmasEve, as: .age, now: newYear, in: Self.gb) == "24/12/2025")
        #expect(TimeText.string(christmasEve, as: .age, now: newYear, in: Self.us) == "12/24/2025")
        let christmas = Self.date(2025, 12, 25)
        #expect(TimeText.string(christmas, as: .age, now: Self.date(2025, 12, 31, 23, 59), in: Self.gb) == "6d")
    }

    /// A clock running ahead of the server's must not count backwards.
    @Test("A time ahead of now reads now")
    func ageInTheFuture() {
        #expect(age(-300) == "now")
    }

    // MARK: - spokenAge

    @Test("A spoken age: just now, then counted units, singular and plural")
    func spokenRungs() {
        #expect(spoken(59) == "just now")
        #expect(spoken(60) == "1 minute ago")
        #expect(spoken(120) == "2 minutes ago")
        #expect(spoken(3_600) == "1 hour ago")
        #expect(spoken(86_399) == "23 hours ago")
        #expect(spoken(86_400) == "1 day ago")
        #expect(spoken(604_799) == "6 days ago")
    }

    @Test("Past a week, a spoken age names the day, the month spelled out")
    func spokenPastAWeek() {
        #expect(spoken(604_800, Self.gb) == "on 11 December")
        #expect(spoken(604_800, Self.us) == "on December 11")
        #expect(spoken(604_800, Self.fr) == "on 11 décembre")
        #expect(spoken(365 * 86_400, Self.gb) == "on 18 December 2024")
        #expect(spoken(365 * 86_400, Self.us) == "on December 18, 2024")
    }

    @Test("A short age's VoiceOver label is its spoken form")
    func ageIsSpokenAsAPhrase() {
        let fiveMinutes = Self.now.addingTimeInterval(-300)
        #expect(TimeText.spoken(fiveMinutes, as: .age, now: Self.now, in: Self.gb) == "5 minutes ago")
        let lastWeek = Self.now.addingTimeInterval(-8 * 86_400)
        #expect(TimeText.spoken(lastWeek, as: .age, now: Self.now, in: Self.gb) == "on 10 December")
    }

    // MARK: - clock

    @Test("The clock follows the region's hour cycle")
    func clockByRegion() {
        #expect(plain(TimeText.string(Self.now, as: .clock, in: Self.us)) == "5:06 PM")
        #expect(TimeText.string(Self.now, as: .clock, in: Self.gb) == "17:06")
        #expect(TimeText.string(Self.now, as: .clock, in: Self.fr) == "17:06")
    }

    @Test("The clock follows the device's 12- or 24-hour setting over the region's")
    func clockBySetting() {
        let us24 = TimeContext(locale: Locale(identifier: "en_US@hours=h23"), timeZone: Self.utc)
        let gb12 = TimeContext(locale: Locale(identifier: "en_GB@hours=h12"), timeZone: Self.utc)
        let fr12 = TimeContext(locale: Locale(identifier: "fr_FR@hours=h12"), timeZone: Self.utc)
        #expect(TimeText.string(Self.now, as: .clock, in: us24) == "17:06")
        #expect(plain(TimeText.string(Self.now, as: .clock, in: gb12)).lowercased() == "5:06 pm")
        // ⚠️ THE 12-HOUR FORM, NOT ITS MARKER: French writes the afternoon
        // "PM" on one OS's locale data and "ap.m." on another's (CI's Xcode 26
        // runtime, 2026-12-19) — the hour cycle is what the setting decides.
        let french = plain(TimeText.string(Self.now, as: .clock, in: fr12))
        #expect(french.hasPrefix("5:06"), "\(french) is not on a 12-hour clock")
        #expect(!french.contains("17"))
    }

    // MARK: - day

    private func day(_ date: Date, _ context: TimeContext = gb, now: Date = now) -> String {
        TimeText.string(date, as: .day, now: now, in: context)
    }

    @Test("23:59 is yesterday's at 00:00; the first minute is today's")
    func dayAtMidnight() {
        let midnight = Self.date(2025, 12, 18, 0, 0)
        #expect(day(Self.date(2025, 12, 17, 23, 59), now: midnight) == "Yesterday")
        #expect(day(midnight, now: midnight) == "Today")
        #expect(day(Self.date(2025, 12, 18, 23, 59), now: Self.date(2025, 12, 18, 23, 59)) == "Today")
    }

    @Test("Within the last 7 days a day is its weekday; the 7th day back is a date")
    func dayWithinTheWeek() {
        #expect(day(Self.date(2025, 12, 16)) == "Tuesday")
        #expect(day(Self.date(2025, 12, 12)) == "Friday")
        #expect(day(Self.date(2025, 12, 12), Self.fr) == "vendredi")
        #expect(day(Self.date(2025, 12, 11), Self.gb) == "11 December")
        #expect(day(Self.date(2025, 12, 11), Self.us) == "December 11")
        #expect(day(Self.date(2025, 12, 11), Self.fr) == "11 décembre")
    }

    @Test("31 Dec to 1 Jan: last year's days spell their year out")
    func dayAcrossTheNewYear() {
        let newYear = Self.date(2026, 1, 1, 0, 0)
        #expect(day(Self.date(2025, 12, 31, 23, 59), now: newYear) == "Yesterday")
        #expect(day(Self.date(2025, 12, 25), now: newYear) == "25 December 2025")
        #expect(day(Self.date(2025, 12, 25), Self.us, now: newYear) == "December 25, 2025")
        #expect(day(Self.date(2025, 12, 25), Self.fr, now: newYear) == "25 décembre 2025")
    }

    @Test("A day ahead of now (a skewed clock) is today's")
    func dayInTheFuture() {
        #expect(day(Self.now.addingTimeInterval(86_400)) == "Today")
    }

    // MARK: - date, dateTime, variants

    @Test("A date: medium with the month short, long with it spelled out")
    func dates() {
        #expect(TimeText.string(Self.now, as: .date, in: Self.gb) == "18 Dec 2025")
        #expect(TimeText.string(Self.now, as: .date, in: Self.us) == "Dec 18, 2025")
        #expect(TimeText.string(Self.now, as: .date, in: Self.fr) == "18 déc. 2025")
        #expect(TimeText.string(Self.now, as: .longDate, in: Self.gb) == "18 December 2025")
        #expect(TimeText.string(Self.now, as: .longDate, in: Self.us) == "December 18, 2025")
        #expect(TimeText.string(Self.now, as: .longDate, in: Self.fr) == "18 décembre 2025")
    }

    /// The words around them are the region's own ("at", "à", a comma), so
    /// the case holds the parts and their order, not the glue.
    @Test("A date and time: the weekday, the day, the month and the region's clock")
    func dateTimes() {
        let gb = TimeText.string(Self.now, as: .dateTime, in: Self.gb)
        #expect(gb.hasPrefix("Thu") && gb.contains("18 Dec") && gb.hasSuffix("17:06"), "\(gb)")
        let us = plain(TimeText.string(Self.now, as: .dateTime, in: Self.us))
        #expect(us.hasPrefix("Thu") && us.contains("Dec 18") && us.hasSuffix("5:06 PM"), "\(us)")
        let full = TimeText.string(Self.now, as: .fullDateTime, in: Self.gb)
        #expect(full.hasPrefix("Thursday") && full.contains("18 December 2025") && full.hasSuffix("17:06"), "\(full)")
        let fullUS = plain(TimeText.string(Self.now, as: .fullDateTime, in: Self.us))
        #expect(fullUS.hasPrefix("Thursday") && fullUS.contains("December 18, 2025") && fullUS.hasSuffix("5:06 PM"), "\(fullUS)")
        let fullFR = TimeText.string(Self.now, as: .fullDateTime, in: Self.fr)
        #expect(fullFR.hasPrefix("jeudi") && fullFR.contains("18 décembre 2025") && fullFR.hasSuffix("17:06"), "\(fullFR)")
    }

    @Test("A month is named alone this year, with its year another year")
    func months() {
        #expect(TimeText.string(Self.date(2025, 7, 4), as: .month, now: Self.now, in: Self.us) == "July")
        #expect(TimeText.string(Self.date(2024, 9, 4), as: .month, now: Self.now, in: Self.us) == "September 2024")
        #expect(TimeText.string(Self.date(2025, 7, 4), as: .month, now: Self.now, in: Self.fr) == "juillet")
        #expect(TimeText.string(Self.date(2025, 12, 31), as: .month, now: Self.date(2026, 1, 1, 0, 0), in: Self.gb) == "December 2025")
    }

    @Test("A weekday's initial is spoken as its weekday")
    func weekdayInitial() {
        #expect(TimeText.string(Self.now, as: .weekdayInitial, in: Self.gb) == "T")
        #expect(TimeText.spoken(Self.now, as: .weekdayInitial, in: Self.gb) == "Thursday")
    }

    @Test("Every role has words and a spoken form")
    func everyRoleSpeaks() {
        for role in TimeRole.allCases {
            #expect(!TimeText.string(Self.now, as: role, now: Self.now, in: Self.gb).isEmpty, "\(role)")
            #expect(!TimeText.spoken(Self.now, as: role, now: Self.now, in: Self.gb).isEmpty, "\(role)")
        }
    }

    // MARK: - phrases

    @Test("A phrase carries its words whole")
    func phrases() {
        let twoHours = Self.now.addingTimeInterval(-7_200)
        #expect(TimeText.phrase(.saved, twoHours, now: Self.now, in: Self.gb) == "Saved 2 hours ago")
        #expect(TimeText.phrase(.lastUsed, Self.now, now: Self.now, in: Self.gb) == "Last used just now")
        #expect(TimeText.phrase(.lastUsed, Self.date(2025, 3, 5), now: Self.now, in: Self.gb) == "Last used on 5 March")
        #expect(TimeText.phrase(.added, Self.now, now: Self.now, in: Self.gb) == "Added 18 Dec 2025")
        #expect(TimeText.phrase(.sent, Self.now, now: Self.now, in: Self.us) == "Sent Dec 18, 2025")
        #expect(TimeText.phrase(.since, Self.now, now: Self.now, in: Self.gb) == "Since 18 Dec 2025")
        #expect(TimeText.phrase(.untilDate, Self.now, now: Self.now, in: Self.gb) == "Until 18 Dec 2025")
    }

    @Test("Until a moment today is its hour alone; another day names the day")
    func until() {
        let tonight = Self.date(2025, 12, 18, 22, 30)
        #expect(TimeText.phrase(.until, tonight, now: Self.now, in: Self.gb) == "until 22:30")
        #expect(plain(TimeText.phrase(.until, tonight, now: Self.now, in: Self.us)) == "until 10:30 PM")
        let tomorrow = Self.date(2025, 12, 19, 8, 0)
        let words = TimeText.phrase(.until, tomorrow, now: Self.now, in: Self.gb)
        #expect(words.hasPrefix("until Fri") && words.contains("19 Dec") && words.hasSuffix("08:00"), "\(words)")
    }

    // MARK: - cost

    @Test("A context's formatters are built once")
    func formattersAreCached() {
        #expect(TimeFormatters.of(Self.gb) === TimeFormatters.of(Self.gb))
        #expect(TimeFormatters.of(.current) === TimeFormatters.of(.current))
        #expect(TimeFormatters.of(Self.gb) !== TimeFormatters.of(Self.us))
    }
}
