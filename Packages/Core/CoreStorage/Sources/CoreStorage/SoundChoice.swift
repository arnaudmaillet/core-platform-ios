import Foundation

/// The rule behind the viewer's sound choice (#2929): whether the map's heard
/// post plays muted now. Pure.
///
/// - **Muted at every launch**, for everyone (the owner 2026-12-15: a map
///   that speaks as it opens surprises, in public above all). A tap (or a
///   volume key) turns the sound on for this launch only.
/// - **13–17** (`TeenProtections`): quiet hours take it back as well — a
///   sound turned on before the last 22:00 has lapsed.
public enum SoundChoiceRule {
    /// A teen's quiet hours, local time (#401: what the server applies to
    /// their notifications, 22:00–07:00).
    public static let quietStartHour = 22
    public static let quietEndHour = 7

    /// Whether `date` falls in a teen's quiet hours.
    public static func isQuietHours(_ date: Date, calendar: Calendar) -> Bool {
        let hour = calendar.component(.hour, from: date)
        return hour >= quietStartHour || hour < quietEndHour
    }

    /// The last time quiet hours began, at or before `date`: today's 22:00
    /// once it has struck, yesterday's before.
    public static func lastQuietStart(atOrBefore date: Date, calendar: Calendar) -> Date {
        let today = calendar.date(bySettingHour: quietStartHour, minute: 0, second: 0, of: date) ?? date
        if today <= date { return today }
        return calendar.date(byAdding: .day, value: -1, to: today) ?? today
    }

    /// The next time quiet hours begin, after `date`.
    public static func nextQuietStart(after date: Date, calendar: Calendar) -> Date {
        let last = lastQuietStart(atOrBefore: date, calendar: calendar)
        return calendar.date(byAdding: .day, value: 1, to: last) ?? date.addingTimeInterval(24 * 60 * 60)
    }

    /// Whether the sound is muted now.
    /// - Parameters:
    ///   - isMinor: the viewer is treated as 13–17.
    ///   - sessionUnmute: when the viewer turned the sound on this launch,
    ///     if they did.
    public static func isMuted(isMinor: Bool, sessionUnmute: Date?, now: Date, calendar: Calendar) -> Bool {
        guard let sessionUnmute else { return true }
        guard isMinor else { return false }
        // Quiet hours began since the sound was turned on: it is off again.
        return sessionUnmute < lastQuietStart(atOrBefore: now, calendar: calendar)
    }
}

/// The viewer's sound choice on the map (#2929, sound by choice): the speaker
/// on the heard post mutes or unmutes it (`FeedSoundSession.isMutedByChoice`,
/// set by the composition root); a post opened from the map plays its sound.
/// The rule is `SoundChoiceRule`'s.
///
/// - **It lasts this launch**: never written, so every launch starts muted
///   (the owner 2026-12-15), and another account signing in starts muted.
/// - **Fail-safe**: a member whose age bracket this device has not read yet
///   (a first sign-in, before `AccountRepository.currentAccount` answers) is
///   treated as 13–17 until it is.
///
/// ONE instance in the app (`AppContainer.soundChoice`).
@MainActor
public final class SoundChoice {
    /// Sent with `isMuted` each time it changes: a tap, a volume key, the
    /// viewer or their bracket changing, quiet hours beginning.
    public let changes = StoreChanges<Bool>()

    private let scope: StorageScope
    private let teen: TeenProtections
    private let now: () -> Date
    private let calendar: Calendar
    /// When the viewer turned the sound on, this launch.
    private var sessionUnmute: Date?
    private var lastMuted: Bool = false
    /// Quiet hours beginning while a teen's sound is on.
    private var lapse: Timer?
    private var observations: [StoreObservation] = []

    public init(
        scope: StorageScope, teen: TeenProtections,
        now: @escaping () -> Date = Date.init, calendar: Calendar = .current
    ) {
        self.scope = scope
        self.teen = teen
        self.now = now
        self.calendar = calendar
        lastMuted = isMuted
        observations = [
            // Another viewer: the choice of this launch was theirs.
            scope.ownerChanges.observeOnMain { [weak self] in
                self?.sessionUnmute = nil
                self?.settle()
            },
            teen.changes.observeOnMain { [weak self] in self?.settle() }
        ]
    }

    /// Whether the viewer is treated as 13–17: the account's bracket, or a
    /// member whose bracket this device has not read yet.
    public var treatsAsMinor: Bool {
        if teen.isMinor { return true }
        guard case .member(let account, _) = scope.owner else { return false }
        return teen.recordedAccount != account
    }

    /// Whether the map's sound is muted now.
    public var isMuted: Bool {
        SoundChoiceRule.isMuted(isMinor: treatsAsMinor, sessionUnmute: sessionUnmute, now: now(), calendar: calendar)
    }

    /// The viewer mutes or unmutes: the speaker's tap, or a volume key while
    /// muted. It lasts this launch.
    public func setMuted(_ muted: Bool) {
        sessionUnmute = muted ? nil : now()
        settle()
    }

    /// Reads the rule again: tells `changes` when the answer moved, and
    /// arms the lapse of a teen's sound at the next quiet hours.
    func settle() {
        let muted = isMuted
        lapse?.invalidate()
        lapse = nil
        if !muted, treatsAsMinor {
            let fire = SoundChoiceRule.nextQuietStart(after: now(), calendar: calendar)
            let timer = Timer(fire: fire, interval: 0, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.settle() }
            }
            RunLoop.main.add(timer, forMode: .common)
            lapse = timer
        }
        guard muted != lastMuted else { return }
        lastMuted = muted
        changes.send(muted)
    }

    #if DEBUG
    /// Whether the lapse at the next quiet hours is armed. Tests.
    var debugLapseDate: Date? { lapse?.fireDate }
    #endif
}
