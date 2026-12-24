import CoreModels
import Foundation

/// Every navigable destination in the app, in one place.
///
/// In-app taps, universal links, and push notification payloads all parse
/// into an `AppRoute`, so cross-feature navigation has exactly one code path.
/// Features never import each other; they emit routes and the app-level
/// resolver maps them onto feature coordinators.
public enum AppRoute: Equatable, Sendable {
    case feed
    /// The Messages inbox, a primary root tab. The category selects which of
    /// the inbox's paged surfaces lands active — `.all` is the plain
    /// "open Messages" case.
    case messages(MessagesCategory)
    /// A user's profile. Origins that already render the user (feed cells,
    /// search rows) attach a `ProfileIdentityStub` so the destination can
    /// compose its navigation chrome before the push animates; `nil` when the
    /// origin knows nothing beyond the id (deep links, debug args).
    case profile(ProfileID, stub: ProfileIdentityStub?)
    /// A profile named by its handle — a tapped `@handle`, a
    /// `core-platform.click/@handle` link (#524). The handle without its `@`. The
    /// profile is pushed at once and looks the handle up itself (#800); one
    /// that names no one says so inside it.
    case profileHandle(String)
    /// A profile named by its share token — a scanned QR code or a
    /// `core-platform.click/s/<token>` link (#412). Pushed at once like a handle, and
    /// resolved by the server behind the profile's skeleton; a reset or
    /// switched-off token says so inside it.
    case profileShareToken(String)
    case post(PostID)
    /// A full-screen feed seeded with an ordered run of posts, opened on the
    /// FIRST of them.
    ///
    /// The difference from `.post` is the surrounding stream, and it is the
    /// whole point: `.post` opens one post's detail screen and stops there,
    /// while a viewer who taps a tile in a gallery expects to keep swiping
    /// through what they were looking at. Maps already opened the snap feed
    /// this way for a pin tap; this gives the same destination a name any
    /// origin can use.
    case postStream([PostID])
    /// The post's comments only (no post header/media) — the snap feed already
    /// shows the post full-screen, so its comment button routes here.
    case comments(PostID)
    /// The people search screen.
    ///
    /// It used to be a ROOT TAB, reached from the bar's detached trailing item.
    /// That item is the "+" now, so search moved into the headers that
    /// actually want it — Explore and For You — and this is the name they use.
    /// The screen itself is unchanged: pushed onto the current tab, it renders
    /// its field in the navigation bar from its own
    /// `navigationItem.searchController`, where the tab used to have the system
    /// draw that field as a capsule in the tab bar instead.
    case search
    /// The posts carrying a `#tag` (#524): a tapped tag in any text, a hashtag
    /// completion, a searched `#tag`. The tag without its `#`, lowercased —
    /// what the index stores.
    case hashtag(String)
    case conversation(ConversationID)
    /// A conversation opened at one of its messages (#2722): a message's
    /// push lands on its bubble, brought into view and flashed, rather than
    /// at the tail. A message outside the loaded history leaves the tail.
    case conversationMessage(ConversationID, messageID: String)
    /// A channel opened from a showcase (#3053) — its pin on the map, or a
    /// tap on its card outside the button: the channel's own thread, drawn
    /// from what the card knows, its history unread while joining waits for
    /// an admin.
    case channel(ChannelOpening)
    /// Open a direct-message thread with a profile, finding or creating the
    /// conversation as needed. The stub carries whatever identity the origin
    /// was already rendering — a picker row, a suggestion, a map pin — so the
    /// thread's header is correct on the push's first frame instead of after a
    /// lookup; `nil` when the origin knows only the id (deep links, debug args).
    case messageUser(ProfileID, stub: ProfileIdentityStub?)
    /// Open a DM with `profile` and seed the composer with `text` — the
    /// profile share sheet's "send this profile to someone" path.
    ///
    /// Separate from `messageUser` rather than an extra associated value on
    /// it: this is additive, so the five existing `messageUser` call sites
    /// keep working, and the two intents stay legible at the call site
    /// ("message them" vs "send them this"). Nothing is sent automatically —
    /// the thread opens with the text typed and waiting.
    case sendLink(String, to: ProfileID, stub: ProfileIdentityStub?)
    /// A family supervision invite (#417): a scanned QR code or a shared
    /// `core-platform.click/family/<code>` link. Opens the screen that accepts
    /// it, with the code filled in; nothing is linked until the viewer
    /// confirms there. The code as `SupervisionInviteCode` normalizes it.
    case supervisionInvite(String)
    /// A place's page — a shared `core-platform.click/place/…` link (#985):
    /// a country, or a city by its point and name. Opened alone, with no
    /// map under it: its posts come page by page from the server.
    ///
    /// `since`: the page lists the posts published from then on — the map's
    /// centre label opens it on the posts it counted (#3103). Nil: all of them.
    case place(PlaceLink, since: Date? = nil)
    /// The map, on one person's posts (#2713): the main search's "View on
    /// map". The Home tab, back to the map at its root, and the map follows
    /// the person as its row's tap does — their posts only, the camera on
    /// their most active group. The origin has checked they have posts on
    /// the map: one with none says so where they are, and never leaves.
    case personOnMap(ProfileID)
    /// The map, on a post the viewer has just published (#3108): the Home tab,
    /// back to the map at its root, and the map on the post's face, heard. A
    /// tap on it opens the post.
    case postOnMap(PostID, at: PostPlacePoint)
    /// One of the viewer's own posts, opened from its tile on their profile
    /// (#3108): the Profile tab, back to its root. For a post on no map.
    case ownPost(PostID)
    /// Settings → Family and Teens, on the supervision with this account (the
    /// other side) when it still exists — a supervision notification's tap
    /// (#1106). A link that has ended opens the page alone.
    case supervision(otherAccountID: String)
    /// A conversation's "Share as a Post" (#2216): the Text Post screen,
    /// presented with `embed`'s card attached — a channel's, as its owner's
    /// screen knows it — a text to write and an optional place. Chat emits
    /// it from a channel's creation and info screens; the app opens Upload's
    /// composer, which Chat can't reach (no feature imports another).
    case composeShowcase(PostEmbed)
    /// "Edit post" on one of the viewer's own posts (#3109): a sheet over
    /// whatever is on top, with the post's words. Emitted by a menu that has
    /// checked whose post it is; the server refuses anyone else's.
    case editPost(PostID)
    /// Why one of the viewer's own posts is limited, age-restricted or removed
    /// (#3112): the decision's reasons and its appeal. The label on the post
    /// emits it, and only the author sees that label.
    case ownPostStanding(PostID, PostStanding)
}

