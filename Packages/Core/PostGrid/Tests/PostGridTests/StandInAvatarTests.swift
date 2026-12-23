import CoreModels
import MediaCore
import MediaCoreFixtures
import Testing
import UIKit
@testable import PostGrid

/// A card re-dated to the reading it stands in for (a text page's caption
/// card, its resting placeholder) keeps the author's picture.
///
/// ⚠️ **It used to lose it.** `overrideAgeText` reconfigured the author band
/// with no pipeline, which clears the picture and cannot load it back: the
/// card wore the author's INITIALS, then swapped to the photograph — read on
/// device as the avatar reloading.
@MainActor
struct StandInAvatarTests {
    private static let avatar = URL(string: "https://example.test/yuki.jpg")!

    private static func post() -> GalleryPost {
        GalleryPost(
            id: PostID("p"), kind: .text, isRepost: false,
            thumbnailURL: nil, caption: "Third coffee.", publishedAtMS: 0,
            authorID: ProfileID("yuki"), authorName: "Yuki", authorHandle: "yuki.snow",
            authorAvatarURL: avatar, reactionCount: 1, commentCount: 1
        )
    }

    @Test func aRedatedStandInKeepsTheAuthorsPicture() async {
        let pipeline = ImagePipeline(fetcher: PlaceholderImageFetcher())
        pipeline.store(UIImage(systemName: "person.fill")!, for: Self.avatar)
        let card = PostGridListRowCell(frame: CGRect(x: 0, y: 0, width: 343, height: 200))
        card.configure(with: Self.post(), imagePipeline: pipeline)
        #expect(card.authorBandShowsPicture, "guard: a cached picture draws at configure")

        card.overrideAgeText("7m")

        #expect(card.authorBandShowsPicture, "re-dating the stand-in dropped the picture for the initials")
        #expect(card.authorBand.model?.age == "7m")
    }
}
