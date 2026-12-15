import Foundation
import Testing
@testable import CoreStorage

/// Sound by choice on the map (#2929): everyone starts muted at every launch
/// and turns the sound on for that launch only (the owner 2026-12-15); a
/// teen's quiet hours take it back as well.
@MainActor
struct SoundChoiceTests {
    nonisolated private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        return calendar
    }()

    nonisolated private static func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    /// One device: its defaults, its scope and its teen flag, signed in as
    /// `account` whose bracket was read. A new `SoundChoice` over the same
    /// device is a relaunch.
    private final class Device {
        let defaults: UserDefaults
        let scope = StorageScope()
        let teen: TeenProtections
        var now = SoundChoiceTests.date(14, 15)

        init(account: String = "acc-1", isMinor: Bool) {
            defaults = UserDefaults(suiteName: "SoundChoiceTests-\(UUID().uuidString)")!
            teen = TeenProtections(defaults: defaults, screenTime: ScreenTimeStore(defaults: defaults))
            scope.owner = .member(account: account, profile: nil)
            teen.record(account: account, isMinor: isMinor)
        }

        @MainActor
        func launch() -> SoundChoice {
            SoundChoice(scope: scope, teen: teen, now: { self.now }, calendar: SoundChoiceTests.calendar)
        }
    }

    // MARK: - The teen rule

    @Test func aTeenStartsMutedAndTheSpeakerTurnsTheSoundOnForTheLaunchOnly() {
        let device = Device(isMinor: true)
        let choice = device.launch()
        #expect(choice.isMuted, "a teen's map starts muted")
        choice.setMuted(false)
        #expect(!choice.isMuted, "the speaker turns it on")
        // A relaunch starts muted again: nothing was remembered.
        #expect(device.launch().isMuted)
    }

    @Test func quietHoursTakeBackATeensSoundTurnedOnBefore() {
        let device = Device(isMinor: true)
        let choice = device.launch()
        choice.setMuted(false)
        #expect(choice.debugLapseDate == Self.date(14, 22), "armed for tonight's quiet hours")
        device.now = Self.date(14, 22, 1)
        choice.settle()
        #expect(choice.isMuted, "quiet hours: the map never plays by itself")
        // Still muted the next morning: that choice has lapsed.
        device.now = Self.date(15, 9)
        #expect(choice.isMuted)
    }

    /// A tap during quiet hours is a choice made then: it holds.
    @Test func aTeensTapDuringQuietHoursHolds() {
        let device = Device(isMinor: true)
        device.now = Self.date(14, 23)
        let choice = device.launch()
        #expect(choice.isMuted)
        choice.setMuted(false)
        #expect(!choice.isMuted)
        device.now = Self.date(15, 6, 30)
        #expect(!choice.isMuted)
    }

    private final class Sent: @unchecked Sendable {
        var values: [Bool] = []
    }

    @Test func theChangesAreSentWhenTheAnswerMoves() {
        let device = Device(isMinor: true)
        let choice = device.launch()
        let sent = Sent()
        let observation = choice.changes.observeOnMain { sent.values.append($0) }
        choice.setMuted(false)
        choice.setMuted(false)
        choice.setMuted(true)
        #expect(sent.values == [false, true])
        withExtendedLifetime(observation) {}
    }

    // MARK: - Everyone else

    /// The owner 2026-12-15: a map that speaks as it opens surprises — muted
    /// at every launch, the speaker turns it on for the launch.
    @Test func anAdultStartsMutedAtEveryLaunchAndTheSpeakerTurnsTheSoundOnForTheLaunch() {
        let device = Device(isMinor: false)
        let choice = device.launch()
        #expect(choice.isMuted, "an adult's map starts muted too")
        choice.setMuted(false)
        #expect(!choice.isMuted)
        #expect(device.launch().isMuted, "nothing remembered: a relaunch is muted")
        #expect(device.defaults.dictionaryRepresentation().keys.allSatisfy { !$0.contains("sound.") })
    }

    @Test func anotherAccountStartsMuted() {
        let device = Device(account: "acc-1", isMinor: false)
        let choice = device.launch()
        choice.setMuted(false)
        device.scope.owner = .member(account: "acc-2", profile: nil)
        device.teen.record(account: "acc-2", isMinor: false)
        #expect(choice.isMuted, "the launch's choice was the other viewer's")
    }

    /// Quiet hours are a teen's: an adult's sound, once on, holds at night.
    @Test func quietHoursDoNotMuteAnAdult() {
        let device = Device(isMinor: false)
        device.now = Self.date(14, 21)
        let choice = device.launch()
        choice.setMuted(false)
        device.now = Self.date(14, 23)
        choice.settle()
        #expect(!choice.isMuted && choice.debugLapseDate == nil)
    }

    /// A member whose bracket this device has not read yet — a first
    /// sign-in — is treated as 13–17 until it is: towards silence.
    @Test func aMemberNotReadYetIsTreatedAsATeen() {
        let device = Device(account: "acc-1", isMinor: false)
        let choice = device.launch()
        device.scope.owner = .member(account: "acc-new", profile: nil)
        #expect(choice.treatsAsMinor && choice.isMuted)
        device.teen.record(account: "acc-new", isMinor: false)
        #expect(!choice.treatsAsMinor && choice.isMuted, "read an adult: muted as at any launch")
    }

    @Test func aGuestStartsMutedToo() {
        let device = Device(isMinor: false)
        device.scope.owner = .guest
        device.teen.clear()
        let choice = device.launch()
        #expect(choice.isMuted)
        choice.setMuted(false)
        #expect(!choice.isMuted)
    }

    // MARK: - The rule, pure

    @Test func quietHoursRunFromTenAtNightToSevenInTheMorning() {
        #expect(SoundChoiceRule.isQuietHours(Self.date(14, 22), calendar: Self.calendar))
        #expect(SoundChoiceRule.isQuietHours(Self.date(15, 6, 59), calendar: Self.calendar))
        #expect(!SoundChoiceRule.isQuietHours(Self.date(15, 7), calendar: Self.calendar))
        #expect(!SoundChoiceRule.isQuietHours(Self.date(14, 21, 59), calendar: Self.calendar))
        #expect(SoundChoiceRule.lastQuietStart(atOrBefore: Self.date(15, 9), calendar: Self.calendar) == Self.date(14, 22))
        #expect(SoundChoiceRule.lastQuietStart(atOrBefore: Self.date(14, 22), calendar: Self.calendar) == Self.date(14, 22))
        #expect(SoundChoiceRule.nextQuietStart(after: Self.date(14, 22), calendar: Self.calendar) == Self.date(15, 22))
    }
}
