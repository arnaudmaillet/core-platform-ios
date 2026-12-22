import CoreModels
import CoreNavigation
import CoreStorage
import DesignSystem
import MediaCore
import MediaCoreFixtures
import MediaUI
import Testing
import UIKit
@testable import Search

/// How the search screen is left (#3092): the system ‹ and UIKit's back
/// swipes, no Cancel, in both modes; what a completed pop does, and that a
/// swipe let go changes nothing. The swipe itself needs a finger: its two
/// ends are told to `SearchDeparture`, as the transition tells it.
@MainActor
struct SearchLeavingTests {
    private struct Answers: SearchProviding {
        func searchProfiles(
            matching query: String, sort: SearchSortOrder, limit: Int32
        ) async throws -> [ProfileSearchResult] {
            [ProfileSearchResult(id: ProfileID("p1"), handle: query, displayName: query, isVerified: false)]
        }
        func suggestions(forPrefix prefix: String, limit: Int32) async throws -> [SearchSuggestion] { [] }
    }

    /// The map, and the search opened over it, in the app's kind of stack.
    @MainActor
    private final class Stack {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let map = UIViewController()
        let navigation: ArbitratedNavigationController
        let viewModel: SearchViewModel
        let screen: SearchViewController

        init() {
            viewModel = SearchViewModel(
                repository: Answers(), router: nil,
                recentSearches: RecentSearchStore(
                    defaults: UserDefaults(suiteName: UUID().uuidString)!, now: { 1 }
                )
            )
            screen = SearchViewController(
                viewModel: viewModel,
                imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
                presence: SectionPresenceStore(scope: StorageScope())
            )
            navigation = ArbitratedNavigationController(rootViewController: map)
            window.rootViewController = navigation
            window.makeKeyAndVisible()
            navigation.pushViewController(screen, animated: false)
            window.layoutIfNeeded()
        }

        var top: UIViewController? { navigation.topViewController }

        /// ‹, without the slide a test host does not play.
        func goBack() {
            navigation.popViewController(animated: false)
            window.layoutIfNeeded()
        }

        /// Submits `text` and waits for its answer.
        func ask(_ text: String) async -> SearchResultsViewController? {
            type(text, on: screen)
            _ = screen.textFieldShouldReturn(field(of: screen))
            window.layoutIfNeeded()
            await answer(to: text)
            return top as? SearchResultsViewController
        }

        func answer(to text: String) async {
            for _ in 0..<3_000 {
                if case .results(let people) = viewModel.currentPhase, people.first?.handle == "@\(text)" { return }
                try? await Task.sleep(for: .milliseconds(10))
            }
        }

        /// The answer to `text`, and the refine screen opened from its query.
        func refine(_ text: String) async throws -> SearchViewController {
            let results = try #require(await ask(text))
            results.onEditQuery?()
            window.layoutIfNeeded()
            return try #require(top as? SearchViewController)
        }

        func field(of screen: SearchViewController) -> UITextField {
            screen.navigationItem.titleView as? UITextField ?? UITextField()
        }

        /// As a keystroke would: no synthetic event reaches the field's
        /// `.editingChanged` handler (`SearchFilterTrayTests`), so it is called.
        func type(_ text: String, on screen: SearchViewController) {
            field(of: screen).text = text
            screen.perform(NSSelectorFromString("searchTextChanged"))
        }

        var answersShown: [String]? {
            guard case .results(let people) = viewModel.currentPhase else { return nil }
            return people.map(\.handle)
        }

        var isSuggesting: Bool {
            if case .suggesting = viewModel.currentPhase { true } else { false }
        }
    }

    // MARK: - The bar

