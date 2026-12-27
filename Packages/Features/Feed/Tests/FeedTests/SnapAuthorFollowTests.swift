import CoreModels
import CoreStorage
import DesignSystem
import MediaCore
import MediaCoreFixtures
import MediaUI
import Testing
import UIKit
@testable import Feed
@testable import PostSurfaces

/// THE RELATION IS THE LINE UNDER THE AUTHOR'S NAME (#3035): "👥 Friends",
/// "Follows you" or "@handle", on a media page's author line bound by the
/// screen (`SnapFeedViewController.bindAuthorLine`). Every change of line is
/// drawn IN PLACE, its cross-fade and nothing else (#925).
///
/// The graph is GATED (`SnapAuthorFollowStoreTests`' shape): every lookup and
/// follow waits until the test answers it, and every wait is a bounded run of
/// yields on the main actor — never the clock.
@MainActor
struct SnapAuthorFollowTests {
    /// Lets the store's tasks, the graph's gates and the main-queue delivery
    /// of graph events move — bounded, and never on the clock. Everything
    /// involved runs on the main actor, so a yield always lets it through.
    private static func settle(until condition: () -> Bool) async {
        for _ in 0..<10_000 where !condition() {
            await Task.yield()
        }
    }

    private static func feed(
        graph: GatedFollowGraph? = GatedFollowGraph(), readable: Bool = true,
        events: FollowGraphEvents? = nil
    ) -> SnapFeedViewController {
        let feed = SnapFeedViewController(
            viewModel: FeedViewModel(repository: FollowFeedProvider(), unavailablePosts: UnavailablePosts(viewerEvents: ViewerEvents())),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            socialGraph: graph,
            followRelations: readable ? graph : nil,
            followEvents: events,
            bookmarks: PostBookmarkStore(scope: StorageScope()),
            savedSounds: SavedSoundStore(scope: StorageScope()),
            viewer: { nil }
        )
        let nav = UINavigationController(rootViewController: UIViewController())
        nav.pushViewController(feed, animated: false)
        feed.loadViewIfNeeded()
        return feed
    }

    private static func model(id: String = "p1", authorID: String) -> FeedItemDisplayModel {
        FeedItemDisplayModel(
            id: PostID(id), authorID: ProfileID(authorID),
            authorName: "Name \(authorID)", metaText: "@\(authorID) · 2h", avatarURL: nil,
            caption: "c", mediaURL: URL(string: "mock://media/1"),
            mediaKind: .image, thumbnailURL: nil, audioText: nil, authorHandle: authorID
        )
    }

