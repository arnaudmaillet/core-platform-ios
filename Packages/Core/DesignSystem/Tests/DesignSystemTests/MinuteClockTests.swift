import Foundation
import Testing
import UIKit
@testable import DesignSystem

/// Ages stay alive (#3028, rule 5): a tick redraws what is on screen without
/// a reload, skips what is not, and a label back on screen catches up. Each
/// case runs its own clock, moved by hand — never the shared one, never a
/// wait.
@MainActor
struct MinuteClockTests {
    private static let gb = TimeContext(locale: Locale(identifier: "en_GB"), timeZone: TimeZone(identifier: "UTC")!)

    /// A clock whose now the test moves.
    @MainActor
    private final class HandClock {
        var now = Date(timeIntervalSince1970: 1_766_073_960) // Thu 2025-12-18 16:06 UTC
        lazy var clock = MinuteClock(now: { [unowned self] in self.now })
    }

    private func onScreen(_ view: UIView) -> UIWindow {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.addSubview(view)
        window.isHidden = false
        return window
    }

    @Test func aVisibleAgeTurnsFromNowIntoMinutesOnTheTick() {
        let hand = HandClock()
        let label = TimeLabel()
        let window = onScreen(label)
        label.show(hand.now, as: .age, clock: hand.clock, in: Self.gb)
        #expect(label.text == "now")
        hand.now.addTimeInterval(60)
        hand.clock.tick()
        #expect(label.text == "1m")
        withExtendedLifetime(window) {}
    }

    @Test func aDayPillTurnsFromTodayIntoYesterdayAtMidnight() {
        let hand = HandClock()
        let label = TimeLabel()
        let window = onScreen(label)
        label.show(hand.now, as: .day, clock: hand.clock, in: Self.gb)
        #expect(label.text == "Today")
        hand.now.addTimeInterval(8 * 3600) // 00:06 the next day
        hand.clock.tick()
        #expect(label.text == "Yesterday")
        withExtendedLifetime(window) {}
    }

    @Test func aTickSkipsALabelOffScreenAndItCatchesUpWhenShownAgain() {
        let hand = HandClock()
        let label = TimeLabel()
        label.show(hand.now, as: .age, clock: hand.clock, in: Self.gb)
        hand.now.addTimeInterval(120)
        hand.clock.tick()
        #expect(label.text == "now", "a label in no window is not redrawn")
        let window = onScreen(label)
        #expect(label.text == "2m", "back on screen, it catches up")
        withExtendedLifetime(window) {}
    }

    @Test func aLabelShowingNothingStopsFollowingTheClock() {
        let hand = HandClock()
        let label = TimeLabel()
        label.show(hand.now, as: .age, clock: hand.clock, in: Self.gb)
        #expect(hand.clock.isFollowing(label))
        label.show(nil, as: .age, clock: hand.clock)
        #expect(!hand.clock.isFollowing(label))
        #expect(label.text == nil)
    }

    @Test func showingAgainFollowsOnceAndRedrawsAtOnce() {
        let hand = HandClock()
        let label = TimeLabel()
        label.show(hand.now, as: .age, clock: hand.clock, in: Self.gb)
        label.show(hand.now.addingTimeInterval(-3_600), as: .age, clock: hand.clock, in: Self.gb)
        #expect(label.text == "1h")
        #expect(hand.clock.isFollowing(label))
    }

    @Test func aShortAgeIsSpokenAsItsPhrase() {
        let hand = HandClock()
        let label = TimeLabel()
        label.show(hand.now.addingTimeInterval(-300), as: .age, clock: hand.clock, in: Self.gb)
        #expect(label.text == "5m")
        #expect(label.accessibilityLabel == "5 minutes ago")
    }

    @Test func aPrefixIsDrawnBeforeTheTimeAndNeverSpoken() {
        let hand = HandClock()
        let label = TimeLabel()
        label.prefix = "· "
        label.show(hand.now.addingTimeInterval(-300), as: .age, clock: hand.clock, in: Self.gb)
        #expect(label.text == "· 5m")
        #expect(label.accessibilityLabel == "5 minutes ago")
    }

    /// A person row's age (a join request's) follows the handle, and is
    /// spoken whole (#3028).
    @Test func aPersonRowsAgeFollowsItsHandleAndIsSpokenWhole() {
        let asked = Date().addingTimeInterval(-300)
        let row = PersonRowContent(displayName: "Ava", handle: "@ava", monogram: "A", handleAge: asked)
        #expect(PersonListCell.handleLine(row, now: asked.addingTimeInterval(300)) == "@ava · 5m")
        #expect(PersonListCell.spokenLabel(row, now: asked.addingTimeInterval(300)) == "Ava, @ava, 5 minutes ago")
        let bare = PersonRowContent(displayName: "Ava", handle: "", monogram: "A", handleAge: asked)
        #expect(PersonListCell.handleLine(bare, now: asked.addingTimeInterval(60)) == "1m")
        let none = PersonRowContent(displayName: "Ava", handle: "@ava", monogram: "A")
        #expect(PersonListCell.handleLine(none, now: asked) == "@ava")
    }

    /// A follower that is not a view (a screen's model) hears every tick.
    @Test func aFollowerThatIsNoViewHearsEveryTick() {
        @MainActor
        final class Listener: TimeTicking {
            var heard: [Date] = []
            func timeDidTick(now: Date) { heard.append(now) }
        }
        let hand = HandClock()
        let listener = Listener()
        hand.clock.follow(listener)
        hand.clock.tick()
        hand.clock.unfollow(listener)
        hand.clock.tick()
        #expect(listener.heard == [hand.now])
    }
}
