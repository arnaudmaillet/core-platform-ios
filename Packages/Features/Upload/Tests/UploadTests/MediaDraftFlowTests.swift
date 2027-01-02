import CoreModels
import CoreStorage
import FeedInterface
import Foundation
import MediaPlayback
import MediaPlaybackFixtures
import Testing
import TestSupport
import Transitions
import UIKit
@testable import Upload

/// A post in the making, kept (#3106): saved and taken up again, cut short and
/// offered back, published and gone from the drafts.
@MainActor
struct MediaDraftFlowTests {
    // MARK: - Stand-ins

    /// A photo library whose items can be deleted between two openings.
    private final class Library: MediaLibraryRecalling {
        var items: [MediaLibraryItem]
        var access: MediaLibraryAccess = .granted

        init(_ items: [MediaLibraryItem]) { self.items = items }

        func requestAccess() async -> MediaLibraryAccess { access }
        func presentLimitedPicker(from host: UIViewController) {}
        func albums() async -> [MediaLibraryAlbum] {
            [MediaLibraryAlbum(id: "recents", title: "Recents", count: items.count)]
        }
        func items(in album: MediaLibraryAlbum.ID) async -> [MediaLibraryItem] { items }
        func recall(_ ids: [MediaLibraryItem.ID]) async -> [MediaLibraryItem] {
            items.filter { ids.contains($0.id) }
        }

