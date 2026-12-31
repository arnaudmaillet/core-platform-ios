import Connect
import CoreContracts
import CoreModels
import CoreNetworking
import CoreNetworkingMocks
import EntityStore
import Foundation
import MediaCore
import MediaCoreFixtures
import Synchronization
import Testing
import TestSupport
import UIKit
@testable import Upload

/// "Edit post" (#3109): the caption changes, the media never does, and a
/// failure loses nothing.
@MainActor
struct EditPostTests {
    /// The posts service, answering one post and recording the updates.
    private final class Posts: Sendable {
        struct State {
            var post = Post_V1_PostView()
            var updates: [Post_V1_UpdatePostRequest] = []
            var refusal: ConnectError?
            var readFails = false
        }
        let state = Mutex(State())

        func client() -> Post_V1_PostServiceClient {
            let bff = MockBFF()
            bff.register(path: "/post.v1.PostService/GetPost") { [self] (_: Post_V1_GetPostRequest) in
                state.withLock { state -> Result<Post_V1_PostView, ConnectError> in
                    state.readFails ? .failure(ConnectError(code: .unavailable, message: "down")) : .success(state.post)
                }
            }
            bff.register(path: "/post.v1.PostService/UpdatePost") { [self] (request: Post_V1_UpdatePostRequest) in
                state.withLock { state -> Result<Post_V1_CommandResponse, ConnectError> in
                    state.updates.append(request)
                    if let refusal = state.refusal { return .failure(refusal) }
                    var response = Post_V1_CommandResponse()
                    response.success = true
                    return .success(response)
                }
            }
            return Post_V1_PostServiceClient(
                client: ConnectClientFactory.makeUnauthenticated(host: "https://mock.bff.local", httpClient: bff)
            )
        }
    }

    private static func attachment(_ index: Int, seconds: Float = 0) -> Post_V1_MediaAttachmentView {
        var view = Post_V1_MediaAttachmentView()
        view.cdnURL = "https://cdn/\(index).mp4"
        view.thumbnailURL = "https://cdn/\(index).jpg"
        view.mimeType = seconds > 0 ? "video/mp4" : "image/jpeg"
        view.width = 1080
        view.height = 1350
        view.durationSeconds = seconds
        view.assetID = "asset-\(index)"
        return view
    }

    private func served(_ caption: String, attachments: [Post_V1_MediaAttachmentView]) -> Posts {
        let posts = Posts()
        posts.state.withLock { state in
            state.post.postID = "p1"
            state.post.profileID = "me"
            state.post.caption = caption
            state.post.attachments = attachments
        }
        return posts
    }

    private func loaded(_ posts: Posts, entities: EntityStore = EntityStore()) async -> EditPostViewModel {
        let model = EditPostViewModel(
            id: PostID("p1"), editor: PostCaptionEditor(postClient: posts.client(), entities: entities)
        )
        model.start()
        await settle { model.authorID != nil || model.phase != .loading }
        return model
    }

    // MARK: - The request

    /// ⚠️ THE MEDIA GOES BACK UNTOUCHED: an update replaces it, so every
    /// attachment is sent as the server gave it — a clip's length and the asset
    /// it is tied to included.
    @Test func theMediaGoesBackFieldForField() async throws {
        let posts = served("old", attachments: [Self.attachment(1), Self.attachment(2, seconds: 12.5)])
        let model = await loaded(posts)
        model.type("  new  ")
        #expect(await model.save() == nil)

        let sent = try #require(posts.state.withLock { $0.updates.first })
        #expect(sent.postID == "p1")
        #expect(sent.profileID == "me")
        #expect(sent.caption == "new")
        #expect(sent.attachments.map(\.assetID) == ["asset-1", "asset-2"])
        #expect(sent.attachments.map(\.cdnURL) == ["https://cdn/1.mp4", "https://cdn/2.mp4"])
        #expect(sent.attachments.map(\.thumbnailURL) == ["https://cdn/1.jpg", "https://cdn/2.jpg"])
        #expect(sent.attachments.map(\.mimeType) == ["image/jpeg", "video/mp4"])
        #expect(sent.attachments.map(\.durationSeconds) == [0, 12.5])
        #expect(sent.attachments.allSatisfy { $0.width == 1080 && $0.height == 1350 })
    }

    // MARK: - The change, everywhere, and back

    @Test func aSavedCaptionIsTheStoresAtOnce() async {
        let entities = EntityStore()
        let model = await loaded(served("old", attachments: [Self.attachment(1)]), entities: entities)
        model.type("new")
        #expect(await model.save() == nil)
        #expect(entities.post(PostID("p1"))?.captionEdit == CaptionEdit(text: "new", holds: true))
    }

