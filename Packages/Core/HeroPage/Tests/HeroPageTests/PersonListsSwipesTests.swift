import CoreNavigation
import DesignSystem
import Testing
import UIKit
@testable import HeroPage

/// What a drag does on the lists behind a hero header's counters (#2843,
/// `dev/engineering/GESTURES.md` §5): pushed, a rightward one goes back from
/// anywhere on the first tab and pages back on the others.
@MainActor
struct PersonListsSwipesTests {
    /// One person per tab.
    private final class Source: PersonListsSource {
        private struct Offline: Error {}
        private(set) var reads: [String] = []
        var fails = false

        func page(of tab: String, after token: String?) async throws -> PersonListPage {
            reads.append(tab)
            if fails { throw Offline() }
            return PersonListPage(
                rows: [PersonListRow(id: "\(tab)-0", name: "Person", detail: "", monogram: "P")],
                nextPageToken: nil, total: 1
            )
        }

        func open(_ row: PersonListRow, in tab: String, from screen: PersonListsViewController) {}
        func perform(_ action: PersonListRowAction, on row: PersonListRow, in tab: String, from screen: PersonListsViewController) {}
        func answer(_ row: PersonListRow, approve: Bool, in tab: String, from screen: PersonListsViewController) {}
        func performLeadingAction(in tab: String, from screen: PersonListsViewController) {}
    }

    private func screen(_ source: Source) -> PersonListsViewController {
        PersonListsViewController(
            title: "Weekend hike",
            tabs: ["members", "subscribers", "admins"].map {
                PersonListTab(id: $0, title: $0.capitalized, empty: .init(symbol: "person", title: "Nobody", message: ""))
            },
            initialTab: "members", source: source, imagePipeline: nil
        )
    }

    /// A budget of looks, not of time (`PersonListsTests`).
    private func settle(until condition: () -> Bool) async -> Bool {
        for _ in 0..<2_000 where !condition() {
            try? await Task.sleep(for: .milliseconds(10))
        }
        return condition()
    }

    /// Whether UIKit's full-surface pop begins from `x`, asked as the shell
    /// asks it: the screen's claims, its table, the stack's back.
    private func pops(_ screen: UIViewController, from x: CGFloat) -> Bool {
        let depth = screen.navigationController?.viewControllers.count ?? 0
        let context = NativePopGate.context(isAtRoot: depth <= 1, rootPlace: .tabRoot) { .available(.native) }
        return NativePopGate.contentPopBegins(on: screen, at: CGPoint(x: x, y: 400), context: context)
    }

    @Test func theFirstTabGoesBackAndTheOthersPage() {
        let lists = screen(Source())
        let stack = UINavigationController(rootViewController: UIViewController())
        stack.pushViewController(lists, animated: false)
        lists.loadViewIfNeeded()
        #expect(pops(lists, from: 200) && pops(lists, from: 4))
        for tab in 1..<3 {
            lists.pager.setActivePage(tab, animated: false)
            #expect(!pops(lists, from: 200), "tab \(tab) went back instead of paging")
            #expect(!pops(lists, from: 4), "tab \(tab): the edge is the edge recogniser's, not this one's")
        }
    }

    /// → pages back past the first tab, with that tab's button as its way
    /// without the gesture; ↓ refreshes the shown tab, as VoiceOver's
    /// "Refresh" does (#2843, the owner's decision 8).
    @Test func theTableDeclaresThePageAndTheRefresh() async throws {
        let source = Source()
        let lists = screen(source)
        lists.loadViewIfNeeded()
        #expect(lists.swipeTable(at: .zero) == SwipeTable([.downward: .action(.refresh)]))
        lists.pager.setActivePage(1, animated: false)
        #expect(lists.swipeTable(at: .zero)[.rightward]
            == .action(SwipeAction(.page(.previous), equivalent: .control("Members"))))

