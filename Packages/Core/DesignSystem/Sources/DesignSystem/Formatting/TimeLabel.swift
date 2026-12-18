import UIKit

/// A label that shows a time in its role and keeps it alive (#3028): it
/// follows `MinuteClock`, redraws on each tick while on screen, catches up
/// when it comes back to a window, and speaks the role's spoken form
/// (`TimeText.spoken`) — "5 minutes ago" for "5m".
///
/// ```swift
/// timeLabel.show(conversation.lastActivityAt, as: .age)
/// ```
///
/// A configure costs the string and nothing else: the label follows the
/// clock once, the spoken form is worked out only when VoiceOver asks.
public final class TimeLabel: UILabel, TimeTicking {
    public private(set) var date: Date?
    public private(set) var role: TimeRole = .age
    /// Drawn before the time, never spoken: a row's separator ("· 5m").
    public var prefix = ""
    private var clock: MinuteClock?
    private var context: TimeContext = .current
    /// The minute the text was drawn for: a label back on screen after a
    /// tick it missed redraws.
    private var drawnMinute: Double = -.infinity

    /// Shows `date` in `role`, or nothing for nil (and stops following).
    public func show(
        _ date: Date?, as role: TimeRole, clock: MinuteClock = .shared, in context: TimeContext = .current
    ) {
        self.date = date
        self.role = role
        self.context = context
        if date == nil {
            self.clock?.unfollow(self)
            self.clock = nil
            text = nil
            return
        }
        if self.clock !== clock {
            self.clock?.unfollow(self)
            self.clock = clock
        }
        clock.follow(self)
        draw(now: clock.now)
    }

    public func timeDidTick(now: Date) { draw(now: now) }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, let clock, date != nil else { return }
        let now = clock.now
        if Self.minute(of: now) != drawnMinute { draw(now: now) }
    }

    public override var accessibilityLabel: String? {
        get {
            guard let date else { return super.accessibilityLabel }
            return TimeText.spoken(date, as: role, now: clock?.now ?? Date(), in: context)
        }
        set { super.accessibilityLabel = newValue }
    }

    private func draw(now: Date) {
        guard let date else { return }
        drawnMinute = Self.minute(of: now)
        let words = prefix + TimeText.string(date, as: role, now: now, in: context)
        if text != words { text = words }
    }

    private static func minute(of date: Date) -> Double {
        (date.timeIntervalSinceReferenceDate / 60).rounded(.down)
    }
}
