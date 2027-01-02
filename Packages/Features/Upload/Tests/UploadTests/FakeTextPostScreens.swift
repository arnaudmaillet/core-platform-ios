import CoreModels
import FeedInterface
import UIKit

/// Feed's writing page (#3272), stood in for: it keeps what it is handed.
@MainActor
final class FakeTextPostScreens: TextPostScreenBuilding {
    private(set) var publisher: (any TextPostPublishing)?
    private(set) var embed: PostEmbed?

    func makeTextPostScreen(
        publisher: any TextPostPublishing, attaching embed: PostEmbed?, drafting: TextPostDrafting
    ) -> UIViewController {
        self.publisher = publisher
        self.embed = embed
        return UIViewController()
    }

    func makeDraftsScreen(open: @escaping @MainActor (PostDraftChoice) async throws -> Void) -> UIViewController {
        UIViewController()
    }
}
