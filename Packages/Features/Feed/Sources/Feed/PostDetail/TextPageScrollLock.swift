import UIKit

/// ⚠️ A TEXT PAGE OPENS LOCKED (#2844, the owner 2026-12-11): its comments
/// do not scroll until the reader asks for more than the page shows.
///
/// - **Locked**, the page is the post and its most popular comments, enough
///   for the list to run on under the toolbar to the page's end; a vertical
///   swipe turns the post (`TextPageDragRule`), and the toolbar's ↑↓ is out
///   of the bar (`TextPageToolbarRule.arrow`, #3020).
/// - **Unlocked** by a tap on "N more comments" (which loads the next ones),
///   on a long post's "… See more" (which unfolds it in place) or on "View N
///   more replies" (which opens the thread). Then the list scrolls, and a drag
///   that starts at one of its ends turns the post.
/// - **Every arrival on a post** locks it again, at its top, its post folded.
///
/// ⚠️ VOICEOVER IS NEVER LOCKED OUT (`holdsList`): the lock is a rule for the
/// finger. VoiceOver reads the list row by row and scrolls it to the row it
/// focuses, and turns the post through the page's "Next post" / "Previous
/// post" actions, so under VoiceOver the list is the unlocked one — the ↑↓
/// live, every row reachable.
///
/// Pure, for tests (`TextPageScrollLockTests`); the page keeps one
/// (`PostDetailTextPage.lock`).
struct TextPageScrollLock: Equatable {
    /// What the reader tapped to unlock the list.
    enum Unlock: Equatable, Sendable {
        /// "N more comments", the toolbar's centre: the next comments too.
        case moreComments
        /// A long post's "… See more": the post unfolds in place.
        case seeMore
        /// "View N more replies": the thread opens.
        case moreReplies
        /// Opened on a comment (a notification's first unseen one, #2715):
        /// the page lands mid-list, and the reader reads on from there (the
        /// owner 2026-12-11).
        case landing
    }

    /// Whether the list holds still.
    private(set) var isLocked = true
    /// Whether the post shows whole: a "… See more" was tapped since the
    /// arrival.
    private(set) var unfoldsPost = false

    /// The reader arrived on the post: locked at its top, its post folded.
    mutating func arrive() {
        isLocked = true
        unfoldsPost = false
    }

    /// The reader asked for more than the page shows.
    mutating func unlock(_ reason: Unlock) {
        isLocked = false
        if reason == .seeMore { unfoldsPost = true }
    }

    /// Whether the list holds still for the reader now: locked, and VoiceOver
    /// is not reading it.
    func holdsList(voiceOverRunning: Bool) -> Bool {
        isLocked && !voiceOverRunning
    }
}

/// How many comments a text page asks for at its opening (#2844, the owner
/// 2026-12-11): enough to fill the device's screen, with a small margin, in
/// the comments request's existing `limit` — the backend changes nothing.
///
/// The screen below the top bar, less the smallest post a page can open on,
/// is filled with the smallest row a comment can be: a one-line top-level
/// comment. Every real row is at least that tall, so the count never falls
/// short of the screen; a page whose rows are taller simply holds some back
/// for the toolbar's centre. Pure, for tests (`TextPageScrollLockTests`).
enum TextPageOpening {
    /// A one-line top-level comment's row: face, name and one line of body,
    /// at the default text size — 55 pt, measured through the stream's own
    /// rows on iOS 27 (iPhone 17 Pro Max simulator, 2026-12-11).
    static let smallestCommentRow: CGFloat = 55
    /// The smallest a post's card stands on its page: the author's band,
    /// one line of words and the closing line, with the hairline under it —
    /// 116 pt, measured as `smallestCommentRow`.
    static let smallestPost: CGFloat = 116
    /// The margin past the screen: one comment more.
    static let margin = 1

    /// The limit for the screen the app shows now: its window's height
    /// below the status bar and the top bar. Nil without a window (a test
    /// host with none): the source's page size.
    @MainActor
    static func screenfulLimit() -> Int? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let windows = scenes.flatMap(\.windows)
        let window = windows.first(where: \.isKeyWindow) ?? windows.first
        guard let window, window.bounds.height > 0 else { return nil }
        let visible = window.bounds.height - window.safeAreaInsets.top - topBarHeight
        return firstPageLimit(visibleHeight: visible)
    }

    /// The top bar's height under the status bar, the page's list starting
    /// below it.
    static let topBarHeight: CGFloat = 54

    /// The first request's `limit` for a page whose list shows
    /// `visibleHeight` points below its top bar, to the screen's end.
    static func firstPageLimit(
        visibleHeight: CGFloat, smallestPost: CGFloat = smallestPost, smallestRow: CGFloat = smallestCommentRow
    ) -> Int {
        guard smallestRow > 0 else { return 1 + margin }
        let room = max(0, visibleHeight - smallestPost)
        let rows = Int((room / smallestRow).rounded(.up))
        return max(1, rows) + margin
    }
}

/// ⚠️ A LONG POST IS CAPPED AT HALF THE PAGE (#2844, the owner 2026-12-11):
/// half the height between the top bar and the toolbar. Past it, its words
/// are cut on a whole line ending in an inline "… See more", as on X or
/// Threads, and a tap unfolds it in place. Pure, for tests
/// (`TextPageScrollLockTests`); the card's cell applies it
/// (`TextPageCardCell.Fold`).
enum TextPagePostCap {
    /// "… See more": the affordance's words.
    static let revealTitle = "See more"

    /// The lines the post's words keep: nil when the card stands within
    /// `limit` whole; otherwise the most whole lines that keep it there —
    /// never fewer than one.
    /// - Parameters:
    ///   - cardHeight: the card's height with its words whole.
    ///   - captionLines: how many lines the words take whole.
    ///   - lineHeight: one line's height.
    ///   - limit: the cap, half the page's visible height.
    static func captionLines(cardHeight: CGFloat, captionLines: Int, lineHeight: CGFloat, limit: CGFloat) -> Int? {
        guard cardHeight > limit + 0.5, captionLines > 1, lineHeight > 0 else { return nil }
        let chrome = cardHeight - CGFloat(captionLines) * lineHeight
        let fitting = Int(((limit - chrome) / lineHeight).rounded(.down))
        let lines = max(1, fitting)
        return lines < captionLines ? lines : nil
    }
}
