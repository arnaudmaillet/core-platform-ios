import CoreModels
import DesignSystem
import Foundation
import MediaPlayback
import PostGrid
import Testing
import TestSupport
import UIKit
@testable import Feed
@testable import PostSurfaces

/// "Save to Photos" on a post (#3111): which rows a post offers, what is asked
/// of the saver, and what the viewer is told.
@MainActor
struct PostSaveTests {
    // MARK: - The rows

    private static func photo(_ name: String = "a") -> GalleryPost.MediaPage {
        GalleryPost.MediaPage(thumbnailURL: URL(string: "https://example.test/\(name).jpg"))
    }

    private static func clip(_ name: String = "a.mp4") -> GalleryPost.MediaPage {
        GalleryPost.MediaPage(
            thumbnailURL: URL(string: "https://example.test/a.jpg"), videoURL: URL(string: "https://example.test/\(name)")
        )
    }

    private func titles(_ allowed: Bool?, _ pages: [GalleryPost.MediaPage], page: Int = 0) -> [String] {
        PostSaveOffer.rows(allowed: allowed, pages: pages, page: page).map(\.title)
    }

    @Test func onePhotographOrOneClipIsSavedByOneRow() {
        #expect(titles(true, [Self.photo()]) == ["Save to Photos"])
        #expect(titles(true, [Self.clip()]) == ["Save to Photos"])
    }

    @Test func aCollectionOffersThePageInFrontAndThemAll() {
        let pages = [Self.photo("a"), Self.clip(), Self.photo("c")]
        #expect(titles(true, pages) == ["Save this photo", "Save all (3)"])
        #expect(titles(true, pages, page: 1) == ["Save this video", "Save all (3)"])
        let rows = PostSaveOffer.rows(allowed: true, pages: pages, page: 2)
        #expect(rows.map(\.choice) == [.page(2), .all])
    }

    /// Refused, not known, or with nothing to save: no row at all.
    @Test func aRefusedPostHasNoRow() {
        #expect(titles(false, [Self.photo()]).isEmpty)
        #expect(titles(nil, [Self.photo()]).isEmpty)
        #expect(titles(true, []).isEmpty)
    }

    @Test func aClipServedOnlyAsAStreamOffersNoRowItCouldNotKeep() {
        #expect(titles(true, [Self.clip("master.m3u8")]).isEmpty)
        let mixed = [Self.photo(), Self.clip("master.m3u8")]
        #expect(titles(true, mixed) == ["Save this photo"], "the photograph still; not all")
        #expect(titles(true, mixed, page: 1).isEmpty)
    }

    /// Its author edits the caption (#3109): the post is still theirs to save,
    /// and still names its sound.
    @Test func anEditedCaptionLeavesWhatThePostAllows() {
        let sound = PostSoundReference(id: "post-7", origin: .reused)
        let post = Post(
            id: PostID("p"), authorID: ProfileID("a"), caption: "Before", attachments: [], publishedAt: .distantPast,
            allowsSaving: true, soundReference: sound, allowsSoundReuse: false
        )
        let edited = post.replacingCaption("After")
        #expect(edited.caption == "After")
        #expect(edited.allowsSaving == true)
        #expect(edited.soundReference == sound)
        #expect(edited.allowsSoundReuse == false)
    }

    // MARK: - The menu and the sheet

    private func gallery(allowsSaving: Bool?) -> GalleryPost {
        var post = GalleryPost(
            id: PostID("p1"), kind: .photo, isRepost: false, pages: [Self.photo("a"), Self.photo("b")],
            caption: "A morning", publishedAtMS: 1_800_000_000_000, authorID: ProfileID("ava")
        )
        post.allowsSaving = allowsSaving
        return post
    }

    /// A view under a window's trait, as a card stands in the app.
    private func anchor(_ saves: PostMediaSaves?) -> UIView {
        let view = UIView()
        view.traitOverrides.postMediaSaves = saves
        view.updateTraitsIfNeeded()
        return view
    }

    private func saveTitles(_ rows: [PostCardMenuAction]) -> [String] {
        rows.compactMap { if case .saveMedia(let title, _) = $0 { title } else { nil } }
    }

