import UIKit

/// THE APP'S SIGNATURE GLYPHS (#1128): the verbs and currencies a viewer
/// meets on every card — like, comment, repost, save, share, gems —
/// drawn as the app's own custom SF Symbols, by name, never spelled at a
/// call site.
///
/// The owner's decisions (2026-10-14, #1128):
/// - **The art is Phosphor (MIT), retouched**, imported as custom SF Symbols
///   (`Resources/Symbols.xcassets`), so a glyph keeps what a system symbol
///   has: text-baseline alignment, rendering modes, Dynamic Type through a
///   text style, the symbol effects (bounce, replace).
/// - **Save is the STAR** (outline / filled gold, `Palette.saveGold`), the
///   收藏 convention; the like is the heart.
/// - **The gems' glyph is the owner's crown** (#2071), traced from the
///   owner's drawings (`dev/symbols/crown`); it was our own side-view gem.
/// - **One family per cluster**: the card's whole action row — share
///   included — is this set. Everything else stays SF Symbols.
/// - **The ⋯ is the system's `ellipsis`** everywhere (the owner, 2026-10-15:
///   a custom one was dropped).
///
/// ⚠️ The three weight masters of each template are the SAME outline today:
/// Phosphor's thin / regular / bold paths do not share a structure, so they
/// cannot be interpolated. A glyph therefore draws at one weight whatever
/// the configuration asks; a designer can redraw the masters behind the same
/// names without touching code.
///
/// ⚠️ A custom symbol is NOT found by `UIImage(systemName:)` — always go
/// through `image(_:)`, which reads this package's catalog. A name that does
/// not resolve draws an empty control and nothing errors, so a test renders
/// every case.
public enum AppSymbol: String, CaseIterable, Sendable {
    /// Like, and Points: the heart, outline.
    case like = "core.heart"
    /// Liked, and the Points glyph: the heart, filled.
    case liked = "core.heart.fill"
    /// Comments on a post: the owner's speech bubble with two lines inside
    /// (#2674), every glyph that means comments.
    case comment = "core.comment"
    /// Comments, filled — a glyph on a coloured disc.
    case commentFilled = "core.comment.fill"
    /// Reposting, and the reposts a post has.
    case repost = "core.repost"
    /// Save: the star, outline.
    case save = "core.star"
    /// Saved: the star, filled (drawn gold, `Palette.saveGold`).
    case saved = "core.star.fill"
    /// Gems, outline: the owner's crown (#2071).
    case crown = "core.crown"
    /// Gems, filled — the glyph beside an amount (`GemSymbol.glyph`).
    case crownFilled = "core.crown.fill"

    // The app's chrome, the owner's own glyphs, traced from their drawings
    // (`dev/symbols/<name>`, `dev/symbols/owner-trace`): one gear, one
    // magnifier and one bell everywhere, the system's never drawn.
    /// Settings: the owner's gear, six rounded lobes round a ring (#2433).
    case settings = "core.settings"
    case settingsFill = "core.settings.fill"
    /// Search: the owner's magnifier (Lucide's "search", #2456), search
    /// fields included (`SearchFieldStyle`).
    case search = "core.search"
    /// Notifications: the owner's bell (#2457); slashed when muted, and a
    /// badge for unread (layer 0 the badge, layer 1 the bell, as the
    /// system's `bell.badge`, for `NotificationsBell`'s palette).
    case bell = "core.bell"
    case bellFill = "core.bell.fill"
    case bellSlash = "core.bell.slash"
    case bellSlashFill = "core.bell.slash.fill"
    case bellBadge = "core.bell.badge"