    /// Refused: every screen goes back, the sheet keeps the words and Save.
    @Test func aRefusedSaveGoesBackAndKeepsTheWords() async throws {
        let entities = EntityStore()
        let posts = served("old", attachments: [Self.attachment(1)])
        posts.state.withLock { $0.refusal = ConnectError(code: .unavailable, message: "down") }
        let model = await loaded(posts, entities: entities)
        model.type("new")

        let failure = await model.save()

        #expect(failure is ComposeError)
        #expect(entities.post(PostID("p1"))?.captionEdit == CaptionEdit(text: "old", holds: false))
        #expect(model.caption == "new")
        #expect(model.canSave, "nothing left to try again with")

        posts.state.withLock { $0.refusal = nil }
        #expect(await model.save() == nil)
        #expect(entities.post(PostID("p1"))?.captionEdit?.text == "new")
    }

    /// A mention its person doesn't take: said as on a new post, and trying
    /// the same words again is not offered.
    @Test func aRefusedMentionIsSaidWithNothingToRetry() async throws {
        let posts = served("old", attachments: [])
        posts.state.withLock { $0.refusal = ConnectError(code: .permissionDenied, message: "PST-1009: no") }
        let model = await loaded(posts)
        model.type("hi @someone")
        let failure = try #require(await model.save())
        let alert = EditPostViewController.failureAlert(failure) {}
        #expect(alert.message == ComposeError.mentionRefused.errorDescription)
        #expect(alert.actions.map(\.title) == ["OK"])

        let network = EditPostViewController.failureAlert(ComposeError.transport("down")) {}
        #expect(network.actions.map(\.title) == ["Cancel", "Try Again"])
    }

    // MARK: - When it can be saved

    @Test func saveWaitsForAChange() async {
        let model = await loaded(served("old", attachments: [Self.attachment(1)]))
        #expect(!model.canSave)
        model.type("old ")
        #expect(!model.canSave, "a trailing space is no change")
        #expect(!model.hasChanges)
        model.type("older")
        #expect(model.canSave)
    }

