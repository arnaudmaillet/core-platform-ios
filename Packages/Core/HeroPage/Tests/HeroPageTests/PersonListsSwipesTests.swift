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
        private(set) var reads: [String] = []

        func page(of tab: String, after token: String?) async throws -> PersonListPage {
            reads.append(tab)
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

    @Test func aRootNeverGoesBack() {
        let lists = screen(Source())
        let stack = UINavigationController(rootViewController: lists)
        lists.loadViewIfNeeded()
        #expect(!pops(lists, from: 200))
        _ = stack
    }
}
