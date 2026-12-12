import AuthInterface
import CoreContracts
import CoreModels
import CoreNavigation
import CoreNetworking
import CoreNetworkingMocks
import Foundation
import Testing
@testable import Notifications

/// A followed post's comments (#2715, piece B): one row per post, "Lena Klein
/// and 2 others commented on Wes Bramley's post", whose tap opens Recent at
/// the first unseen comment. Nothing followed, nothing changes; replies to
/// the viewer's comments notify whatever the bell says.
struct NotificationsFollowedPostTests {
    private struct Session: AuthSessionProviding {
        func currentState() async -> AuthState { .authenticated(AccountID(MockAuthService.accountID)) }
        func stateUpdates() async -> AsyncStream<AuthState> {
            AsyncStream { $0.yield(.authenticated(AccountID(MockAuthService.accountID))); $0.finish() }
        }
        func logout() async {}
    }

    private struct World {
        let dataset: MockSocialDataset
        let notifications: MockNotificationService
        let comments: MockCommentService
        let repository: NotificationsRepository
    }

    private static let viewer = MockSocialDataset.viewerProfileID
    /// Someone else's text post with a conversation.
    private static let followed = "post-0002"

    private func world() -> World {
        let dataset = MockSocialDataset()
        let bff = MockBFF()
        MockSocialServices(dataset: dataset).register(on: bff)
        let notifications = MockNotificationService(dataset: dataset)
        notifications.register(on: bff)
        let comments = MockCommentService(dataset: dataset)
        notifications.followedPostComments = { postID, viewer in
            comments.newestComments(on: postID, excluding: viewer, people: 3)
        }
        let client = ConnectClientFactory.makeUnauthenticated(host: "https://mock.bff.local", httpClient: bff)
        let repository = NotificationsRepository(
            notificationClient: Notification_V1_NotificationServiceClient(client: client),
            profileClient: Profile_V1_ProfileServiceClient(client: client),
            postClient: Post_V1_PostServiceClient(client: client),
            authSession: Session()
        )
        return World(dataset: dataset, notifications: notifications, comments: comments, repository: repository)
    }

    /// Three people's new comments on a followed post make one row, the
    /// newest commenter first, "… and 2 others", naming the post's author.
    @Test func aFollowedPostsCommentsMakeOneRow() async throws {
        let world = world()
        world.notifications.setPostFollow(profileID: Self.viewer, postID: Self.followed, isOn: true)

        // The mock's seeds are relative to now, so the two reads below (the
        // row's and the newest comment's) differ by the wall-clock time
        // between them: seconds on a starved runner, not a fixed budget.
        let readStart = Date()
        let items = try await world.repository.loadNotifications(limit: 100)

        let rows = items.filter { $0.postSubjectID == PostID(Self.followed) }
        #expect(rows.count == 1, "one row per post: \(rows.map(\.id))")
        let row = try #require(rows.first)
        #expect(row.action == .comment)
        #expect(row.otherSenderCount == 2)
        #expect(!row.isRead)
        let newest = try #require(world.comments.newestComments(on: Self.followed, excluding: Self.viewer, people: 3).first)
        let readsApart = Date().timeIntervalSince(readStart)
        #expect(row.senderID == ProfileID(newest.authorID), "the newest commenter leads")
        #expect(row.sampleSenders.count == 2, "the second face is named")

        let authorID = try #require(world.dataset.post(for: Self.followed)?.authorProfileID)
        let author = try #require(world.dataset.authors.first { $0.profileID == authorID })
        #expect(row.subjectAuthor?.name == author.displayName)
        let model = NotificationDisplayModel(item: row)
        // The post's author can lead the row: "their post", not their name twice.
        let post = row.senderID.rawValue == authorID ? "their post" : "\(author.displayName)'s post"
        #expect(model.text == "\(row.senderName) and 2 others commented on \(post)")
        // At the newest comment's time, give or take the time between the
        // two reads (plus a second of rounding to the millisecond).
        let newestAt = Date(timeIntervalSince1970: TimeInterval(newest.createdAtMs) / 1000)
        let drift = abs(row.createdAt.timeIntervalSince(newestAt))
        #expect(drift <= readsApart + 1, "at the newest comment's time: \(drift) s apart, reads \(readsApart) s apart")
        #expect(try await world.repository.unreadCount() == items.filter { !$0.isRead }.count)
    }

    /// Nothing followed (the flag off: nothing is ever followed), or the
    /// bell turned back off: today's rows, exactly.
    @Test func nothingFollowedChangesNothing() async throws {
        let world = world()
        let before = try await world.repository.loadNotifications(limit: 100)
        #expect(!before.contains { $0.subjectAuthor != nil })

        world.notifications.setPostFollow(profileID: Self.viewer, postID: Self.followed, isOn: true)
        world.notifications.setPostFollow(profileID: Self.viewer, postID: Self.followed, isOn: false)
        let after = try await world.repository.loadNotifications(limit: 100)
        #expect(after.map(\.id) == before.map(\.id))
    }

    /// Replies to the viewer's comments keep notifying with the bell off,
    /// and the viewer's own posts keep "commented on your post".
    @Test func repliesNotifyWithTheBellOff() async throws {
        let world = world()
        let before = try await world.repository.loadNotifications(limit: 100)
        let replies = before.filter { $0.action == .reply }.map(\.id)
        try #require(!replies.isEmpty, "guard: the mock seeds replies")

        // Off on every post the replies sit under, and on one of the
        // viewer's own posts too.
        for postID in Set(before.compactMap(\.postSubjectID)) {
            world.notifications.setPostFollow(profileID: Self.viewer, postID: postID.rawValue, isOn: false)
        }
        let after = try await world.repository.loadNotifications(limit: 100)
        #expect(after.filter { $0.action == .reply }.map(\.id) == replies)
        let own = try #require(after.first { $0.action == .comment })
        #expect(NotificationDisplayModel(item: own).phrase == "commented on your post")
    }

