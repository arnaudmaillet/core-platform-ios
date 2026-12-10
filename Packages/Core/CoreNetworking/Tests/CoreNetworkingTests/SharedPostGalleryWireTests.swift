import CoreContracts
import CoreModels
@testable import CoreNetworkingMocks
import Foundation
import Testing
@testable import CoreNetworking

/// A shared carousel's first pages on the provisional wire (#2820): up to
/// nine, each with its kind and still, in order; a message written before
/// them reads as unknown, and so does a stored preview.
struct SharedPostGalleryWireTests {
    private let author = SharedPostPreview.Author(
        profileID: ProfileID("prof-7"), handle: "lena", displayName: "Léna", avatarURL: nil, isFriend: false
    )

    private func carousel(pageCount: Int, pages: [SharedPostPreview.Media.Page]) -> SharedPost {
        .available(SharedPostPreview(postID: "post-g", author: author, content: .media(.init(
            kind: .carousel, coverURL: URL(string: "https://cdn.example/0.jpg"), pixelWidth: 1080, pixelHeight: 1350,
            pageCount: pageCount, pages: pages
        ))))
    }

    private func pages(_ count: Int) -> [SharedPostPreview.Media.Page] {
        (0..<count).map { index in
            SharedPostPreview.Media.Page(
                kind: index % 4 == 3 ? .video : .photo,
                thumbnailURL: URL(string: "https://cdn.example/\(index).jpg?w=1080&h=1350")
            )
        }
    }

    private func media(_ post: SharedPost?) -> SharedPostPreview.Media? {
        guard case .media(let media)? = post?.preview?.content else { return nil }
        return media
    }

    @Test func thePagesRideTheWireInOrderWithTheirKinds() {
        let post = carousel(pageCount: 12, pages: pages(9))
        var view = Chat_V1_MessageView()
        SharedPostWire.write(post, to: &view)
        let read = SharedPostWire.sharedPost(in: view)
        #expect(read == post)
        #expect(media(read)?.pages.map(\.kind) == [.photo, .photo, .photo, .video, .photo, .photo, .photo, .video, .photo])
        #expect(media(read)?.pageCount == 12)
    }

    /// A video page's preview sheet rides with its still (#2820, the owner
    /// 2026-12-10): the tile plays it. A photo never carries one, and a page
    /// written before sheets (`v:<still>`) still reads, sheetless.
    @Test func aVideoPagesSheetRidesTheWire() {
        let still = URL(string: "https://cdn.example/7.jpg?w=1080&h=1350")
        let sheeted = SharedPostPreview.Media.Page(kind: .video, thumbnailURL: still, previewSheetID: "clip-07-0")
        let encoded = SharedPostWire.encodePage(sheeted)
        #expect(encoded == "v@clip-07-0:https://cdn.example/7.jpg?w=1080&h=1350")
        #expect(SharedPostWire.decodePage(encoded) == sheeted)
        #expect(SharedPostWire.decodePage("v:https://cdn.example/7.jpg")?.previewSheetID == nil, "an old page")
        #expect(SharedPostWire.decodePage("p:https://cdn.example/1.jpg")?.kind == .photo)
        #expect(SharedPostWire.decodePage("x:nope") == nil)
        let photo = SharedPostPreview.Media.Page(kind: .photo, thumbnailURL: still, previewSheetID: "clip-07-0")
        #expect(photo.previewSheetID == nil, "a photo has no motion to sample")
        let post = carousel(pageCount: 3, pages: [photo, sheeted, photo])
        var view = Chat_V1_MessageView()
        SharedPostWire.write(post, to: &view)
        #expect(media(SharedPostWire.sharedPost(in: view))?.pages.map(\.previewSheetID) == [nil, "clip-07-0", nil])
    }

    /// The mock gives each video page its OWN clip's opening sheet, when the
    /// catalogue has one — every page, not only the post's first.
    @Test func theMockSheetsEveryVideoPageFromItsOwnClip() throws {
        let dataset = MockSocialDataset()
        let viewer = MockSocialDataset.viewerProfileID
        let videoURLs = dataset.shareGalleries.flatMap { [$0.media].compactMap { $0 } + $0.extraMedia }
            .map(\.url).filter(MockMediaFixtures.isVideoURL)
        let clips = videoURLs.compactMap(MockMediaFixtures.bakedClip(for:))
        try #require(!clips.isEmpty, "the demo galleries carry videos of baked clips")
        let catalogue = clips.map { "\($0)-0" }
        let sheeted = MockSharedPosts.corpus(
            dataset, previewSheets: catalogue, mayRead: { _, _ in true }, areFriends: { _, _ in false }
        )
        let sheetedID = try #require(sheeted.galleries[8])
        let gallery = try #require(media(sheeted.resolve(sheetedID, viewer)))
        #expect(gallery.pages.contains { $0.kind == .video }, "8 pages: some videos")
        for page in gallery.pages {
            #expect((page.kind == .video) == (page.previewSheetID != nil), "a video page has its sheet, a photo none")
        }
        let bare = MockSharedPosts.corpus(dataset, mayRead: { _, _ in true }, areFriends: { _, _ in false })
        let bareID = try #require(bare.galleries[8])
        let plain = try #require(media(bare.resolve(bareID, viewer)))
        #expect(plain.pages.allSatisfy { $0.previewSheetID == nil }, "no catalogue, no sheet")
    }

