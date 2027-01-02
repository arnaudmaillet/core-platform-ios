import CoreModels
import UIKit

/// Sends the post the "+" menu's Text Post screen writes.
///
/// Feed draws that screen and Upload owns the pipeline that publishes, and
/// neither may import the other, so the screen is handed this instead.
public protocol TextPostPublishing: Sendable {
    /// Takes a text post, or a voice post (#2209) with `text` (possibly empty)
    /// under it, by `author`: the profile the screen shows. Returns once the
    /// post is stored on the phone. It then goes out behind the app, which says
    /// how it ends (#3107), and the screen closes. Throws when it cannot be
    /// stored: nothing is sent then.
    func post(_ text: String, voice: TextPostVoice?, place: PostPlaceChoice, as author: AuthorSummary?) async throws
    /// A showcase (#2216): a text post carrying `embed`'s card, a channel's,
    /// with `text` above it. Nothing stores a card yet, so this one returns
    /// once the post is out.
    func publishShowcase(
        _ text: String, embed: PostEmbed, place: PostPlaceChoice, as author: AuthorSummary?
    ) async throws
}

/// A draft the author tapped in the Drafts list, which holds every kind
/// (#3106): words and voices, taken up by the Text Post screen, and posts with
/// photos and videos, taken up by the upload flow.
public enum PostDraftChoice: Equatable, Sendable {
    case text(id: String)
    case media(id: String)
}

/// How a Text Post screen meets the drafts (#3106).
public struct TextPostDrafting {
    /// The text draft the screen opens on; nil opens it empty.
    public var openingDraftID: String?
    /// The upload flow with a media draft taken up again, presented in place of
    /// the Text Post screen. It throws, in words for the author, when the draft
    /// cannot be opened.
    public var makeMediaDraftScreen: @MainActor (_ id: String) async throws -> UIViewController

    public init(
        openingDraftID: String? = nil,
        makeMediaDraftScreen: @escaping @MainActor (_ id: String) async throws -> UIViewController
    ) {
        self.openingDraftID = openingDraftID
        self.makeMediaDraftScreen = makeMediaDraftScreen
    }
}

/// Builds the "+" menu's Text Post screen: a full-screen page to write on.
@MainActor
public protocol TextPostScreenBuilding {
    /// The screen, in its own navigation controller, ready to be presented.
    /// `publisher` is retained for the screen's lifetime. `embed`: a showcase's
    /// card (#2216) under the words, which the author may remove.
    func makeTextPostScreen(
        publisher: any TextPostPublishing, attaching embed: PostEmbed?, drafting: TextPostDrafting
    ) -> UIViewController
    /// The Drafts list, pushed by the media picker's "Drafts" (#3106). `open`
    /// takes the draft tapped up again; what it throws is said over the list.
    func makeDraftsScreen(
        open: @escaping @MainActor (PostDraftChoice) async throws -> Void
    ) -> UIViewController
}
