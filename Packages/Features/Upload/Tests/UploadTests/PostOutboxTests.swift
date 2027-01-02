import CoreModels
import CoreStorage
import Foundation
import MediaPlayback
import Testing
import TestSupport
import UIKit
import UploadInterface
@testable import Upload

/// A post published behind the app (#3107): the flow closes at once, the stored
/// copy goes out, a failure can be sent again, and nothing goes out twice or
/// under another name.
@MainActor
struct PostOutboxTests {
    // MARK: - Stand-ins

    private final class Library: MediaLibraryRecalling {
        var items: [MediaLibraryItem] = ["a", "b", "c"].map { MediaLibraryItem(id: $0, kind: .photo) }
        var access: MediaLibraryAccess { .granted }

        func requestAccess() async -> MediaLibraryAccess { access }
        func presentLimitedPicker(from host: UIViewController) {}
        func albums() async -> [MediaLibraryAlbum] { [] }
        func items(in album: MediaLibraryAlbum.ID) async -> [MediaLibraryItem] { items }
        func recall(_ ids: [MediaLibraryItem.ID]) async -> [MediaLibraryItem] { items.filter { ids.contains($0.id) } }
        func thumbnail(for item: MediaLibraryItem.ID, size: CGSize) async -> UIImage? {
            let square = CGRect(x: 0, y: 0, width: 8, height: 8)
            return UIGraphicsImageRenderer(size: square.size).image { $0.fill(square) }
        }
        func videoFile(for item: MediaLibraryItem.ID) async -> URL? { nil }
    }

    /// Answers when told to: a test decides when a publish lands or fails.
    private actor Composer: PostComposing {
        struct Call: Sendable {
            let caption: String
            let author: String?
            let key: String
            let uploadKeys: [String]
            var place: PostPlaceChoice?
            var sound: PostSoundLink?
            var voice: TextPostVoice?
        }

        private(set) var calls: [Call] = []
        private var answers: [CheckedContinuation<Void, any Error>] = []
        private var profiles: Set<String> = ["one", "two"]

        func author(profile id: String?) async throws -> AuthorSummary? {
            guard let id else { return nil }
            guard profiles.contains(id) else { throw ComposeError.noViewerProfile }
            return AuthorSummary(id: ProfileID(id), handle: id, displayName: id, avatarURL: nil)
        }

        /// What the server lists of anyone's posts; nil: it does not answer.
        private var earlier: EarlierPosts?
        func earlierPosts(of author: ProfileID) async -> EarlierPosts? { earlier }
        func list(_ posts: EarlierPosts) { earlier = posts }

        func signIn(as profiles: Set<String>) { self.profiles = profiles }
        /// The publish waiting the longest gets its answer.
        func land() { answers.isEmpty ? () : answers.removeFirst().resume() }
        /// The newest: the older ones are a dead process's, whose files moving
        /// now would be nobody's.
        func landTheLast() { answers.popLast()?.resume() }
        func fail(_ error: ComposeError = .transport("lost")) {
            if !answers.isEmpty { answers.removeFirst().resume(throwing: error) }
        }

        func publish(media: [ComposeMedia], caption: String, as author: AuthorSummary?) async throws -> FeedEntry {
            try await publish(
                media: media, caption: caption, sound: nil, as: author, place: .offMap, idempotencyKey: ""
            ) { _ in }
        }

        func publish(
            media: [ComposeMedia], caption: String, sound: PostSoundLink?, as author: AuthorSummary?,
            place: PostPlaceChoice, idempotencyKey: String, progress: @escaping @Sendable (Double) -> Void
        ) async throws -> FeedEntry {
            let keys = media.compactMap { piece -> String? in
                if case .image(let picked) = piece { picked.uploadKey } else { nil }
            }
            calls.append(Call(
                caption: caption, author: author?.id.rawValue, key: idempotencyKey, uploadKeys: keys,
                place: place, sound: sound
            ))
            return try await answered(caption, author)
        }

        func publishVoicePost(
            caption: String, voice: TextPostVoice, place: PostPlaceChoice, as author: AuthorSummary?,
            idempotencyKey: String
        ) async throws -> FeedEntry {
            calls.append(Call(
                caption: caption, author: author?.id.rawValue, key: idempotencyKey, uploadKeys: [], voice: voice
            ))
            return try await answered(caption, author)
        }

        private func answered(_ caption: String, _ author: AuthorSummary?) async throws -> FeedEntry {
            try await withCheckedThrowingContinuation { answers.append($0) }
            let by = author ?? AuthorSummary(id: ProfileID("me"), handle: "me", displayName: "Me", avatarURL: nil)
            return FeedEntry(
                post: Post(
                    id: PostID("post-\(caption)"), authorID: by.id, caption: caption, attachments: [],
                    publishedAt: Date()
                ),
                author: by
            )
        }
    }

