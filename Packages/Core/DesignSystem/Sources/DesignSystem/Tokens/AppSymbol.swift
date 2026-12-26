import UIKit

/// THE APP'S SIGNATURE GLYPHS (#1128): the verbs and currencies a viewer
/// meets on every card — like, comment, repost, save, share, gems —
/// drawn as the app's own custom SF Symbols, by name, never spelled at a
/// call site.
///
/// The owner's decisions (2026-10-14, #1128):
/// - **The art is the owner's**, every glyph of the set (their icon family,
///   #2693; the heart since #2894), imported as custom SF Symbols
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
    /// The microphone (#3030, the owner's lot 12): a capsule on an arc
    /// cradle and a stem, no base; the fill fills the capsule.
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
    // (#2643, `dev/symbols/tabs/message`). The owner's play squircle (#2070)
    // was For You's, kept for the tab's return (#2453, `TabGlyph`).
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
    /// picture — also Follow in a card's menu, the mirror of `unfollow`.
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
    /// The arrow of `sendMessage` alone, for a button that is its disc: the
    /// composer's last bubble, whose glass takes the colour (#3160).
    case sendArrow = "core.send.arrow"
    case sendArrowFill = "core.send.arrow.fill"
    /// Emotes and stickers (`face.smiling`): the owner's sticker, redrawn
    /// 2026-12-19 (#3034): oval eyes, the folded corner filled in both faces.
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

    // The owner's lots 1–12 (#2954, `dev/symbols/family/lots`): every glyph
    // the app still drew from SF Symbols, redrawn in their family, outline and
    // `.fill`, each as large to the eye as the system glyph it replaces (the
    // name table: `dev/symbols/family/README.md`). No site draws them yet:
    // #2955–#2958 and #2953 place them (`awaitingPlaces` in the manifest).
    // Their VoiceOver labels: `lotLabels` (`AppSymbol+Lots.swift`).
    // Lot 1: alerts and statuses.
    /// A warning triangle (`exclamationmark.triangle`, `exclamationmark.triangle.fill`).
    case alertTriangle = "core.alert"
    case alertTriangleFill = "core.alert.fill"
    /// An exclamation mark in a circle (`exclamationmark.circle`, `exclamationmark.circle.fill`).
    case warningCircle = "core.warning"
    case warningCircleFill = "core.warning.fill"
    /// The circular arrows round an exclamation mark (`exclamationmark.arrow.circlepath`).
    case syncError = "core.sync.error"
    case syncErrorFill = "core.sync.error.fill"
    /// A tick (`checkmark`).
    case check = "core.check"
    case checkFill = "core.check.fill"
    /// A tick in a circle (`checkmark.circle`, `checkmark.circle.fill`).
    case checkCircle = "core.check.circle"
    case checkCircleFill = "core.check.circle.fill"
    /// A tick in an eight-lobed seal (`checkmark.seal`, `checkmark.seal.fill`).
    case verified = "core.verified"
    case verifiedFill = "core.verified.fill"
    /// An i in a circle (`info.circle`, `info.circle.fill`).
    case infoCircle = "core.info"
    case infoCircleFill = "core.info.fill"
    /// A question mark in a circle (`questionmark.circle`).
    case question = "core.question"
    case questionFill = "core.question.fill"
    /// A cross (`xmark`).
    case closeMark = "core.close"
    case closeMarkFill = "core.close.fill"
    /// A cross in a circle (`xmark.circle`, `xmark.circle.fill`).
    case closeCircle = "core.close.circle"
    case closeCircleFill = "core.close.circle.fill"
    /// A plus in a circle (`plus.circle.fill`).
    case plusCircle = "core.plus.circle"
    case plusCircleFill = "core.plus.circle.fill"
    /// A minus in a circle (`minus.circle`, `minus.circle.fill`).
    case minusCircle = "core.minus.circle"
    case minusCircleFill = "core.minus.circle.fill"
    /// A circle (`circle`, `circle.fill`).
    case circle = "core.circle"
    case circleFill = "core.circle.fill"
    /// A dashed circle (`circle.dashed`, `circle.dotted`, `circle.dashed.inset.filled`).
    case circleDashed = "core.circle.dashed"
    case circleDashedFill = "core.circle.dashed.fill"
    /// A circle barred (`nosign`, `circle.slash`).
    case prohibited = "core.prohibited"
    case prohibitedFill = "core.prohibited.fill"
    /// A clock (`clock`, `clock.fill`).
    case clockFace = "core.clock"
    case clockFaceFill = "core.clock.fill"
    /// An hourglass (`hourglass`).
    case hourglass = "core.hourglass"
    case hourglassFill = "core.hourglass.fill"
    /// The wifi arcs (`wifi`).
    case wifi = "core.wifi"
    case wifiFill = "core.wifi.fill"
    /// The wifi arcs barred (`wifi.slash`).
    case wifiSlash = "core.wifi.slash"
    case wifiSlashFill = "core.wifi.slash.fill"
    /// The wifi arcs with an exclamation mark (`wifi.exclamationmark`).
    case wifiAlert = "core.wifi.alert"
    case wifiAlertFill = "core.wifi.alert.fill"
    /// Three dots (`ellipsis`).
    case moreDots = "core.more"
    case moreDotsFill = "core.more.fill"
    /// The eye barred (`eye.slash`).
    case eyeSlash = "core.eye.slash"
    case eyeSlashFill = "core.eye.slash.fill"
    // Lot 2: people and contacts.
    /// A person in a circle (`person.crop.circle`, `person.crop.circle.fill`).
    case profileCircle = "core.profile"
    case profileCircleFill = "core.profile.fill"
    /// A person with a tick (`person.crop.circle.badge.checkmark`).
    case profileCheck = "core.profile.check"
    case profileCheckFill = "core.profile.check.fill"
    /// A person with a question mark (`person.crop.circle.badge.questionmark`).
    case profileQuestion = "core.profile.question"
    case profileQuestionFill = "core.profile.question.fill"
    /// A person with a cross (`person.crop.circle.badge.xmark`).
    case profileRemove = "core.profile.remove"
    case profileRemoveFill = "core.profile.remove.fill"
    /// A person with a clock (`person.badge.clock`).
    case profileClock = "core.profile.clock"
    case profileClockFill = "core.profile.clock.fill"
    /// A person with a shield (`person.badge.shield.checkmark`).
    case profileShield = "core.profile.shield"
    case profileShieldFill = "core.profile.shield.fill"
    /// Two people, one behind the other (`person.2`, `person.2.fill`, `person.2.circle`, `person.3`).
    case peopleGroup = "core.people"
    case peopleGroupFill = "core.people.fill"
    /// A raised hand (`hand.raised`, `hand.raised.fill`).
    case handRaised = "core.hand.raised"
    case handRaisedFill = "core.hand.raised.fill"
    /// A raised hand barred (`hand.raised.slash`, `hand.raised.slash.fill`).
    case handRaisedSlash = "core.hand.raised.slash"
    case handRaisedSlashFill = "core.hand.raised.slash.fill"
    /// A thumb down (`hand.thumbsdown`).
    case thumbsDown = "core.thumbs.down"
    case thumbsDownFill = "core.thumbs.down.fill"
    /// An at sign (`at`).
    case atSign = "core.mention"
    case atSignFill = "core.mention.fill"
    /// An envelope (`envelope`).
    case envelope = "core.envelope"
    case envelopeFill = "core.envelope.fill"
    /// A handset (`phone`).
    case phoneHandset = "core.phone"
    case phoneHandsetFill = "core.phone.fill"
    /// A speech bubble with caption lines (`captions.bubble`).
    case captions = "core.captions"
    case captionsFill = "core.captions.fill"
    /// The Messages bubble with a tick (`checkmark.message`).
    case messageCheck = "core.message.check"
    case messageCheckFill = "core.message.check.fill"
    /// An arrow turning back left (`arrowshape.turn.up.left`, `arrowshape.turn.up.left.fill`).
    case replyArrow = "core.reply"
    case replyArrowFill = "core.reply.fill"
    /// A tray (`tray`).
    case inbox = "core.inbox"
    case inboxFill = "core.inbox.fill"
    /// A pennant on its pole (`flag`, `flag.fill`).
    case reportFlag = "core.report"
    case reportFlagFill = "core.report.fill"
    // Lot 3: media and sound.
    /// A music note (`music.note`).
    case musicNote = "core.music.note"
    case musicNoteFill = "core.music.note.fill"
    /// A music note barred (`music.note.slash`).
    case musicNoteSlash = "core.music.note.slash"
    case musicNoteSlashFill = "core.music.note.slash.fill"
    /// A speaker with two waves (`speaker.wave.2`, `speaker.wave.2.fill`).
    case speaker = "core.speaker"
    case speakerFill = "core.speaker.fill"
    /// A speaker with one wave (`speaker.wave.1`).
    case speakerLow = "core.speaker.low"
    case speakerLowFill = "core.speaker.low.fill"
    /// A speaker barred (`speaker.slash`, `speaker.slash.fill`).
    case speakerSlash = "core.speaker.slash"
    case speakerSlashFill = "core.speaker.slash.fill"
    /// Six bars of a waveform (`waveform`).
    case waveform = "core.waveform"
    case waveformFill = "core.waveform.fill"
    /// Play in a frame (`play.rectangle`, `play.rectangle.fill`, `rectangle.on.rectangle.angled`).
    case videoPlay = "core.video.play"
    case videoPlayFill = "core.video.play.fill"
    /// A video camera (`video.fill`).
    case videoCamera = "core.video"
    case videoCameraFill = "core.video.fill"
    /// A video camera barred (`video.slash.fill`).
    case videoSlash = "core.video.slash"
    case videoSlashFill = "core.video.slash.fill"
    /// A film strip (`film`).
    case film = "core.film"
    case filmFill = "core.film.fill"
    /// A frame with a small frame inside (`pip`).
    case pip = "core.pip"
    case pipFill = "core.pip.fill"
    /// A two-by-two grid of posts (`rectangle.stack`).
    case postsGrid = "core.posts"
    case postsGridFill = "core.posts.fill"
    /// Two squares, one over the other (`square.fill.on.square.fill`).
    case carouselStack = "core.carousel"
    case carouselStackFill = "core.carousel.fill"
    /// Two arrows going out (`arrow.up.left.and.arrow.down.right`).
    case expandArrows = "core.expand"
    case expandArrowsFill = "core.expand.fill"
    /// Two arrows coming in (`arrow.down.right.and.arrow.up.left`).
    case collapseArrows = "core.collapse"
    case collapseArrowsFill = "core.collapse.fill"
    /// A page with a turned corner (`book.pages`, `book.closed.fill`).
    case book = "core.book"
    case bookFill = "core.book.fill"
    /// A folder (`folder`).
    case folder = "core.folder"
    case folderFill = "core.folder.fill"
    /// A keyboard (`keyboard`).
    case keyboardKeys = "core.keyboard"
    case keyboardKeysFill = "core.keyboard.fill"
    // Lot 4: the camera.
    /// Three overlapping circles (`camera.filters`).
    case filterCircles = "core.filters"
    case filterCirclesFill = "core.filters.fill"
    /// A lightning bolt (`bolt`, `bolt.fill`).
    case bolt = "core.bolt"
    case boltFill = "core.bolt.fill"
    /// A lightning bolt barred (`bolt.slash`).
    case boltSlash = "core.bolt.slash"
    case boltSlashFill = "core.bolt.slash.fill"
    /// A lightning bolt with an A (`bolt.badge.automatic`).
    case boltAuto = "core.bolt.auto"
    case boltAutoFill = "core.bolt.auto.fill"
    /// A camera with two turning arrows (`arrow.triangle.2.circlepath.camera`).
    case cameraFlip = "core.camera.flip"
    case cameraFlipFill = "core.camera.flip.fill"
    /// A frame with corner marks (`aspectratio`).
    case aspectRatio = "core.aspect.ratio"
    case aspectRatioFill = "core.aspect.ratio.fill"
    /// A three-by-three grid (`squareshape.split.3x3`).
    case gridLines = "core.grid"
    case gridLinesFill = "core.grid.fill"
    /// A dashed square (`square.dashed`).
    case gridOff = "core.grid.off"
    case gridOffFill = "core.grid.off.fill"
    /// A grid of dots in a circle (`circle.grid.3x3`).
    case grainDots = "core.grain"
    case grainDotsFill = "core.grain.fill"
    /// A 3 in a circle (`3.circle`).
    case countdownThree = "core.countdown.three"
    case countdownThreeFill = "core.countdown.three.fill"
    /// A 10 in a circle (`10.circle`).
    case countdownTen = "core.countdown.ten"
    case countdownTenFill = "core.countdown.ten.fill"
    /// A key with a cross, pointing left (`delete.left`, `delete.left.fill`).
    case backspace = "core.backspace"
    case backspaceFill = "core.backspace.fill"
    // Lot 5: text and lists.
    /// Lines aligned left (`text.alignleft`).
    case alignLeft = "core.align.left"
    case alignLeftFill = "core.align.left.fill"
    /// Lines centred (`text.aligncenter`).
    case alignCenter = "core.align.center"
    case alignCenterFill = "core.align.center.fill"
    /// Lines aligned right (`text.alignright`).
    case alignRight = "core.align.right"
    case alignRightFill = "core.align.right.fill"
    /// An A and an a (`textformat`).
    case textFormat = "core.text.format"
    case textFormatFill = "core.text.format.fill"
    /// The letters abc (`textformat.abc`).
    case textAbc = "core.text.abc"
    case textAbcFill = "core.text.abc.fill"
    /// A letter A (`character`).
    case letter = "core.letter"
    case letterFill = "core.letter.fill"
    /// A letter A in a frame (`character.textbox`).
    case letterBox = "core.letter.box"
    case letterBoxFill = "core.letter.box.fill"
    /// A large and a small A (`textformat.size`).
    case textSize = "core.text.size"
    case textSizeFill = "core.text.size.fill"
    /// Quotation marks (`text.quote`).
    case quote = "core.quote"
    case quoteFill = "core.quote.fill"
    /// Lines with a cross (`text.badge.xmark`).
    case textSlash = "core.text.slash"
    case textSlashFill = "core.text.slash.fill"
    /// A bulleted list (`list.bullet`, `list.bullet.rectangle`).
    case listBullet = "core.list.bullet"
    case listBulletFill = "core.list.bullet.fill"
    /// A hash sign (`number`).
    case hashSign = "core.hashtag"
    case hashSignFill = "core.hashtag.fill"
    /// The return arrow (`return`).
    case returnKey = "core.return"
    case returnKeyFill = "core.return.fill"
    /// Three lines narrowing down (`line.3.horizontal.decrease`).
    case filterLines = "core.filter"
    case filterLinesFill = "core.filter.fill"
    /// Three sliders (`slider.horizontal.3`).
    case sliders = "core.sliders"
    case slidersFill = "core.sliders.fill"
    /// An arrow pointing up left (`arrow.up.left`).
    case arrowUpLeft = "core.arrow.up.left"
    case arrowUpLeftFill = "core.arrow.up.left.fill"
    // Lot 6: the editor's tools.
    /// Scissors (`scissors`).
    case scissors = "core.scissors"
    case scissorsFill = "core.scissors.fill"
    /// Crop marks with a turning arrow (`crop.rotate`).
    case crop = "core.crop"
    case cropFill = "core.crop.fill"
    /// A frame with a turning arrow (`rotate.left`).
    case rotate = "core.rotate"
    case rotateFill = "core.rotate.fill"
    /// An arrow turning back (`arrow.uturn.backward`, `arrow.uturn.forward`).
    case undo = "core.undo"
    case undoFill = "core.undo.fill"
    /// A circular arrow (`arrow.clockwise`, `arrow.counterclockwise`).
    case refreshArrow = "core.refresh"
    case refreshArrowFill = "core.refresh.fill"
    /// A wand with stars (`wand.and.stars`).
    case wand = "core.wand"
    case wandFill = "core.wand.fill"
    /// Three sparkles (`sparkles`).
    case sparkles = "core.sparkles"
    case sparklesFill = "core.sparkles.fill"
    /// Two triangles facing each other (`arrow.trianglehead.left.and.right.righttriangle.left.righttriangle.right`).
    case mirror = "core.mirror"
    case mirrorFill = "core.mirror.fill"
    /// Stacked layers (`square.3.layers.3d.top.filled`).
    case layers = "core.layers"
    case layersFill = "core.layers.fill"
    /// A strip cut in three (`rectangle.split.3x1`, `timeline.selection`).
    case splitStrip = "core.split"
    case splitStripFill = "core.split.fill"
    /// Two arrows pressing a frame (`rectangle.compress.vertical`).
    case compress = "core.compress"
    case compressFill = "core.compress.fill"
    /// A dial with its needle (`speedometer`).
    case speedDial = "core.speed"
    case speedDialFill = "core.speed.fill"
    /// An arrow out of a square (`arrow.right.square`).
    case continueArrow = "core.continue"
    case continueArrowFill = "core.continue.fill"
    /// A tray with a clock (`square.and.arrow.down.badge.clock`).
    case draftScheduled = "core.draft.scheduled"
    case draftScheduledFill = "core.draft.scheduled.fill"
    /// A square (`square.fill`, `rectangle.fill`).
    case squareShape = "core.square"
    case squareShapeFill = "core.square.fill"
    /// Two chevrons, up and down (`chevron.up.chevron.down`).
    case chevronUpDown = "core.chevron.up.down"
    case chevronUpDownFill = "core.chevron.up.down.fill"
    // Lot 7: the editor's image adjustments.
    /// A crescent moon (`moon`, `moon.fill`).
    case moon = "core.moon"
    case moonFill = "core.moon.fill"
    /// A circle, half filled (`circle.lefthalf.filled`, `circle.tophalf.filled`, `circle.bottomhalf.filled`, `triangle.lefthalf.filled`).
    case contrastCircle = "core.contrast"
    case contrastCircleFill = "core.contrast.fill"
    /// A drop, half filled (`drop.halffull`).
    case saturationDrop = "core.saturation"
    case saturationDropFill = "core.saturation.fill"
    /// A thermometer (`thermometer.medium`).
    case temperature = "core.temperature"
    case temperatureFill = "core.temperature.fill"
    /// A swirl (`hurricane`).
    case swirl = "core.swirl"
    case swirlFill = "core.swirl.fill"
    /// Three waves (`water.waves`).
    case waves = "core.waves"
    case wavesFill = "core.waves.fill"
    // Lot 8: the map and places.
    /// A target sight (`location`, `location.fill`).
    case location = "core.location"
    case locationFill = "core.location.fill"
    /// A target sight barred (`location.slash`).
    case locationSlash = "core.location.slash"
    case locationSlashFill = "core.location.slash.fill"
    /// A map pin (`mappin`).
    case mappin = "core.mappin"
    case mappinFill = "core.mappin.fill"
    /// A map pin barred (`mappin.slash`).
    case mappinSlash = "core.mappin.slash"
    case mappinSlashFill = "core.mappin.slash.fill"
    /// A map pin in a circle (`mappin.circle`, `mappin.circle.fill`).
    case mappinCircle = "core.mappin.circle"
    case mappinCircleFill = "core.mappin.circle.fill"
    /// A map pin in a circle, barred (`mappin.slash.circle`).
    case mappinCircleSlash = "core.mappin.circle.slash"
    case mappinCircleSlashFill = "core.mappin.circle.slash.fill"
    /// A map pin over its ground (`mappin.and.ellipse`).
    case mappinGround = "core.mappin.ground"
    case mappinGroundFill = "core.mappin.ground.fill"
    /// Four arrows (`arrow.up.and.down.and.arrow.left.and.right`).
    case move = "core.move"
    case moveFill = "core.move.fill"
    /// A trophy (`trophy.fill`).
    case trophy = "core.trophy"
    case trophyFill = "core.trophy.fill"
    /// A storefront (`storefront.fill`).
    case shop = "core.shop"
    case shopFill = "core.shop.fill"
    /// An airplane (`airplane`).
    case airplane = "core.airplane"
    case airplaneFill = "core.airplane.fill"
    /// A calendar (`calendar`).
    case calendar = "core.calendar"
    case calendarFill = "core.calendar.fill"
    /// A briefcase (`briefcase`).
    case briefcase = "core.briefcase"
    case briefcaseFill = "core.briefcase.fill"
    // Lot 9: wallet, emotes and celebrations.
    /// A heart in a circle (`heart.circle.fill`).
    case heartCircle = "core.heart.circle"
    case heartCircleFill = "core.heart.circle.fill"
    /// A flame (`flame`, `flame.fill`).
    case flame = "core.flame"
    case flameFill = "core.flame.fill"
    /// A gift (`gift`).
    case gift = "core.gift"
    case giftFill = "core.gift.fill"
    /// A palette (`paintpalette`).
    case paintPalette = "core.palette"
    case paintPaletteFill = "core.palette.fill"
    /// An app with a badge (`app.badge`, `app.badge.checkmark`).
    case appBadge = "core.app.badge"
    case appBadgeFill = "core.app.badge.fill"
    /// An arrow out of a circle (`arrow.up.forward.circle`).
    case linkExternal = "core.link.external"
    case linkExternalFill = "core.link.external.fill"
    /// A fork and a knife (`fork.knife`).
    case forkKnife = "core.food"
    case forkKnifeFill = "core.food.fill"
    /// A leaf (`leaf`).
    case leaf = "core.leaf"
    case leafFill = "core.leaf.fill"
    /// A light bulb (`lightbulb`).
    case lightbulb = "core.lightbulb"
    case lightbulbFill = "core.lightbulb.fill"
    /// A party popper (`party.popper`, `party.popper.fill`).
    case party = "core.party"
    case partyFill = "core.party.fill"
    /// A cup on its saucer (`cup.and.saucer`).
    case cup = "core.cup"
    case cupFill = "core.cup.fill"
    /// The infinity sign (`infinity`).
    case infinitySign = "core.infinity"
    case infinitySignFill = "core.infinity.fill"
    /// A waving hand (`hand.wave`).
    case handWave = "core.hand.wave"
    case handWaveFill = "core.hand.wave.fill"
    /// A basket with a minus (`cart.badge.minus`).
    case cartMinus = "core.cart.minus"
    case cartMinusFill = "core.cart.minus.fill"
    /// A C in a circle (`c.circle`).
    case copyright = "core.copyright"
    case copyrightFill = "core.copyright.fill"
    // Lot 10: devices and connections.
    /// A smartphone (`iphone`, `candybarphone`).
    case smartphone = "core.smartphone"
    case smartphoneFill = "core.smartphone.fill"
    /// A tablet (`ipad`).
    case tablet = "core.tablet"
    case tabletFill = "core.tablet.fill"
    /// A laptop (`laptopcomputer`, `pc`).
    case laptop = "core.laptop"
    case laptopFill = "core.laptop.fill"
    /// A laptop and a phone (`laptopcomputer.and.iphone`).
    case devices = "core.devices"
    case devicesFill = "core.devices.fill"
    /// A smartphone with waves (`iphone.radiowaves.left.and.right`).
    case smartphoneWaves = "core.smartphone.waves"
    case smartphoneWavesFill = "core.smartphone.waves.fill"
    /// An antenna with waves (`antenna.radiowaves.left.and.right`).
    case antenna = "core.antenna"
    case antennaFill = "core.antenna.fill"
    /// A smartphone with a lock (`lock.iphone`).
    case smartphoneLock = "core.smartphone.lock"
    case smartphoneLockFill = "core.smartphone.lock.fill"
    /// A key in a viewfinder (`key.viewfinder`).
    case keyScan = "core.key.scan"
    case keyScanFill = "core.key.scan.fill"
    /// A server rack (`server.rack`).
    case server = "core.server"
    case serverFill = "core.server.fill"
    /// A shield (`shield`).
    case shield = "core.shield"
    case shieldFill = "core.shield.fill"
    /// Two squares linked (`app.connected.to.app.below.fill`).
    case appsLinked = "core.apps.linked"
    case appsLinkedFill = "core.apps.linked.fill"
    // Lot 11: documents and data.
    /// A page with lines (`doc.text`).
    case document = "core.document"
    case documentFill = "core.document.fill"
    /// A page with a magnifier (`doc.text.magnifyingglass`).
    case documentSearch = "core.document.search"
    case documentSearchFill = "core.document.search.fill"
    /// A page with a zip (`doc.zipper`).
    case archive = "core.archive"
    case archiveFill = "core.archive.fill"
    /// A page with an arrow down (`arrow.down.doc`).
    case documentDownload = "core.document.download"
    case documentDownloadFill = "core.document.download.fill"
    /// An arrow into a box (`arrow.down.circle`, `square.and.arrow.down`).
    case download = "core.download"
    case downloadFill = "core.download.fill"
    /// An arrow out of a box (`square.and.arrow.up`).
    case export = "core.export"
    case exportFill = "core.export.fill"
    /// Bars in a square (`chart.bar`, `chart.bar.doc.horizontal`).
    case chart = "core.chart"
    case chartFill = "core.chart.fill"
    /// A heart in a square (`heart.text.square`).
    case health = "core.health"
    case healthFill = "core.health.fill"
    /// A checkerboard in a square (`checkerboard.rectangle`).
    case transparency = "core.transparency"
    case transparencyFill = "core.transparency.fill"
    /// A walker with speed lines (`figure.walk.motion`).
    case motionWalker = "core.motion"
    case motionWalkerFill = "core.motion.fill"
    /// An insect (`ant`).
    case bug = "core.bug"
    case bugFill = "core.bug.fill"
    // Lot 12: beyond the inventory.
    /// A tag (`tag`).
    case tag = "core.tag"
    case tagFill = "core.tag.fill"
    /// The comment's bubble with → in a disc: the comments open, in the app
    /// (`commentaire-ouvrir`, the quick composer's View comments, #3008).
    case commentOpen = "core.comment.open"
    case commentOpenFill = "core.comment.open.fill"
    /// The same bubble with ↗: the comments elsewhere (`commentaire-lien`,
    /// #3008; no place yet).
    case commentLink = "core.comment.link"
    case commentLinkFill = "core.comment.link.fill"

    /// The glyph as a template image, sized by `configuration` (a text style
    /// for a glyph beside text, a point size for fixed chrome — see
    /// `textStyle(_:)` and `fixed(_:)`).
    public func image(_ configuration: UIImage.SymbolConfiguration? = nil) -> UIImage? {
        let image = UIImage(named: rawValue, in: .module, with: configuration)
        image?.accessibilityLabel = accessibilityLabel
        // Alone in a bubble, the glyph is centred for the eye (`OpticalCentre`).
        return image?.carrying(self)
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
        case .sendMessage, .sendMessageFill, .sendArrow, .sendArrowFill: "Send"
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
        default: Self.lotLabels[self] ?? rawValue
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
