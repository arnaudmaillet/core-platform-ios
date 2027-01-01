import CoreModels
import CoreNavigation
import CoreStorage
import EntityStore
import Foundation
import MediaCore
import MediaCoreFixtures
import Testing
import TestSupport
import UIKit
@testable import DesignSystem
@testable import Feed
@testable import PostSurfaces
@testable import ShareSheet

/// A post's share sheet sends in place (#2719): the post goes to every one
/// selected with the note, a toast says who got it, and the viewer stays on
/// the post. A partial failure offers Retry for the ones it missed alone.
/// Without Messages' send, the old tap stays. The sheet's own close is
/// ShareSheetSelectionTests': an animated presentation never completes in
/// the test host, so what the sheet hands over on Send is called here.
@MainActor
struct SnapShareInPlaceTests {
    private final class Posts: FeedProviding, @unchecked Sendable {
        private struct SeededOnly: Error {}
        func cachedFirstPage() async -> [FeedEntry]? { nil }
        func loadFirstPage() async throws -> FeedPage { throw SeededOnly() }
        func loadPage(afterToken token: String) async throws -> FeedPage { throw SeededOnly() }
        func loadPost(_ id: PostID) async throws -> FeedEntry { throw SeededOnly() }
    }

    private final class Routes: Router {
        var routes: [AppRoute] = []
        func route(to route: AppRoute) { routes.append(route) }
        func destination(for route: AppRoute) -> UIViewController? { nil }
    }

    /// Messages' send, recorded: it fails for `failing` the first time.
    /// Locked: the send runs on the shared executor while the test reads
    /// `sends` on the main actor.
    private final class Sharing: PostSharing, @unchecked Sendable {
        typealias Send = (post: SharedPost, note: String?, targets: [ShareTarget])
        let people: [ShareTarget]
        private let lock = NSLock()
        private var failing: Set<ShareTarget>
        private var _sends: [Send] = []
        var sends: [Send] { lock.withLock { _sends } }

        init(people: [ShareTarget], failing: Set<ShareTarget> = []) {
            self.people = people
            self.failing = failing
        }

        func shareTargets(limit: Int) async -> [ShareTarget] { people }
        func searchTargets(query: String, limit: Int) async -> [ShareTarget] { [] }
        func send(_ post: SharedPost, note: String?, to targets: [ShareTarget]) async -> [ShareTarget] {
            lock.withLock {
                _sends.append((post, note, targets))
                let failed = targets.filter { failing.contains($0) }
                failing.subtract(failed)
                return failed
            }
        }
    }

    private struct People: ShareTargeting {
        let people: [ShareTarget]
        func shareTargets(limit: Int) async -> [ShareTarget] { people }
        func searchTargets(query: String, limit: Int) async -> [ShareTarget] { [] }
    }

    private static func person(_ name: String) -> ShareTarget {
        ShareTarget(id: ProfileID("p-\(name)"), displayName: name, handle: name.lowercased(), avatarURL: nil)
    }

    private static let lena = person("Lena")
    private static let tom = person("Tom")
    private static let mia = person("Mia")
    private static let crew = ShareTarget(group: ConversationID("grp-crew"), name: "Weekend crew", avatarURL: nil)

    private func media(_ id: String) -> FeedItemDisplayModel {
        FeedItemDisplayModel(
            id: PostID(id), authorID: ProfileID("x"), authorName: "X", metaText: "", avatarURL: nil,
            caption: "caption", mediaURL: URL(string: "https://example.test/\(id).jpg"), mediaKind: .image,
            thumbnailURL: nil, audioText: nil, likeCount: 3
        )
    }

