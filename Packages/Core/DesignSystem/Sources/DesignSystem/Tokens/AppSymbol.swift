import UIKit

/// THE APP'S SIGNATURE GLYPHS (#1128): the verbs and currencies a viewer
/// meets on every card — like, comment, repost, save, share, gems —
/// drawn as the app's own custom SF Symbols, by name, never spelled at a
/// call site.
///
/// The owner's decisions (2026-10-14, #1128):
/// - **The art is the owner's** (their icon family, #2693; the heart since
///   #2894, which retired the set's last Phosphor drawing), imported as
///   custom SF Symbols (`Resources/Symbols.xcassets`), so a glyph keeps what
///   a system symbol has: text-baseline alignment, rendering modes, Dynamic
///   Type through a text style, the symbol effects (bounce, replace).
/// - **Save is the STAR** (outline / filled gold, `Palette.saveGold`), the
///   收藏 convention; the like is the heart.
/// - **The gems' glyph is the owner's crown** (#2071), traced from the
///   owner's drawings (`dev/symbols/crown`); it was our own side-view gem.
/// - **One family per cluster**: the card's whole action row — share
///   included — is this set. Everything else stays SF Symbols.
/// - **The ⋯ is the system's `ellipsis`** everywhere (the owner, 2026-10-15:
///   a custom one was dropped).
///
/// **Outline or fill is decided by ROLE** (#2777): a control's outline at
/// rest and fill when on; a mark's, a glyph's over media and a primary
/// button's fill. Ask through `image(role:isOn:_:)`, never a fill case by
/// hand — see `SymbolRole`.
///
/// ⚠️ The three weight masters of each template are the SAME outline today
/// (one drawing per glyph, no thin or bold). A glyph therefore draws at one weight whatever
/// the configuration asks; a designer can redraw the masters behind the same
/// names without touching code.
///
/// ⚠️ A custom symbol is NOT found by `UIImage(systemName:)` — always go
/// through `image(_:)`, which reads this package's catalog. A name that does
/// not resolve draws an empty control and nothing errors, so a test renders
/// every case.
public enum AppSymbol: String, CaseIterable, Sendable {
    /// Like, and Points: the heart, outline (the owner's `coeur`, #2894).
    case like = "core.heart"
    /// Liked, and the Points glyph: the heart, filled.
    case liked = "core.heart.fill"
    /// Comments on a post: the owner's speech bubble with two lines inside
    /// (#2674), every glyph that means comments.
    case comment = "core.comment"
    /// Comments, filled — a glyph on a coloured disc.
    case commentFilled = "core.comment.fill"
    /// Reposting, and the reposts a post has: the owner's two arrows round a
    /// loop (#2693). The fill, the arrows heavier, has no site yet (a
    /// reposted state).
    case repost = "core.repost"
    case repostFill = "core.repost.fill"
    /// Save: the star, outline.
    case save = "core.star"
    /// Saved: the star, filled (drawn gold, `Palette.saveGold`).
    case saved = "core.star.fill"
    /// Gems, outline: the owner's crown (#2071).
    case crown = "core.crown"
    /// Gems, filled — the glyph beside an amount (`GemSymbol.glyph`).
    case crownFilled = "core.crown.fill"

    // The app's chrome, the owner's own glyphs (`dev/symbols/<name>`; their
    // icon family since #2693, `dev/symbols/family`): one gear, one magnifier
    // and one bell everywhere, the system's never drawn.
    /// Settings: the owner's gear, rounded lobes round a ring (#2433, #2693).
    case settings = "core.settings"
    case settingsFill = "core.settings.fill"
    /// Search: the owner's magnifier (#2456, redrawn #2693), search fields
    /// included (`SearchFieldStyle`). The fill, a solid lens, has no site yet.
    case search = "core.search"
    case searchFill = "core.search.fill"
    /// Notifications: the owner's bell (#2457); slashed when muted, and a
    /// badge for unread (layer 0 the badge, layer 1 the bell, as the
    /// system's `bell.badge`, for `NotificationsBell`'s palette).
    case bell = "core.bell"
    case bellFill = "core.bell.fill"
    case bellSlash = "core.bell.slash"
    case bellSlashFill = "core.bell.slash.fill"
    case bellBadge = "core.bell.badge"

