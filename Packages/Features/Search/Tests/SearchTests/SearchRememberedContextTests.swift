import CoreModels
import CoreStorage
import DesignSystem
import Foundation
import LocalStore
import Testing
@testable import Search

// A remembered person's row opens whole (#2853): the context their row last
// said comes from the device on the first frame, not a beat later from the
// network. A compact person row was 48 pt on one line and 56 pt on two, so
// a "Following" landing late grew the row under the eye: the face slid down,
// the name up, and every row below moved. It is 56 either way now
// (`PersonRowDensity.reservedLines`, 2026-12-12); what is left to see is the
// name gliding up, which a remembered context also spares.

private final class StoreFolder: Sendable {
    let url = FileManager.default.temporaryDirectory
        .appending(path: "SearchRememberedContextTests-\(UUID().uuidString)", directoryHint: .isDirectory)

    deinit { try? FileManager.default.removeItem(at: url) }
}

private actor SilentSearch: SearchProviding {
    func searchProfiles(
        matching query: String, sort: SearchSortOrder, limit: Int32
    ) async throws -> [ProfileSearchResult] { [] }
    func suggestions(forPrefix prefix: String, limit: Int32) async throws -> [SearchSuggestion] { [] }
}

private struct Corpus: ExploreProviding {
    var posts: [ExplorePost] = []
    func corpus(limit: Int) async throws -> [ExplorePost] { posts }
}

/// Answers every person as followed, as a failed read (`offline`), or with
/// their picture but no relation (`noViewer`: read before the viewer was
/// known); counts the asks, and can hold the first one until `release()`.
private actor People: ProfileMetadataProviding {
    private let offline: Bool
    private let noViewer: Bool
    private let holdsFirstAsk: Bool
    private(set) var asks: [Set<ProfileID>] = []
    private var held: [CheckedContinuation<Void, Never>] = []

    init(offline: Bool = false, noViewer: Bool = false, holdsFirstAsk: Bool = false) {
        self.offline = offline
        self.noViewer = noViewer
        self.holdsFirstAsk = holdsFirstAsk
    }

    func metadata(for ids: [ProfileID]) async -> [ProfileID: ProfileRowMetadata] {
        asks.append(Set(ids))
        if holdsFirstAsk, asks.count == 1 {
            await withCheckedContinuation { held.append($0) }
        }
        return Dictionary(uniqueKeysWithValues: ids.map { id in
            let picture = URL(string: "https://cdn.example/\(id.rawValue).jpg")
            if offline { return (id, ProfileRowMetadata(avatarURL: nil, isFollowed: false, followerCount: nil)) }
            if noViewer {
                return (id, ProfileRowMetadata(
                    avatarURL: picture, isFollowed: false, followerCount: nil, relationIsKnown: false
                ))
            }
            return (id, ProfileRowMetadata(avatarURL: picture, isFollowed: true, followerCount: 3))
        })
    }

    func release() {
        held.forEach { $0.resume() }
        held = []
    }
}

@MainActor
final class SearchRememberedContextTests {
    private let folder = StoreFolder()
    /// One history for every launch: the device's, as `RecentSearchStore` is.
    private let suite = "SearchRememberedContextTests-\(UUID().uuidString)"
    private let lena = ProfileID("prof-2")

    deinit { UserDefaults().removePersistentDomain(forName: suite) }

    /// One launch's cache, over a new store on the same file.
    private func launchCache() throws -> SearchLocalCache {
        SearchLocalCache(store: try LocalStore(
            directory: folder.url, viewer: { .member(account: "acct-1", profile: "me") }
        ))
    }

    /// A history whose person's name IS their handle: one line until the
    /// context gives it a second.
    private func history() -> RecentSearchStore {
        let store = RecentSearchStore(defaults: UserDefaults(suiteName: suite)!, now: { 1 })
        if store.recents.isEmpty {
            store.recordProfile(id: lena.rawValue, displayName: "lena_klein", handle: "lena_klein")
        }
        return store
    }

