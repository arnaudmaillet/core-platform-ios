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

    @Test func aRootNeverGoesBack() {
        let place = screen()
        let stack = UINavigationController(rootViewController: place)
        place.loadViewIfNeeded()
        #expect(!pops(place, from: 200))
        _ = stack
    }
}