        func thumbnail(for item: MediaLibraryItem.ID, size: CGSize) async -> UIImage? {
            guard items.contains(where: { $0.id == item }) else { return nil }
            return UIGraphicsImageRenderer(size: CGSize(width: 40, height: 40)).image { context in
                UIColor.red.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 40, height: 20))
                UIColor.blue.setFill()
                context.fill(CGRect(x: 0, y: 20, width: 40, height: 20))
            }
        }

        func videoFile(for item: MediaLibraryItem.ID) async -> URL? {
            guard items.contains(where: { $0.id == item && $0.isVideo }),
                  let source = URL(string: "mock://video/\(item)?w=64&h=64") else { return nil }
            return try? await PlaceholderVideoFetcher(durationSeconds: 0.4, framesPerSecond: 10)
                .playableURL(for: source)
        }
    }

    private actor Composer: PostComposing {
        struct Call: Sendable {
            let media: [ComposeMedia]
            let caption: String
            let key: String
            let place: PostPlaceChoice
            let sound: PostSoundLink?
        }

        private(set) var calls: [Call] = []
        private var failures: Int

        init(failures: Int = 0) { self.failures = failures }

        func publish(media: [ComposeMedia], caption: String, as author: AuthorSummary?) async throws -> FeedEntry {
            try await publish(media: media, caption: caption, as: author, idempotencyKey: "")
        }

        func publish(
            media: [ComposeMedia], caption: String, as author: AuthorSummary?, idempotencyKey: String
        ) async throws -> FeedEntry {
            try await publish(
                media: media, caption: caption, sound: nil, as: author, place: .offMap, idempotencyKey: idempotencyKey
            ) { _ in }
        }

        func publish(
            media: [ComposeMedia], caption: String, sound: PostSoundLink?, as author: AuthorSummary?,
            place: PostPlaceChoice, idempotencyKey: String, progress: @escaping @Sendable (Double) -> Void
        ) async throws -> FeedEntry {
            calls.append(Call(media: media, caption: caption, key: idempotencyKey, place: place, sound: sound))
            if failures > 0 {
                failures -= 1
                throw ComposeError.transport("the answer was lost")
            }
            let by = AuthorSummary(id: ProfileID("me"), handle: "me", displayName: "Me", avatarURL: nil)
            return FeedEntry(
                post: Post(id: PostID("new"), authorID: by.id, caption: caption, attachments: [], publishedAt: Date()),
                author: by
            )
        }
    }

    private static let photo = MediaLibraryItem(id: "photo", kind: .photo)
    private static let clip = MediaLibraryItem(id: "clip", kind: .video(duration: 0.4))

    private let name = "media-flow-test-\(UUID().uuidString)"
    private let store: PostDraftStore

    /// The "On the map" row's stand-in: its device place is where the phone
    /// is, moved between two attempts by the tests.
    private let choosers = FakePlaceChoosers()

    init() {
        store = PostDraftStore(name: name, scope: StorageScope())
        choosers.devicePlace = PostPlace(latitude: 48.85, longitude: 2.35, origin: .device)
    }

    private func builder(_ composer: Composer = Composer(), library: Library? = nil) -> UploadFeatureBuilder {
        UploadFeatureBuilder(
            testing: composer, textPostScreens: { FakeTextPostScreens() }, placeChoosers: choosers, drafts: store,
            library: library
        )
    }

    private static let link = PostSoundLink(reference: PostSoundReference(id: "post-7", origin: .reused), origin: nil)

    private func song() throws -> VideoSoundtrack {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).m4a")
        try Data([4, 2]).write(to: url)
        return VideoSoundtrack(
            fileURL: url, title: "Song", startSeconds: 3, musicVolume: 0.6, originalVolume: 0.2, link: Self.link
        )
    }

    /// A carousel with a bit of everything on it.
    private func edits(song: VideoSoundtrack) -> [String: MediaEdits] {
        var photo = MediaEdits()
        photo.filter = .mono
        photo.crop = MediaCrop(rect: CGRect(x: 0, y: 0, width: 1, height: 0.5))
        photo.overlays = [FrameOverlay(id: "t", content: .text(TextOverlay(text: "Hi")))]
        var clip = MediaEdits()
        clip.timeline = MediaTimeline(segments: [
            MediaSegment(start: 0.1, end: 0.2, speed: 2, transitionOut: .dissolve),
            MediaSegment(start: 0.25, end: 0.4, filter: .noir),
        ])
        clip.adjustments.warmth = 0.3
        clip.overlays = [FrameOverlay(id: "s", content: .sticker(id: "party"))]
        clip.soundtrack = song
        return ["photo": photo, "clip": clip]
    }

    private func flow(
        _ builder: UploadFeatureBuilder, _ library: Library, items: [MediaLibraryItem],
        edits: [String: MediaEdits] = [:]
    ) -> (flow: MediaPostFlow, stack: UploadNavigationController) {
        let flow = builder.makeFlow(library: library)
        flow.draft.items = items
        flow.draft.adopt(edits, for: items)
        let stack = builder.makeNavigation(
            [builder.makePicker(for: flow, isRoot: true), builder.makeEditor(for: flow)], for: flow
        )
        return (flow, stack)
    }

    /// The drafts as another launch would find them.
    private func reopen(_ id: String, _ library: Library) async throws -> MediaPostFlow.Restored {
        try await MediaPostFlow.restore(store.media.open(id), library: library, places: choosers, isSaved: true)
    }

    // MARK: - Saved, then taken up again

    /// A carousel with trims, a filter, text, a sticker and a song, saved and
    /// reopened, publishes what it would have without the detour.
    @Test func aDraftPublishesWhatItWouldHaveWithoutTheDetour() async throws {
        let library = Library([Self.photo, Self.clip])
        let composer = Composer()
        let builder = builder(composer, library: library)
        let song = try song()
        let (flow, stack) = flow(builder, library, items: [Self.clip, Self.photo], edits: edits(song: song))
        // The keeper reads the step off the screens that are up.
        defer { withExtendedLifetime(stack) {} }
        flow.draft.caption = "Sunday"
        flow.draft.coverID = "photo"
        flow.draft.settings.allowsDownloads = false
        let picked = PostPlaceChoice(place: PostPlace(name: "Bercy", latitude: 48.8386, longitude: 2.3785), level: .city)
        flow.draft.placeChoice = picked

        let straight = PostPublisher(composer: composer, photoLibrary: PhotoLibrarySaver())
        _ = try await straight.publish(flow.draft, from: flow.library(for: flow.draft.items), as: nil)
        await flow.keeper.setAside()
        let id = try #require(store.media.drafts.first?.id)

        // The song's temporary file is gone, as after a relaunch.
        try FileManager.default.removeItem(at: song.fileURL)
        let restored = try await reopen(id, library)
        #expect(restored.step == .editor)
        #expect(restored.flow.keeper.notice == nil)
        #expect(restored.flow.draft.settings.allowsDownloads == false)
        let again = builder.makeFinalisation(for: restored.flow)
        again.loadViewIfNeeded()
        again.debugTapPost()
        #expect(await settle { await composer.calls.count == 2 })

        let calls = await composer.calls
        try #require(calls.count == 2)
        #expect(calls[1].caption == "Sunday")
        #expect(calls.map(\.place) == [picked, picked], "the place or its level did not survive the draft")
        #expect(calls[0].media.count == 2 && calls[1].media.count == 2)
        guard case .image(let first) = calls[0].media[0], case .image(let second) = calls[1].media[0],
              case .video(let film) = calls[0].media[1], case .video(let kept) = calls[1].media[1]
        else { Issue.record("the cover did not lead both times"); return }
        #expect(first.image.pngData() == second.image.pngData(), "the photograph changed")
        #expect(film.sourceURL == kept.sourceURL)
        #expect(film.keptPieces == kept.keptPieces)
        #expect(film.finish == kept.finish)
        // A collection names its sound (#3113): the draft keeps the name, and
        // the file the editor plays.
        #expect(calls.map(\.sound) == [Self.link, Self.link], "the sound's name did not survive the draft")
        #expect(film.soundtrack == nil && kept.soundtrack == nil)
        var keptSong = try #require(restored.flow.draft.edits["clip"]?.soundtrack)
        #expect(try Data(contentsOf: keptSong.fileURL) == Data([4, 2]))
        keptSong.fileURL = song.fileURL
        #expect(keptSong == song)
    }

    /// A draft from before the ten-item limit (#3134) opens where it can be
    /// thinned out, says why it goes no further, and loses nothing.
    @Test func aDraftHoldingTooManyIsSaidInWordsBeforePublishing() async throws {
        let items = (0..<PostLimits.items + 2).map { MediaLibraryItem(id: "photo-\($0)", kind: .photo) }
        let library = Library(items)
        let builder = builder()
        let (flow, _) = flow(builder, library, items: items)
        await flow.keeper.setAside()
        let restored = try await reopen(try #require(store.media.drafts.first?.id), library)

        #expect(restored.step == .selection)
        #expect(restored.flow.draft.items == items)
        let screens = builder.screens(of: restored)
        let picker = try #require(screens.last as? MediaPickerViewController)
        #expect(picker.debugSelection == items.map(\.id))

        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = builder.makeNavigation(screens, for: restored.flow)
        window.isHidden = false
        defer { window.isHidden = true }
        #expect(picker.refusesToGoOn(with: picker.debugSelection.count))
        let alert = picker.presentedViewController as? UIAlertController
        #expect(alert?.message == "A post can hold 10 photos and videos at most. Remove 2 to continue.")
        #expect(!picker.refusesToGoOn(with: PostLimits.items))
    }

    /// The caption a draft keeps still names its people; its row reads their
    /// handles.
    @Test func aDraftKeepsWhomItsCaptionMentions() async throws {
        let library = Library([Self.photo])
        let (flow, _) = flow(builder(), library, items: [Self.photo])
        flow.draft.caption = "With [@ann](profile:prof-9)"
        await flow.keeper.setAside()
        let draft = try #require(store.media.drafts.first)
        #expect(draft.text == "With @ann")
        #expect(try await reopen(draft.id, library).flow.draft.caption == "With [@ann](profile:prof-9)")
    }

    /// A lone video holds its sound in its file and names it too (#3113): read
    /// back with no screen, as the outbox does, it still has both.
    @Test func aVideoReadBackStillHoldsItsSound() async throws {
        let library = Library([Self.clip])
        let composer = Composer()
        let song = try song()
        var dressed = MediaEdits()
        dressed.soundtrack = song
        let (flow, _) = flow(builder(composer), library, items: [Self.clip], edits: ["clip": dressed])
        await flow.keeper.setAside()
        try FileManager.default.removeItem(at: song.fileURL)

        let id = try #require(store.media.drafts.first?.id)
        // Its files go with it, as the outbox's job keeps its own.
        let work = try await store.media.open(id)
        defer { withExtendedLifetime(work) {} }
        let post = try await RestoredPost.read(work.folder, library: library, places: nil)
        #expect(post.notice == nil)
        let publisher = PostPublisher(composer: composer, photoLibrary: PhotoLibrarySaver())
        _ = try await publisher.publish(post.draft, from: post.source(library), as: nil)

        let call = try #require(await composer.calls.first)
        #expect(call.sound == Self.link)
        guard case .video(let film) = call.media.first else { Issue.record("no video was sent"); return }
        let laid = try #require(film.soundtrack, "the film went out without its sound")
        #expect(try Data(contentsOf: laid.fileURL) == Data([4, 2]))
        #expect(laid.startSeconds == 3 && laid.musicVolume == 0.6 && laid.originalVolume == 0.2)
    }

    /// What the camera caught is the draft's own: it survives the flow, whose
    /// temporary folder goes with it.
    @Test func aTakeSurvivesTheFlowThatShotIt() async throws {
        let library = Library([])
        let builder = builder()
        var made: MediaPostFlow? = builder.makeFlow(library: library)
        let shot = try #require(made?.draft.captureFolder.newFile("clip", pathExtension: "mov"))
        try Data([1, 2, 3]).write(to: shot)
        made?.draft.take = DraftTake(
            clips: [CaptureClip(url: shot, duration: 2)], ratio: .square, filter: .noir
        )
        await made?.keeper.setAside()
        made = nil
        #expect(!FileManager.default.fileExists(atPath: shot.path), "guard: the temporary take is gone")

        let draft = try #require(store.media.drafts.first)
        #expect(draft.itemsText == "1 video")
        let restored = try await reopen(draft.id, library)

        #expect(restored.step == .camera)
        let take = restored.flow.draft.take
        #expect(take.ratio == .square && take.filter == .noir)
        #expect(try Data(contentsOf: #require(take.clips.first?.url)) == Data([1, 2, 3]))
        let camera = try #require(builder.screens(of: restored).first as? CaptureViewController)
        #expect(camera.take.clips == take.clips)
        #expect(camera.settings.filter == .noir)
    }

    /// What the sheet was left at is what the row says when the draft is taken
    /// up again (#3102), and "Save draft" writes it with the row on screen.
    @Test func aDraftReopensOnThePlaceItsAuthorChose() async throws {
        let uploads = builder()
        let library = Library([Self.photo])
        let (post, stack) = flow(uploads, library, items: [Self.photo])
        let screen = uploads.makeFinalisation(for: post)
        stack.pushViewController(screen, animated: false)
        screen.loadViewIfNeeded()
        let chosen = PostPlaceChoice(
            place: PostPlace(name: "Bercy", latitude: 48.8386, longitude: 2.3785), level: .country
        )
        try #require(choosers.made.last).choose(chosen)
        #expect(post.draft.placeChoice == chosen)
        post.keeper.saveDraft()
        #expect(await settle { store.media.drafts.count == 1 })

        let restored = try await reopen(#require(store.media.drafts.first?.id), library)

        #expect(restored.step == .details)
        #expect(restored.flow.draft.placeChoice == chosen, "the place was not kept with the draft")
        let again = uploads.makeFinalisation(for: restored.flow)
        again.loadViewIfNeeded()
        #expect(choosers.made.count == 2 && choosers.made.last?.choice == chosen, "the row says something else")
    }

    /// A post the phone placed is from where it was made, wherever its draft
    /// is taken up.
    @Test func aDraftStaysWhereItWasMade() async throws {
        let uploads = builder()
        let library = Library([Self.photo])
        let (post, stack) = flow(uploads, library, items: [Self.photo])
        let screen = uploads.makeFinalisation(for: post)
        stack.pushViewController(screen, animated: false)
        screen.loadViewIfNeeded()
        await post.keeper.setAside()
        choosers.devicePlace = PostPlace(latitude: 40.71, longitude: -74, origin: .device)

        let restored = try await reopen(#require(store.media.drafts.first?.id), library)

        #expect(restored.flow.draft.placeChoice?.place?.latitude == 48.85)
    }

    /// A photograph shot in one place and posted later is still from there.
    @Test func aCaptureKeepsWhereItWasShot() async throws {
        let library = Library([])
        let flow = builder().makeFlow(library: library)
        let shot = flow.draft.captureFolder.newFile("photo", pathExtension: "jpg")
        try Data([1]).write(to: shot)
        let photo = flow.captures.register(shot, kind: .photo)
        flow.draft.items = [photo]
        await flow.keeper.setAside()
        choosers.devicePlace = PostPlace(latitude: 40.71, longitude: -74, origin: .device)

        let restored = try await reopen(#require(store.media.drafts.first?.id), library)

        #expect(restored.flow.captures.place(for: photo.id)?.latitude == 48.85)
    }

    /// The author finds the screens they had walked through under the last.
    @Test func aDraftReopensWhereItStopped() async throws {
        let library = Library([Self.photo, Self.clip])
        let builder = builder()
        let (flow, stack) = flow(builder, library, items: [Self.photo, Self.clip])
        stack.pushViewController(builder.makeFinalisation(for: flow), animated: false)
        flow.draft.caption = "Almost"
        await flow.keeper.setAside()

        let restored = try await reopen(#require(store.media.drafts.first?.id), library)
        let screens = builder.screens(of: restored)

        #expect(screens.count == 3)
        let picker = try #require(screens.first as? MediaPickerViewController)
        #expect(picker.debugSelection == ["photo", "clip"])
        #expect((screens[1] as? MediaEditorViewController)?.items.map(\.id) == ["photo", "clip"])
        #expect((screens[2] as? NewPostViewController)?.debugCaption == "Almost")
    }

    // MARK: - What has gone from the library

    @Test func aMissingItemIsToldAndTheRestOpens() async throws {
        let library = Library([Self.photo, Self.clip])
        let builder = builder()
        let (flow, _) = flow(builder, library, items: [Self.photo, Self.clip])
        flow.draft.coverID = "clip"
        await flow.keeper.setAside()
        let id = try #require(store.media.drafts.first?.id)
        library.items = [Self.photo]

        let restored = try await reopen(id, library)

        #expect(restored.flow.draft.items == [Self.photo])
        #expect(restored.flow.draft.coverID == nil, "the cover is an item that is gone")
        #expect(restored.step == .editor)
        #expect(restored.flow.keeper.notice?.contains("1 item can't be found") == true)
        #expect(!restored.flow.keeper.hasUnsavedWork, "opening it is not changing it")
    }

    @Test func aDraftWhoseItemsAreAllGoneKeepsItsWords() async throws {
        let library = Library([Self.photo])
        let (flow, _) = flow(builder(), library, items: [Self.photo])
        flow.draft.caption = "Words"
        await flow.keeper.setAside()
        library.items = []

        let restored = try await reopen(#require(store.media.drafts.first?.id), library)

        #expect(restored.step == .selection)
        #expect(restored.flow.draft.caption == "Words")
        #expect(restored.flow.keeper.notice?.contains("What you wrote is still here") == true)
    }

    /// Refused access is not a deletion: the draft waits, whole.
    @Test func withoutPhotoAccessTheDraftSaysWhyItCannotOpen() async throws {
        let library = Library([Self.photo])
        let (flow, _) = flow(builder(), library, items: [Self.photo])
        await flow.keeper.setAside()
        library.access = .denied
        let id = try #require(store.media.drafts.first?.id)

        await #expect(throws: DraftOpenError.noPhotoAccess) { _ = try await reopen(id, library) }
        #expect(store.media.drafts.count == 1)
    }

    // MARK: - Cut short

    /// Nothing asked, nothing said: a change in the editor is on disk, and the
    /// next launch offers the post back as it was.
    @Test func aPostCutShortInTheEditorComesBack() async throws {
        let library = Library([Self.photo])
        let (flow, stack) = flow(builder(), library, items: [Self.photo])
        let editor = try #require(stack.topViewController as? MediaEditorViewController)
        editor.loadViewIfNeeded()
        editor.change("photo") { $0.filter = .fade }
        #expect(flow.draft.edits["photo"]?.filter == .fade, "the editor's change did not reach the draft")
        await flow.keeper.flush()
        #expect(store.media.unfinished == nil, "a post still being made was offered")

        #expect(store.media.drafts.isEmpty, "the silent copy showed in the drafts")

        // Another launch, over the same files.
        let next = PostDraftStore(name: name, scope: StorageScope())
        #expect(next.media.unfinished?.itemsText == "1 photo")
        let work = try #require(next.media.continueUnfinished())
        let restored = try await MediaPostFlow.restore(work, library: library, places: choosers, isSaved: false)
        #expect(restored.step == .editor)
        #expect(restored.flow.draft.edits["photo"]?.filter == .fade)
        #expect(restored.flow.keeper.hasUnsavedWork, "nobody saved it: leaving must ask")
    }

    /// A few pictures ticked in the grid are not a post yet.
    @Test func choosingPicturesTakesNoCopy() async throws {
        let builder = builder()
        let flow = builder.makeFlow(library: Library([Self.photo]))
        let stack = builder.makeNavigation([builder.makePicker(for: flow, isRoot: true)], for: flow)
        flow.draft.items = [Self.photo]
        await flow.keeper.flush()
        #expect(store.media.debugWorking.isEmpty)
        #expect(flow.keeper.hasUnsavedWork, "but Cancel asks before dropping them")
        withExtendedLifetime(stack) {}
    }

    /// Pulled down from its top (#3279): the ✕'s own answer. Nothing picked,
    /// what the flow kept goes with it.
    @Test func aPullOnTheGalleryAsksWhenSomethingIsPicked() throws {
        let builder = builder()
        let flow = builder.makeFlow(library: Library([Self.photo]))
        let picker = builder.makePicker(for: flow, isRoot: true)
        let stack = builder.makeNavigation([picker], for: flow)
        #expect(stack.transitioningDelegate is PagePullDismissal)
        // The stack takes UIKit's back swipe to hold it to the edge, and took
        // the pull's finger with it.
        let pull = try #require(stack.view.gestureRecognizers?.first { $0 is PagePullPan })
        #expect(pull.delegate is PagePullDismissal)
        #expect(picker.pagePull == .closes)
        flow.draft.items = [Self.photo]
        #expect(picker.pagePull == .asks)
        flow.draft.items = []
        picker.pagePullDidClose()
        #expect(!flow.keeper.hasUnsavedWork)
        withExtendedLifetime(stack) {}
    }

    /// The camera's vertical drags are its own.
    @Test func theCameraIsNotPulled() {
        let builder = builder()
        let flow = builder.makeFlow(library: Library([]))
        #expect(!(builder.makeCamera(for: flow) is any PagePullClosing))
    }

    // MARK: - Leaving

    private func present(_ screen: UIViewController) -> (window: UIWindow, root: UIViewController) {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = screen
        window.isHidden = false
        window.layoutIfNeeded()
        return (window, screen)
    }

    @Test func leavingWithWorkAsks() async throws {
        let (flow, stack) = flow(builder(), Library([Self.photo]), items: [Self.photo])
        let (window, _) = present(stack)
        defer { window.isHidden = true }

        flow.keeper.leave()

        let sheet = try #require(stack.presentedViewController as? UIAlertController)
        #expect(sheet.actions.map(\.title) == ["Save Draft", "Discard", "Keep Editing"])
        #expect(sheet.actions[1].style == .destructive)
    }

    /// A saved draft opened and left as it was asks nothing; changed, what
    /// would be lost is the changes, and the sheet says so.
    @Test func leavingASavedDraftAsksOnlyWhenItChanged() async throws {
        let library = Library([Self.photo])
        let builder = builder()
        await flow(builder, library, items: [Self.photo]).flow.keeper.setAside()
        let restored = try await reopen(#require(store.media.drafts.first?.id), library)
        let stack = builder.makeNavigation(builder.screens(of: restored), for: restored.flow)
        let (window, _) = present(stack)
        defer { window.isHidden = true }
        #expect(!restored.flow.keeper.hasUnsavedWork)

        restored.flow.draft.caption = "Changed"
        restored.flow.keeper.leave()

        let sheet = try #require(stack.presentedViewController as? UIAlertController)
        #expect(sheet.actions.map(\.title) == ["Save Draft", "Discard Changes", "Keep Editing"])
    }

    @Test func savingReplacesTheDraftThatWasOpened() async throws {
        let library = Library([Self.photo])
        await flow(builder(), library, items: [Self.photo]).flow.keeper.setAside()
        let id = try #require(store.media.drafts.first?.id)
        let restored = try await reopen(id, library)
        restored.flow.draft.caption = "Second thoughts"

        await restored.flow.keeper.setAside()

        #expect(store.media.drafts.map(\.id) == [id])
        #expect(store.media.drafts.first?.text == "Second thoughts")
    }

    // MARK: - Words that did not go out (#3107)

    /// Kept by the outbox, taken up on the Text Post page as a text draft.
    @Test func aTextPostThatDidNotGoOpensAsATextDraft() async throws {
        let composer = Composer(failures: 1)
        let builder = builder(composer)
        let place = PostPlaceChoice(place: PostPlace(latitude: 48.85, longitude: 2.35), level: .city)
        try await builder.outbox.take("Only words", voice: nil, place: place, as: nil)
        #expect(await settle { store.media.drafts.first?.publishFailure != nil })
        #expect(await composer.calls.map(\.place) == [place])
        let kept = try #require(store.media.drafts.first)
        #expect(kept.itemsText == "Text post" && kept.publishFailure == "the answer was lost")

        _ = try await builder.makeDraftViewController(kept.id)

        #expect(store.media.drafts.isEmpty)
        #expect(store.drafts.map(\.text) == ["Only words"])
        #expect(store.drafts.map(\.place) == [place], "it comes back somewhere else on the map")
    }

    // MARK: - The way in

    @Test func theDraftsButtonShowsHowManyThereAre() async throws {
        let builder = builder()
        let flow = builder.makeFlow(library: Library([Self.photo]))
        let picker = builder.makePicker(for: flow, isRoot: true)
        #expect(picker.navigationItem.rightBarButtonItems?.map(\.title) == ["Next", "Drafts"])

        store.save("Words")

        #expect(picker.navigationItem.rightBarButtonItems?.map(\.title) == ["Next", "Drafts (1)"])
    }
}
