import CoreModels
import CoreStorage
import DesignSystem
import EntityStore
import FeedInterface
import MapsInterface
import MediaCore
import MediaCoreFixtures
import PostSurfaces
import Testing
import UIKit
@testable import Feed
@testable import ThreadKit

/// The "+" menu's Text Post page (#3272) in a window, with what it talks to
/// stood in for: who posts, the map, the drafts and the publisher.
@MainActor
struct TextPostPageFixture {
    /// The profiles the page can post as.
    final class Viewer: CommentsProviding, @unchecked Sendable {
        private let lock = NSLock()
        private var active: ViewerIdentity?
        /// Without network: whoever asks is still waiting.
        private let isOffline: Bool
        static let demo = ViewerIdentity(
            name: "Demo Viewer", avatarURL: nil, profileID: ProfileID("prof-me"), handle: "you"
        )

        init(_ active: ViewerIdentity?, isOffline: Bool = false) {
            self.active = active
            self.isOffline = isOffline
        }

        nonisolated func cachedViewerIdentity() -> ViewerIdentity? { lock.withLock { active } }
        func viewerIdentity() async -> ViewerIdentity? {
            if isOffline { try? await Task.sleep(for: .seconds(3_600)) }
            return lock.withLock { active }
        }
        func setActiveViewer(_ id: ProfileID) async {
            lock.withLock { active = ViewerIdentity(name: "Night Radio", avatarURL: nil, profileID: id, handle: "night") }
        }
        func loadComments(for postID: PostID) async throws -> [CommentEntry] { [] }
        func addComment(
            _ body: String, to postID: PostID, parentID: String?, commentID: String
        ) async throws -> CommentEntry { throw FeedError.transport(message: "no comment here") }
    }

    final class Publisher: TextPostPublishing, @unchecked Sendable {
        enum Call: Equatable {
            case post(String, seconds: TimeInterval?, PostPlaceChoice, by: String?)
            case showcase(String, PostEmbed, PostPlaceChoice, by: String?)
        }
        /// A refusal in words, as the outbox's.
        struct Refused: LocalizedError { var errorDescription: String? { "Your text is too long." } }

        private let lock = NSLock()
        private var recorded: [Call] = []
        private var gate: CheckedContinuation<Void, Never>?
        private var isHeld = false
        private var failure: (any Error)?
        var calls: [Call] { lock.withLock { recorded } }

        /// Every later call waits for `release()`.
        func hold() { lock.withLock { isHeld = true } }
        func release() {
            let waiting = lock.withLock {
                isHeld = false
                defer { gate = nil }
                return gate
            }
            waiting?.resume()
        }
        func fail(with error: (any Error)?) { lock.withLock { failure = error } }

        func post(
            _ text: String, voice: TextPostVoice?, place: PostPlaceChoice, as author: AuthorSummary?
        ) async throws {
            try await take(.post(text, seconds: voice?.duration, place, by: author?.id.rawValue))
        }

        func publishShowcase(
            _ text: String, embed: PostEmbed, place: PostPlaceChoice, as author: AuthorSummary?
        ) async throws {
            try await take(.showcase(text, embed, place, by: author?.id.rawValue))
        }

        private func take(_ call: Call) async throws {
            await withCheckedContinuation { continuation in
                let waits = lock.withLock {
                    recorded.append(call)
                    if isHeld { gate = continuation }
                    return isHeld
                }
                if !waits { continuation.resume() }
            }
            if let failure = lock.withLock({ failure }) { throw failure }
        }
    }

    /// The map's row, stood in for.
    final class Place: PostPlaceChoosing, PostPlaceChooserBuilding {
        var choice = PostPlaceChoice()
        var onChange: ((PostPlaceChoice) -> Void)?
        var devicePlace: PostPlace?
        let row = UIView()