    @Test func aMediaPostMayLoseItsWordsATextPostMayNot() async {
        let media = await loaded(served("old", attachments: [Self.attachment(1)]))
        media.type("")
        #expect(media.canSave)

        let text = await loaded(served("old", attachments: []))
        text.type("  \n")
        #expect(!text.canSave)
        #expect(text.hasChanges, "closing would lose something: it asks")
        #expect(
            EditPostViewController.footer(for: text.face!, isEmpty: text.isEmpty, remaining: text.remaining)
                == "A text post can\u{2019}t be empty."
        )
    }

    /// The server counts Unicode scalars: a family emoji is seven of them.
    @Test func theLimitIsCountedAsTheServerCountsIt() async {
        let model = await loaded(served("old", attachments: [Self.attachment(1)]))
        model.type(String(repeating: "👨‍👩‍👧‍👦", count: 315))
        #expect(model.remaining == PostLimits.captionScalars - 315 * 7)
        #expect(!model.canSave)
        model.type(String(repeating: "a", count: PostLimits.captionScalars))
        #expect(model.canSave)
    }

    // MARK: - Mentions (#3134)

    private static let ann = MentionedPerson(handle: "ann", profileID: ProfileID("prof-9"))

    /// The people a post mentions stay mentioned when its words change, and
    /// every screen reads their handles.
    @Test func anEditKeepsWhomThePostMentions() async throws {
        let entities = EntityStore()
        let posts = served("With \(Self.ann.link)", attachments: [Self.attachment(1)])
        let model = await loaded(posts, entities: entities)
        let cell = NewPostCaptionCell(frame: CGRect(x: 0, y: 0, width: 320, height: 120))
        cell.configure(text: model.caption) { model.type($0) }
        let words = try #require(TypedInput("Caption", in: cell))
        #expect(words.text == "With @ann")
        #expect(cell.field.text == model.caption, "the link is what is sent")
        #expect(!model.hasChanges)

        words.type("Still with @ann")
        #expect(model.caption == "Still with \(Self.ann.link)")
        #expect(await model.save() == nil)
        #expect(posts.state.withLock { $0.updates.last?.caption } == "Still with \(Self.ann.link)")
        #expect(entities.post(PostID("p1"))?.captionEdit?.text == "Still with @ann")
    }

    /// A failed edit puts the handles back, not the links.
    @Test func aFailedEditPutsTheHandlesBack() async {
        let entities = EntityStore()
        let posts = served("With \(Self.ann.link)", attachments: [Self.attachment(1)])
        posts.state.withLock { $0.refusal = ConnectError(code: .unavailable, message: "down") }
        let model = await loaded(posts, entities: entities)
        model.type("Without anyone")
        #expect(await model.save() != nil)
        #expect(entities.post(PostID("p1"))?.captionEdit?.text == "With @ann")
    }

    /// The held copy reads a handle and names nobody: words typed over it
    /// before the server answers take the post's own people.
    @Test func wordsTypedOverTheHeldCopyKeepThePostsPeople() async {
        let entities = EntityStore()
        let author = AuthorSummary(id: ProfileID("me"), handle: "me", displayName: "Me", avatarURL: nil)
        entities.upsert([FeedEntry(
            post: Post(id: PostID("p1"), authorID: author.id, caption: "With @ann", attachments: [], publishedAt: Date()),
            author: author
        )])
        let posts = served("With \(Self.ann.link)", attachments: [])
        let model = EditPostViewModel(
            id: PostID("p1"), editor: PostCaptionEditor(postClient: posts.client(), entities: entities)
        )
        model.start()
        model.type("Still with @ann")
        #expect(await settle { model.authorID != nil })
        #expect(model.caption == "Still with \(Self.ann.link)")
    }

    /// The server counts the link, so the room left does too.
    @Test func theRoomLeftCountsTheLinks() async {
        let model = await loaded(served(Self.ann.link, attachments: [Self.attachment(1)]))
        #expect(model.remaining == PostLimits.captionScalars - Self.ann.link.count)
    }

    // MARK: - Opening

    /// Words typed over the held copy while the server answers are kept.
    @Test func theServersAnswerNeverReplacesWhatWasTyped() async {
        let entities = EntityStore()
        let author = AuthorSummary(id: ProfileID("me"), handle: "me", displayName: "Me", avatarURL: nil)
        entities.upsert([FeedEntry(
            post: Post(id: PostID("p1"), authorID: author.id, caption: "held", attachments: [], publishedAt: Date()),
            author: author
        )])
        let editor = PostCaptionEditor(postClient: served("old", attachments: []).client(), entities: entities)
        let model = EditPostViewModel(id: PostID("p1"), editor: editor)
        model.start()
        #expect(model.phase == .editing, "the held words wait for no one")
        #expect(model.caption == "held")
        model.type("typed")
        #expect(await settle { model.authorID != nil })
        #expect(model.caption == "typed")
        #expect(model.face?.caption == "old")
    }

    @Test func aPostThatWontLoadSaysSoAndTriesAgain() async {
        let posts = served("old", attachments: [])
        posts.state.withLock { $0.readFails = true }
        let model = await loaded(posts)
        #expect(model.phase == .failed(message: "Couldn't load this post."))
        #expect(!model.canSave)
    }

    // MARK: - The sheet

    @Test func theSheetsFieldIsTheNewPostsAndItsBarFollows() async throws {
        let editor = PostCaptionEditor(
            postClient: served("old", attachments: [Self.attachment(1)]).client(), entities: EntityStore()
        )
        let navigation = EditPostAssembly(
            editor: editor, imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()), onSaved: { _ in }
        ).makeEditor(for: PostID("p1"))
        let sheet = try #require((navigation as? UINavigationController)?.viewControllers.first as? EditPostViewController)
        sheet.focusesOnOpening = false
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 375, height: 667))
        window.rootViewController = navigation
        window.isHidden = false
        window.layoutIfNeeded()
        let save = try #require(sheet.navigationItem.rightBarButtonItem)
        #expect(!save.isEnabled)
        #expect(!sheet.isModalInPresentation)

        await settle {
            window.layoutIfNeeded()
            return Self.find(NewPostCaptionCell.self, in: sheet.view) != nil
        }
        let cell = try #require(Self.find(NewPostCaptionCell.self, in: sheet.view))
        #expect(cell.field.text == "old")
        try #require(TypedInput("Caption", in: cell)).type("new words")
        #expect(save.isEnabled)
        #expect(sheet.isModalInPresentation, "a pull would lose the words unasked")
        #expect(sheet.navigationItem.rightBarButtonItem === save, "the bar's item was rebuilt while typing")
    }

    private static func find<T: UIView>(_ type: T.Type, in view: UIView) -> T? {
        if let match = view as? T { return match }
        return view.subviews.lazy.compactMap { find(type, in: $0) }.first
    }
}