    // What a viewer does to content, the owner's own glyphs (#2416, #2458,
    // #2459; their icon family since #2693).
    /// Share and forward, everywhere: the owner's send glyph (#2416), read
    /// through `PostActionSymbol.share`.
    case send = "core.send"
    case sendFill = "core.send.fill"
    /// The camera and the gallery (#2458): a body with a centred hump, a
    /// lens and a flash; a photo, a hill and a sun in a soft square (#2693).
    /// The gallery's fill has no site yet (a selected or prominent state).
    case camera = "core.camera"
    case cameraFill = "core.camera.fill"
    case gallery = "core.gallery"
    case galleryFill = "core.gallery.fill"
    /// The bin (#2459): delete, clear, discard. A lid with a handle over a
    /// tub with one slot; the fill is the owner's, the slot cut out (#2693).
    case trash = "core.trash"
    case trashFill = "core.trash.fill"
    /// The microphone (#2459): a capsule with three slots on a cradle, no
    /// stand. The outline is derived from the drawn fill.
    case mic = "core.mic"
    case micFill = "core.mic.fill"
    /// A conversation's pin (#2459): the owner's push pin (#2693).
    /// ⚠️ CONVERSATIONS ONLY — the map's pins (favourite places and
    /// profiles) stay `pin`.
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
    /// The set's weight, 6.4, as every glyph beside it (the owner,
    /// 2026-12-07, #2777).
    case message = "core.message"
    case messageFill = "core.message.fill"
    /// The same bubble in the main tab bar, where it keeps the tab bar's
    /// heavier 7.5 beside the house (the owner, 2026-12-03, #2693):
    /// `TabGlyph.messages` only, in its four states.
    case tabMessage = "core.tab.message"
    case tabMessageFill = "core.tab.message.fill"
    case tabMessageBadge = "core.tab.message.badge"
    case tabMessageBadgeFill = "core.tab.message.badge.fill"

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

    // A channel's mark and the guest's sign-in, the owner's own glyphs (#2415,
    // #2434; drawn in their icon family since #2894: `dev/symbols/megaphone`,
    // `dev/symbols/login`).
    /// A channel: the owner's megaphone, filled — the one channel glyph,
    /// named here only (#2415).
    case megaphoneFill = "core.megaphone.fill"
    /// The megaphone's outline (the "+" menu's New Channel, the empty
    /// Channels tab).
    case megaphone = "core.megaphone"
    /// A guest's Sign in bubble: the owner's door, an arrow coming in (#2434).
    case login = "core.login"
    /// The door, filled (#2894): no site yet.
    case loginFill = "core.login.fill"
    /// Log Out: the owner's door, an arrow going out (#2894). No Log Out draws
    /// a glyph yet: its places wait for the owner (`awaitingPlaces` in
    /// `dev/symbols/family/manifest.json`).
    case logout = "core.logout"
    case logoutFill = "core.logout.fill"
    /// Sign up: the owner's person with a plus (#2894), the sign-up page's
    /// picture.
    case signup = "core.signup"
    case signupFill = "core.signup.fill"
    /// Nothing here, unavailable: the gallery's frame, barred (#2894). Its
    /// places wait for the owner's confirmation (`awaitingPlaces`). Named
    /// `emptyFrame`: `.empty` is too common a case name for the family's
    /// usage guard to tell apart.
    case emptyFrame = "core.empty"
    case emptyFrameFill = "core.empty.fill"

    // Friends, the owner's two people (#2603, drawn in their icon family
    // since #2894, `dev/symbols/friends`): the
    // mark after a friend's name (`FriendsNameLabel`) and the map's Friends
    // filter. Where two people mean people in general (members, followers),
    // the system's `person.2` stays.
    /// A friend: the owner's two people, filled.
    case friendsFill = "core.friends.fill"
    /// The two people's outline (the map's Friends filter, unselected).
    case friends = "core.friends"