    /// A media page's chrome, its author line bound by the screen itself.
    private static func page(
        _ feed: SnapFeedViewController, authorID: String
    ) -> (chrome: SnapChromeView, line: SnapAuthorLineView) {
        let chrome = SnapChromeView(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        chrome.actionColumn.standColumn(forMedia: true)
        let model = model(authorID: authorID)
        chrome.configure(with: model)
        feed.bindAuthorLine(of: chrome, to: model)
        return (chrome, chrome.actionColumn.authorLine)
    }

    private static func shownLines(_ line: SnapAuthorLineView) -> [String?] {
        [line.nameLabel.name, line.contextLine.drawnText]
    }

    /// An unknown relation says the handle (#3041); the name wears no mark.
    @Test func anAuthorWhoseRelationIsUnknownShowsTheHandle() {
        let feed = Self.feed()
        let (_, line) = Self.page(feed, authorID: "prof-1")

        #expect(line.contextLine.line == .handle)
        #expect(Self.shownLines(line) == ["Name prof-1", "@prof-1"])
        #expect(!line.nameLabel.debugShowsGlyph)
    }

    /// Each relation draws its line (#3041, #3035's rule); the name wears no
    /// mark.
    @Test(arguments: [
        (FollowRelation.notFollowing, AuthorContextLine.handle, "@prof-2"),
        (.followedBy, .followsYou, "Follows you"),
        (.following, .handle, "@prof-2"),
        (.mutual, .friends, "Friends"),
        (.viewer, .handle, "@prof-2"),
        (.blocked, .handle, "@prof-2"),
        (.requested, .requested, "Requested"),
    ])
    func eachRelationDrawsItsOwnLine(
        _ relation: FollowRelation, _ expected: AuthorContextLine, _ words: String
    ) {
        let feed = Self.feed()
        feed.followStore.setRelation(relation, for: ProfileID("prof-2"))
        let (_, line) = Self.page(feed, authorID: "prof-2")

        #expect(line.contextLine.line == expected)
        #expect(Self.shownLines(line) == ["Name prof-2", words])
        #expect(!line.nameLabel.debugShowsGlyph, "the name wears a mark")
    }

    /// A friend's line carries the owner's two people before "Friends"
    /// (#3041), the line's own glyph, not a mark after the name.
    @Test func aFriendsLineCarriesTheOwnersGlyph() {
        let feed = Self.feed()
        feed.followStore.setRelation(.mutual, for: ProfileID("prof-2"))
        let (_, line) = Self.page(feed, authorID: "prof-2")
        #expect(line.contextLine.debugShowsGlyph, "a friend's line lost its two people")
        #expect(!line.nameLabel.debugShowsGlyph)
    }

    /// A page asks for its author's unknown relation, once, and the answer
    /// re-draws its line.
    @Test func theGraphsAnswerDrawsTheMarkInPlace() async {
        let graph = GatedFollowGraph()
        let feed = Self.feed(graph: graph)
        let (chrome, line) = Self.page(feed, authorID: "prof-2")

        await Self.settle { graph.pendingLookups == 1 }
        #expect(graph.lookups == [ProfileID("prof-2")])
        graph.answerLookup(.mutual)
        await Self.settle { line.contextLine.line == .friends }

        #expect(line.contextLine.line == .friends)
        #expect(chrome.actionColumn.authorLine === line)
    }

    /// A page reused for another author re-evaluates: the mark belongs to the
    /// author, not to the line.
    @Test func pagingToAnotherAuthorReEvaluatesTheMark() {
        let feed = Self.feed()
        feed.followStore.setRelation(.notFollowing, for: ProfileID("prof-2"))
        feed.followStore.setRelation(.mutual, for: ProfileID("prof-1"))

        let (chrome, line) = Self.page(feed, authorID: "prof-2")
        #expect(line.contextLine.line == .handle)
        feed.bindAuthorLine(of: chrome, to: Self.model(id: "p2", authorID: "prof-1"))
        #expect(line.contextLine.line == .friends)
        feed.bindAuthorLine(of: chrome, to: Self.model(id: "p3", authorID: "prof-2"))
        #expect(line.contextLine.line == .handle)
    }

    /// ⚠️ THE LINE IS ITS OWN CROSS-FADE (#925, #2419, #3041): a follower
    /// turning into a friend on screen fades "Follows you" into "👥 Friends";
    /// and the reverse fades back.
    @Test func aLineChangingOnScreenCrossFades() async {
        let graph = GatedFollowGraph()
        let feed = Self.feed(graph: graph)
        feed.followStore.setRelation(.followedBy, for: ProfileID("prof-2"))
        let (chrome, line) = Self.page(feed, authorID: "prof-2")
        let window = UIWindow(frame: chrome.bounds)
        window.isHidden = false
        defer { window.isHidden = true }
        window.addSubview(chrome)
        chrome.layoutIfNeeded()
        #expect(line.contextLine.window != nil, "the line is not on screen: nothing to prove")
        #expect(line.contextLine.line == .followsYou)
        // Time held for the layers: on a starved runner the fade was over
        // before the test looked (#3172).
        window.layer.speed = 0

        feed.followStore.resolve(for: ProfileID("prof-2"), refresh: true)
        await Self.settle { graph.pendingLookups == 1 }
        graph.answerLookup(.mutual)
        await Self.settle { line.contextLine.line == .friends }
        #expect(line.contextLine.line == .friends, "the line did not change")
        #expect(line.contextLine.debugIsCrossFading, "the friendship cut in")

        feed.followStore.setRelation(.followedBy, for: ProfileID("prof-2"))
        #expect(line.contextLine.line == .followsYou)
        #expect(line.contextLine.debugIsCrossFading, "the line left without its fade")
    }

    /// PASSIVE (#2419): in the app's person pill the line takes no touch and no Follow is offered to
    /// VoiceOver; the pill is ONE element (#1277) saying the name, then
    /// "friend", "follows you" or the handle (#3041,
    /// `AuthorContextLine.spoken`).
    @Test(arguments: [
        (AuthorContextLine.handle, "Ava Moreau, @ava"),
        (.friends, "Ava Moreau, friend"),
        (.followsYou, "Ava Moreau, follows you"),
    ])
    func theLineIsPassive(_ line: AuthorContextLine, _ words: String) throws {
        let host = SnapAuthorIdentityView()
        host.setPerson(id: ProfileID("prof-2"), name: "Ava Moreau", meta: "@ava", avatarURL: nil,
                       pipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()), animated: true)
        host.setContextLine(line)
        let pill = try #require(Self.personPill(in: host))

        #expect(host.debugContextLine.subviews.allSatisfy { !$0.isAccessibilityElement })
        #expect(pill.isAccessibilityElement)
        #expect(pill.accessibilityLabel == words)
        #expect(pill.accessibilityCustomActions?.isEmpty ?? true, "the line offers an action")
    }

