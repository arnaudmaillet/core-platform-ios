import CoreModels
import CoreStorage
import DesignSystem
import Foundation
import MediaCore
import MediaCoreFixtures
import Testing
import UIKit
@testable import Search

/// The Search screen's resting and typing lists wear the shared row's
/// `compact` density (#2853): a remembered query 48 pt, "See more" 48 pt, a
/// query completion 48 pt, and a person 56 pt whether its second line is
/// there yet or not (the owner, 2026-12-12) — every slot 40 pt on one text
/// margin. The submitted People results keep `standard` (`SearchPeoplePage`).
@MainActor
struct SearchCompactRowsTests {
    private actor Completions: SearchProviding {
        func searchProfiles(
            matching query: String, sort: SearchSortOrder, limit: Int32
        ) async throws -> [ProfileSearchResult] { [] }
        func suggestions(forPrefix prefix: String, limit: Int32) async throws -> [SearchSuggestion] {
            [
                SearchSuggestion(text: prefix + " season", kind: .other, id: ""),
                SearchSuggestion(text: prefix + "_fan", kind: .profile, id: "p9"),
            ]
        }
    }

    @MainActor
    private final class Host {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 440, height: 956))
        let screen: SearchViewController
        let store = RecentSearchStore(defaults: UserDefaults(suiteName: UUID().uuidString)!, now: { 1 })

        init() {
            // More than the collapsed window, so Recent ends in "See more".
            for index in 0..<RecentSearchStore.collapsedLimit { store.recordQuery("query \(index)") }
            store.recordProfile(id: "p1", displayName: "Ada Lovelace", handle: "ada")
            // A person whose name is their handle: one line until a context
            // lands, and 56 all the same.
            store.recordProfile(id: "p2", displayName: "lena_klein", handle: "lena_klein")
            let model = SearchViewModel(repository: Completions(), recentSearches: store, suggestDebounce: .zero)
            screen = SearchViewController(
                viewModel: model, imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
                presence: SectionPresenceStore(scope: StorageScope())
            )
            window.rootViewController = UINavigationController(rootViewController: screen)
            window.isHidden = false
            screen.loadViewIfNeeded()
            window.layoutIfNeeded()
        }

        func close() {
            window.rootViewController = nil
            window.isHidden = true
        }

        var list: UICollectionView? { screen.view.subviews.compactMap { $0 as? UICollectionView }.first }

        /// The laid-out height of every item of this kind on screen.
        func heights(_ matches: (SearchItem) -> Bool) -> [CGFloat] {
            guard let list else { return [] }
            list.layoutIfNeeded()
            let items = screen.debugItems
            var flat = 0
            var heights: [CGFloat] = []
            for section in 0..<list.numberOfSections {
                for item in 0..<list.numberOfItems(inSection: section) {
                    defer { flat += 1 }
                    guard items.indices.contains(flat), matches(items[flat]),
                          let cell = list.cellForItem(at: IndexPath(item: item, section: section))
                    else { continue }
                    heights.append(cell.frame.height)
                }
            }
            return heights
        }

        var personCells: [PersonListCell] { list?.visibleCells.compactMap { $0 as? PersonListCell } ?? [] }

        func type(_ text: String) {
            let field = screen.navigationItem.titleView as? UITextField
            field?.text = text
            // No synthetic event reaches `.editingChanged` on a
            // `UISearchTextField` (see `SearchFilterTrayTests`): the handler.
            screen.perform(NSSelectorFromString("searchTextChanged"))
        }
    }

    /// On the point (`PersonListCell` lands on it, not a pixel over).
    private func near(_ height: CGFloat, _ expected: CGFloat) -> Bool { abs(height - expected) < 0.01 }

    private func settle(until condition: () -> Bool) async -> Bool {
        for _ in 0..<3_000 {
            await Task.yield()
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return condition()
    }

    @Test func theRestingListIsCompact() async {
        let host = Host()
        defer { host.close() }
        let isSeeMore: (SearchItem) -> Bool = { if case .seeMoreRecents = $0 { true } else { false } }
        #expect(await settle { host.screen.debugItems.contains(where: isSeeMore) })

        let people = ["profile:p1", "profile:p2"]
        let person = host.heights { $0 == .row("profile:p1") }
        let oneLinePerson = host.heights { $0 == .row("profile:p2") }
        let queries = host.heights { if case .row(let id) = $0 { !people.contains(id) } else { false } }
        let seeMore = host.heights(isSeeMore)

        #expect(person.count == 1 && person.allSatisfy { near($0, 56) }, "two-line person row: \(person)")
        #expect(
            oneLinePerson.count == 1 && oneLinePerson.allSatisfy { near($0, 56) }, "one-line person: \(oneLinePerson)"
        )
        #expect(!queries.isEmpty && queries.allSatisfy { near($0, 48) }, "queries: \(queries)")
        #expect(seeMore.count == 1 && seeMore.allSatisfy { near($0, 48) }, "see more: \(seeMore)")
        let cells = host.personCells
        #expect(!cells.isEmpty && cells.allSatisfy { $0.debugSlot == 40 && $0.debugTextGap == 12 })
    }

    @Test func theCompletionsAreCompact() async {
        let host = Host()
        defer { host.close() }
        host.type("jjk")
        #expect(await settle { host.screen.debugItems.contains(.row("jjk season")) })

        let completions = host.heights { if case .row(let id) = $0 { id != "jjk_fan" } else { false } }
        let person = host.heights { $0 == .row("jjk_fan") }
        #expect(!completions.isEmpty && completions.allSatisfy { near($0, 48) }, "completions: \(completions)")
        // A person completion: one line (its handle), the person's 56.
        #expect(person.count == 1 && person.allSatisfy { near($0, 56) }, "person completion: \(person)")
        #expect(host.personCells.allSatisfy { $0.debugSlot == 40 })
    }
}