    // The owner's icon family, part 2 (#2693, `dev/symbols/family`): each
    // takes the place of the system glyph named beside it, everywhere the
    // app draws that action (the guard `OwnedSymbolGuardTests` keeps the
    // system's name out of call sites). Outline or fill by role
    // (`SymbolRole`, #2777).
    /// A lock (`lock`): private, locked, the voice composer's hold.
    case lock = "core.lock"
    case lockFill = "core.lock.fill"
    /// An open lock (`lock.open`): unlocked, hands free.
    case lockOpen = "core.lock.open"
    case lockOpenFill = "core.lock.open.fill"
    /// Copy (`doc.on.doc`).
    case copy = "core.copy"
    case copyFill = "core.copy.fill"
    /// Paste (`doc.on.clipboard`), where the app draws Paste itself.
    case paste = "core.paste"
    case pasteFill = "core.paste.fill"
    /// Copy Link (`link`): a link, a profile's website.
    case link = "core.link"
    case linkFill = "core.link.fill"
    /// Edit (`pencil`): a post's Edit, the profile's edit.
    case edit = "core.edit"
    case editFill = "core.edit.fill"
    /// Compose (`square.and.pencil`): a new message, a new post.
    case compose = "core.compose"
    case composeFill = "core.compose.fill"
    /// Send a message or a comment (`arrow.up.circle.fill`): the composers'
    /// send button.
    case sendMessage = "core.send.message"
    case sendMessageFill = "core.send.message.fill"
    /// Emotes and stickers (`face.smiling`).
    case emote = "core.emote"
    case emoteFill = "core.emote.fill"
    /// Create (`plus`): a new post, the create menu.
    case plus = "core.plus"
    case plusFill = "core.plus.fill"
    /// A QR code (`qrcode`): a profile's, a place's, a channel's.
    case qrcode = "core.qrcode"
    case qrcodeFill = "core.qrcode.fill"
    /// Select Text (`text.magnifyingglass`, `selection.pin.in.out`).
    case selectText = "core.select.text"
    case selectTextFill = "core.select.text.fill"
    /// A timer (`timer`): the capture timer, a timed mute.
    case timer = "core.timer"
    case timerFill = "core.timer.fill"
    /// Clear or remove from History (`clock.badge.xmark`).
    case historyClear = "core.history.clear"
    case historyClearFill = "core.history.clear.fill"
    /// Unfollow and Remove Follower (`person.badge.minus`,
    /// `person.crop.circle.badge.minus`).
    case unfollow = "core.unfollow"
    case unfollowFill = "core.unfollow.fill"
    /// The map's depths on the edge zoom ruler's label (#2668): the world, a
    /// country, a city, a street.
    case world = "core.world"
    case worldFill = "core.world.fill"
    case country = "core.country"
    case countryFill = "core.country.fill"
    case city = "core.city"
    case cityFill = "core.city.fill"
    case street = "core.street"
    case streetFill = "core.street.fill"
    /// The owner's chevrons (#2693): disclosures, See all, expanders, the way
    /// back, and the navigation bar's back indicator (`chevronLeft`). The
    /// system's `.forward` / `.backward` sites take right / left flipped for
    /// a right-to-left layout.
    case chevronRight = "core.chevron.right"
    case chevronRightFill = "core.chevron.right.fill"
    case chevronLeft = "core.chevron.left"
    case chevronLeftFill = "core.chevron.left.fill"
    case chevronUp = "core.chevron.up"
    case chevronUpFill = "core.chevron.up.fill"
    case chevronDown = "core.chevron.down"
    case chevronDownFill = "core.chevron.down.fill"

