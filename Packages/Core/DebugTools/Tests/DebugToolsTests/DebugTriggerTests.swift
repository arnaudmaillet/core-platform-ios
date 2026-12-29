import DebugDashboard
import DesignSystem
import Testing
import UIKit
@testable import DebugTools

/// The debug button and its catalogue (#3223): what it fires, when, and a
/// window that never gets between the screen under test and its toasts.
struct DebugTriggerTests {
    /// What a player was asked to do, with no clock and no system.
    private final class Record {
        var times: [TimeInterval] = []
        var work: [@MainActor () -> Void] = []
        var sent: [(kind: String, after: TimeInterval)] = []
        var askedForAScreen = 0

        func player() -> DebugDemoPlayer {
            DebugDemoPlayer(
                topScreen: { [self] in askedForAScreen += 1; return nil },
                schedule: { [self] delay, work in times.append(delay); self.work.append(work) },
                send: { [self] push, delay in sent.append((push.kind, delay)) }
            )
        }
    }

    private func store() throws -> UserDefaults {
        let name = "debug-trigger-\(UUID().uuidString)"
        return try #require(UserDefaults(suiteName: name))
    }

    private func app() -> UIWindow {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.rootViewController = UIViewController()
        window.isHidden = false
        window.layoutIfNeeded()
        return window
    }

    private func isNear(_ one: TimeInterval, _ other: TimeInterval) -> Bool { abs(one - other) < 0.001 }

    // MARK: - The catalogue

    /// Every row does something: a toast, a notification, or both.
    @Test(arguments: DebugDemo.allCases)
    func everyDemoFires(demo: DebugDemo) {
        switch demo.section {
        case .toasts: #expect(!demo.shots.isEmpty && demo.notification == nil)
        case .notifications: #expect(demo.shots.isEmpty && demo.notification != nil)
        case .hardCases: #expect(!demo.shots.isEmpty)
        }
    }

    @Test func aNotificationIsShapedAsTheServersPush() throws {
        let reaction = try #require(DebugDemo.reaction.notification)
        #expect(reaction.key == "NTF_PUSH_REACTION" && reaction.arguments.count == 1 && reaction.title == nil)
        #expect(reaction.userInfo["subject_kind"] == "post" && reaction.userInfo["conversation_id"] == nil)
        #expect(DebugDemo.followRequest.notification?.key == "NTF_PUSH_FOLLOW_REQUEST")
        #expect(DebugDemo.followAccepted.notification?.key == "NTF_PUSH_FOLLOW_ACCEPTED")
        let shared = try #require(DebugDemo.sharedPost.notification)
        #expect(shared.title != nil && shared.userInfo["conversation_id"] == "conv-2")
        #expect(shared.userInfo["subject_kind"] == "message")
    }

    /// `-toast-demo` fires what it did before the catalogue, at the same times.
    @Test func theLaunchArgumentKeepsItsTimes() {
        func times(_ mode: String) -> [TimeInterval] { DebugDemo.launchShots(mode).map(\.after) }
        let kinds = zip(times("kinds"), [2.5, 4.5, 6.5, 8.5])
        #expect(times("kinds").count == 4 && kinds.allSatisfy { isNear($0, $1) })
        let condition = zip(times("condition").sorted(), [2.5, 4, 8, 14])
        #expect(times("condition").count == 4 && condition.allSatisfy { isNear($0, $1) })
        #expect(times("undo") == [2.5] && times("pop") == [2.5])
        #expect(times("long") == [3, 8, 13, 18])
        #expect(times("spam").count == 20 && isNear(times("spam")[1], 2.62) && isNear(times("spam")[10], 6.2))
        #expect(times("toggle").count == 12 && isNear(times("toggle")[11], 30))
        #expect(times("").count == 200 && isNear(times("")[1], 5.5))
    }

    // MARK: - Firing

    @Test func theDelayHoldsTheToastAndTheNotification() {
        let record = Record()
        record.player().play(.together, after: 10)
        #expect(record.times == [10])
        #expect(record.sent.map(\.kind) == ["reaction"] && record.sent.map(\.after) == [10])
    }

    /// The burst still to come of the last choice is dropped by a new one.
    @Test func aNewChoiceDropsWhatTheLastHadLeft() {
        let record = Record()
        let player = record.player()
        player.play(.burst)
        let burst = record.work
        player.play(.success)
        burst.forEach { $0() }
        #expect(record.askedForAScreen == 0, "the burst went on")
        record.work.last?()
        #expect(record.askedForAScreen == 1)
    }

