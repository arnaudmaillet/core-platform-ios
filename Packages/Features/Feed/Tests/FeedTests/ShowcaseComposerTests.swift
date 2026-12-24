import CoreModels
import CoreStorage
import FeedInterface
import MapsInterface
import MediaCore
import MediaCoreFixtures
import PostGrid
import PostSurfaces
import Testing
import UIKit
@testable import Feed
@testable import ThreadKit

/// A channel's "Share as a Post" opens the Text Post screen with its card
/// attached (#2216, part 3): the full card above the composer, removable —
/// the words then publish as a plain text post — and a place on the map that
/// goes with the card.
@MainActor
struct ShowcaseComposerTests {
    private final class HeldFeed: FeedProviding, @unchecked Sendable {
        private let lock = NSLock()
        private var held: [PostID: FeedEntry] = [:]

        func cachedFirstPage() async -> [FeedEntry]? { nil }
        func loadFirstPage() async throws -> FeedPage { FeedPage(entries: [], nextPageToken: nil, isCold: false) }
        func loadPage(afterToken token: String) async throws -> FeedPage {
            FeedPage(entries: [], nextPageToken: nil, isCold: false)
        }
        func loadPost(_ id: PostID) async throws -> FeedEntry {
            try lock.withLock {
                guard let entry = held[id] else { throw FeedError.transport(message: "unknown \(id)") }
                return entry
            }
        }
        nonisolated func peekPost(_ id: PostID) -> FeedEntry? { lock.withLock { held[id] } }
        func remember(_ entry: FeedEntry) async { lock.withLock { held[entry.post.id] = entry } }
    }

    private final class Viewer: CommentsProviding, @unchecked Sendable {
        let viewer = ViewerIdentity(name: "Demo Viewer", avatarURL: nil, profileID: ProfileID("prof-me"), handle: "you")
        nonisolated func cachedTopComments(for postID: PostID) -> [CommentEntry]? { [] }
        nonisolated func seedTopComments(_ entries: [CommentEntry], for postID: PostID) {}
        nonisolated func cachedViewerIdentity() -> ViewerIdentity? { viewer }
        func viewerIdentity() async -> ViewerIdentity? { viewer }
        func loadComments(for postID: PostID) async throws -> [CommentEntry] { [] }
        func addComment(_ body: String, to postID: PostID, parentID: String?, commentID: String) async throws -> CommentEntry {
            CommentEntry(id: "c", authorID: ProfileID("prof-me"), authorName: "Demo Viewer", authorHandle: "you", body: body, createdAt: Date())
        }
    }

    /// Records which publish the screen asked for.
    private final class Publisher: TextPostPublishing, @unchecked Sendable {
        enum Call: Equatable {
            case plain(String, PostPlaceChoice)
            case showcase(String, PostEmbed, PostPlaceChoice)
        }
        private let lock = NSLock()
        private var recorded: [Call] = []
        var calls: [Call] { lock.withLock { recorded } }

        private func entry(_ text: String, embed: PostEmbed?, author: AuthorSummary?) -> FeedEntry {
            let by = author ?? AuthorSummary(id: ProfileID("prof-me"), handle: "you", displayName: "You", avatarURL: nil)
            return FeedEntry(
                post: Post(id: PostID("post-new"), authorID: by.id, caption: text, attachments: [], publishedAt: Date(), embed: embed),
                author: by
            )
        }

        func publishTextPost(_ text: String, as author: AuthorSummary?) async throws -> FeedEntry {
            throw TextPostVoiceUnsupported()
        }

        func publishTextPost(
            _ text: String, voice: TextPostVoice?, place: PostPlaceChoice, as author: AuthorSummary?
        ) async throws -> FeedEntry {
            lock.withLock { recorded.append(.plain(text, place)) }
            return entry(text, embed: nil, author: author)
        }

        func publishTextPost(
            _ text: String, embed: PostEmbed, place: PostPlaceChoice, as author: AuthorSummary?
        ) async throws -> FeedEntry {
            lock.withLock { recorded.append(.showcase(text, embed, place)) }
            return entry(text, embed: embed, author: author)
        }
    }

    private struct Page {
        let window: UIWindow
        let navigation: UINavigationController
        let composer: TextPostComposerViewController
        let panel: PostDetailViewController
        let publisher: Publisher
        let place: Place
    }

    /// The map's row, stood in for.
    private final class Place: PostPlaceChoosing, PostPlaceChooserBuilding {
        var choice = PostPlaceChoice()
        var onChange: ((PostPlaceChoice) -> Void)?
        var devicePlace: PostPlace?
        let row = UIView()