    // What a viewer does to content, the owner's own glyphs (#2416, #2458,
    // #2459), traced from their drawings the same way.
    /// Share and forward, everywhere: the owner's send glyph (#2416), read
    /// through `PostActionSymbol.share`.
    case send = "core.send"
    case sendFill = "core.send.fill"
    /// The camera and the gallery (#2458): a body with a centred hump, a
    /// lens and a flash; two stacked photos. The gallery's fill has no site
    /// yet (a selected or prominent state).
    case camera = "core.camera"
    case cameraFill = "core.camera.fill"
    case gallery = "core.gallery"
    case galleryFill = "core.gallery.fill"
    /// The bin (#2459): delete, clear, discard. Its fill is derived (the
    /// lid and tub solid, the slots cut out, the handle an open arch).
    case trash = "core.trash"
    case trashFill = "core.trash.fill"
    /// The microphone (#2459): a capsule with three slots on a cradle, no
    /// stand. The outline is derived from the drawn fill.
    case mic = "core.mic"
    case micFill = "core.mic.fill"
    /// A conversation's pin (#2459): the owner's bookmark. ⚠️ CONVERSATIONS
    /// ONLY — the map's pins (favourite places and profiles) stay `pin`.
    case bookmark = "core.bookmark"
    case bookmarkFill = "core.bookmark.fill"
    /// Unpin: the bookmark crossed by the bell's slash (`core.bell.slash`).
    case bookmarkSlash = "core.bookmark.slash"

    // The tab bar's own glyphs (#1191): each an outline, a fill (the
    // selected tab), and both with a badge layer (unread) — palette layer 0
    // the glyph, layer 1 the badge. Home's is the owner's house crossed by a
    // road and a side street, taken as drawn from their vectors (#2617,
    // `dev/symbols/tabs/home`; their folded map, #2413, went with it).
    // Messages' is the owner's speech bubble, taken as drawn the same way
    // (#2643, `dev/symbols/tabs/message`; Phosphor's two bubbles, `core.chats`,
    // went with it). For You's is the owner's play squircle (#2070).
    case home = "core.home"
    case homeFill = "core.home.fill"
    case homeBadge = "core.home.badge"
    case homeBadgeFill = "core.home.badge.fill"
    case squarePlay = "core.square.play"
    case squarePlayFill = "core.square.play.fill"
    case squarePlayBadge = "core.square.play.badge"
    case squarePlayBadgeFill = "core.square.play.badge.fill"
    /// Messages: the owner's speech bubble, a fold inside (#2643). The
    /// Messages tab, and every glyph that means messages or a conversation
    /// (the "Message" actions, the empty inbox and conversation). ⚠️ NOT a
    /// post's comments: those keep `comment` (`PostActionSymbol.comments`).
    case message = "core.message"
    case messageFill = "core.message.fill"
    case messageBadge = "core.message.badge"
    case messageBadgeFill = "core.message.badge.fill"

    // Play and pause (#2276): the owner's two drawings, everywhere a play or
    // a pause is drawn — in ONE box, so a swap between them
    // (`PlayPauseGlyph`) never moves the glyph; the play's image centred on
    // its optical centre, as SF centres its play in a disc
    // (`dev/symbols/play-pause`).
    /// Play: the owner's rounded triangle with a full back.
    case play = "core.play.fill"
    /// Pause: the owner's two tall ovals.
    case pause = "core.pause.fill"
    /// Play on a disc, knocked out of it — `play.circle.fill`'s look (a
    /// video in a conversation).
    case playCircle = "core.play.circle.fill"

    // A channel's mark and the guest's sign-in, the owner's own glyphs,
    // traced from their drawings (`dev/symbols/megaphone`, `dev/symbols/login`).
    /// A channel: the owner's megaphone, filled — the one channel glyph,
    /// named here only (#2415).
    case megaphoneFill = "core.megaphone.fill"
    /// The megaphone's outline, derived from the fill (the "+" menu's New
    /// Channel, the empty Channels tab).
    case megaphone = "core.megaphone"
    /// A guest's Sign in bubble: the owner's door, an arrow coming in (#2434).
    case login = "core.login"