    /// After a relaunch the mock reads back what the device keeps; a change
    /// made since wins.
    @Test func theDevicesChoicesSurviveARelaunch() async throws {
        let world = world()
        world.notifications.deviceFollows = { _ in [Self.followed: true] }
        let kept = try await world.repository.loadNotifications(limit: 100)
        #expect(kept.contains { $0.postSubjectID == PostID(Self.followed) && $0.subjectAuthor != nil })

        world.notifications.setPostFollow(profileID: Self.viewer, postID: Self.followed, isOn: false)
        let off = try await world.repository.loadNotifications(limit: 100)
        #expect(!off.contains { $0.subjectAuthor != nil })
    }

    /// The viewer's own post, followed by default, makes no second row: its
    /// comments already notify as today's "commented on your post".
    @Test func theViewersOwnPostMakesNoSecondRow() async throws {
        let world = world()
        let before = try await world.repository.loadNotifications(limit: 100)
        let own = try #require(before.compactMap(\.postSubjectID).first)
        world.notifications.setPostFollow(profileID: Self.viewer, postID: own.rawValue, isOn: true)
        let after = try await world.repository.loadNotifications(limit: 100)
        #expect(after.map(\.id) == before.map(\.id))
    }

    /// The author leading their own post's row reads "their post".
    @Test func theAuthorLeadingReadsTheirPost() {
        let item = NotificationItem(
            id: "n1", action: .comment, senderID: ProfileID("prof-9"), senderName: "Wes Bramley",
            otherSenderCount: 2, postSubjectID: PostID("p-1"),
            subjectAuthor: NotificationActor(id: ProfileID("prof-9"), name: "Wes Bramley", avatarURL: nil),
            isRead: false, createdAt: Date(timeIntervalSince1970: 0)
        )
        #expect(NotificationDisplayModel(item: item).text == "Wes Bramley and 2 others commented on their post")
    }

    /// A post that couldn't be read names the follow, not a stranger.
    @Test func anUnnamedAuthorReadsAsAPostYouFollow() {
        let item = NotificationItem(
            id: "n1", action: .comment, senderID: ProfileID("prof-1"), senderName: "Lena Klein",
            otherSenderCount: 0, postSubjectID: PostID("p-1"),
            subjectAuthor: NotificationActor(id: ProfileID("prof-9"), name: "", avatarURL: nil),
            isRead: false, createdAt: Date(timeIntervalSince1970: 0)
        )
        #expect(NotificationDisplayModel(item: item).text == "Lena Klein commented on a post you follow")
    }

    /// A stored followed row keeps its author through a cold start.
    @Test func aStoredFollowedRowKeepsItsAuthor() throws {
        let item = NotificationItem(
            id: "n1", action: .comment, senderID: ProfileID("prof-1"), senderName: "Lena Klein",
            otherSenderCount: 2, postSubjectID: PostID("p-1"),
            subjectPreview: NotificationSubjectPreview(thumbnailURL: nil, excerpt: "Third coffee.", authorID: ProfileID("prof-9")),
            subjectAuthor: NotificationActor(id: ProfileID("prof-9"), name: "Wes Bramley", avatarURL: nil),
            isRead: false, createdAt: Date(timeIntervalSince1970: 0)
        )
        let data = try JSONEncoder().encode(NotificationsLocalCache.Record(item))
        let back = try JSONDecoder().decode(NotificationsLocalCache.Record.self, from: data).item
        #expect(back == item)
    }

    // MARK: - The tap

    private struct Stub: NotificationsProviding {
        let items: [NotificationItem]
        func loadNotifications(limit: Int32, after pageToken: String?) async throws -> NotificationsPage {
            NotificationsPage(items: items, nextPageToken: nil)
        }
        func markAllRead() async throws {}
        func unreadCount() async throws -> Int { 0 }
    }

    private final class SpyRouter: Router {
        private(set) var routes: [AppRoute] = []
        func route(to route: AppRoute) { routes.append(route) }
    }

    /// A followed post's row opens its post on Recent at the first unseen
    /// comment, the one that brings its three commenters; the viewer's own
    /// post's row opens as today.
    @MainActor
    @Test func aFollowedRowOpensRecentAtTheFirstUnseenComment() async {
        let followed = NotificationItem(
            id: "followed", action: .comment, senderID: ProfileID("prof-1"), senderName: "Lena Klein",
            otherSenderCount: 2, postSubjectID: PostID("p-1"),
            subjectAuthor: NotificationActor(id: ProfileID("prof-9"), name: "Wes Bramley", avatarURL: nil),
            isRead: false, createdAt: Date(timeIntervalSince1970: 10)
        )
        let own = NotificationItem(
            id: "own", action: .comment, senderID: ProfileID("prof-2"), senderName: "Ava",
            otherSenderCount: 0, postSubjectID: PostID("p-mine"), isRead: false, createdAt: Date(timeIntervalSince1970: 5)
        )
        let viewModel = NotificationsViewModel(repository: Stub(items: [followed, own]), router: SpyRouter())
        var loaded = false
        viewModel.onPhaseChange = { phase in loaded = loaded || !(phase.content ?? []).isEmpty }
        viewModel.viewDidLoad()
        for _ in 0..<6_000 where !loaded {
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(loaded)
        #expect(viewModel.newCommenters(ofRow: "followed") == 3)
        #expect(viewModel.newCommenters(ofRow: "own") == nil)
    }
}