        func makeRow(over host: UIViewController) -> UIView {
            row.heightAnchor.constraint(equalToConstant: 44).isActive = true
            return row
        }
        func restore(_ choice: PostPlaceChoice?) { self.choice = choice ?? PostPlaceChoice() }
        func postDidChange() {}
        func choiceToPublish() -> PostPlaceChoice { choice }
        func makeChooser(
            for subject: PostPlaceSubject, startingAt choice: PostPlaceChoice?
        ) -> any PostPlaceChoosing { self }
    }

    private let embed = PostEmbed.channel(ChannelEmbed(
        conversationID: ConversationID("ch-daily"), name: "Daily light", description: "Tonight's light.",
        subscriberCount: 820, viewerState: .member
    ))
    private let bercy = PostPlace(name: "Skatepark de Bercy", latitude: 48.8349, longitude: 2.3814)

    private func openPage(attaching embed: PostEmbed?, showsEmbeds: Bool = true) throws -> Page {
        let publisher = Publisher()
        let place = Place()
        let draftsFile = "showcase-drafts-test-\(UUID().uuidString)"
        let pile = PostBookmarkStore(
            defaults: UserDefaults(suiteName: "showcase.bookmarks.tests.\(UUID().uuidString)")!,
            scope: StorageScope(owner: .member(account: "acc-1", profile: "prof-1"))
        )
        let screen = FeedFeatureBuilder(dependencies: .testing(
            repository: HeldFeed(),
            commentsProvider: Viewer(),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            postDrafts: PostDraftStore(name: draftsFile,
            scope: StorageScope()),
            postPlaceChoosers: { place },
            bookmarks: PostBookmarkStore(scope: StorageScope()),
            viewHistory: PostViewHistoryStore(scope: StorageScope()),
            unavailablePosts: UnavailablePosts(viewerEvents: ViewerEvents()),
            savedSounds: SavedSoundStore(scope: StorageScope()),
            viewerProfile: { nil }
        )).makeTextPostScreen(publisher: publisher, bookmarks: pile, attaching: embed, showsEmbeds: showsEmbeds)
        let navigation = try #require(screen as? UINavigationController)
        let composer = try #require(navigation.viewControllers.first as? TextPostComposerViewController)
        let window = UIWindow(frame: CGRect(origin: .zero, size: CGSize(width: 390, height: 844)))
        window.traitOverrides.preferredContentSizeCategory = .large
        window.rootViewController = navigation
        window.isHidden = false
        window.layoutIfNeeded()
        let panel = try #require(composer.children.first as? PostDetailViewController)
        return Page(window: window, navigation: navigation, composer: composer, panel: panel, publisher: publisher, place: place)
    }