    @Test func aPostsMenuOffersTheSaveOnlyWhenItsAuthorAllowsIt() {
        let saves = PostMediaSaves(saver: Saver(), read: { _ in throw CancellationError() }, viewer: { nil })
        let view = anchor(saves)
        #expect(saveTitles(PostMenuRows(comment: {}).rows(for: gallery(allowsSaving: true), anchor: view))
            == ["Save this photo", "Save all (2)"])
        #expect(saveTitles(PostMenuRows(comment: {}).rows(for: gallery(allowsSaving: false), anchor: view)).isEmpty)
        #expect(saveTitles(PostMenuRows(comment: {}).rows(for: gallery(allowsSaving: nil), anchor: view)).isEmpty)
    }

    @Test func whereNobodySavesNoRowShows() {
        #expect(saveTitles(PostMenuRows(comment: {}).rows(for: gallery(allowsSaving: true), anchor: anchor(nil))).isEmpty)
    }

    /// A card's share hands over the post, never the file behind it.
    @Test func aCardSharesItsPostsLinkNeverItsMediasAddress() {
        let shared = PostMenuRows.shareItems(for: gallery(allowsSaving: false))
        let links = shared.compactMap { $0 as? URL }.map(\.absoluteString)
        #expect(links == ["https://core-platform.click/p/p1"])
        #expect(shared.first as? String == "A morning")
    }

    @Test func thePostsShareSheetFollowsTheSameRule() {
        let screen = UIViewController()
        screen.traitOverrides.postMediaSaves = PostMediaSaves(
            saver: Saver(), read: { _ in throw CancellationError() }, viewer: { nil }
        )
        screen.view.updateTraitsIfNeeded()
        screen.updateTraitsIfNeeded()
        func chips(_ allowed: Bool?) -> [String] {
            let model = GalleryPostProjection.seedModel(from: gallery(allowsSaving: allowed))
            return SnapPostSaving.actions(for: model, page: 1, on: screen).map(\.title)
        }
        #expect(chips(true) == ["Save this photo", "Save all (2)"])
        #expect(chips(false).isEmpty)
        #expect(chips(nil).isEmpty)
    }

    // MARK: - What is asked of the saver

    private static func entry(
        by author: String = "ava", allowsSaving: Bool? = true, sound: PostSoundReference? = nil,
        attachments: [(url: String, mime: String)] = [("https://example.test/a.mp4", "video/mp4")]
    ) -> FeedEntry {
        FeedEntry(
            post: Post(
                id: PostID("p1"), authorID: ProfileID(author), caption: "",
                attachments: attachments.map {
                    MediaAttachment(
                        url: URL(string: $0.url), thumbnailURL: URL(string: "https://example.test/small.jpg"),
                        mimeType: $0.mime, pixelWidth: 100, pixelHeight: 100
                    )
                },
                publishedAt: Date(timeIntervalSince1970: 0), allowsSaving: allowsSaving, soundReference: sound
            ),
            author: AuthorSummary(id: ProfileID(author), handle: author, displayName: author, avatarURL: nil)
        )
    }

    /// The sound stays only when it is known to be the author's own.
    @Test func theSoundStaysOnlyWhenItIsKnownToBeTheAuthors() throws {
        func keeps(_ sound: PostSoundReference?, isOwn: Bool = false) throws -> Bool {
            try PostSaveOrder.make(.page(0), of: Self.entry(sound: sound), isOwn: isOwn).keepsSound
        }
        #expect(try keeps(PostSoundReference(id: "s", origin: .original)))
        #expect(try !keeps(PostSoundReference(id: "s", origin: .reused)))
        #expect(try !keeps(nil), "nobody said: without")
        #expect(try keeps(nil, isOwn: true))
    }

    @Test func onlySomeoneElsesPostWearsItsAuthorsCredit() throws {
        let theirs = try PostSaveOrder.make(.page(0), of: Self.entry(), isOwn: false)
        #expect(theirs.credit == MediaCredit(handle: "ava"))
        let own = try PostSaveOrder.make(.page(0), of: Self.entry(allowsSaving: false), isOwn: true)
        #expect(own.credit == nil)
    }

    /// The picture itself, not the thumbnail a tile draws.
    @Test func aPhotographIsAskedAtItsOwnAddress() throws {
        let entry = Self.entry(attachments: [("https://example.test/full.jpg", "image/jpeg")])
        let order = try PostSaveOrder.make(.all, of: entry, isOwn: false)
        #expect(order.pieces == [.picture(URL(string: "https://example.test/full.jpg")!)])
    }

    // MARK: - The save

    /// Answers as told, and keeps what it was asked.
    private final class Saver: MediaSaving, @unchecked Sendable {
        private let lock = NSLock()
        private let grants: Bool
        private let leavesSoundOut: Bool
        private let waits: Bool
        private var _orders: [MediaSaveOrder] = []
        var orders: [MediaSaveOrder] { lock.withLock { _orders } }

        init(grants: Bool = true, leavesSoundOut: Bool = false, waits: Bool = false) {
            self.grants = grants
            self.leavesSoundOut = leavesSoundOut
            self.waits = waits
        }

        func requestAccess() async -> Bool { grants }

        func save(
            _ order: MediaSaveOrder, progress: @escaping @Sendable (Double) -> Void
        ) async throws -> MediaSaveReceipt {
            lock.withLock { _orders.append(order) }
            progress(0.5)
            if waits { try await Task.sleep(for: .seconds(60)) }
            return MediaSaveReceipt(count: order.pieces.count, leftSoundOut: leavesSoundOut)
        }
    }

    private func screen() -> (UIViewController, UIWindow) {
        let screen = UIViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = screen
        window.makeKeyAndVisible()
        return (screen, window)
    }

    @Test func aSaveReadsThePostAgainThenSaysItIsDone() async {
        let (screen, window) = screen()
        defer { window.isHidden = true }
        let saver = Saver(leavesSoundOut: true)
        var read: [PostID] = []
        let saves = PostMediaSaves(saver: saver, read: { id in
            read.append(id)
            return Self.entry()
        }, viewer: { ProfileID("me") })

        let run = saves.save(.page(0), of: PostID("p1"), from: screen, progress: .onControl)
        await run.finished()

        #expect(run.state == .saved)
        #expect(read == [PostID("p1")])
        #expect(saver.orders.count == 1)
        #expect(saves.debugLastMessage == "Saved to Photos, without the sound")
        #expect(saves.run(of: .page(0), for: PostID("p1")) == nil)
    }

    /// The author changed their mind after the row was drawn.
    @Test func aPostRefusedSinceItsRowWasDrawnIsNotSaved() async {
        let (screen, window) = screen()
        defer { window.isHidden = true }
        let saver = Saver()
        let saves = PostMediaSaves(
            saver: saver, read: { _ in Self.entry(allowsSaving: false) }, viewer: { ProfileID("me") }
        )
        let run = saves.save(.all, of: PostID("p1"), from: screen, progress: .onControl)
        await run.finished()
        #expect(run.state == .ended)
        #expect(saver.orders.isEmpty)
        #expect(saves.debugLastMessage == "This post can't be saved")
    }

    @Test func aStoppedSaveEndsWithoutAWord() async {
        let (screen, window) = screen()
        defer { window.isHidden = true }
        let saver = Saver(waits: true)
        let saves = PostMediaSaves(saver: saver, read: { _ in Self.entry() }, viewer: { nil })
        let run = saves.save(.all, of: PostID("p1"), from: screen, progress: .onControl)
        #expect(saves.save(.all, of: PostID("p1"), from: screen, progress: .onControl) === run, "one save, not two")
        await settle { saver.orders.count == 1 }
        run.cancel()
        await run.finished()
        #expect(run.state == .ended)
        #expect(saves.debugLastMessage == nil)
    }

    @Test func refusedAccessSaysHowToTurnItOn() async throws {
        let (screen, window) = screen()
        defer { window.isHidden = true }
        let saver = Saver(grants: false)
        let saves = PostMediaSaves(saver: saver, read: { _ in Self.entry() }, viewer: { nil })
        await saves.save(.all, of: PostID("p1"), from: screen, progress: .onControl).finished()
        #expect(saver.orders.isEmpty)
        let alert = try #require(screen.presentedViewController as? UIAlertController)
        #expect(alert.message?.contains("Settings") == true)
        #expect(alert.actions.map(\.title) == ["Not now", "Settings"])
    }

    @Test func theWordsCountWhatWasSaved() {
        #expect(PostMediaSaves.words(for: MediaSaveReceipt(count: 1, leftSoundOut: false)) == "Saved to Photos")
        #expect(PostMediaSaves.words(for: MediaSaveReceipt(count: 5, leftSoundOut: false)) == "5 saved to Photos")
    }

    // MARK: - Kept on the device

    @Test func aPostKeptOnTheDeviceKeepsItsAuthorsAnswer() {
        for allowed in [true, false] {
            let post = Self.entry(allowsSaving: allowed, sound: PostSoundReference(id: "s", origin: .reused)).post
            let kept = FeedRepository.makePost(from: FeedLocalCache.postView(from: post))
            #expect(kept.allowsSaving == allowed)
            #expect(kept.soundReference == post.soundReference)
        }
        let unknown = FeedRepository.makePost(from: FeedLocalCache.postView(from: Self.entry(allowsSaving: nil).post))
        #expect(unknown.allowsSaving == false, "not known is not a yes")
    }
}