    /// `[ ‹ ][ field ]`: UIKit's back button, nothing of ours, no Cancel.
    private func expectBackAndField(_ screen: SearchViewController, under below: UIViewController?) {
        let item = screen.navigationItem
        #expect(item.hidesBackButton == false)
        #expect(item.leftBarButtonItems?.isEmpty ?? true, "‹ is the system's, not an item")
        #expect(item.rightBarButtonItems?.isEmpty ?? true, "a Cancel, or something else, trails")
        #expect(item.backAction == nil, "two chevrons on iOS 27.2")
        #expect(item.titleView is UISearchTextField)
        #expect(below?.navigationItem.backButtonDisplayMode == .minimal, "the chevron alone")
        #expect(screen.leaving == .nativeBack)
        #expect(NativePopPolicy.shouldBegin(
            isAtRoot: false, isTransitioning: false, hidesBackButton: item.hidesBackButton,
            ownsInteractiveDismissal: nil, hasCustomLeadingItem: item.leftBarButtonItem != nil,
            leadingItemsSupplementBackButton: item.leftItemsSupplementBackButton, declaredLeaving: screen.leaving
        ), "the edge swipe is refused")
    }

    @Test func theSearchScreenWearsBackAndTheField() {
        let stack = Stack()
        expectBackAndField(stack.screen, under: stack.map)
    }

    @Test func theRefineScreenWearsBackAndTheField() async throws {
        let stack = Stack()
        let refine = try await stack.refine("haddad")
        expectBackAndField(refine, under: stack.navigation.viewControllers.dropLast().last)
    }

    // MARK: - ‹

    @Test func backLeavesForTheMapWithTheKeyboardDown() {
        let stack = Stack()
        let field = stack.field(of: stack.screen)
        #expect(field.isFirstResponder, "the screen opens focused")
        stack.goBack()
        #expect(stack.top === stack.map)
        #expect(!field.isFirstResponder)
    }

    /// The answer is back BEFORE the screen beneath comes into view.
    @Test func backFromARefineRestoresTheAnswerFirst() async throws {
        let stack = Stack()
        let refine = try await stack.refine("haddad")
        stack.type("haddadx", on: refine)
        #expect(stack.isSuggesting, "typing moves the shared phase to the typeahead")

        refine.departure.popBegan(interactive: false)
        #expect(stack.top === refine, "not popped yet")
        #expect(stack.answersShown == ["@haddad"])
        #expect(!stack.field(of: refine).isFirstResponder)
    }

    @Test func backFromARefineLandsOnItsAnswer() async throws {
        let stack = Stack()
        let refine = try await stack.refine("haddad")
        stack.type("haddadx", on: refine)
        stack.goBack()
        #expect(stack.top is SearchResultsViewController)
        #expect(stack.answersShown == ["@haddad"])
    }

    /// Submitting pops too, and must not roll the new question back.
    @Test func submittingARefineKeepsTheNewQuestion() async throws {
        let stack = Stack()
        let refine = try await stack.refine("haddad")
        stack.type("nobody", on: refine)
        _ = refine.textFieldShouldReturn(stack.field(of: refine))
        #expect(stack.top is SearchResultsViewController)
        #expect(stack.answersShown == nil, "the old answer came back under the new question")
        await stack.answer(to: "nobody")
        #expect(stack.answersShown == ["@nobody"])
    }

    // MARK: - The swipe

    @Test func aSwipeLetGoKeepsTheQueryAndTheFocus() async throws {
        let stack = Stack()
        let refine = try await stack.refine("haddad")
        let field = stack.field(of: refine)
        stack.type("haddadx", on: refine)
        #expect(field.isFirstResponder)

        refine.departure.popBegan(interactive: true)
        #expect(field.isFirstResponder, "the keyboard follows the screen: nothing has left yet")
        #expect(stack.isSuggesting, "the answer was restored as the swipe began")
        // What UIKit may do to a field whose view goes back and forth.
        field.resignFirstResponder()

        refine.departure.popEnded(cancelled: true)
        #expect(field.text == "haddadx")
        #expect(field.isFirstResponder)
        #expect(stack.isSuggesting)
    }

    /// The answer beneath takes the view model's callbacks as it comes into
    /// view under the swipe; let go, the list hears what is typed again.
    @Test func aSwipeLetGoLeavesTheListAlive() async throws {
        let stack = Stack()
        let refine = try await stack.refine("haddad")
        refine.departure.popBegan(interactive: true)
        stack.navigation.viewControllers.dropLast().last?.beginAppearanceTransition(true, animated: false)
        refine.departure.popEnded(cancelled: true)

        stack.type("", on: refine)
        #expect(refine.debugSections.contains(.recent), "the list went deaf")
    }

    @Test func aCompletedSwipeRestoresTheAnswerAtTheEnd() async throws {
        let stack = Stack()
        let refine = try await stack.refine("haddad")
        stack.type("haddadx", on: refine)
        var posts = 0
        stack.viewModel.onPostResultsChange = { _ in posts += 1 }

        refine.departure.popBegan(interactive: true)
        #expect(stack.isSuggesting)
        #expect(posts == 0)
        refine.departure.popEnded(cancelled: false)
        #expect(stack.answersShown == ["@haddad"])
        #expect(posts == 1, "the Posts tab is told too")
        #expect(!stack.field(of: refine).isFirstResponder)
    }

    // MARK: - Back from the answer

    @Test func backFromTheAnswerFindsTheQueryKept() async throws {
        let stack = Stack()
        _ = try #require(await stack.ask("haddad"))
        #expect(stack.navigation.viewControllers.count == 3)
        stack.goBack()
        #expect(stack.top === stack.screen)
        #expect(stack.field(of: stack.screen).text == "haddad")
        #expect(stack.isSuggesting, "the typeahead for it, not the answer")
        #expect(!stack.field(of: stack.screen).isFirstResponder)

        stack.type("", on: stack.screen)
        #expect(stack.screen.debugSections.contains(.recent), "the list went deaf")
        stack.goBack()
        #expect(stack.top === stack.map)
    }

    /// Asked again from the answer: the question ‹ comes back to is the last.
    @Test func backFromARefinedAnswerFindsTheLastQuery() async throws {
        let stack = Stack()
        let refine = try await stack.refine("haddad")
        stack.type("nobody", on: refine)
        _ = refine.textFieldShouldReturn(stack.field(of: refine))
        await stack.answer(to: "nobody")
        stack.goBack()
        #expect(stack.top === stack.screen)
        #expect(stack.field(of: stack.screen).text == "nobody")
    }
}