    // Friends, the owner's two people (#2603, `dev/symbols/friends`): the
    // mark after a friend's name (`FriendsNameLabel`) and the map's Friends
    // filter. Where two people mean people in general (members, followers),
    // the system's `person.2` stays.
    /// A friend: the owner's two people, filled.
    case friendsFill = "core.friends.fill"
    /// The two people's outline, derived from the fill (the map's Friends
    /// filter, unselected).
    case friends = "core.friends"

    /// The glyph as a template image, sized by `configuration` (a text style
    /// for a glyph beside text, a point size for fixed chrome — see
    /// `textStyle(_:)` and `fixed(_:)`).
    public func image(_ configuration: UIImage.SymbolConfiguration? = nil) -> UIImage? {
        let image = UIImage(named: rawValue, in: .module, with: configuration)
        image?.accessibilityLabel = accessibilityLabel
        return image
    }

    /// What VoiceOver reads for the glyph alone (a control says its own
    /// label; this is for a glyph that stands by itself).
    public var accessibilityLabel: String {
        switch self {
        case .like: "Like"
        case .liked: "Liked"
        case .comment, .commentFilled: "Comments"
        case .repost: "Repost"
        case .save: "Save"
        case .saved: "Saved"
        case .crown, .crownFilled: GemSymbol.name
        case .settings, .settingsFill: "Settings"
        case .search: "Search"
        case .bell, .bellFill, .bellBadge: "Notifications"
        case .bellSlash, .bellSlashFill: "Notifications muted"
        case .send, .sendFill: "Share"
        case .camera, .cameraFill: "Camera"
        case .gallery, .galleryFill: "Photo Library"
        case .trash, .trashFill: "Delete"
        case .mic, .micFill: "Microphone"
        case .bookmark, .bookmarkFill: "Pin"
        case .bookmarkSlash: "Unpin"
        case .home, .homeFill, .homeBadge, .homeBadgeFill: "Home"
        case .squarePlay, .squarePlayFill, .squarePlayBadge, .squarePlayBadgeFill: "For You"
        case .message, .messageFill, .messageBadge, .messageBadgeFill: "Messages"
        case .play, .playCircle: "Play"
        case .pause: "Pause"
        case .megaphone, .megaphoneFill: "Channel"
        case .login: "Sign in"
        case .friends, .friendsFill: "Friends"
        }
    }

    // MARK: - Sizing, in one place

    /// A glyph BESIDE TEXT takes that text's style: it grows with Dynamic
    /// Type and stops at the app's ceiling (XXXL, `TextSizeCeiling`), as the
    /// text it sits by does through `.appFont`.
    public static func textStyle(
        _ style: UIFont.TextStyle, scale: UIImage.SymbolScale = .default
    ) -> UIImage.SymbolConfiguration {
        UIImage.SymbolConfiguration(font: .appFont(forTextStyle: style), scale: scale)
    }

    /// A glyph in FIXED CHROME (the card's pill, the toolbar bubbles) keeps
    /// its measured size, as the fonts there do.
    public static func fixed(_ pointSize: CGFloat, weight: UIImage.SymbolWeight = .regular) -> UIImage.SymbolConfiguration {
        UIImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
    }
}

public extension UIImage {
    /// A symbol by NAME — the app's own (`core.*`, `AppSymbol`) or the
    /// system's. Every component that takes a symbol name loads it through
    /// here, so a token that names a custom glyph (`LikesSymbol.glyph`,
    /// `PostActionSymbol.repost`…) draws it; `UIImage(systemName:)` would
    /// find nothing and draw an empty control.
    static func symbol(named name: String, configuration: UIImage.SymbolConfiguration? = nil) -> UIImage? {
        if let custom = AppSymbol(rawValue: name) { return custom.image(configuration) }
        return configuration.map { UIImage(systemName: name, withConfiguration: $0) } ?? UIImage(systemName: name)
    }
}