        lists.pager.setActivePage(0, animated: false)
        for _ in 0..<200 where !source.reads.contains("members") { await Task.yield() }
        let before = source.reads.filter { $0 == "members" }.count
        let action = try #require(lists.view.accessibilityCustomActions?.first { $0.name == "Refresh" })
        #expect(action.actionHandler?(action) == true)
        for _ in 0..<200 where source.reads.filter({ $0 == "members" }).count == before { await Task.yield() }
        #expect(source.reads.filter { $0 == "members" }.count == before + 1)
    }

    private func window(over lists: PersonListsViewController) -> UIWindow {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 393, height: 852))
        window.rootViewController = UINavigationController(rootViewController: lists)
        window.isHidden = false
        window.layoutIfNeeded()
        return window
    }

    private func firstList(in view: UIView) -> UICollectionView? {
        if let list = view as? UICollectionView { return list }
        for subview in view.subviews {
            if let list = firstList(in: subview) { return list }
        }
        return nil
    }

    /// A finger's pull on the list as it stands on screen, the titled blur's
    /// clearance settled: it refreshes at the app's distance (#2235), once;
    /// short of it, nothing, UIKit's own trigger included.
    @Test func aPullRefreshesAtTheAppsDistance() async throws {
        let source = Source()
        let lists = screen(source)
        let window = window(over: lists)
        defer {
            window.rootViewController = nil
            window.isHidden = true
        }
        #expect(await settle { lists.debugFeed("members")?.rows.isEmpty == false })
        window.layoutIfNeeded()
        let list = try #require(firstList(in: lists.view))
        let control = try #require(list.refreshControl as? AppRefreshControl)
        control.minimumShown = 0
        // At rest, as the list stands; then the finger, reading by reading:
        // a scroll view moved by a test has no finger on it.
        list.contentOffset.y = -list.adjustedContentInset.top
        control.debugFollow(list, isTracking: false)
        func pull(to distance: CGFloat) {
            for step in stride(from: CGFloat(0), through: distance, by: 10) {
                control.debugFollow(pulled: step, isTracking: true)
            }
        }
        pull(to: PullRefreshRule.threshold - 10)
        control.sendActions(for: .valueChanged)
        control.debugFollow(pulled: 0, isTracking: false)
        #expect(lists.debugFeed("members")?.pagesRequested == 1, "a pull let go short refreshed")

        pull(to: PullRefreshRule.threshold)
        #expect(lists.debugFeed("members")?.pagesRequested == 2, "a full pull did not refresh")
        control.debugFollow(pulled: 0, isTracking: false)
        #expect(await settle { !control.isRefreshing }, "the loader never ended")
    }

    /// The same people again, or no answer, change nothing shown: the loader
    /// ends all the same, and the next refresh is taken. In a window: without
    /// one UIKit's control never says it is refreshing.
    @Test(arguments: [false, true]) func aRefreshEndsWhateverTheAnswer(_ fails: Bool) async throws {
        let source = Source()
        let lists = screen(source)
        let window = window(over: lists)
        defer {
            window.rootViewController = nil
            window.isHidden = true
        }
        #expect(await settle { lists.debugFeed("members")?.rows.isEmpty == false })
        let control = try #require(AppRefreshControl.first(in: lists.view))
        control.minimumShown = 0
        source.fails = fails
        for turn in 1...2 {
            #expect(lists.performSwipeAction(.refresh), "refresh \(turn) refused")
            #expect(control.isRefreshing, "refresh \(turn): no loader")
            #expect(await settle { !control.isRefreshing }, "refresh \(turn): the loader never ended")
        }
        #expect(lists.debugFeed("members")?.pagesRequested == 3)
        #expect(lists.debugFeed("members")?.rows.count == 1, "a failed read keeps the rows")
    }

    @Test func aRootNeverGoesBack() {
        let lists = screen(Source())
        let stack = UINavigationController(rootViewController: lists)
        lists.loadViewIfNeeded()
        #expect(!pops(lists, from: 200))
        _ = stack
    }
}
