import CoreModels
import CoreStorage
import EntityStore
import Foundation
import MediaCore
import MediaCoreFixtures
import Testing
import UIKit
@testable import PostGrid

/// The author's own limited, age-restricted or removed post says so on its
/// tile and its card (#3112), from the app's store, which holds a standing for
/// no one else's.
@MainActor
struct PostStandingTests {
    private let id = PostID("p1")

    private func post(_ kind: GalleryPost.Kind = .photo) -> GalleryPost {
        GalleryPost(
            id: id, kind: kind, isRepost: false, thumbnailURL: URL(string: "https://example.com/p1.jpg"),
            caption: "words", publishedAtMS: 0, authorID: ProfileID("me"), authorName: "Me", authorHandle: "me",
            reactionCount: 3
        )
    }

    private func staking(_ entities: EntityStore) -> PostCardStaking {
        let defaults = UserDefaults(suiteName: "post-standing-\(UUID().uuidString)")!
        return PostCardStaking(
            wallet: WalletStore(defaults: defaults, scope: StorageScope()), entities: entities,
            saves: PostBookmarkStore(scope: StorageScope())
        )
    }

    private func label(in view: UIView) -> PostStandingLabel? {
        if let label = view as? PostStandingLabel { return label.isHidden ? nil : label }
        return view.subviews.lazy.compactMap { self.label(in: $0) }.first
    }

    private func mark(on tile: PostGridTileCell) -> PostStandingMark? {
        tile.subviews.lazy.compactMap { $0 as? PostStandingMark }.first { !$0.isHidden }
    }

    // MARK: - The tile

    @Test func aTileWearsItsMarkAndARemovedOneStepsBack() {
        let entities = EntityStore()
        let staking = staking(entities)
        let tile = PostGridTileCell(frame: CGRect(x: 0, y: 0, width: 130, height: 130))
        tile.configure(with: post(), imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()))
        staking.bindReadout(tile, to: id)
        #expect(mark(on: tile) == nil)

        entities.setStanding(.limited, for: id)
        #expect(mark(on: tile)?.accessibilityLabel?.hasPrefix("Limited reach") == true)
        #expect(tile.contentView.alpha == 1)

        entities.setStanding(.removed, for: id)
        #expect(abs(tile.contentView.alpha - PostStandingMark.removedAlpha) < 0.01)
        #expect(tile.alpha == 1, "the flights read the cell's own alpha")

        entities.setStanding(nil, for: id)
        #expect(mark(on: tile) == nil)
        #expect(tile.contentView.alpha == 1)
    }

    @Test func aRecycledTileForgetsIt() {
        let entities = EntityStore()
        entities.setStanding(.removed, for: id)
        let staking = staking(entities)
        let tile = PostGridTileCell(frame: CGRect(x: 0, y: 0, width: 130, height: 130))
        staking.bindReadout(tile, to: id)
        #expect(mark(on: tile) != nil)
        tile.prepareForReuse()
        #expect(mark(on: tile) == nil)
        #expect(tile.contentView.alpha == 1)
    }

    // MARK: - The card

    /// The shell, as a label finds it.
    private final class Shell: UIViewController, PostStandingOpening {
        var opened: (PostStanding, PostID)?
        func openPostStanding(_ standing: PostStanding, of post: PostID) { opened = (standing, post) }
    }

    @Test func aCardsLabelOpensTheDecision() throws {
        let entities = EntityStore()
        entities.setStanding(.ageRestricted, for: id)
        let shell = Shell()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 375, height: 667))
        window.rootViewController = shell
        window.isHidden = false
        let card = PostGridListRowCell(frame: CGRect(x: 0, y: 0, width: 367, height: 300))
        shell.view.addSubview(card)
        let staking = staking(entities)
        card.configure(with: post(.text), imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()))
        staking.bind(card, to: id)
        card.layoutIfNeeded()

        let standing = try #require(label(in: card))
        #expect(standing.accessibilityLabel == "Adults only")
        #expect(standing.accessibilityValue == PostStanding.ageRestricted.detail)
        standing.sendActions(for: .primaryActionTriggered)
        #expect(shell.opened?.0 == .ageRestricted)
        #expect(shell.opened?.1 == id)

        // The same card on another post, which has none.
        card.configure(with: GalleryPost(
            id: PostID("p2"), kind: .text, isRepost: false, thumbnailURL: nil, caption: "x", publishedAtMS: 0
        ), imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()))
        staking.bind(card, to: PostID("p2"))
        #expect(self.label(in: card) == nil)
    }

    /// A profile's own card with nothing in its "..." draws no band; the label
    /// brings it back, or it would be drawn nowhere.
    @Test func aBareBandComesBackForTheLabel() {
        let band = PostAuthorBandView()
        band.configure(with: PostAuthorBandModel(post: post(.text), showsIdentity: false), imagePipeline: nil)
        #expect(band.isCollapsed)
        band.setStanding(.limited, of: id)
        #expect(!band.isCollapsed)
        band.setStanding(nil, of: id)
        #expect(band.isCollapsed)
    }

    /// The narrowest phone, the largest text: the label is whole.
    @Test func theLabelFitsTheNarrowestCard() throws {
        let band = PostAuthorBandView()
        band.frame = CGRect(x: 0, y: 0, width: 320 - 32, height: 40)
        band.configure(with: PostAuthorBandModel(post: post(.text)), imagePipeline: nil)
        band.menuActions = { [.edit {}] }
        band.setStanding(.limited, of: id)
        band.layoutIfNeeded()
        let standing = try #require(label(in: band))
        #expect(standing.frame.width >= standing.intrinsicContentSize.width - 0.5)
        #expect(band.debugNameFrame.maxX <= standing.convert(standing.bounds, to: band).minX)
    }
}