    private final class Outcomes {
        var all: [OutgoingPostOutcome] = []
        var observation: AnyObject?
    }

    private let name = "outbox-test-\(UUID().uuidString)"
    private let scope = StorageScope(owner: .member(account: "acc", profile: "one"))
    private let composer = Composer()
    private let library = Library()
    private let phone = FakeSurroundings()

    /// The app as one launch builds it, over the same files as the last.
    private func launch() -> (drafts: PostDraftStore, outbox: PostOutbox, said: Outcomes) {
        let drafts = PostDraftStore(name: name, scope: scope)
        let outbox = PostOutbox(
            publisher: PostPublisher(composer: composer, photoLibrary: PhotoLibrarySaver()), drafts: drafts.media,
            makeLibrary: { [library] in library }, surroundings: phone,
            defaults: .forTest(name)
        )
        let said = Outcomes()
        said.observation = outbox.observeOutcomes { [weak said] in said?.all.append($0) }
        return (drafts, outbox, said)
    }

    private func flow(_ drafts: PostDraftStore, _ caption: String, items: [String] = ["a"]) -> MediaPostFlow {
        let flow = MediaPostFlow(library: library, work: drafts.media.begin(), places: FakePlaceChoosers())
        flow.draft.items = library.items.filter { items.contains($0.id) }
        flow.draft.caption = caption
        return flow
    }

    /// Whether `owner`'s drafts hold a post, read as another launch would: what
    /// the app itself shows is only the present viewer's.
    private func isKept(for owner: StorageScope.Owner) -> Bool {
        !MediaDraftStore(name: name, scope: StorageScope(owner: owner)).drafts.isEmpty
    }

    private func phase(_ outbox: PostOutbox) -> OutgoingPost.Phase? { outbox.posts.first?.phase }

    private func hasFailed(_ outbox: PostOutbox) -> Bool {
        if case .failed = phase(outbox) { true } else { false }
    }

    // MARK: - What lands (#3108)

