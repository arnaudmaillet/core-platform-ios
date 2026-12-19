import CoreModels
import CoreNavigation
import DesignSystem
import EntityStore
import MediaCore
import MediaUI
import PostGrid
import UIKit

/// THE FRIENDS MARK ON THE LISTS' AUTHOR BANDS (#2300, #2603): a text post's
/// author is a list card's band — For You's flat rows (the profile's, the
/// place page's and a post set's are the same page), a shelf's text card,
/// For You's preview — and its name wears the same mark as the same post's
/// page and every media post's author row (one mark, the same on every
/// author name).
///
/// PostGrid draws the mark and cannot see the follow, so the band's host
/// binds it from here — the SAME source and rule as a feed page's author
/// row, not a second one:
/// - the relation: `SnapAuthorFollowStore`, over the app's `EntityStore`
///   (#896), so a follow made on one surface is every surface's mark;
/// - the binding: `AuthorMarkBinding` (#1972) — the name known now on bind,
///   every bound name redrawn on an answer (a card configured off screen
///   included) and on a viewer change;
/// - the Follow beside the flat rows' "…" (#2419):
///   `SnapAuthorFollowStore.follow` behind the member gate — optimistic flip,
///   `.toggleOn`, failure put back and said — and Requested's withdrawal.
///
/// One per composition root (`FeedFeatureBuilder`), shared by the surfaces
/// it builds.
@MainActor
final public class PostAuthorMarks {
    public let store: SnapAuthorFollowStore
    let binding: AuthorMarkBinding
    /// Follows from every other surface (a profile's Follow), heard here.
    private var followSubscription: FollowGraphSubscription?

    public init(
        writer: (any SocialGraphWriting)?, reader: (any SocialGraphReading)?, entities: any ProfileEntityReading & ProfileEntityWriting,
        followEvents: FollowGraphEvents? = nil,
        viewer: @escaping @MainActor () -> ProfileID?
    ) {
        store = SnapAuthorFollowStore(writer: writer, reader: reader, entities: entities, viewer: viewer)
        binding = AuthorMarkBinding(store: store)
        store.onRelationChange = { [weak self] author in
            self?.binding.relationDidChange(for: author)
        }
        store.onEveryRelationChange = { [weak self] in
            self?.binding.viewerDidChange()
        }
        followSubscription = followEvents?.subscribeOnMain { [weak self] change in
            self?.store.graphDidChange(change)
        }
    }

    /// Binds `band` to `author` — nil draws no mark (a bare band, a post
    /// with no author). `offersFollow`: the band draws the author's
    /// Follow too (the flat rows, #2419); a shelf's card is told none.
    public func bind(_ band: any AuthorMarkDrawing, to author: ProfileID?, offersFollow: Bool = false) {
        binding.bind(band, to: author, offersFollow: offersFollow)
    }

    /// The Follow for `author` as known now — for a still copy of a bound
    /// band (the reveal's stand-in).
    public func followOffer(for author: ProfileID?) -> AuthorFollowOffer {
        store.followOffer(for: author)
    }

    /// The mark for `author` as known now — for a still copy of a bound band
    /// (a preview, a stand-in).
    public func mark(for author: ProfileID?) -> PersonRelationMark {
        store.mark(for: author)
    }

    /// The line under `author`'s name as known now (#3036) — for a still
    /// copy of a bound band (a preview, a stand-in).
    public func contextLine(for author: ProfileID?) -> AuthorContextLine {
        store.contextLine(for: author)
    }

    /// Follow (#2419): follows `author` — the member gate first (a guest's
    /// sign-in prompt), then the store's optimistic follow and the follow
    /// haptic; a refusal puts Follow back and says so from the screen
    /// `source` is on.
    public func follow(_ author: ProfileID, handle: String?, name: String?, from source: UIResponder) {
        store.follow(author, handle: handle, name: name, from: source)
    }

    /// Requested's "Cancel Request" (#2419): withdraws the pending request
    /// to `author`, optimistically; a refusal puts Requested back and says so.
    public func cancelRequest(to author: ProfileID, handle: String?, from source: UIResponder) {
        store.cancelRequest(to: author, handle: handle, from: source)
    }
}