    private static func personPill(in view: UIView) -> PersonPill? {
        for sub in view.subviews {
            if let pill = sub as? PersonPill { return pill }
            if let found = personPill(in: sub) { return found }
        }
        return nil
    }

    /// A follow back accepted ELSEWHERE — on the author's own profile —
    /// says "Friends", and an unfollow elsewhere "Follows you" again: the
    /// page and the profile's button never disagree.
    @Test func aFollowOrUnfollowMadeElsewhereReachesThePage() async {
        let events = FollowGraphEvents()
        let feed = Self.feed(events: events)
        feed.followStore.setRelation(.followedBy, for: ProfileID("prof-2"))
        let (_, line) = Self.page(feed, authorID: "prof-2")
        #expect(line.contextLine.line == .followsYou)

        events.publish(FollowChange(profileID: ProfileID("prof-2"), isFollowing: true))
        await Self.settle { line.contextLine.line == .friends }
        #expect(line.contextLine.line == .friends)

        events.publish(FollowChange(profileID: ProfileID("prof-2"), isFollowing: false))
        await Self.settle { line.contextLine.line == .followsYou }
        #expect(line.contextLine.line == .followsYou)
    }

    /// A friend unfollowed elsewhere still follows the viewer: "Follows
    /// you", and following again from anywhere makes a friend again.
    @Test func aFriendUnfollowedElsewhereStillFollowsTheViewer() async {
        let events = FollowGraphEvents()
        let feed = Self.feed(events: events)
        feed.followStore.setRelation(.mutual, for: ProfileID("prof-2"))
        let (_, line) = Self.page(feed, authorID: "prof-2")
        #expect(line.contextLine.line == .friends)

        events.publish(FollowChange(profileID: ProfileID("prof-2"), isFollowing: false))
        await Self.settle { line.contextLine.line == .followsYou }
        #expect(line.contextLine.line == .followsYou)
        #expect(feed.followStore.relation(for: ProfileID("prof-2")) == .followedBy)

        events.publish(FollowChange(profileID: ProfileID("prof-2"), isFollowing: true))
        await Self.settle { line.contextLine.line == .friends }
        #expect(line.contextLine.line == .friends)
    }

    /// An unfollow does not make the viewer themself, or someone they block,
    /// followable.
    @Test func anUnfollowElsewhereLeavesTheViewerAndTheBlockedAlone() async {
        let events = FollowGraphEvents()
        let feed = Self.feed(events: events)
        feed.followStore.setRelation(.viewer, for: ProfileID("me"))
        feed.followStore.setRelation(.blocked, for: ProfileID("prof-3"))

        events.publish(FollowChange(profileID: ProfileID("me"), isFollowing: false))
        events.publish(FollowChange(profileID: ProfileID("prof-3"), isFollowing: false))
        // Delivery keeps publication order: once a later change has landed,
        // both of these have been heard — no clock to outwait.
        events.publish(FollowChange(profileID: ProfileID("prof-4"), isFollowing: true))
        await Self.settle { feed.followStore.relation(for: ProfileID("prof-4")) != nil }
        #expect(feed.followStore.relation(for: ProfileID("prof-4")) == .following, "the events were never heard")

        #expect(feed.followStore.relation(for: ProfileID("me")) == .viewer)
        #expect(feed.followStore.relation(for: ProfileID("prof-3")) == .blocked)
    }

