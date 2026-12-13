import CoreModels
import CoreStorage
import DesignSystem
import Foundation
import LocalStore
import Testing
@testable import Search

// A viewer change about the viewer the screen already read for keeps what it
// read (#2853). Under `-mock-auto-login` the startup sign-in reaches the
// session as a guest → member change, and the app publishes it ~2 s late,
// once every per-viewer repository has reset: after Search had read
// "Following" for that very member. The screen wiped it, the cache
// coordinator had just emptied the device store, and lena_klein's row lost
// its second line until a re-read — which could say nothing. A real change
// (another account, a profile switch) still clears.

private final class Viewer: @unchecked Sendable {
    private let lock = NSLock()
    private var current: LocalStoreViewer

    init(_ viewer: LocalStoreViewer) { current = viewer }

    var value: LocalStoreViewer {
        get { lock.withLock { current } }
        set { lock.withLock { current = newValue } }
    }
}

private final class StoreFolder: Sendable {
    let url = FileManager.default.temporaryDirectory
        .appending(path: "SearchViewerChangeContextTests-\(UUID().uuidString)", directoryHint: .isDirectory)

    deinit { try? FileManager.default.removeItem(at: url) }
}

private actor SilentSearch: SearchProviding {
    func searchProfiles(
        matching query: String, sort: SearchSortOrder, limit: Int32
    ) async throws -> [ProfileSearchResult] { [] }
    func suggestions(forPrefix prefix: String, limit: Int32) async throws -> [SearchSuggestion] { [] }
}

/// The first read knows the relation ("Following"); every later one says
/// nothing about it, as a read made before the viewer's profile resolved does.
private actor People: ProfileMetadataProviding {
    private(set) var asks = 0

    func metadata(for ids: [ProfileID]) async -> [ProfileID: ProfileRowMetadata] {
        asks += 1
        let first = asks == 1
        return Dictionary(uniqueKeysWithValues: ids.map { id in
            let picture = URL(string: "https://cdn.example/\(id.rawValue).jpg")
            return (id, ProfileRowMetadata(
                avatarURL: picture, isFollowed: first, followerCount: first ? 3 : nil, relationIsKnown: first
            ))
        })
    }
}

@MainActor
final class SearchViewerChangeContextTests {
    private let folder = StoreFolder()
    private let suite = "SearchViewerChangeContextTests-\(UUID().uuidString)"
    private let lena = ProfileID("prof-2")
    private let me = LocalStoreViewer.member(account: "acct-demo", profile: "me")

    deinit { UserDefaults().removePersistentDomain(forName: suite) }

    private struct Screen {
        let viewModel: SearchViewModel
        let store: LocalStore
        let cache: SearchLocalCache
        let people: People
        let phases: () -> [SearchViewModel.Phase]
    }

    /// The history's person whose name is her handle, read once: "Following".
    private func openRead(as viewer: Viewer, events: ViewerEvents? = nil) async throws -> Screen {
        let store = try LocalStore(directory: folder.url, viewer: { viewer.value })
        let cache = SearchLocalCache(store: store)
        let history = RecentSearchStore(defaults: UserDefaults(suiteName: suite)!, now: { 1 })
        history.recordProfile(id: lena.rawValue, displayName: "lena_klein", handle: "lena_klein")
        let people = People()
        let viewModel = SearchViewModel(
            repository: SilentSearch(), recentSearches: history, metadata: people, localCache: cache,
            viewerEvents: events
        )
        var phases: [SearchViewModel.Phase] = []
        viewModel.onPhaseChange = { phases.append($0) }
        viewModel.showExplore()
        let screen = Screen(viewModel: viewModel, store: store, cache: cache, people: people, phases: { phases })
        #expect(await settle { self.lenaRow(phases.last)?.context == .following })
        cache.waitForPendingWrites()
        return screen
    }

    /// The app's order on a viewer change: the cache coordinator empties the
    /// device store, then the screens hear it (`ViewerEvents`).
    private func publishViewerChange(to screen: Screen) {
        screen.store.removeAll()
        screen.viewModel.viewerDidChange()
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

    @Test func aLateNoticeAboutTheSameViewerKeepsWhatWasRead() async throws {
        let screen = try await openRead(as: Viewer(me))
        let before = screen.phases().count

        publishViewerChange(to: screen)

        let after = screen.phases().dropFirst(before)
        #expect(after.allSatisfy { lenaRow($0)?.context == .following }, "the row lost its \"Following\"")
        #expect(await screen.people.asks == 1, "the screen asked again for what it already knew")
        // And the device store, emptied by the coordinator, has it back for the next launch.
        screen.cache.waitForPendingWrites()
        #expect(screen.cache.contexts(for: [lena]) == [lena: .following], "the remembered context was erased")
        withExtendedLifetime(screen.viewModel) {}
    }

    @Test func anotherAccountStillClearsWhatWasRead() async throws {
        let viewer = Viewer(me)
        let screen = try await openRead(as: viewer)

        viewer.value = .member(account: "acct-other", profile: "them")
        publishViewerChange(to: screen)

        #expect(lenaRow(screen.phases().last)?.context == ProfileRowContext.none, "another account kept the row")
        #expect(await settle { await screen.people.asks == 2 }, "the new viewer was not read for")
        #expect(await settle { self.lenaRow(screen.phases().last)?.avatarURL != nil })
        #expect(lenaRow(screen.phases().last)?.context == ProfileRowContext.none)
        withExtendedLifetime(screen.viewModel) {}
    }

    /// A switch is announced before its viewer change, while the device store
    /// may still name the previous profile: what was read is that profile's.
    @Test func aProfileSwitchStillClearsWhatWasRead() async throws {
        let events = ViewerEvents()
        let screen = try await openRead(as: Viewer(me), events: events)

        events.publishActiveProfileChange(ProfileID("other-profile"))
        publishViewerChange(to: screen)

        #expect(lenaRow(screen.phases().last)?.context == ProfileRowContext.none, "a profile switch kept the row")
        withExtendedLifetime(screen.viewModel) {}
    }
}