    private func makeFeed(targeting: any ShareTargeting, routes: Routes) -> (SnapFeedViewController, UIWindow) {
        let posts = Posts()
        let suite = "share-in-place-\(UUID().uuidString)"
        let controller = SnapFeedViewController(
            viewModel: FeedViewModel(
                repository: posts, router: routes, unavailablePosts: UnavailablePosts(viewerEvents: ViewerEvents())
            ),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            makeCommentsPanelContent: { id in
                PostDetailViewController(
                    viewModel: PostDetailViewModel(postID: id, repository: posts),
                    imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher())
                )
            },
            wallet: WalletStore(defaults: UserDefaults(suiteName: suite)!, scope: StorageScope()),
            bookmarks: PostBookmarkStore(
                defaults: UserDefaults(suiteName: suite + "-bookmarks")!,
                scope: StorageScope(owner: .member(account: "acc-1", profile: "prof-1"))
            ), savedSounds: SavedSoundStore(scope: StorageScope()), viewer: { nil }
        )
        controller.shareTargeting = targeting
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = controller
        window.makeKeyAndVisible()
        controller.seedProjection([media("a")])
        controller.view.layoutIfNeeded()
        return (controller, window)
    }

    /// The post's sheet, opened as its share button opens it.
    private func openSheet(_ feed: SnapFeedViewController) throws -> ShareSheetViewController {
        feed.postActions.presentShareSheet(for: PostID("a"))
        return try #require(feed.presentedViewController as? ShareSheetViewController)
    }

    /// Send: what the sheet hands the feed once it has closed.
    private func send(_ sheet: ShareSheetViewController, note: String?) throws {
        let sends = try #require(sheet.configuration.sendsSelection, "no send in place")
        sends(sheet.qaSelectedTargets, note)
    }

    @Test func sendGoesToEveryoneAndStaysOnThePost() async throws {
        let sharing = Sharing(people: [Self.lena, Self.crew, Self.tom])
        let routes = Routes()
        let (feed, window) = makeFeed(targeting: sharing, routes: routes)
        let sheet = try openSheet(feed)
        sheet.qaTap(Self.lena)
        sheet.qaTap(Self.crew)
        try send(sheet, note: "For you")
        await settle { feed.postActions.debugLastToast != nil }

        let sent = try #require(sharing.sends.first)
        #expect(sharing.sends.count == 1)
        #expect(sent.targets == [Self.lena, Self.crew])
        #expect(sent.note == "For you")
        #expect(sent.post.postID == "a")
        #expect(feed.postActions.debugLastToast?.message == "Sent to Lena and Weekend crew")
        #expect(routes.routes.isEmpty, "the viewer stays on the post: no conversation is pushed")
        withExtendedLifetime(window) {}
    }

    @Test func theToastNamesOneTwoOrCountsThree() async throws {
        let sharing = Sharing(people: [Self.lena, Self.tom, Self.mia])
        let (feed, window) = makeFeed(targeting: sharing, routes: Routes())
        let sends = try #require(try openSheet(feed).configuration.sendsSelection)
        for (picked, words) in [
            ([Self.lena], "Sent to Lena"),
            ([Self.lena, Self.tom], "Sent to Lena and Tom"),
            ([Self.lena, Self.tom, Self.mia], "Sent to 3 people")
        ] {
            let before = sharing.sends.count
            sends(picked, nil)
            await settle { sharing.sends.count > before && feed.postActions.debugLastToast?.message == words }
            #expect(feed.postActions.debugLastToast?.message == words)
        }
        withExtendedLifetime(window) {}
    }

    /// Tom fails: the toast names him alone, and Retry sends to him alone,
    /// with the same post and note.
    ///
    /// Retry runs through the toast's own action, not a tap: a tap on a toast
    /// already leaving is ignored, and the failure toast leaves on the live
    /// clock (4 s) — which a loaded runner let run out before the test got
    /// its turn, so Retry never sent (run 48907677791, the test at 325 s).
    /// When the toast may leave is DesignSystem's to test.
    @Test func aPartialFailureRetriesTheOnesItMissed() async throws {
        let sharing = Sharing(people: [Self.lena, Self.tom], failing: [Self.tom])
        let (feed, window) = makeFeed(targeting: sharing, routes: Routes())
        let sheet = try openSheet(feed)
        sheet.qaTap(Self.lena)
        sheet.qaTap(Self.tom)
        try send(sheet, note: "Look")
        try #require(await settle { feed.postActions.debugLastToast != nil }, "the send said nothing")
        let failure = try #require(feed.postActions.debugLastToast)
        #expect(failure.message == "Couldn't send to Tom")
        let retry = try #require(failure.toast.action, "the failure offers no Retry")
        #expect(retry.title == "Retry")

        retry.handler()
        try #require(await settle { sharing.sends.count == 2 }, "Retry sent nothing")
        #expect(sharing.sends.last?.targets == [Self.tom])
        #expect(sharing.sends.last?.note == "Look")
        #expect(await settle { feed.postActions.debugLastToast?.message == "Sent to Tom" })
        #expect(feed.postActions.debugLastToast?.message == "Sent to Tom")
        withExtendedLifetime(window) {}
    }

    /// Each person reached is one share (#3253): counted as it leaves, taken
    /// back for the ones it missed, counted again once a Retry reaches them.
    @Test func theShareCountFollowsWhoGotIt() async throws {
        let sharing = Sharing(people: [Self.lena, Self.tom], failing: [Self.tom])
        let (feed, window) = makeFeed(targeting: sharing, routes: Routes())
        let id = PostID("a"), store = feed.viewModel.entities
        store.mergeCounts([id: PostCounts(shares: 10)], tier: .recent, freshness: .fresh)
        let sheet = try openSheet(feed)
        sheet.qaTap(Self.lena)
        sheet.qaTap(Self.tom)
        try send(sheet, note: nil)
        #expect(store.post(id)?.shareCount == 12, "at once, before the server answers")
        try #require(await settle { feed.postActions.debugLastToast != nil }, "the send said nothing")
        #expect(store.post(id)?.shareCount == 11)
        let retry = try #require(feed.postActions.debugLastToast?.toast.action)
        retry.handler()
        try #require(await settle { feed.postActions.debugLastToast?.message == "Sent to Tom" })
        #expect(store.post(id)?.shareCount == 12)
        withExtendedLifetime(window) {}
    }

    /// Flag off: the profile sheet's people alone, no selection, and a tap
    /// opens the draft conversation with the link, as before.
    @Test func withoutMessagesSendATapOpensTheDraft() async throws {
        let routes = Routes()
        let (feed, window) = makeFeed(targeting: People(people: [Self.lena]), routes: routes)
        let sheet = try openSheet(feed)
        #expect(sheet.configuration.sendsSelection == nil)
        sheet.onSendToTarget?(Self.lena, sheet.card)
        await settle { !routes.routes.isEmpty }
        guard case .sendLink(_, let target, _)? = routes.routes.first else {
            Issue.record("no draft conversation: \(routes.routes)")
            return
        }
        #expect(target == Self.lena.id)
        withExtendedLifetime(window) {}
    }
}
