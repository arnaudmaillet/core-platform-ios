import CoreModels
import CoreStorage
import DesignSystem
import Foundation
import MediaCore
import MediaCoreFixtures
import Testing
import UIKit
@testable import Search

/// ↖ on a query completion (#2854): one trailing action per row kind, and a
/// tap that fills the field to refine from — the typing path, nothing
/// submitted, nothing remembered.
@MainActor
struct SearchCompletionFillTests {
    // MARK: - One trailing action per row kind

    @Test func eachRowKindCarriesItsOwnTrailingAction() throws {
        let query = SearchRowDisplayModel(entry: try #require(RecentSearch.query("jjk", searchedAtMS: 1)))
        let person = SearchRowDisplayModel(entry: try #require(RecentSearch.profile(
            id: "p1", displayName: "Ada", handle: "ada", searchedAtMS: 1
        )))
        let completion = SearchRowDisplayModel(suggestion: SearchSuggestion(text: "jjk season", kind: .other, id: ""))
        let tag = SearchRowDisplayModel(suggestion: SearchSuggestion(text: "jjk", kind: .hashtag, id: ""))
        let profile = SearchRowDisplayModel(suggestion: SearchSuggestion(text: "ada", kind: .profile, id: "p2"))

        #expect(query.trailingAccessory == .remove, "history keeps its ✕")
        #expect(person.trailingAccessory == .remove, "a remembered person keeps its ✕")
        #expect(completion.trailingAccessory == .fill)
        #expect(tag.trailingAccessory == .fill)
        #expect(profile.trailingAccessory == .viewOnMap(ProfileID("p2")), "a person completion keeps the map's")
    }

    /// The ↖ wears the ✕'s tint and target, and says what it fills.
    @Test func theFillButtonIsTheCrossesSibling() {
        let fill = PersonRowTrailingAction.fillSearch("jjk season") {}
        let remove = PersonRowTrailingAction.remove("jjk") {}
        #expect(fill.tint == remove.tint)
        #expect(fill.image != nil)
        #expect(fill.accessibilityLabel == "Fill search with “jjk season”")
    }

    // MARK: - The fill

    private actor Completions: SearchProviding {
        func searchProfiles(
            matching query: String, sort: SearchSortOrder, limit: Int32
        ) async throws -> [ProfileSearchResult] { [] }
        func suggestions(forPrefix prefix: String, limit: Int32) async throws -> [SearchSuggestion] {
            [SearchSuggestion(text: prefix + (prefix == "jjk" ? " season" : " trailer"), kind: .other, id: "")]
        }
    }

    @MainActor
    private final class Host {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 440, height: 956))
        let navigation: UINavigationController
        let screen: SearchViewController
        let model: SearchViewModel
        let store = RecentSearchStore(defaults: UserDefaults(suiteName: UUID().uuidString)!, now: { 1 })

        init() {
            model = SearchViewModel(repository: Completions(), recentSearches: store, suggestDebounce: .zero)
            screen = SearchViewController(
                viewModel: model, imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
                presence: SectionPresenceStore(scope: StorageScope())
            )
            navigation = UINavigationController(rootViewController: screen)
            window.rootViewController = navigation
            window.makeKeyAndVisible()
            screen.loadViewIfNeeded()
            window.layoutIfNeeded()
        }

        func close() {
            window.rootViewController = nil
            window.isHidden = true
        }

        var field: UITextField? { screen.navigationItem.titleView as? UITextField }
        var list: UICollectionView? { screen.view.subviews.compactMap { $0 as? UICollectionView }.first }

        func type(_ text: String) {
            field?.text = text
            // No synthetic event reaches `.editingChanged` on a
            // `UISearchTextField` (see `SearchFilterTrayTests`): the handler.
            screen.perform(NSSelectorFromString("searchTextChanged"))
        }

        /// The laid-out row showing `text`.
        func cell(_ text: String) -> PersonListCell? {
            list?.layoutIfNeeded()
            return list?.visibleCells.compactMap { $0 as? PersonListCell }
                .first { $0.accessibilityLabel == text }
        }

        var query: String? {
            if case .suggesting(let query, _) = model.currentPhase { return query }
            return nil
        }
    }

    private func settle(until condition: () -> Bool) async -> Bool {
        for _ in 0..<3_000 {
            await Task.yield()
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return condition()
    }

    @Test func theArrowFillsTheFieldAndSearchesNothing() async throws {
        let host = Host()
        defer { host.close() }
        host.type("jjk")
        #expect(await settle { host.cell("jjk season") != nil })
        let row = try #require(host.cell("jjk season"))
        let label = "Fill search with “jjk season”"
        #expect(row.debugTrailingLabel == label)
        // VoiceOver: the same action on the row, so the small button need
        // not be found.
        #expect(row.accessibilityCustomActions?.map(\.name) == [label])
        host.list?.contentOffset.y = 200

        row.debugTapTrailing()

        #expect(host.field?.text == "jjk season", "no trailing space, nothing else")
        if let field = host.field, field.isFirstResponder {
            #expect(field.selectedTextRange == field.textRange(from: field.endOfDocument, to: field.endOfDocument))
        }
        #expect(host.query == "jjk season", "the typing path")
        #expect(host.store.recents.isEmpty, "nothing written to the history")
        #expect(host.navigation.topViewController === host.screen, "nothing submitted")
        if let list = host.list {
            #expect(list.contentOffset.y == -list.adjustedContentInset.top, "the list back at its top")
        }
        // The completions follow the new text, as typing would.
        #expect(await settle { host.screen.debugItems.contains(.row("jjk season trailer")) })
        #expect(host.store.recents.isEmpty)
    }

    /// The rest of the row is unchanged: it searches.
    @Test func tappingTheRowStillSearches() async {
        let host = Host()
        defer { host.close() }
        host.type("jjk")
        #expect(await settle { host.screen.debugItems.contains(.row("jjk season")) })
        let path = IndexPath(item: host.screen.debugItems.firstIndex(of: .row("jjk season")) ?? 0, section: 0)

        if let list = host.list { host.screen.collectionView(list, didSelectItemAt: path) }

        #expect(host.store.recents.map(\.text) == ["jjk season"])
    }
}
