import CoreModels
import CoreNavigation
import CoreStorage
import MediaCore
import PostGrid
import Testing
import UIKit
@testable import Place
@testable import PostSurfaces

/// What a drag does on the place page (#2843, `dev/engineering/GESTURES.md`
/// §12): a page of one tab, so a rightward one goes back from anywhere.
@MainActor
struct PlaceSwipesTests {
    private struct SilentFetcher: ImageFetching {
        func fetchImageData(for url: URL) async throws -> Data { Data() }
    }

    private func screen(loadPosts: @escaping @MainActor () async -> [GalleryPost] = { [] }) -> PlaceProfileViewController {
        PlaceProfileViewController(
            postIDs: [PostID("p1")], placeName: "Paris • City Cluster",
            imagePipeline: ImagePipeline(fetcher: SilentFetcher()), videoPlayback: nil,
            loadPosts: { await loadPosts() },
            presence: SectionPresenceStore(scope: StorageScope()),
            bookmarks: PostBookmarkStore(scope: StorageScope()),
            withheldPosts: UnavailablePosts(viewerEvents: ViewerEvents()), openPost: { _, _, _ in }
        )
    }

    /// Whether UIKit's full-surface pop begins from `x`, asked as the shell
    /// asks it: the screen's claims, its table, the stack's back.
    private func pops(_ screen: UIViewController, from x: CGFloat, y: CGFloat = 400) -> Bool {
        let depth = screen.navigationController?.viewControllers.count ?? 0
        let context = NativePopGate.context(isAtRoot: depth <= 1, rootPlace: .tabRoot) { .available(.native) }
        return NativePopGate.contentPopBegins(on: screen, at: CGPoint(x: x, y: y), context: context)
    }

    @Test func aRightwardDragGoesBackFromAnywhere() {
        let place = screen()
        let stack = UINavigationController(rootViewController: UIViewController())
        stack.pushViewController(place, animated: false)
        place.loadViewIfNeeded()
        for x in [4, 29, 200, 390] as [CGFloat] { #expect(pops(place, from: x), "from \(x)") }
    }

    /// The refresh is declared, and VoiceOver's "Refresh" does it without the
    /// pull (#2843, the owner's decision 8).
    @Test func theTableDeclaresTheRefresh() async throws {
        var loads = 0
        let place = screen { loads += 1; return [] }
        place.loadViewIfNeeded()
        #expect(place.swipeTable(at: .zero) == SwipeTable([.downward: .action(.refresh)]))
        for _ in 0..<200 where loads == 0 { await Task.yield() }
        let first = loads
        let action = try #require(place.view.accessibilityCustomActions?.first { $0.name == "Refresh" })
        var answered = false
        for _ in 0..<200 where !answered {
            answered = action.actionHandler?(action) ?? false
            await Task.yield()
        }
        #expect(answered)
        for _ in 0..<200 where loads == first { await Task.yield() }
        #expect(loads > first, "the place is asked again")
    }

    @Test func aRootNeverGoesBack() {
        let place = screen()
        let stack = UINavigationController(rootViewController: place)
        place.loadViewIfNeeded()
        #expect(!pops(place, from: 200))
        _ = stack
    }
}
