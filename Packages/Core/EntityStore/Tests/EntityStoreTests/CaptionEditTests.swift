import CoreModels
import Foundation
import Testing
@testable import EntityStore

/// A caption edited by its author reaches every screen at once, holds against
/// the copies still saying the old words, and goes back when the server refuses
/// it (#3109).
@MainActor
struct CaptionEditTests {
    private let id = PostID("p1")

    private func entry(_ caption: String) -> FeedEntry {
        let author = AuthorSummary(id: ProfileID("me"), handle: "me", displayName: "Me", avatarURL: nil)
        let media = MediaAttachment(
            url: URL(string: "https://cdn/1.jpg"), thumbnailURL: nil, mimeType: "image/jpeg",
            pixelWidth: 4, pixelHeight: 5, assetID: "asset-1"
        )
        return FeedEntry(
            post: Post(id: id, authorID: author.id, caption: caption, attachments: [media], publishedAt: Date(timeIntervalSince1970: 0)),
            author: author, likeCount: 7
        )
    }

    @Test func anEditIsToldAndChangesOnlyTheWords() {
        let store = EntityStore()
        store.upsert([entry("old")])
        var heard: [String?] = []
        let observation = store.observePost(id) { id in heard.append(store.post(id)?.post?.caption) }

        store.editCaption("new", of: id)

        #expect(heard == ["new"])
        #expect(store.post(id)?.likeCount == 7)
        #expect(store.post(id)?.post?.attachments == entry("old").post.attachments)
        withExtendedLifetime(observation) {}
    }

    /// A page asked for before the edit landed still carries the old words.
    @Test func aPageReadBeforeTheEditDoesNotPutTheOldWordsBack() {
        let store = EntityStore()
        store.upsert([entry("old")])
        store.editCaption("new", of: id)
        store.upsert([entry("old")])
        #expect(store.post(id)?.post?.caption == "new")
        #expect(store.withCaptionEdit(entry("old")).post.caption == "new")
    }

    /// A gallery's post the store holds only a count for: the edit is known
    /// all the same, for the screens drawing their own copy.
    @Test func aPostTheStoreNeverLoadedCarriesItsEdit() {
        let store = EntityStore()
        store.mergeCounts([id: PostCounts(likes: 3)])
        store.editCaption("new", of: id)
        #expect(store.post(id)?.post == nil)
        #expect(store.post(id)?.captionEdit == CaptionEdit(text: "new", holds: true))
    }

    /// Refused: the old words are back, and the next page read is believed —
    /// a save whose answer was lost may have landed after all.
    @Test func aRefusedEditGoesBackAndStopsHolding() {
        let store = EntityStore()
        store.upsert([entry("old")])
        store.editCaption("new", of: id)
        store.revertCaption(to: "old", of: id)
        #expect(store.post(id)?.post?.caption == "old")
        #expect(store.withCaptionEdit(entry("from the server")).post.caption == "from the server")
        store.upsert([entry("from the server")])
        #expect(store.post(id)?.post?.caption == "from the server")
    }

    @Test func theNextViewerKnowsNothingOfTheEdit() {
        let store = EntityStore()
        store.editCaption("new", of: id)
        store.viewerDidChange()
        #expect(store.post(id) == nil)
        #expect(store.withCaptionEdit(entry("old")).post.caption == "old")
    }
}
