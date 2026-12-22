import CoreModels
import CoreStorage
import EntityStore
import Foundation
import MediaCore
import MediaCoreFixtures
import PostGrid
import Testing
import UIKit
@testable import PostSurfaces

/// The author's own restricted post says so in EVERY shape a grid draws it as
/// (#3112): a mosaic tile, a half-width card in a pair, a list's row. The pair
/// was the one forgotten first, and a profile draws its media posts in pairs.
@MainActor
struct PostStandingCardsTests {
    private let id = PostID("p1")

    private func post() -> GalleryPost {
        GalleryPost(
            id: id, kind: .photo, isRepost: false, thumbnailURL: URL(string: "https://example.com/p1.jpg"),
            aspectRatio: 0.75, caption: "words", publishedAtMS: 0, authorID: ProfileID("me"), authorName: "Me",
            authorHandle: "me", reactionCount: 3
        )
    }

    private func staking(_ entities: EntityStore) -> PostCardStaking {
        let defaults = UserDefaults(suiteName: "post-standing-cards-\(UUID().uuidString)")!
        return PostCardStaking(
            wallet: WalletStore(defaults: defaults, scope: StorageScope()), entities: entities,
            saves: PostBookmarkStore(scope: StorageScope())
        )
    }

    @Test func everyShapeAGridBindsSaysIt() {
        let pipeline = ImagePipeline(fetcher: PlaceholderImageFetcher())
        let tile = PostGridTileCell(frame: CGRect(x: 0, y: 0, width: 130, height: 130))
        tile.configure(with: post(), imagePipeline: pipeline)
        let pair = PostShelfMediaCardCell(frame: CGRect(x: 0, y: 0, width: 160, height: 213))
        pair.configure(with: post(), imagePipeline: pipeline)
        let row = PostGridListRowCell(frame: CGRect(x: 0, y: 0, width: 367, height: 500))
        row.configure(with: post(), imagePipeline: pipeline)
        for cell in [tile, pair, row] as [UICollectionViewCell] {
            #expect(cell is any PostStandingShowing, "\(type(of: cell)) says nothing of a restricted post")
        }
    }

    @Test func aPairedCardWearsTheMarkDimsAndSaysIt() {
        let entities = EntityStore()
        let staking = staking(entities)
        let card = PostShelfMediaCardCell(frame: CGRect(x: 0, y: 0, width: 160, height: 213))
        card.configure(with: post(), imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()))
        staking.bindReadout(card, to: id)
        let bare = card.subviews.count
        #expect(card.accessibilityValue == nil)

        entities.setStanding(.removed, for: id)
        #expect(card.subviews.count == bare + 1)
        #expect(card.contentView.alpha < 0.5)
        #expect(card.alpha == 1, "the flights read the cell's own alpha")
        #expect(card.accessibilityValue == "Removed. Only you can see it.")

        entities.setStanding(.limited, for: id)
        #expect(card.contentView.alpha == 1)

        card.prepareForReuse()
        #expect(card.accessibilityValue == nil)
        let marks = Array(card.subviews.dropFirst(bare))
        #expect(marks.allSatisfy { $0.isHidden })
    }
}