        func makeRow(over host: UIViewController) -> UIView { UIView() }
        func makeCompactRow(over host: UIViewController) -> UIView {
            row.heightAnchor.constraint(equalToConstant: 44).isActive = true
            row.widthAnchor.constraint(equalToConstant: 120).isActive = true
            return row
        }
        func restore(_ choice: PostPlaceChoice?) { self.choice = choice ?? PostPlaceChoice() }
        func postDidChange() {}
        func choiceToPublish() -> PostPlaceChoice { choice }
        func makeChooser(
            for subject: PostPlaceSubject, startingAt choice: PostPlaceChoice?
        ) -> any PostPlaceChoosing { self }
    }

    private struct NoPosts: FeedProviding {
        func loadFirstPage() async throws -> FeedPage { FeedPage(entries: [], nextPageToken: nil, isCold: false) }
        func loadPage(afterToken token: String) async throws -> FeedPage { try await loadFirstPage() }
        func cachedFirstPage() async -> [FeedEntry]? { nil }
        func loadPost(_ id: PostID) async throws -> FeedEntry { throw FeedError.transport(message: "no post") }
    }

    static let bercy = PostPlace(name: "Skatepark de Bercy", latitude: 48.8349, longitude: 2.3814)

    let window: UIWindow
    let navigation: UINavigationController
    let page: TextPostComposerViewController
    let publisher = Publisher()
    let place: Place
    let drafts: PostDraftStore
    let viewerEvents = ViewerEvents()
    /// How many times the page closed.
    let closes = Counter()

    final class Counter { var count = 0 }

    /// `profile`: the active one, as the app holds it with no face yet.
    /// `seed`: fills the drafts before the page opens, and says which to open on.
    init(
        as viewer: ViewerIdentity? = Viewer.demo, profile: ProfileID? = nil, isOffline: Bool = false,
        attaching embed: PostEmbed? = nil, showsEmbeds: Bool = true,
        size: CGSize = CGSize(width: 390, height: 844),
        contentSize: UIContentSizeCategory = .large,
        seed: (PostDraftStore) throws -> String? = { _ in nil }
    ) throws {
        let file = "text-post-page-test-\(UUID().uuidString)"
        drafts = PostDraftStore(name: file, scope: StorageScope())
        let opening = try seed(drafts)
        let map = Place()
        place = map
        let screen = TextPostAssembly(dependencies: .testing(
            repository: NoPosts(),
            commentsProvider: Viewer(viewer, isOffline: isOffline),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            postDrafts: drafts,
            postPlaceChoosers: { map },
            bookmarks: PostBookmarkStore(scope: StorageScope()),
            viewHistory: PostViewHistoryStore(scope: StorageScope()),
            unavailablePosts: UnavailablePosts(viewerEvents: viewerEvents),
            savedSounds: SavedSoundStore(scope: StorageScope()),
            viewerProfile: { profile }
        )).makeTextPostScreen(
            publisher: publisher, attaching: embed,
            drafting: TextPostDrafting(openingDraftID: opening) { _ in UIViewController() },
            showsEmbeds: showsEmbeds
        )
        navigation = try #require(screen as? UINavigationController)
        page = try #require(navigation.viewControllers.first as? TextPostComposerViewController)
        window = UIWindow(frame: CGRect(origin: .zero, size: size))
        window.traitOverrides.preferredContentSizeCategory = contentSize
        window.rootViewController = navigation
        window.isHidden = false
        window.layoutIfNeeded()
        page.debugOnClose = { [closes] in closes.count += 1 }
    }

    /// Types `text` over what the page holds.
    func write(_ text: String) {
        page.field.text = text
        page.refreshPost()
    }

    func item(_ id: String) -> UIBarButtonItem? {
        let items = [page.navigationItem.leftBarButtonItem].compactMap { $0 } + (page.navigationItem.rightBarButtonItems ?? [])
        return items.first { $0.identifier == id }
    }

    func tap(_ id: String) { item(id).map { $0.primaryAction?.performWithSender($0, target: nil) } }

    /// The sheet or the alert over the page.
    var asked: UIAlertController? { navigation.presentedViewController as? UIAlertController }

    static func all<T: UIView>(_ type: T.Type, in view: UIView) -> [T] {
        (view as? T).map { [$0] } ?? [] + view.subviews.flatMap { all(type, in: $0) }
    }
}
