import LaunchArguments

/// The full-screen MEDIA page's layout: #2651's, the default since the
/// owner validated it on the device (2026-12-02), or the classic one behind
/// `-snap-layout-classic` (DEBUG). A text page always keeps the classic
/// chrome.
///
/// ```
///   classic      [‹] ……… [♥ 250]      column ♥ ⟨emotes⟩ ↗
///                bottom: danmaku, caption, strip · [author][☆ ⇄][◉]
///   authorOnTop  [‹] alone                                 (#2651)
///                column: ◉ alone
///                bottom: (◉) name (Follow), caption, strip edge to edge ·
///                        [↗ ☆ 💬 ♥] │ 😆 🔥 … the emotes   (#2779)
/// ```
///
/// Read when the screen is made, so a switch takes effect on the next
/// full-screen page that opens.
enum SnapPageLayout: Equatable {
    /// `-snap-layout-classic`: the screen before #2651.
    case classic
    /// The default (#2651): the author line above the caption, the page's
    /// own `[↗ ☆ 💬 ♥] │ emotes` bar (#2779).
    case authorOnTop

    /// The layout the flags ask for now.
    static func fromFlags() -> SnapPageLayout {
        DebugFlags.isOn("-snap-layout-classic") ? .classic : .authorOnTop
    }

    /// #2651: the page draws its own footer (`SnapPageFooter`) on a dark
    /// band — the danmaku, the zone and the empty state leave the page, the
    /// toolbar shows nothing, the emote wheel goes.
    var hasPageFooter: Bool { self == .authorOnTop }

    /// The balance leaves the top bar for the heart's stake menu (#2336).
    var showsBalanceInStakeMenu: Bool { self == .authorOnTop }

    /// The page's Follow never undoes itself: Unfollow is the share sheet's
    /// (the author line's Follow, #2651).
    var offersUnfollowInShareSheet: Bool { self == .authorOnTop }

    /// The emote wheel stands in the column: the classic layout only.
    var showsEmoteWheel: Bool { self == .classic }

    /// `-media-actions-beside-follow` (#3044, DEBUG): on the default layout's
    /// media pages, ♥ ☆ ↗ beside Follow on the author line, a resting comment
    /// field at the bottom in the emotes' place (#3056), the caption and the
    /// sound one row. Off, the page is #2779's.
    static func actionsBesideFollowFromFlags() -> Bool {
        #if DEBUG
        DebugFlags.isOn("-media-actions-beside-follow")
        #else
        false
        #endif
    }
}
