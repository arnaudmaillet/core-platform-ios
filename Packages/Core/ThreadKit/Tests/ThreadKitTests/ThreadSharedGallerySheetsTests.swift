import CoreModels
import MediaCore
import Testing
import UIKit
@testable import ThreadKit

/// A shared gallery's video tiles play their preview sheets only while the
/// gallery is the conversation's live media (#2820, the owner 2026-12-10):
/// never live yet, nothing loads; live, they load; off the screen, they go.
@MainActor
struct ThreadSharedGallerySheetsTests {
    /// Counts the sheets asked for; has none to give.
    private final class Sheets: AnimatedIconProviding {
        var asked: [String] = []
        func cached(_ id: String) -> AnimatedIconArt? { nil }
        func art(for id: String) async throws -> AnimatedIconArt {
            asked.append(id)
            throw CancellationError()
        }
    }

    private func gallery() -> SharedPost {
        let pages = (0..<4).map { index in
            SharedPostPreview.Media.Page(
                kind: index % 2 == 1 ? .video : .photo,
                thumbnailURL: URL(string: "https://cdn.example/\(index).jpg"),
                previewSheetID: index % 2 == 1 ? "clip-\(index)-0" : nil
            )
        }
        let author = SharedPostPreview.Author(
            profileID: ProfileID("prof-a"), handle: "a", displayName: "A", avatarURL: nil, isFriend: false
        )
        return .available(SharedPostPreview(
            postID: "post-g", author: author,
            content: .media(SharedPostPreview.Media(kind: .carousel, coverURL: nil, pageCount: 4, pages: pages)),
            publishedAt: nil
        ))
    }

    @Test func theSheetsWaitUntilTheGalleryIsLive() async {
        let view = ThreadSharedPostView()
        let sheets = Sheets()
        view.configure(gallery(), pipeline: nil, previewSheets: sheets)
        #expect(view.galleryHasSheets, "video tiles with sheets: a candidate")
        await Task.yield()
        #expect(sheets.asked.isEmpty, "never live: nothing loads")

        view.setGallerySheetsLive(true)
        for _ in 0..<50 where Set(sheets.asked).count < 2 { try? await Task.sleep(for: .milliseconds(20)) }
        #expect(Set(sheets.asked) == ["clip-1-0", "clip-3-0"], "live: each video tile asks for its own (\(sheets.asked))")
        #expect(view.debugGallerySheetsLive)

        view.setGallerySheetsLive(false)
        #expect(!view.debugGallerySheetsLive, "another bubble live: held")
        view.unloadGallerySheets()
        #expect(!view.debugGallerySheetsLive, "off the screen: let go")
    }
}