    /// Where it stands, and whether it is the first, go with the word that it
    /// is live.
    @Test func theFirstPostIsSaidOnceAndTheNextIsLikeAnyOther() async throws {
        await composer.list(EarlierPosts(newest: [], hasMore: false))
        let app = launch()
        for caption in ["Hello", "Again"] {
            #expect(await flow(app.drafts, caption).keeper.post(through: app.outbox))
            let sent = caption == "Hello" ? 1 : 2
            #expect(await settle { await composer.calls.count == sent })
            await composer.land()
            #expect(await settle { app.said.all.count == sent })
        }
        #expect(app.said.all == [
            .published(.landed("post-Hello", isFirst: true)), .published(.landed("post-Again")),
        ])
    }

    /// The phone was locked while it went out: the word waits for its author.
    @Test func aPostThatLandsWhileAwayIsSaidOnTheWayBack() async throws {
        let app = launch()
        #expect(await flow(app.drafts, "Hello").keeper.post(through: app.outbox))
        #expect(await settle { await composer.calls.count == 1 })
        phone.isInBackground = true
        await composer.land()
        #expect(await settle { app.outbox.posts.isEmpty })
        #expect(app.said.all.isEmpty, "said to nobody")
        phone.isInBackground = false
        #expect(await settle { app.said.all == [.published(.landed("post-Hello"))] })
    }

    // MARK: - Behind the app

    /// The flow lets go at once, long before the answer; the draft goes with it.
    @Test func postHandsOverBeforeAnythingIsSent() async throws {
        let app = launch()
        let flow = flow(app.drafts, "Sunday", items: ["a", "b"])

        #expect(await flow.keeper.post(through: app.outbox))

        #expect(app.outbox.posts.map(\.text) == ["Sunday"])
        #expect(app.outbox.posts.first?.itemsText == "2 items")
        #expect(app.drafts.media.drafts.isEmpty && app.drafts.media.unfinished == nil, "offered while it goes out")
        #expect(await settle { await composer.calls.count == 1 })
        #expect(await composer.calls.first?.author == "one")
        await composer.land()

        #expect(await settle { app.said.all == [.published(.landed("post-Sunday"))] })
        #expect(app.outbox.posts.isEmpty)
        #expect(app.drafts.media.drafts.isEmpty)
    }

    @Test func postsGoOutOneAtATimeInOrder() async throws {
        let app = launch()
        let first = flow(app.drafts, "First")
        #expect(await first.keeper.post(through: app.outbox))
        let second = flow(app.drafts, "Second")
        #expect(await second.keeper.post(through: app.outbox))
        #expect(app.outbox.posts.map(\.text) == ["First", "Second"])

        #expect(await settle { await composer.calls.count == 1 })
        await composer.land()
        #expect(await settle { await composer.calls.count == 2 })
        await composer.land()

        #expect(await settle { app.said.all.count == 2 })
        #expect(await composer.calls.map(\.caption) == ["First", "Second"])
    }

    /// The share done only ever grows, and the media's preparation is part of it.
    @Test func theShareDoneIsShown() async throws {
        let app = launch()
        #expect(await flow(app.drafts, "Shown").keeper.post(through: app.outbox))
        #expect(await settle { await composer.calls.count == 1 })

        guard case .posting(let share) = phase(app.outbox) else { Issue.record("not on its way"); return }
        #expect(abs(share - PostPublisher.preparationShare) < 0.001)
        await composer.land()
        #expect(await settle { app.outbox.posts.isEmpty })
    }

    // MARK: - Failing, and again

    /// It waits in the drafts with the reason, and Retry sends the same post.
    @Test func aFailedPostIsKeptAndRetriedUnderTheSameKeys() async throws {
        let app = launch()
        #expect(await flow(app.drafts, "Once", items: ["a", "b"]).keeper.post(through: app.outbox))
        #expect(await settle { await composer.calls.count == 1 })
        await composer.fail(.transport("The server said no"))

        #expect(await settle { hasFailed(app.outbox) })
        let draft = try #require(app.drafts.media.drafts.first)
        #expect(app.said.all == [.failed(id: draft.id)])
        #expect(phase(app.outbox) == .failed("The server said no"))

        app.outbox.retry(draft.id)
        app.outbox.retry(draft.id)
        #expect(app.outbox.posts.map(\.id) == [draft.id], "the card jumped to another post")
        #expect(await settle { await composer.calls.count == 2 })
        #expect(app.drafts.media.drafts.isEmpty, "it can be opened and posted while it goes out")
        await composer.land()
        #expect(await settle { app.outbox.posts.isEmpty && app.drafts.media.drafts.isEmpty })

        let calls = await composer.calls
        #expect(calls.count == 2, "two taps on Retry sent it twice")
        #expect(calls[0].key == calls[1].key && !calls[0].key.isEmpty)
        #expect(calls[0].uploadKeys == calls[1].uploadKeys && calls[0].uploadKeys.count == 2)
    }

    /// Changed by its author, a failed post is a draft like any other.
    @Test func editingAFailedPostTakesItsCardAway() async throws {
        let app = launch()
        #expect(await flow(app.drafts, "Oops").keeper.post(through: app.outbox))
        #expect(await settle { await composer.calls.count == 1 })
        await composer.fail()
        #expect(await settle { hasFailed(app.outbox) })

        let id = try #require(app.outbox.posts.first?.id)
        let opened = try await MediaPostFlow.restore(
            app.drafts.media.open(id), library: library, places: FakePlaceChoosers(), isSaved: true
        )
        opened.flow.draft.caption = "Better"
        await opened.flow.keeper.setAside()

        #expect(app.outbox.posts.isEmpty)
        #expect(app.drafts.media.drafts.map(\.text) == ["Better"])
    }

    /// A carousel that lost a picture is not what its author posted.
    @Test func aPostWhoseMediaIsGoneIsNotSentShorter() async throws {
        let app = launch()
        let flow = flow(app.drafts, "Two", items: ["a", "b"])
        library.items.removeAll { $0.id == "b" }

        #expect(await flow.keeper.post(through: app.outbox))

        #expect(await settle { hasFailed(app.outbox) })
        #expect(await composer.calls.isEmpty)
    }

    /// A draft from before the ten-item limit (#3134): refused in words before
    /// anything is sent, with no Retry, and opened where it can be thinned out.
    @Test func aPostOverTheLimitIsRefusedInWordsWithNoRetry() async throws {
        library.items = (0..<PostLimits.items + 2).map { MediaLibraryItem(id: "photo-\($0)", kind: .photo) }
        let app = launch()
        let flow = flow(app.drafts, "Many", items: library.items.map(\.id))

        #expect(await flow.keeper.post(through: app.outbox))

        #expect(await settle { hasFailed(app.outbox) })
        #expect(phase(app.outbox) == .failed("A post can hold 10 photos and videos at most. Remove 2 to continue."))
        #expect(app.outbox.posts.first?.canRetry == false)
        #expect(await composer.calls.isEmpty)
        let opened = try await MediaPostFlow.restore(
            app.drafts.media.open(try #require(app.outbox.posts.first?.id)), library: library,
            places: FakePlaceChoosers(), isSaved: true
        )
        #expect(opened.step == .selection && opened.flow.draft.items.count == PostLimits.items + 2)
    }

    /// Whom the caption mentions is in the stored copy (#3134): a failure, a
    /// relaunch and a Retry later, the same links leave under the same key, and
    /// the card reads the handle.
    @Test func aPostSentAgainMentionsTheSamePeople() async throws {
        let caption = "With [@ann](profile:prof-9)"
        let first = launch()
        #expect(await flow(first.drafts, caption).keeper.post(through: first.outbox))
        #expect(first.outbox.posts.map(\.text) == ["With @ann"])
        #expect(await settle { await composer.calls.count == 1 })
        await composer.fail(.transport("no"))
        #expect(await settle { hasFailed(first.outbox) })

        let next = launch()
        let id = try #require(next.outbox.posts.first?.id)
        #expect(next.outbox.posts.first?.canRetry == true)
        next.outbox.retry(id)
        #expect(await settle { await composer.calls.count == 2 })
        await composer.land()
        #expect(await settle { next.outbox.posts.isEmpty })

        let calls = await composer.calls
        #expect(calls.map(\.caption) == [caption, caption])
        #expect(calls[0].key == calls[1].key && !calls[0].key.isEmpty)
        withExtendedLifetime(first.outbox) {}
    }

    // MARK: - Taken back

    @Test func aPostTakenBackIsADraftAgain() async throws {
        let app = launch()
        #expect(await flow(app.drafts, "First").keeper.post(through: app.outbox))
        #expect(await flow(app.drafts, "Second").keeper.post(through: app.outbox))
        #expect(await settle { await composer.calls.count == 1 })
        let waiting = try #require(app.outbox.posts.last)

        app.outbox.cancel(waiting.id)

        #expect(await settle { app.said.all == [.cancelled(id: waiting.id)] })
        #expect(app.outbox.posts.map(\.text) == ["First"])
        #expect(app.drafts.media.drafts.map(\.text) == ["Second"])
        #expect(app.drafts.media.drafts.first?.publishFailure == nil, "it did not fail")
        await composer.land()
        #expect(await settle { app.outbox.posts.isEmpty })
        #expect(await composer.calls.count == 1)
    }

    // MARK: - A process that died

    /// Not lost, not sent twice: the next launch goes on with it, unasked,
    /// under the keys it went out with.
    @Test func aPublishCutShortGoesOnAtTheNextLaunch() async throws {
        let first = launch()
        #expect(await flow(first.drafts, "Cut").keeper.post(through: first.outbox))
        #expect(await settle { await composer.calls.count == 1 })

        let next = launch()

        #expect(await settle { await composer.calls.count == 2 })
        #expect(next.drafts.media.unfinished == nil && next.drafts.media.drafts.isEmpty, "asked about it")
        #expect(next.outbox.posts.map(\.text) == ["Cut"])
        let calls = await composer.calls
        #expect(calls[0].key == calls[1].key)
        #expect(calls[0].uploadKeys == calls[1].uploadKeys)
        await composer.landTheLast()
        #expect(await settle { next.said.all == [.published(.landed("post-Cut"))] })
        withExtendedLifetime(first.outbox) {}
    }

    /// The place, its level and the sound are the post's, settled when it was
    /// posted: a launch later, the phone elsewhere and the sound's first file
    /// gone, it goes out as it was, under the same key (#3100, #3104, #3113).
    @Test func aPostTakenUpAgainKeepsItsPlaceAndItsSound() async throws {
        let here = PostPlaceChoice(place: PostPlace(latitude: 48.85, longitude: 2.35, origin: .device), level: .precise)
        let link = PostSoundLink(reference: PostSoundReference(id: "post-7", origin: .reused), origin: nil)
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).m4a")
        try Data([4, 2]).write(to: file)
        var dressed = MediaEdits()
        dressed.soundtrack = VideoSoundtrack(fileURL: file, title: "Song", link: link)
        let first = launch()
        let flow = flow(first.drafts, "Set", items: ["a", "b"])
        flow.draft.adopt(["a": dressed, "b": dressed], for: flow.draft.items)
        flow.draft.placeChoice = here
        #expect(await flow.keeper.post(through: first.outbox))
        #expect(await settle { await composer.calls.count == 1 })
        try FileManager.default.removeItem(at: file)

        let next = launch()
        #expect(await settle { await composer.calls.count == 2 })
        let calls = await composer.calls
        #expect(calls.map(\.place) == [here, here])
        #expect(calls.map(\.sound) == [link, link])
        #expect(calls[0].key == calls[1].key && !calls[0].key.isEmpty)
        #expect(calls[0].uploadKeys == calls[1].uploadKeys)
        await composer.fail()
        await composer.fail()
        withExtendedLifetime((first.outbox, next.outbox)) {}
    }

    /// A post that takes the app down with it is not begun at every launch for
    /// ever: its author decides.
    @Test func aPublishThatNeverEndsStopsBeingBegun() async throws {
        let first = launch()
        #expect(await flow(first.drafts, "Heavy").keeper.post(through: first.outbox))
        #expect(await settle { await composer.calls.count == 1 })
        var launches = [first]
        for run in 2...PostOutbox.runLimit {
            launches.append(launch())
            #expect(await settle { await composer.calls.count == run })
        }

        let last = launch()

        #expect(await settle { hasFailed(last.outbox) })
        #expect(phase(last.outbox) == .failed(PostOutbox.interruptedMessage))
        #expect(await composer.calls.count == PostOutbox.runLimit)
        for _ in launches { await composer.fail() }
        withExtendedLifetime(launches) {}
    }

    // MARK: - The network, and leaving

    @Test func withNoNetworkAPostWaitsAndGoesOutOnce() async throws {
        let app = launch()
        phone.isOnline = false
        #expect(await flow(app.drafts, "Later").keeper.post(through: app.outbox))

        #expect(phase(app.outbox) == .waiting(0))
        let id = try #require(app.outbox.posts.first?.id)
        #expect(app.said.all == [.waiting(id: id)])
        #expect(await composer.calls.isEmpty)

        phone.isOnline = true
        #expect(await settle { await composer.calls.count == 1 })
        await composer.land()
        #expect(await settle { app.outbox.posts.isEmpty })
        #expect(await composer.calls.count == 1)
    }

    /// Airplane mode in the middle: the same post, under the same keys, when
    /// the network is back. Nothing is said to have failed.
    @Test func aPostCutByTheNetworkGoesOnWhenItIsBack() async throws {
        let app = launch()
        #expect(await flow(app.drafts, "Flight", items: ["a", "b"]).keeper.post(through: app.outbox))
        #expect(await settle { await composer.calls.count == 1 })

        phone.isOnline = false
        await composer.fail(.media("upload failed", failure: .offline))
        #expect(await settle { if case .waiting = phase(app.outbox) { true } else { false } })
        #expect(app.drafts.media.drafts.isEmpty)
        #expect(await composer.calls.count == 1)
        phone.isOnline = true
        #expect(await settle { await composer.calls.count == 2 })
        await composer.land()

        #expect(await settle { app.said.all == [.published(.landed("post-Flight"))] })
        let calls = await composer.calls
        #expect(calls[0].key == calls[1].key && calls[0].uploadKeys == calls[1].uploadKeys)
    }

    /// The phone says it has a network and nothing gets through: a few tries,
    /// then its author's word.
    @Test func aPostThatKeepsBreakingIsNotTriedForEver() async throws {
        let app = launch()
        #expect(await flow(app.drafts, "Weak").keeper.post(through: app.outbox))
        for run in 1...(PostOutbox.retryDelays.count + 1) {
            #expect(await settle { await composer.calls.count == run })
            await composer.fail(.transport("lost", failure: .timeout))
        }

        #expect(await settle { hasFailed(app.outbox) })
        #expect(phone.pauses == PostOutbox.retryDelays)
        #expect(!phone.holdsTime, "it kept the phone awake")
    }

    /// An export stops when the app leaves: it starts again with the app back in
    /// front, not in the background where it would only stop again.
    @Test func whatLeavingTheAppCutShortStartsAgainOnReturn() async throws {
        let app = launch()
        #expect(await flow(app.drafts, "Away").keeper.post(through: app.outbox))
        #expect(await settle { await composer.calls.count == 1 })
        #expect(phone.holdsTime, "no time was asked for")

        phone.isInBackground = true
        await composer.fail(.media("couldn't prepare the video"))
        #expect(await settle { !phone.holdsTime })
        #expect(await composer.calls.count == 1)
        #expect(app.said.all.isEmpty)

        phone.isInBackground = false
        #expect(await settle { await composer.calls.count == 2 })
        await composer.land()
        #expect(await settle { app.outbox.posts.isEmpty && !phone.holdsTime })
    }

    /// Begun with the app away, as a second post is with the phone locked: an
    /// export stops there too, and it is no failure.
    @Test func aTryBegunWithTheAppAwayStartsAgainOnReturn() async throws {
        let app = launch()
        phone.isInBackground = true
        #expect(await flow(app.drafts, "Second").keeper.post(through: app.outbox))
        #expect(await settle { await composer.calls.count == 1 })
        await composer.fail(.media("One of the videos couldn't be prepared."))
        #expect(await settle { !phone.holdsTime })
        #expect(app.said.all.isEmpty && app.drafts.media.drafts.isEmpty)

        phone.isInBackground = false
        #expect(await settle { await composer.calls.count == 2 })
        await composer.land()
        #expect(await settle { app.outbox.posts.isEmpty })
    }

    /// iOS takes the time back while the bytes go on, then wakes the app: it is
    /// asked for again as long as a post is on its way, and only then.
    @Test func aWokenAppAsksForTimeAgain() async throws {
        let app = launch()
        app.outbox.wokeInBackground()
        #expect(!phone.holdsTime, "it kept the phone awake for nothing")
        #expect(await flow(app.drafts, "Locked").keeper.post(through: app.outbox))
        #expect(await settle { await composer.calls.count == 1 })
        phone.isInBackground = true
        phone.holdBackgroundTime(false)

        app.outbox.wokeInBackground()

        #expect(phone.holdsTime)
        await composer.land()
        #expect(await settle { app.outbox.posts.isEmpty && !phone.holdsTime })
    }

    /// Woken with no memory of it: the post is still being read back.
    @Test func aProcessStartedByTheWakeAsksForTimeToo() async throws {
        let first = launch()
        #expect(await flow(first.drafts, "Killed").keeper.post(through: first.outbox))
        #expect(await settle { await composer.calls.count == 1 })
        phone.holdBackgroundTime(false)

        let next = launch()
        next.outbox.wokeInBackground()

        #expect(phone.holdsTime)
        #expect(await settle { await composer.calls.count == 2 })
        await composer.landTheLast()
        #expect(await settle { next.outbox.posts.isEmpty && !phone.holdsTime })
        withExtendedLifetime(first.outbox) {}
    }

    @Test func aPostWaitingForTheNetworkCanBeTakenBack() async throws {
        let app = launch()
        phone.isOnline = false
        #expect(await flow(app.drafts, "No").keeper.post(through: app.outbox))

        app.outbox.cancel(try #require(app.outbox.posts.first?.id))

        // Both at once: the draft is back before the post leaves the outbox, so
        // that it is never in neither.
        #expect(await settle { app.outbox.posts.isEmpty && app.drafts.media.drafts.map(\.text) == ["No"] })
        #expect(await composer.calls.isEmpty)
    }

    // MARK: - Words and voices

    private func recording() throws -> TextPostVoice {
        let file = FileManager.default.temporaryDirectory.appending(path: "take-\(UUID().uuidString).m4a")
        try Data([1, 2, 3]).write(to: file)
        return TextPostVoice(fileURL: file, duration: 4, waveform: [1, 2])
    }

    /// Stored, then sent like any other, as the profile its page showed: on the
    /// bar while it goes, said when it is out.
    @Test func aTextPostGoesOutBehindTheApp() async throws {
        let app = launch()
        let two = AuthorSummary(id: ProfileID("two"), handle: "two", displayName: "Two", avatarURL: nil)
        let place = PostPlaceChoice(place: PostPlace(latitude: 48.85, longitude: 2.35), level: .city)
        try await app.outbox.take("Hello", voice: nil, place: place, as: two)
        #expect(app.outbox.posts.map(\.kind) == [.text], "the page closed on a post nobody shows")
        #expect(await settle { await composer.calls.count == 1 })
        #expect(await composer.calls.first?.author == "two", "not the profile the page showed")
        #expect(await composer.calls.first?.place == place)
        await composer.land()
        #expect(await settle { app.outbox.posts.isEmpty })
        #expect(app.said.all.count == 1 && app.drafts.media.drafts.isEmpty)
    }

    /// No network: the post waits, and goes out once when there is one.
    @Test func aTextPostWaitsForTheNetwork() async throws {
        let app = launch()
        phone.isOnline = false
        try await app.outbox.take("Later", voice: nil, place: PostPlaceChoice(), as: nil)
        #expect(app.outbox.posts.count == 1)
        #expect(await composer.calls.isEmpty)
        phone.isOnline = true
        #expect(await settle { await composer.calls.count == 1 })
        await composer.land()
        #expect(await settle { app.outbox.posts.isEmpty })
        #expect(await composer.calls.map(\.caption) == ["Later"])
    }

    /// What the server would refuse is refused while the words are still on
    /// the page, and nothing is stored.
    @Test func wordsThatCannotBePostedStayOnTheirPage() async throws {
        let app = launch()
        let long = String(repeating: "a", count: PostLimits.captionScalars + 1)
        for words in ["  \n", long] {
            await #expect(throws: ComposeError.self) {
                try await app.outbox.take(words, voice: nil, place: PostPlaceChoice(), as: nil)
            }
        }
        #expect(app.outbox.posts.isEmpty && app.drafts.media.drafts.isEmpty)
        #expect(await composer.calls.isEmpty)
    }

    /// A recording outlives the file its page had; one that failed is kept with
    /// the reason, and sent again it is the same post.
    @Test func aVoicePostGoesOutFromItsOwnCopy() async throws {
        let app = launch()
        let voice = try recording()
        try await app.outbox.take("", voice: voice, place: PostPlaceChoice(), as: nil)
        #expect(app.outbox.posts.map(\.kind) == [.voice])
        try FileManager.default.removeItem(at: voice.fileURL)
        #expect(await settle { await composer.calls.count == 1 })
        await composer.fail(.transport("no"))
        #expect(await settle { !app.said.all.isEmpty })

        let kept = try #require(app.drafts.media.drafts.first)
        #expect(app.said.all == [.failed(id: kept.id)])
        #expect(kept.itemsText == "Voice post")
        app.outbox.retry(kept.id)
        #expect(await settle { await composer.calls.count == 2 })
        await composer.land()
        #expect(await settle { app.outbox.posts.isEmpty && app.drafts.media.drafts.isEmpty })

        let calls = await composer.calls
        #expect(calls[0].key == calls[1].key)
        let played = try #require(calls[1].voice)
        #expect(try Data(contentsOf: played.fileURL) == Data([1, 2, 3]), "its author could not hear it")
        #expect(played.duration == 4 && played.waveform == [1, 2])
    }

    // MARK: - Whose post it is

    /// Changing profile neither renames the post nor shows it to the other.
    @Test func aPostKeepsTheProfileItWasMadeUnder() async throws {
        let app = launch()
        #expect(await flow(app.drafts, "First").keeper.post(through: app.outbox))
        #expect(await flow(app.drafts, "Second").keeper.post(through: app.outbox))
        #expect(await settle { await composer.calls.count == 1 })

        scope.owner = .member(account: "acc", profile: "two")
        #expect(app.outbox.posts.isEmpty, "another profile sees it")
        await composer.land()
        #expect(await settle { await composer.calls.count == 2 })
        await composer.fail()
        #expect(await settle { isKept(for: .member(account: "acc", profile: "one")) })
        #expect(app.drafts.media.drafts.isEmpty && app.outbox.posts.isEmpty)

        #expect(await composer.calls.map(\.author) == ["one", "one"])
        #expect(app.said.all.isEmpty, "told the wrong profile")
        scope.owner = .member(account: "acc", profile: "one")
        #expect(await settle { hasFailed(app.outbox) })
        #expect(app.outbox.posts.map(\.text) == ["Second"])
    }

    /// Signed out, or in as someone else: nothing goes out, and it waits for
    /// its author.
    @Test func nothingGoesOutUnderAnotherAccount() async throws {
        scope.owner = .member(account: "acc", profile: nil)
        let app = launch()
        #expect(await flow(app.drafts, "First").keeper.post(through: app.outbox))
        #expect(await flow(app.drafts, "Mine").keeper.post(through: app.outbox))
        #expect(await settle { await composer.calls.count == 1 })

        scope.owner = .member(account: "other", profile: "nine")
        await composer.signIn(as: ["nine"])
        await composer.land()
        #expect(await settle { isKept(for: .member(account: "acc", profile: nil)) })

        scope.owner = .member(account: "acc", profile: "one")
        #expect(await settle { hasFailed(app.outbox) })
        #expect(await composer.calls.count == 1, "it went out under another account")
        #expect(app.outbox.posts.map(\.text) == ["Mine"])
    }
}

private extension PublishedPost {
    static func landed(_ id: String, isFirst: Bool = false) -> PublishedPost {
        PublishedPost(id: PostID(id), coverURL: nil, mapPoint: nil, isFirst: isFirst, copyFailed: false)
    }
}