    /// Nothing to follow THROUGH, no relation drawn: the handle.
    @Test func withoutAFollowSeamTheLineIsTheHandle() {
        let feed = Self.feed(graph: nil)
        feed.followStore.setRelation(.mutual, for: ProfileID("prof-2"))
        let (_, line) = Self.page(feed, authorID: "prof-2")

        #expect(line.contextLine.line == .handle)
    }
}

/// The attribution's identity: what it draws, never which post it came from.
@MainActor
struct SnapAttributionItemTests {
    private static func model(id: String, author: String) -> FeedItemDisplayModel {
        FeedItemDisplayModel(
            id: PostID(id), authorID: ProfileID(author),
            authorName: author, metaText: "@\(author) · 2h", avatarURL: nil,
            caption: "c", mediaURL: URL(string: "mock://media/1"),
            mediaKind: .video, thumbnailURL: nil, audioText: nil
        )
    }

    /// The key is what is DRAWN: the name, the line, whether it opens, the cover.
    @Test func theContentKeyFollowsWhatIsDrawn() {
        let ada = Self.model(id: "p1", author: "Ada")
        let key = SnapMediaAttributionView.contentKey(for: ada, sound: .sound("A"), cover: .note)

        #expect(key == SnapMediaAttributionView.contentKey(
            for: Self.model(id: "p9", author: "Ada"), sound: .sound("A"), cover: .note))
        #expect(key != SnapMediaAttributionView.contentKey(
            for: Self.model(id: "p1", author: "Grace"), sound: .sound("A"), cover: .note))
        #expect(key != SnapMediaAttributionView.contentKey(for: ada, sound: .sound("B"), cover: .note))
        #expect(key != SnapMediaAttributionView.contentKey(for: ada, sound: .none, cover: .note))
        #expect(key != SnapMediaAttributionView.contentKey(
            for: ada, sound: .sound("A"), cover: .artwork(URL(string: "mock://art/1")!)))
    }
}

/// A follow graph whose every lookup and follow waits for the test's answer,
/// recording what it is asked.
///
/// On the main actor, like the screen, its store and the tests: a gate is
/// reached and answered on one serial executor, so a few yields always let it
/// move — nothing waits on the shared cooperative pool.
@MainActor
private final class GatedFollowGraph: SocialGraphReading, SocialGraphWriting {
    private var lookupGates: [CheckedContinuation<FollowRelation, any Error>] = []
    private var followGates: [CheckedContinuation<Void, any Error>] = []
    private(set) var lookups: [ProfileID] = []
    private(set) var follows: [ProfileID] = []
    /// What an accepted follow did: `.requested` is a private account (#968).
    var outcome: FollowOutcome = .following

    var pendingLookups: Int { lookupGates.count }
    var pendingFollows: Int { followGates.count }

    func followRelation(to profileID: ProfileID) async throws -> FollowRelation {
        lookups.append(profileID)
        return try await withCheckedThrowingContinuation { lookupGates.append($0) }
    }

    func setFollowing(_ following: Bool, for profileID: ProfileID) async throws {
        follows.append(profileID)
        try await withCheckedThrowingContinuation { (gate: CheckedContinuation<Void, any Error>) in
            followGates.append(gate)
        }
    }

    func follow(_ profileID: ProfileID) async throws -> FollowOutcome {
        try await setFollowing(true, for: profileID)
        return outcome
    }

    func answerLookup(_ relation: FollowRelation) {
        lookupGates.removeFirst().resume(returning: relation)
    }

    func answerFollow(accepting: Bool) {
        let gate = followGates.removeFirst()
        if accepting {
            gate.resume()
        } else {
            gate.resume(throwing: URLError(.badServerResponse))
        }
    }
}

/// No pages, ever: the tests drive the bars directly.
private final class FollowFeedProvider: FeedProviding, @unchecked Sendable {
    func cachedFirstPage() async -> [FeedEntry]? { nil }
    func loadFirstPage() async throws -> FeedPage {
        FeedPage(entries: [], nextPageToken: nil, isCold: false)
    }
    func loadPage(afterToken token: String) async throws -> FeedPage {
        FeedPage(entries: [], nextPageToken: nil, isCold: false)
    }
    func loadPost(_ id: PostID) async throws -> FeedEntry {
        throw URLError(.fileDoesNotExist)
    }
}