    // Settings' glyphs, the owner's (#2894, `dev/symbols/family`): one per
    // root row, the page in outline (the owner's choice, 2026-12-13), and
    // wherever a glyph means the same (the table in `family/README.md`).
    /// Account: a profile card (`person.crop.circle` in Settings).
    case account = "core.account"
    case accountFill = "core.account.fill"
    /// Security and Login: a key (`lock.shield` in Settings).
    case key = "core.key"
    case keyFill = "core.key.fill"
    /// Family and Teens: an adult and a child (`figure.2.and.child.holdinghands`).
    case family = "core.family"
    case familyFill = "core.family.fill"
    /// Wallet and Purchases: a wallet with its clasp (`creditcard`).
    case wallet = "core.wallet"
    case walletFill = "core.wallet.fill"
    /// Ads and Data: a target (`chart.bar.doc.horizontal`).
    case target = "core.target"
    case targetFill = "core.target.fill"
    /// Safety, a status in good standing: a shield with a tick (`exclamationmark.shield`, `checkmark.shield`).
    case shieldCheck = "core.shield.check"
    case shieldCheckFill = "core.shield.check.fill"
    /// What you see, who sees you: an eye (`eye`).
    case eye = "core.eye"
    case eyeFill = "core.eye.fill"
    /// Your activity, a history: the history arrow round two hands (`clock.arrow.circlepath`).
    case activity = "core.activity"
    case activityFill = "core.activity.fill"
    /// Playback and Sound: play with two waves (`play.rectangle`).
    case playback = "core.playback"
    case playbackFill = "core.playback.fill"
    /// Display: a sun (`circle.lefthalf.filled`).
    case display = "core.display"
    case displayFill = "core.display.fill"
    /// Comments on media: a photo with a bubble (`core.comment` in Settings).
    case photoComment = "core.photo.comment"
    case photoCommentFill = "core.photo.comment.fill"
    /// Language: a globe (`globe` where it means a language).
    case globe = "core.globe"
    case globeFill = "core.globe.fill"
    /// Storage: a two-tier cylinder (`internaldrive`).
    case storage = "core.storage"
    case storageFill = "core.storage.fill"
    /// Battery: a battery at its low level (`battery.50`).
    case battery = "core.battery"
    case batteryFill = "core.battery.fill"
    /// Help and Support: a lifebuoy (`questionmark.circle` where it means help).
    case help = "core.help"
    case helpFill = "core.help.fill"
    /// Legal: a pair of scales (`doc.text` in Settings, the Legal Notice's `building.columns`).
    case legal = "core.legal"
    case legalFill = "core.legal.fill"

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
        case .repost, .repostFill: "Repost"
        case .save: "Save"
        case .saved: "Saved"
        case .crown, .crownFilled: GemSymbol.name
        case .settings, .settingsFill: "Settings"
        case .search, .searchFill: "Search"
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
        case .message, .messageFill, .tabMessage, .tabMessageFill, .tabMessageBadge, .tabMessageBadgeFill: "Messages"
        case .play, .playCircle: "Play"
        case .pause: "Pause"
        case .megaphone, .megaphoneFill: "Channel"
        case .login, .loginFill: "Sign in"
        case .logout, .logoutFill: "Log Out"
        case .signup, .signupFill: "Sign Up"
        case .emptyFrame, .emptyFrameFill: "Unavailable"
        case .friends, .friendsFill: "Friends"
        case .lock, .lockFill: "Locked"
        case .lockOpen, .lockOpenFill: "Unlocked"
        case .copy, .copyFill: "Copy"
        case .paste, .pasteFill: "Paste"
        case .link, .linkFill: "Link"
        case .edit, .editFill: "Edit"
        case .compose, .composeFill: "Compose"
        case .sendMessage, .sendMessageFill: "Send"
        case .emote, .emoteFill: "Emotes"
        case .plus, .plusFill: "Create"
        case .qrcode, .qrcodeFill: "QR Code"
        case .selectText, .selectTextFill: "Select Text"
        case .timer, .timerFill: "Timer"
        case .historyClear, .historyClearFill: "Clear History"
        case .unfollow, .unfollowFill: "Unfollow"
        case .world, .worldFill: "World"
        case .country, .countryFill: "Country"
        case .city, .cityFill: "City"
        case .street, .streetFill: "Street"
        case .account, .accountFill: "Account"
        case .key, .keyFill: "Security"
        case .family, .familyFill: "Family"
        case .wallet, .walletFill: "Wallet"
        case .target, .targetFill: "Ads"
        case .shieldCheck, .shieldCheckFill: "Safety"
        case .eye, .eyeFill: "Visibility"
        case .activity, .activityFill: "Activity"
        case .playback, .playbackFill: "Playback"
        case .display, .displayFill: "Display"
        case .photoComment, .photoCommentFill: "Comments on Media"
        case .globe, .globeFill: "Language"
        case .storage, .storageFill: "Storage"
        case .battery, .batteryFill: "Battery"
        case .help, .helpFill: "Help"
        case .legal, .legalFill: "Legal"
        case .chevronRight, .chevronRightFill: "Next"
        case .chevronLeft, .chevronLeftFill: "Back"
        case .chevronUp, .chevronUpFill: "Up"
        case .chevronDown, .chevronDownFill: "Down"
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
