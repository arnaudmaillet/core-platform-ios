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

    @Test func aRootNeverGoesBack() {
        let lists = screen(Source())
        let stack = UINavigationController(rootViewController: lists)
        lists.loadViewIfNeeded()
        #expect(!pops(lists, from: 200))
        _ = stack
    }
}
