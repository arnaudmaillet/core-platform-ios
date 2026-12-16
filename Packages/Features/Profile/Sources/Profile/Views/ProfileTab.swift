import DesignSystem
import LaunchArguments
import PostGrid
import ProfileData

/// A page in the profile's pager.
///
/// ⚠️ **Not a `GalleryFilter.Format`, and the distinction is the reason this
/// type exists.** That axis is the KIND of post — activity, media, short — and
/// it is crossed with a source (all / posts / reposts / tagged) to pick out
/// part of what this profile has published. Saved and Reactions are neither
/// half of that: they are different CORPORA, made mostly of other people's
/// posts, and every question the source filter asks is meaningless about them.
/// Adding them as formats would have made "Reposts × Saved" a state the model
/// could hold and nothing could answer.
public enum ProfileTab: Equatable, Sendable {
    /// One of the profile's own published-content pages.
    case format(GalleryFilter.Format)
    /// Posts the profile saved: the viewer's pile on their own profile,
    /// engagement's `ListSavedPosts` on anyone else's — shown only when its
    /// owner shows the tab (#837, #411).
    case saved
    /// Posts the profile liked: engagement's `ListLikesByProfile` (#411),
    /// hidden from others when its owner hides the tab.
    case reactions
    /// The profile's reposts, alone (#696): its authored corpus split on
    /// `isRepost`. Every profile since #772.
    case reposts
    /// Posts by others that mention the profile (#696): the tagged corpus.
    /// Every profile since #772.
    case tagged
    /// Posts the viewer viewed (#1344): their own profile only, newest
    /// first, kept on the device until the backend keeps it (#944).
    case history
    /// The channels the profile owns (#2232, behind `-channels`): a
    /// channel is its owner's broadcast, attached to their profile (#2211).
    /// Not a corpus of posts at all — its page is a list of channels
    /// (`ProfileChannelsPage`), read through Chat's seam — and, like every
    /// tab, shown only with one in it (#742).
    case channels
    /// A demo page (#2694, DEBUG switch `-profile-many-tabs`): an empty page
    /// with a numbered title, so the owner sees the selector with many tabs.
    /// Never in a tab list without the switch (`demoTabs`).
    case demo(Int)

    /// What the selector calls it.
    ///
    /// Short on purpose: the strip shares a slot with the bar's glass, and
    /// "Reactions" alone costs more than "Saved" and "Posts" together.
    ///
    /// Only Posts is a page since #631 — the profile's every post, laid out
    /// like For You. Media is the gallery its "View all" pushes; Short is no
    /// page at all any more (it was text posts, which are cards now).
    public var title: String {
        switch self {
        case .format(.activity): "Posts"
        case .format(.media): "Gallery"
        case .format(.short): "Short"
        case .saved: "Saved"
        case .reactions: "Liked"
        case .reposts: "Reposts"
        case .tagged: "Tagged"
        case .history: "History"
        case .channels: "Channels"
        case .demo(let number): "Demo \(number)"
        }
    }

    /// The glyph its selector tab wears (#2953, the owner 2026-12-15): every
    /// tab is its glyph, the selected one its title too. All the owner's
    /// family (#2954): Posts the stack of posts, History the clock with its
    /// arrow (history in Settings too), Tagged the tag; Saved the star (the
    /// app's save; the pin stays the conversations'), Channels the megaphone
    /// (#2415). A new tab needs one.
    public var symbol: AppSymbol {
        switch self {
        case .format(.activity): .postsGrid
        case .format(.media): .gallery
        case .format(.short): .squarePlay
        case .saved: .save
        case .reactions: .like
        case .reposts: .repost
        case .tagged: .tag
        case .history: .activity
        case .channels: .megaphone
        // A debug page (`-profile-many-tabs`): the gallery's glyph.
        case .demo: .gallery
        }
    }

    /// Its tab in the selector: title and glyph.
    var selectorTab: SelectorTab { SelectorTab(title: title, symbol: symbol) }

    /// Whether the page loads more as it scrolls: the published-content
    /// pages. Saved and Liked arrive whole.
    var pages: Bool {
        switch self {
        case .format, .reposts, .tagged: true
        case .saved, .reactions, .history, .channels, .demo: false
        }
    }

    /// The format this page filters by, or nil when it is not that kind of page.
    /// The source tray and the stored format preference both key off this —
    /// neither has anything to say about a corpus.
    public var format: GalleryFilter.Format? {
        if case .format(let format) = self { return format }
        return nil
    }