    @Test func theTopScreenIsTheSelectedTabsLast() {
        let shown = UIViewController()
        let stack = UINavigationController(rootViewController: UIViewController())
        stack.pushViewController(shown, animated: false)
        let tabs = UITabBarController()
        tabs.viewControllers = [stack, UIViewController()]
        #expect(DebugDemoPlayer.topScreen(from: tabs) === shown)
    }

    // MARK: - The menu

    @Test func theMenuHasEveryDemoOnceAndReplaysTheLast() throws {
        let record = Record()
        let defaults = try store()
        let trigger = DebugTriggerButton(
            defaults: defaults, player: record.player(), switchIsOn: { true }, appWindow: { nil }
        )
        func replay() throws -> UIAction {
            let first = try #require(trigger.menu().children.first as? UIMenu)
            return try #require(first.children.first as? UIAction)
        }
        #expect(try replay().attributes.contains(.disabled), "nothing to replay yet")
        let rows = trigger.menu().children.compactMap { $0 as? UIMenu }
            .filter { menu in DebugDemo.Section.allCases.contains { $0.rawValue == menu.title } }
            .flatMap(\.children).map(\.title)
        #expect(rows == DebugDemo.allCases.map(\.title))

        trigger.play(.warning)
        #expect(record.times == [0])
        DebugTriggerMemory(defaults: defaults).delay = .tenSeconds
        trigger.play(.undo)
        #expect(record.times == [0, 10])
        #expect(try replay().title == "Replay: \(DebugDemo.undo.title)")
        #expect(try !replay().attributes.contains(.disabled))
    }

    // MARK: - The window

    /// The dashboard's switch, live: on, a window; off, none.
    @Test func theSwitchShowsAndHidesTheButton() throws {
        let app = app()
        defer { app.isHidden = true }
        var isOn = false
        let trigger = DebugTriggerButton(
            defaults: try store(), player: Record().player(), switchIsOn: { isOn }, appWindow: { app }
        )
        trigger.refresh()
        #expect(trigger.window == nil, "off, it makes nothing")
        isOn = true
        trigger.refresh()
        let window = try #require(trigger.window)
        #expect(!window.isHidden)
        trigger.refresh()
        #expect(trigger.window === window, "a second look makes no second window")
        isOn = false
        trigger.refresh()
        #expect(trigger.window == nil && window.isHidden)
    }

    @Test func theWindowIsNeverKeyAndLetsTouchesThrough() throws {
        let app = app()
        defer { app.isHidden = true }
        let window = DebugTriggerWindow(over: app, memory: DebugTriggerMemory(defaults: try store())) { UIMenu() }
        defer { window.isHidden = true }
        window.layoutIfNeeded()
        #expect(!window.canBecomeKey)
        #expect(window.windowLevel == .normal, "over it, `OutboxSurroundings` would see a cover")
        let centre = window.button.center
        let hit = try #require(window.hitTest(centre, with: nil))
        #expect(hit.isDescendant(of: window.button))
        #expect(window.hitTest(CGPoint(x: 20, y: 20), with: nil) == nil)
        #expect(window.button.accessibilityLabel?.isEmpty == false)
    }

    /// Dragged anywhere, it stays in its room, and is there at the next launch.
    @Test func theButtonStaysInItsRoomAndKeepsItsPlace() throws {
        let app = app()
        defer { app.isHidden = true }
        let memory = DebugTriggerMemory(defaults: try store())
        let window = DebugTriggerWindow(over: app, memory: memory) { UIMenu() }
        window.move(to: CGPoint(x: -300, y: 5000))
        #expect(abs(window.button.frame.minX - DebugTriggerWindow.margin) < 0.5)
        #expect(window.button.frame.maxY <= window.bounds.height - DebugTriggerWindow.margin + 0.5)
        window.move(to: CGPoint(x: 120, y: 300))
        window.remember()
        window.isHidden = true
        let next = DebugTriggerWindow(over: app, memory: memory) { UIMenu() }
        defer { next.isHidden = true }
        #expect(abs(next.button.center.x - 120) < 0.5 && abs(next.button.center.y - 300) < 0.5)
    }

    /// Down by the bottom, it climbs over the keyboard and comes back.
    @Test func theButtonStandsAboveTheKeyboard() throws {
        let app = app()
        defer { app.isHidden = true }
        let memory = DebugTriggerMemory(defaults: try store())
        memory.place = CGPoint(x: 1, y: 1)
        let window = DebugTriggerWindow(over: app, memory: memory) { UIMenu() }
        defer { window.isHidden = true }
        let rest = window.button.frame.maxY
        window.keyboardMoved(to: 540)
        #expect(window.frame.minY + window.button.frame.maxY <= 540)
        window.keyboardMoved(to: 874)
        #expect(abs(window.button.frame.maxY - rest) < 0.5)
    }
}
