import Testing
import UIKit
@testable import CoreNavigation

/// The non-gesture equivalents a swipe table names (#2842, PR C; design doc
/// 0018, decisions 7 and 8): a VoiceOver action becomes a custom action on
/// the screen's view, beside the ones it offers, read again when it runs.
@MainActor
struct SwipeEquivalentsTests {
    private final class Screen: UIViewController, SwipeDeclaring {
        var table = SwipeTable([.downward: .action(.refresh)])
        func swipeTable(at origin: CGPoint) -> SwipeTable { table }
    }

    @Test func aTablesActionsAreListedOncePerKind() {
        let table = SwipeTable([
            .downward: .action(.refresh),
            .fromTrailingEdge: .action(SwipeAction(.switchTab(.next), equivalent: .tabBar)),
            .leftward: .action(SwipeAction(.switchTab(.next), equivalent: .tabBar)),
            .upward: .block(reason: "scrub")
        ])
        #expect(table.actions.map(\.kind) == [.switchTab(.next), .refresh])
        #expect(table.accessibilityActions.map(\.name) == ["Refresh"], "the tab bar is UIKit's own")
    }

    @Test func refreshIsOfferedToVoiceOverAndPerformsTheAction() throws {
        let screen = Screen()
        screen.loadViewIfNeeded()
        let other = UIAccessibilityCustomAction(name: "Share") { _ in true }
        screen.view.accessibilityCustomActions = [other]
        var performed: [SwipeAction.Kind] = []
        screen.installSwipeEquivalents { kind in
            performed.append(kind)
            return true
        }
        screen.installSwipeEquivalents { _ in true }
        let names = screen.view.accessibilityCustomActions?.map(\.name) ?? []
        #expect(names == ["Share", "Refresh"], "the screen's own kept, Refresh once")
        let refresh = try #require(screen.view.accessibilityCustomActions?.last)
        #expect(refresh.actionHandler?(refresh) == true)
        #expect(performed.isEmpty, "the latest install's handler")
    }

    /// An action the screen no longer declares answers false, so VoiceOver
    /// says it did nothing (a search covering the list).
    @Test func anActionNoLongerDeclaredDoesNothing() throws {
        let screen = Screen()
        screen.loadViewIfNeeded()
        var performed = 0
        screen.installSwipeEquivalents { _ in
            performed += 1
            return true
        }
        let refresh = try #require(screen.view.accessibilityCustomActions?.first)
        screen.table = SwipeTable([.leftward: .block(reason: "search covers the pager")])
        #expect(refresh.actionHandler?(refresh) == false)
        #expect(performed == 0)
        screen.table = SwipeTable([.downward: .action(.refresh)])
        #expect(refresh.actionHandler?(refresh) == true)
        #expect(performed == 1)
    }
}