    /// What anyone else's profile shows: Posts | Reposts | Tagged, three
    /// pages with the selector at the foot (#696, the owner's call
    /// 2026-10-08). Each is its own list, laid out like For You: Posts is
    /// their own posts WITHOUT reposts, Reposts only those, Tagged others'
    /// posts that mention them. It was one list narrowed by a top source
    /// filter (#631) — "it is no longer a sort".
    ///
    /// Channels follows Posts (#2232, the owner 2026-11-10): a channel is
    /// the person's own creation, like their posts.
    public static let publicTabs: [ProfileTab] = [.format(.activity), .channels, .reposts, .tagged]

    /// The public pages, then Saved and Liked: what the viewer sees on their
    /// own, and on anyone else's whose owner shows them (#411) — each only
    /// with something in it (#742).
    ///
    /// ⚠️ NO TOP SOURCE FILTER ANY MORE (#772, the owner's call 2026-10-10):
    /// Reposts and Tagged were a menu in the bar's leading run (All / Posts /
    /// Reposts / Tagged) narrowing one Posts list; they are pages in the
    /// selector now, exactly as on someone else's profile, and like every
    /// source they show only with something in them (#742).
    ///
    /// History follows Saved (#1344, the owner 2026-10-17): the viewer's own
    /// profile only — its data is empty anywhere else, so it never shows there.
    public static let ownTabs: [ProfileTab] = publicTabs + [.saved, .history, .reactions]

    /// Twelve demo pages after the real ones when the `-profile-many-tabs`
    /// switch is on (#2694, the owner 2026-12-04: "alimente mon profile avec
    /// beaucoup d'onglet dans le selecteur pour que je vois comment ca se
    /// comporte"); none otherwise. Twelve since #2953: as glyphs, the mock
    /// profile's two real tabs and six demo pages fit the column, and the
    /// switch is there to show the scroll.
    static func demoTabs(on: Bool = DebugFlags.isOn("-profile-many-tabs")) -> [ProfileTab] {
        on ? (1...12).map(ProfileTab.demo) : []
    }
}

// MARK: - What a tab says when it is empty

extension ProfileTab {
    /// The glyph, headline and explanation a page shows when it has nothing.
    ///
    /// Per TAB rather than per page, because the answer is about what the tab
    /// IS: an empty Gallery and an empty Saved pile are both blank grids and
    /// mean entirely different things, and the difference is the only thing
    /// worth saying at that moment.
    ///
    /// ⚠️ The subtitle here is a DEFAULT, not the last word. A format page can
    /// be empty because of the source filter rather than because the profile
    /// has nothing — "no media in reposts" — and that is more useful than a
    /// generic sentence. The page prefers the model's message when it has one
    /// and falls back to this; see `ProfileGalleryPagerView.pageState`.
    var emptyState: (symbol: String, title: String, subtitle: String) {
        switch self {
        case .format(.activity):
            (AppSymbol.postsGrid.name(role: .mark), "No Posts Yet", "Posts and reposts will appear here.")
        case .format(.media):
            (AppSymbol.gallery.name(role: .mark), "No Photos or Videos", "Photos and videos will appear here.")
        case .format(.short):
            // No page shows it since #631. Worded for what it filtered —
            // text posts — not for the video clips it once claimed.
            (AppSymbol.alignLeft.name(role: .mark), "No Text Posts", "Text posts will appear here.")
        case .saved:
            (AppSymbol.save.name(role: .mark), "No Saved Posts", "Posts you bookmark will appear here.")
        case .reactions:
            (AppSymbol.like.name(role: .mark), "No Reactions Yet", "Posts you react to or like will show up here.")
        case .reposts:
            (PostActionSymbol.repost, "No Reposts Yet", "Reposts will appear here.")
        case .tagged:
            (AppSymbol.atSign.name(role: .mark), "No Tagged Posts", "Posts that mention them will appear here.")
        case .history:
            (AppSymbol.activity.name(role: .mark), "No History Yet", "Posts you watch will appear here.")
        case .channels:
            // Never drawn: the tab leaves with its last channel (#2232).
            (AppSymbol.megaphone.name(role: .mark), "No Channels", "Channels will appear here.")
        case .demo(let number):
            (AppSymbol.gridOff.name(role: .mark), "Demo \(number)", "A demo tab: Debug → Profile: many tabs.")
        }
    }
}