    private func settle(until condition: () -> Bool) async throws {
        var attempts = 0
        while !condition(), attempts < 300 {
            attempts += 1
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test func theComposerOpensWithTheFullCard() throws {
        let page = try openPage(attaching: embed)
        let attachment = try #require(page.composer.showcaseAttachment, "no card attached")
        #expect(attachment.card.embed == embed)
        #expect(attachment.card.size == .full)
        #expect(attachment.card.debugNameText == "Daily light")
        #expect(!attachment.card.isUserInteractionEnabled, "the card's Open would leave the sheet")
        #expect(attachment.isDescendant(of: page.composer.view))
        #expect(page.composer.debugDraftShowcase == DraftShowcase(embed: embed))
        // Its place is the page's row, under the card (#3102).
        page.composer.view.layoutIfNeeded()
        let row = page.place.row.convert(page.place.row.bounds, to: page.composer.view)
        #expect(page.place.row.isDescendant(of: page.composer.view))
        #expect(attachment.frame.maxY <= row.minY, "the card covers the row")
    }

    @Test func publishingSendsTheEmbedAndThePlace() async throws {
        let page = try openPage(attaching: embed)
        page.place.choice = PostPlaceChoice(place: bercy, level: .city)
        page.panel.debugSend("The channel for tonight's light")
        try await settle { page.composer.debugIsPublished }
        let place = PostPlaceChoice(place: bercy, level: .city)
        #expect(page.publisher.calls == [.showcase("The channel for tonight's light", embed, place)])
        // The card is the post's now, drawn on its page: the attachment goes,
        // and so does the row.
        #expect(page.composer.showcaseAttachment == nil)
        #expect(page.composer.placeRow == nil && page.place.row.window == nil)
    }

    /// Words alone are placed as a showcase is, by the same row (#3102).
    @Test func aTextPostIsPlacedByTheSameRow() async throws {
        let page = try openPage(attaching: nil)
        #expect(page.place.row.isDescendant(of: page.composer.view))
        page.place.choice = PostPlaceChoice(place: bercy, level: .precise)
        page.panel.debugSend("Words")
        try await settle { page.composer.debugIsPublished }
        #expect(page.publisher.calls == [.plain("Words", PostPlaceChoice(place: bercy, level: .precise))])
    }

    /// The composer is drawn and touched above the row, so what rides over its
    /// field — the people to mention — is never under it (#3134). Where the
    /// composer has nothing, the row answers.
    @Test func theRowStandsUnderTheComposer() throws {
        let page = try openPage(attaching: nil)
        defer { page.window.isHidden = true }
        let bar = page.panel.composeBar
        let row = try #require(page.composer.placeRow)
        page.window.layoutIfNeeded()
        func touched(_ point: CGPoint) -> UIView? { page.window.hitTest(point, with: nil) }
        func middle(_ view: UIView) -> CGPoint {
            view.convert(CGPoint(x: view.bounds.midX, y: view.bounds.midY), to: page.window)
        }
        #expect(touched(middle(row))?.isDescendant(of: row) == true, "the row can't be tapped")

        let field = middle(bar.textView)
        row.transform = CGAffineTransform(translationX: 0, y: field.y - middle(row).y)
        #expect(row.bounds.contains(row.convert(field, from: page.window)), "the row is not over the field")
        #expect(touched(field)?.isDescendant(of: bar) == true, "the row covers the composer")
    }

    /// A text draft keeps its place and level (#3100), and opens on them.
    @Test func aDraftKeepsItsPlace() throws {
        let page = try openPage(attaching: nil)
        let choice = PostPlaceChoice(place: bercy, level: .city)
        page.place.choice = choice
        let store = PostDraftStore(name: "place-draft-\(UUID().uuidString)", scope: StorageScope())
        let saved = try #require(store.save("Kept", place: choice))
        page.place.choice = PostPlaceChoice()
        page.composer.open(saved)
        #expect(page.place.choice == choice)
        // One kept without a place takes none from the draft before it.
        let older = try #require(store.save("Older"))
        page.composer.open(older)
        #expect(page.place.choice == PostPlaceChoice(), "another draft's place was carried over")
    }

    @Test func removingTheCardPublishesAPlainTextPost() async throws {
        let page = try openPage(attaching: embed)
        page.composer.showcaseAttachment?.debugRemove()
        #expect(page.composer.showcaseAttachment == nil)
        #expect(page.composer.debugDraftShowcase == nil)
        #expect(page.composer.placeRow != nil, "the row went with the card")
        page.panel.debugSend("Just words")
        try await settle { page.composer.debugIsPublished }
        #expect(page.publisher.calls == [.plain("Just words", PostPlaceChoice())])
    }

    /// `-channels` off: the screen opens plain, as the "+" menu's.
    @Test func withTheFlagOffNoCardIsAttached() async throws {
        let page = try openPage(attaching: embed, showsEmbeds: false)
        #expect(page.composer.showcaseAttachment == nil)
        #expect(page.composer.debugDraftShowcase == nil)
        page.panel.debugSend("Words")
        try await settle { page.composer.debugIsPublished }
        #expect(page.publisher.calls == [.plain("Words", PostPlaceChoice())])
    }

    /// The "+" menu's Text Post attaches nothing, flag on or off.
    @Test func thePlainScreenAttachesNothing() throws {
        let page = try openPage(attaching: nil)
        #expect(page.composer.showcaseAttachment == nil)
        #expect(page.navigation.sheetPresentationController?.selectedDetentIdentifier != .large)
    }

    @Test func aShowcaseOpensFullHeight() throws {
        let page = try openPage(attaching: embed)
        #expect(page.navigation.sheetPresentationController?.selectedDetentIdentifier == .large)
    }

    /// A draft with no showcase publisher ignores a showcase set on it.
    @Test func aDraftWithoutShowcasesPublishesPlainText() {
        let draft = PostDetailDraft { text, _, _ in
            FeedEntry(
                post: Post(id: PostID("p"), authorID: ProfileID("a"), caption: text, attachments: [], publishedAt: Date()),
                author: AuthorSummary(id: ProfileID("a"), handle: "a", displayName: "A", avatarURL: nil)
            )
        }
        #expect(draft.publishShowcase == nil)
    }
}
