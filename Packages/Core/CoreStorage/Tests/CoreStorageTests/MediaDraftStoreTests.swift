import Foundation
import Testing
import TestSupport
@testable import CoreStorage

/// Media drafts on disk (#3106): what is saved, what is only being made, whose
/// it is, and what becomes of the files.
@MainActor
struct MediaDraftStoreTests {
    private let name = "media-drafts-test-\(UUID().uuidString)"
    private let scope = StorageScope(owner: .member(account: "acc", profile: "one"))

    private func makeStore() -> MediaDraftStore { MediaDraftStore(name: name, scope: scope) }

    private func file(_ bytes: Int = 64) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "draft-source-\(UUID().uuidString).mov")
        try Data(repeating: 7, count: bytes).write(to: url)
        return url
    }

    private func page(_ text: String, files: [URL] = [], videos: Int = 1) -> MediaDraftPage {
        MediaDraftPage(
            content: Data(text.utf8),
            files: files.map { .init(source: $0, name: $0.lastPathComponent) },
            text: text, videoCount: videos
        )
    }

    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    // MARK: - Saving

    @Test func aSavedDraftOutlivesItsSourcesAndTheStore() async throws {
        let store = makeStore()
        let source = try file()
        let work = store.begin()
        try await work.write(page("Sunday", files: [source]))
        let id = try await work.save(keeping: [source.lastPathComponent])
        try FileManager.default.removeItem(at: source)

        let reopened = makeStore()

        let draft = try #require(reopened.drafts.first)
        #expect(draft.id == id)
        #expect(draft.text == "Sunday")
        #expect(draft.itemsText == "1 video")
        #expect(draft.byteCount == 64)
        let folder = reopened.folder(of: id)
        #expect(try folder.content() == Data("Sunday".utf8))
        #expect(exists(folder.file(named: source.lastPathComponent)), "the take went with its temporary file")
    }

    @Test func savingAgainReplacesTheDraftItWasOpenedFromAndDropsWhatItNoLongerUses() async throws {
        let store = makeStore()
        let old = try file(), new = try file()
        let first = store.begin()
        try await first.write(page("First", files: [old]))
        let id = try await first.save(keeping: [old.lastPathComponent])

        let again = try await store.open(id)
        try await again.write(page("Second", files: [new]))
        #expect(store.drafts.map(\.text) == ["First"], "a draft changed before it was saved")
        try await again.save(keeping: [new.lastPathComponent])

        #expect(store.drafts.map(\.text) == ["Second"])
        #expect(store.drafts.map(\.id) == [id])
        #expect(!exists(store.folder(of: id).file(named: old.lastPathComponent)), "the replaced file stayed")
        #expect(exists(store.folder(of: id).file(named: new.lastPathComponent)))
    }

    @Test func throwingChangesAwayLeavesTheDraftAsItWas() async throws {
        let store = makeStore()
        let first = store.begin()
        try await first.write(page("First"))
        let id = try await first.save(keeping: [])

        let again = try await store.open(id)
        try await again.write(page("Second"))
        await again.discard()

        #expect(store.drafts.map(\.text) == ["First"])
        #expect(store.unfinished == nil)
    }

    // MARK: - Publishing

    /// The draft goes once the post is out, never before; the files its
    /// screens still read go with the last of them.
    @Test func aPublishedPostTakesItsDraftWithIt() async throws {
        let store = makeStore()
        let source = try file()
        let first = store.begin()
        try await first.write(page("Out", files: [source]))
        let id = try await first.save(keeping: [source.lastPathComponent])

        var work: MediaDraftWork? = try await store.open(id)
        try await work?.write(page("Out", files: [source]))
        #expect(store.drafts.count == 1, "the draft went before the post was out")
        let folder = try #require(work?.folder)

        await work?.published()
        #expect(store.drafts.isEmpty)
        #expect(exists(folder.file(named: source.lastPathComponent)), "a file still being read was deleted")

        work = nil
        #expect(await settle { !exists(folder.url) }, "a published post left its files behind")
        #expect(store.unfinished == nil, "a published post was offered back")
    }

    /// The keys live beside the post, and come back with it (#3107).
    @Test func thePublishKeysAreKeptBesideTheDraft() async throws {
        let store = makeStore()
        let work = store.begin()
        try await work.write(page("Keyed"))
        await work.writePublishKeys(Data("keys".utf8))
        try await work.write(page("Keyed, revised"))
        let id = try await work.save(keeping: [])

        let relaunched = makeStore()
        #expect(relaunched.folder(of: id).publishKeys() == Data("keys".utf8))
        // Its launch sweep doesn't know the first store's live work: done
        // before the draft is opened again, or it takes the copy away.
        await relaunched.waitForDisk()
        let reopened = try await store.open(id)
        #expect(reopened.folder.publishKeys() == Data("keys".utf8))
    }

    /// On its way out, a post is neither a draft to open nor one to continue;
    /// not sent, it is the draft it was, with the reason.
    @Test func aPostOnItsWayIsNoDraft() async throws {
        let store = makeStore()
        let kept = try file(), dropped = try file()
        let first = store.begin()
        try await first.write(page("Going", files: [kept, dropped]))
        let id = try await first.save(keeping: [kept.lastPathComponent, dropped.lastPathComponent])

        let work = try await store.open(id)
        try await work.beginPublishing(keeping: [kept.lastPathComponent])
        #expect(store.drafts.isEmpty, "it could be opened, and posted twice")
        #expect(store.unfinished == nil)
        #expect(work.id == id && work.summary?.text == "Going")
        #expect(work.owner == .member(account: "acc", profile: "one"))

        try await work.save(failure: "Lost")
        #expect(store.drafts.map(\.publishFailure) == ["Lost"])
        #expect(store.drafts.map(\.id) == [id])
        #expect(exists(store.folder(of: id).file(named: kept.lastPathComponent)))
        #expect(!exists(store.folder(of: id).file(named: dropped.lastPathComponent)))

        // Changed and saved again, it is a draft like any other.
        let again = try await store.open(id)
        try await again.write(page("Changed"))
        try await again.save()
        #expect(store.drafts.first?.text == "Changed")
        #expect(store.drafts.first?.publishFailure == nil)
    }

    /// The app died while a post was going out: the next launch knows it was,
    /// and does not take it for a post being made.
    @Test func aPublishCutShortIsKnownAtTheNextLaunch() async throws {
        let store = makeStore()
        let work = store.begin()
        try await work.write(page("Cut"))
        await work.writePublishKeys(Data("keys".utf8))
        try await work.beginPublishing()

        let next = makeStore()

        #expect(next.unfinished == nil)
        #expect(next.drafts.isEmpty)
        let summary = try #require(next.interruptedPublishes.first)
        #expect(next.interruptedPublishes.count == 1 && summary.text == "Cut")
        let taken = next.continuePublish(summary)
        #expect(next.interruptedPublishes.isEmpty, "taken up twice")
        #expect(taken.folder.publishKeys() == Data("keys".utf8))
        withExtendedLifetime(work) {}
    }

    /// A video made ready for a publish waits with the post that failed, a
    /// launch and a retry later too, and only with it (#3158).
    @Test func aPreparedVideoWaitsWithItsPostAndNoLonger() async throws {
        let store = makeStore()
        let work = store.begin()
        try await work.write(page("Cut"))
        try await work.beginPublishing()
        let made = try file()
        let kept = try #require(await work.keepPrepared(made, as: "film.mp4"))
        #expect(exists(kept) && !exists(made) && kept == work.folder.prepared(named: "film.mp4"))
        let isBackedUp = try root.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup != true
        #expect(kept.path.hasPrefix(root.path) && !isBackedUp)

        let id = try await work.save(failure: "Lost")
        #expect(exists(makeStore().folder(of: id).prepared(named: "film.mp4")))
        #expect(store.drafts.first?.byteCount == 64)
        #expect(await work.keepPrepared(try file(), as: "late.mp4") == nil, "a post put back took a file")

        // Tried again, then taken back: a draft like any other.
        let again = try await store.open(id)
        try await again.beginPublishing()
        #expect(exists(again.folder.prepared(named: "film.mp4")))
        try await again.save()
        #expect(!exists(store.folder(of: id).prepared(named: "film.mp4")))
        #expect(store.drafts.first?.byteCount == 0)
    }

    @Test func theVideosAPostNoLongerHasGo() async throws {
        let store = makeStore()
        let work = store.begin()
        try await work.write(page("Edited"))
        for name in ["one.mp4", "two.mp4"] { _ = await work.keepPrepared(try file(), as: name) }

        await work.keepOnlyPrepared(["two.mp4"])

        #expect(!exists(work.folder.prepared(named: "one.mp4")) && exists(work.folder.prepared(named: "two.mp4")))
    }

    // MARK: - Deleting

    @Test func aDeletedDraftFreesItsFiles() async throws {
        let store = makeStore()
        let source = try file(4096)
        let work = store.begin()
        try await work.write(page("Gone", files: [source]))
        let id = try await work.save(keeping: [source.lastPathComponent])
        #expect(store.byteCount == 4096)
        let folder = store.folder(of: id)

        let removal = store.remove([id])
        #expect(store.drafts.isEmpty)
        #expect(store.byteCount == 0)
        removal.commit()
        await store.waitForDisk()

        #expect(!exists(folder.url))
        #expect(try Self.files(under: root).isEmpty, "a deleted draft left something on the device")
    }

    @Test func undoPutsADeletedDraftBackWhole() async throws {
        let store = makeStore()
        let source = try file()
        let work = store.begin()
        try await work.write(page("Back", files: [source]))
        let id = try await work.save(keeping: [source.lastPathComponent])

        let removal = store.remove([id])
        removal.undo()

        #expect(store.drafts.map(\.text) == ["Back"])
        #expect(exists(store.folder(of: id).file(named: source.lastPathComponent)))
    }

    /// An app killed while "Undo" was up deleted the draft all the same.
    @Test func theNextLaunchFreesWhatNobodyTookBack() async throws {
        let store = makeStore()
        let work = store.begin()
        try await work.write(page("Gone", files: [try file()]))
        let id = try await work.save(keeping: [])
        _ = store.remove([id])

        let next = makeStore()
        await next.waitForDisk()

        #expect(next.drafts.isEmpty)
        #expect(try Self.files(under: root).isEmpty)
    }

    // MARK: - Profiles

    @Test func aDraftNeverShowsUnderAnotherProfile() async throws {
        let store = makeStore()
        let mine = store.begin()
        try await mine.write(page("Mine"))
        try await mine.save(keeping: [])
        let unfinished = store.begin()
        try await unfinished.write(page("Mine too"))

        scope.owner = .member(account: "acc", profile: "two")

        #expect(store.drafts.isEmpty)
        #expect(store.unfinished == nil)
        // What the first profile was making lands with the first profile.
        try await unfinished.save(keeping: [])
        #expect(store.drafts.isEmpty, "a late save joined the other profile's drafts")
        let theirs = store.begin()
        try await theirs.write(page("Theirs"))
        try await theirs.save(keeping: [])
        #expect(store.drafts.map(\.text) == ["Theirs"])

        scope.owner = .guest
        #expect(store.drafts.isEmpty)
        scope.owner = .member(account: "acc", profile: "one")
        #expect(Set(store.drafts.map(\.text)) == ["Mine", "Mine too"])
    }

    @Test func undoAfterAChangeOfProfileGivesTheDraftBackToItsOwner() async throws {
        let store = makeStore()
        let work = store.begin()
        try await work.write(page("Mine"))
        let id = try await work.save(keeping: [])
        let removal = store.remove([id])

        scope.owner = .member(account: "acc", profile: "two")
        removal.undo()

        #expect(store.drafts.isEmpty)
        scope.owner = .member(account: "acc", profile: "one")
        #expect(store.drafts.map(\.text) == ["Mine"])
    }

    /// Right after a launch, or offline, the active profile is not known yet:
    /// what is made then is that profile's once it is, and no other's.
    @Test func aDraftMadeBeforeTheProfileIsKnownJoinsTheActiveOne() async throws {
        scope.owner = .member(account: "acc", profile: nil)
        let store = makeStore()
        let early = store.begin()
        try await early.write(page("Early"))
        let id = try await early.save(keeping: [])
        let changed = try await store.open(id)
        try await changed.write(page("Early, then changed"))

        scope.owner = .member(account: "acc", profile: "one")
        #expect(store.drafts.map(\.text) == ["Early"])
        // Saved over from the flow that was open meanwhile: still one draft.
        try await changed.save(keeping: [])
        #expect(store.drafts.map(\.text) == ["Early, then changed"])

        scope.owner = .member(account: "acc", profile: "two")
        #expect(store.drafts.isEmpty, "another profile of the account saw it")
    }

    // MARK: - The safety copy

    /// A process that dies runs no `deinit`: the copy is simply there at the
    /// next launch.
    @Test func aPostCutShortIsOfferedAtTheNextLaunch() async throws {
        let store = makeStore()
        let work = store.begin()
        try await work.write(page("Half done"))
        #expect(store.unfinished == nil, "a post still being made was offered")

        let next = makeStore()

        #expect(next.unfinished?.text == "Half done")
        #expect(next.drafts.isEmpty, "a safety copy showed as a draft")
        withExtendedLifetime(work) {}
    }

    @Test func aPostNobodySavedNorThrewAwayIsOfferedBack() async throws {
        let store = makeStore()
        var work: MediaDraftWork? = store.begin()
        try await work?.write(page("Closed by a route"))
        work = nil

        #expect(await settle { store.unfinished?.text == "Closed by a route" })
        let taken = try #require(store.continueUnfinished())
        #expect(store.unfinished == nil, "offered while it is being made")
        #expect(try taken.folder.content() == Data("Closed by a route".utf8))
    }

    /// Starting another post answers the offer: nothing is thrown away.
    @Test func beginningAnotherPostKeepsTheUnfinishedOneInTheDrafts() async throws {
        let saved = makeStore()
        let origin = saved.begin()
        try await origin.write(page("Saved"))
        let id = try await origin.save(keeping: [])
        let changed = try await saved.open(id)
        try await changed.write(page("Saved, then changed"))

        let next = makeStore()
        #expect(next.unfinished != nil)
        _ = next.begin()

        #expect(next.unfinished == nil)
        #expect(Set(next.drafts.map(\.text)) == ["Saved", "Saved, then changed"], "a draft was replaced unasked")
        withExtendedLifetime(changed) {}
    }

    /// A copy whose writer died before it was whole is nothing to offer.
    @Test func aCopyThatWasNeverWholeIsSwept() async throws {
        let store = makeStore()
        let work = store.begin()
        try await work.write(page("Whole"))
        try FileManager.default.removeItem(at: work.folder.url.appending(path: "summary.json"))

        let next = makeStore()
        await next.waitForDisk()

        #expect(next.unfinished == nil)
        #expect(!exists(work.folder.url))
    }

    private var root: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "MediaDrafts/\(name)")
    }

    private static func files(under url: URL) throws -> [String] {
        try FileManager.default.subpathsOfDirectory(atPath: url.path).filter { path in
            var isFolder: ObjCBool = false
            FileManager.default.fileExists(atPath: url.appending(path: path).path, isDirectory: &isFolder)
            return !isFolder.boolValue
        }
    }
}