    @Test func nineAtMostAndNeverMoreThanThePostHolds() {
        #expect(media(carousel(pageCount: 12, pages: pages(12)))?.pages.count == 9)
        #expect(media(carousel(pageCount: 3, pages: pages(5)))?.pages.count == 3)
    }

    @Test func aPageWithoutItsStillKeepsItsPlace() {
        let post = carousel(pageCount: 2, pages: [
            .init(kind: .video, thumbnailURL: nil), .init(kind: .photo, thumbnailURL: URL(string: "https://cdn.example/1.jpg")),
        ])
        var view = Chat_V1_MessageView()
        SharedPostWire.write(post, to: &view)
        #expect(media(SharedPostWire.sharedPost(in: view))?.pages.first == .init(kind: .video, thumbnailURL: nil))
    }

    /// A message written before #2820: the cover and the count, no pages.
    @Test func anOldMessageHasNoPages() {
        let old = "cpshare://v1/media?id=post-g&k=carousel&c=https://cdn.example/0.jpg&w=1080&h=1350&n=3"
            + "&ai=prof-7&ah=lena&an=L&aa=&af=0"
        guard case .resolved(let post)? = SharedPostWire.decode(old) else {
            Issue.record("the old shape no longer reads")
            return
        }
        #expect(media(post)?.pageCount == 3)
        #expect(media(post)?.pages.isEmpty == true)
        #expect(SharedPostWire.decodePage("x:https://cdn.example/1.jpg") == nil, "an unknown page kind is skipped")
    }

    /// A preview stored before #2820 (the local cache) still decodes.
    @Test func aStoredPreviewWithoutPagesStillDecodes() throws {
        let json = #"{"kind":"carousel","coverURL":"https://cdn.example/0.jpg","pixelWidth":1080,"pixelHeight":1350,"pageCount":4}"#
        let decoded = try JSONDecoder().decode(SharedPostPreview.Media.self, from: Data(json.utf8))
        #expect(decoded.pageCount == 4)
        #expect(decoded.pages.isEmpty)
        let stored = try #require(media(carousel(pageCount: 4, pages: pages(4))))
        let again = try JSONDecoder().decode(SharedPostPreview.Media.self, from: JSONEncoder().encode(stored))
        #expect(again.pages == pages(4))
    }

    /// The mock serves a gallery's first pages, and seeds one past nine for
    /// the veil.
    @Test func theMockServesTheFirstNinePages() {
        let dataset = MockSocialDataset()
        let shared = MockSharedPosts.corpus(dataset, mayRead: { _, _ in true }, areFriends: { _, _ in false })
        let viewer = MockSocialDataset.viewerProfileID
        let small = media(shared.resolve(shared.seeds[.carousel] ?? "", viewer))
        #expect(small?.kind == .carousel)
        #expect((small?.pageCount ?? 0) <= 9)
        #expect(small?.pages.count == small?.pageCount)
        let large = media(shared.resolve(shared.seeds[.largeCarousel] ?? "", viewer))
        #expect((large?.pageCount ?? 0) > 9)
        #expect(large?.pages.count == 9)
        #expect(large?.pages.allSatisfy { $0.thumbnailURL != nil } == true)
        let photo = media(shared.resolve(shared.seeds[.photo] ?? "", viewer))
        #expect(photo?.pages.isEmpty == true, "a single photo carries no pages")
    }

    /// Galleries of every size to share (the owner, 2026-12-10): 2 to 10
    /// pages and 12, each readable and opening as a post, none in the feed.
    @Test func theMockSharesAGalleryOfEverySize() throws {
        let dataset = MockSocialDataset()
        let shared = MockSharedPosts.corpus(dataset, mayRead: { _, _ in true }, areFriends: { _, _ in false })
        let viewer = MockSocialDataset.viewerProfileID
        for count in Array(2...10) + [12] {
            let postID = try #require(shared.galleries[count], "no gallery of \(count) pages")
            let gallery = try #require(media(shared.resolve(postID, viewer)))
            #expect(gallery.pageCount == count)
            #expect(gallery.pages.count == min(count, 9))
            #expect(dataset.post(for: postID) != nil, "a tile opens its post")
        }
        let feed = Set(dataset.posts.map(\.postID))
        #expect(dataset.shareGalleries.allSatisfy { !feed.contains($0.postID) }, "share-only galleries stay out of the feed")
    }

    /// The conversations carry them, each older than the last message.
    @Test func conversationsCarryGalleriesOfSeveralSizes() {
        let galleries = Dictionary(uniqueKeysWithValues: (Array(2...10) + [12]).map { ($0, "post-g\($0)") })
        let shares = MockChatService.seededSharedPosts(
            in: "conv-0", seeds: [:], galleries: galleries, other: "other", viewer: "viewer", now: 1_000_000_000, minute: 60_000
        )
        let named = shares.compactMap { view -> String? in
            guard case .reference(let postID) = SharedPostWire.value(in: view) else { return nil }
            return postID
        }
        #expect(named == ["post-g2", "post-g5", "post-g7"])
        #expect(Set(shares.map(\.senderID)) == ["other", "viewer"], "sent and received")
    }
}