    private func open(
        cache: SearchLocalCache, people: People, explore: Corpus? = nil
    ) -> (SearchViewModel, () -> [SearchViewModel.Phase]) {
        let viewModel = SearchViewModel(
            repository: SilentSearch(), recentSearches: history(), explore: explore, metadata: people,
            localCache: cache
        )
        var phases: [SearchViewModel.Phase] = []
        viewModel.onPhaseChange = { phases.append($0) }
        viewModel.showExplore()
        return (viewModel, { phases })
    }

    private func lenaRow(_ phase: SearchViewModel.Phase?) -> SearchRowDisplayModel? {
        guard case .explore(let model)? = phase else { return nil }
        return model.recents.first { $0.profileID == lena }
    }

    /// A look budget, 6,000 × 10 ms like the other suites' (#1031).
    private func settle(until condition: () async -> Bool) async -> Bool {
        for _ in 0..<6_000 where !(await condition()) {
            try? await Task.sleep(for: .milliseconds(10))
        }
        return await condition()
    }

    /// The previous session: the history's person was read, and her row
    /// said "Following".
    private func previousSession() async throws {
        let cache = try launchCache()
        let (viewModel, phases) = open(cache: cache, people: People())
        #expect(await settle { lenaRow(phases().last)?.context == .following })
        cache.waitForPendingWrites()
        withExtendedLifetime(viewModel) {}
    }

    @Test func aRememberedPersonOpensOnTheContextTheirRowLastSaid() async throws {
        try await previousSession()

        let (viewModel, phases) = open(cache: try launchCache(), people: People())
        // The FIRST phase, published before any await: the row is already
        // two lines, so nothing grows when this session's read lands.
        let first = try #require(lenaRow(phases().first))
        #expect(first.context == .following)
        #expect(first.rowContent.context.label == "Following")
        withExtendedLifetime(viewModel) {}
    }

    @Test func aFailedReadLeavesTheRememberedContext() async throws {
        try await previousSession()

        let people = People(offline: true)
        let (viewModel, phases) = open(cache: try launchCache(), people: people)
        #expect(await settle { await people.asks.count == 1 })
        #expect(await settle { phases().count >= 2 })
        #expect(lenaRow(phases().last)?.context == .following, "a failed read took the second line away")
        withExtendedLifetime(viewModel) {}
    }

    /// A read that got the picture but not the relation (no viewer yet, a
    /// failed relation call) is not "a stranger": it keeps the remembered
    /// context, draws the picture, and is not kept over the next launch.
    @Test func aReadWithoutTheRelationLeavesTheRememberedContext() async throws {
        try await previousSession()

        let people = People(noViewer: true)
        let cache = try launchCache()
        let (viewModel, phases) = open(cache: cache, people: people)
        #expect(await settle { lenaRow(phases().last)?.avatarURL != nil })
        #expect(lenaRow(phases().last)?.context == .following, "an unknown relation took the second line away")
        cache.waitForPendingWrites()
        #expect(try launchCache().contexts(for: [lena]) == [lena: .following], "an unknown relation was kept")
        withExtendedLifetime(viewModel) {}
    }

    /// Suggestions' own ask, once their list lands, replaces the history's
    /// ask in flight: it used to drop the history's people with it, and a
    /// remembered person's row never completed.
    @Test func suggestionsAskingForTheirPeopleStillReadsTheHistorysPeople() async throws {
        let people = People(holdsFirstAsk: true)
        let grace = ExplorePost(
            id: "p1", authorID: ProfileID("grace"), authorName: "Grace", authorHandle: "grace",
            authorAvatarURL: nil, reactionCount: 9
        )
        let (viewModel, phases) = open(cache: try launchCache(), people: people, explore: Corpus(posts: [grace]))
        #expect(await settle { await people.asks.count == 2 })
        let asks = await people.asks
        #expect(asks.first == [lena])
        #expect(asks.last?.contains(lena) == true, "the history's person was dropped from the ask")
        #expect(asks.last?.contains(ProfileID("grace")) == true)
        await people.release()
        #expect(await settle { lenaRow(phases().last)?.context == .following })
        withExtendedLifetime(viewModel) {}
    }
}
