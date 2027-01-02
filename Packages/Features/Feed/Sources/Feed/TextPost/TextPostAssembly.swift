import CoreModels
import CoreStorage
import DesignSystem
import FeedInterface
import PostGrid
import Transitions
import UIKit

/// Builds the writing page: the "+" menu's Text Post, and a channel's "Share as
/// a Post". Made once by `FeedFeatureBuilder`.
@MainActor
struct TextPostAssembly {
    private let dependencies: FeedFeatureBuilder.Dependencies

    init(dependencies: FeedFeatureBuilder.Dependencies) {
        self.dependencies = dependencies
    }

    /// `showsEmbeds`: whether a card can be attached (`-channels`).
    func makeTextPostScreen(
        publisher: any TextPostPublishing, attaching embed: PostEmbed?, drafting: TextPostDrafting?,
        showsEmbeds: Bool = PostEmbeds.areDrawn
    ) -> UIViewController {
        let page = TextPostComposerViewController(
            publisher: publisher, drafts: dependencies.postDrafts, drafting: drafting,
            author: TextPostAuthor(
                provider: dependencies.commentsProvider, switcher: dependencies.makeProfileSwitcher(),
                viewerEvents: dependencies.unavailablePosts.viewerEvents, activeProfile: dependencies.viewerProfile
            ),
            placeChooser: dependencies.postPlaceChoosers?().makeChooser(for: .words, startingAt: nil),
            attaching: showsEmbeds ? embed : nil, pipeline: dependencies.imagePipeline
        )
        ScreenGroundRule.current.dress(page)
        let navigation = UINavigationController(rootViewController: page)
        // As the gallery and New Channel: making something new is full screen.
        navigation.modalPresentationStyle = .fullScreen
        PagePullDismissal.install(on: navigation)
        navigation.adoptBackPolicy(rootPlace: .presented)
        return navigation
    }

    /// The Drafts list on its own, for the media picker (#3106).
    func makeDraftsScreen(
        open: @escaping @MainActor (PostDraftChoice) async throws -> Void
    ) -> UIViewController {
        PostDraftsViewController(store: dependencies.postDrafts, listsMedia: true, open: open)
    }
}
