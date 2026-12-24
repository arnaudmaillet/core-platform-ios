import CoreModels
import UIKit

/// Publishes the post the "+" menu's Text Post screen writes.
///
/// Feed draws that screen and Upload owns the pipeline that publishes
/// (`PostComposer`), and neither may import the other — so the screen is handed
/// this instead.
public protocol TextPostPublishing: Sendable {
    /// Creates and publishes a text-only post whose caption is `text`, authored
    /// by `author` — the profile the screen showed as the post's author, so the
    /// post is by whoever the viewer saw it would be by. Nil publishes as the
    /// account's default profile.
    ///
    /// Returns the entry exactly as it was broadcast on `ComposedPostChannel`,
    /// so the screen can become that post without fetching it back. Throws on
    /// any failed step, and nothing is broadcast then.
    func publishTextPost(_ text: String, as author: AuthorSummary?) async throws -> FeedEntry
    /// A voice post (#2209): a text post whose caption is `voice`, with
    /// `text` (possibly empty) under it. The voice is uploaded, then the post
    /// is created with it — never as an attachment, never as its sound.
    func publishTextPost(_ text: String, voice: TextPostVoice?, as author: AuthorSummary?) async throws -> FeedEntry
    /// The same — words, or a voice with its words — on the map as `place`
    /// says (#3100). A choice naming no place is the publisher's to fill in,
    /// or to leave off the map.
    func publishTextPost(
        _ text: String, voice: TextPostVoice?, place: PostPlaceChoice, as author: AuthorSummary?
    ) async throws -> FeedEntry
    /// A showcase (#2216): a text post whose caption's place is `embed`'s
    /// card — a channel's — with `text` above it, on the map as `place`
    /// says. The embed rides the create request (`PostEmbedWire`), never as
    /// an attachment: the post stays a text post.
    func publishTextPost(
        _ text: String, embed: PostEmbed, place: PostPlaceChoice, as author: AuthorSummary?
    ) async throws -> FeedEntry
    /// Whether a post on its way goes on once the page that sent it is closed
    /// (#3107): the page may then be left before it lands.
    var outlivesItsPage: Bool { get }
    /// The page closed with its post on its way: a failure is no longer the
    /// page's to say.
    @MainActor func pageDidClose()
}

/// A publisher that sends no embed (fakes, previews): it refuses a showcase
/// rather than posting its words alone.
public struct TextPostEmbedUnsupported: Error, Equatable {
    public init() {}
}

/// A publisher that sends no voice (fakes, previews).
public struct TextPostVoiceUnsupported: Error, Equatable {
    public init() {}
}

public extension TextPostPublishing {
    var outlivesItsPage: Bool { false }
    @MainActor func pageDidClose() {}

    func publishTextPost(_ text: String, voice: TextPostVoice?, as author: AuthorSummary?) async throws -> FeedEntry {
        guard voice == nil else { throw TextPostVoiceUnsupported() }
        return try await publishTextPost(text, as: author)
    }

    /// A publisher that places nothing (fakes, previews).
    func publishTextPost(
        _ text: String, voice: TextPostVoice?, place: PostPlaceChoice, as author: AuthorSummary?
    ) async throws -> FeedEntry {
        try await publishTextPost(text, voice: voice, as: author)
    }

    func publishTextPost(
        _ text: String, embed: PostEmbed, place: PostPlaceChoice, as author: AuthorSummary?
    ) async throws -> FeedEntry {
        throw TextPostEmbedUnsupported()
    }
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

/// Builds the "+" menu's Text Post screen: a text post's own page with no post
/// behind it yet, which BECOMES that post when its first message is sent.
@MainActor
public protocol TextPostScreenBuilding {
    /// The screen, in its own navigation controller, ready to be presented full
    /// screen. `publisher` is retained for the screen's lifetime.
    func makeTextPostScreen(publisher: any TextPostPublishing) -> UIViewController
    /// The same screen opened on a showcase (#2216): `embed`'s card attached
    /// under the words — the author may remove it, which publishes a plain
    /// text post — and an optional place.
    func makeTextPostScreen(publisher: any TextPostPublishing, attaching embed: PostEmbed) -> UIViewController
    /// Either of the two, with the drafts of every kind within reach.
    func makeTextPostScreen(
        publisher: any TextPostPublishing, attaching embed: PostEmbed?, drafting: TextPostDrafting
    ) -> UIViewController
    /// The Drafts list, pushed by the media picker's "Drafts" (#3106). `open`
    /// takes the draft tapped up again; what it throws is said over the list.
    func makeDraftsScreen(
        open: @escaping @MainActor (PostDraftChoice) async throws -> Void
    ) -> UIViewController
}

public extension TextPostScreenBuilding {
    /// Builders that attach nothing (fakes): the plain screen.
    func makeTextPostScreen(publisher: any TextPostPublishing, attaching embed: PostEmbed) -> UIViewController {
        makeTextPostScreen(publisher: publisher)
    }

    /// Builders with no drafts (fakes): the same screens without them.
    func makeTextPostScreen(
        publisher: any TextPostPublishing, attaching embed: PostEmbed?, drafting: TextPostDrafting
    ) -> UIViewController {
        guard let embed else { return makeTextPostScreen(publisher: publisher) }
        return makeTextPostScreen(publisher: publisher, attaching: embed)
    }

    func makeDraftsScreen(
        open: @escaping @MainActor (PostDraftChoice) async throws -> Void
    ) -> UIViewController {
        UIViewController()
    }
}
