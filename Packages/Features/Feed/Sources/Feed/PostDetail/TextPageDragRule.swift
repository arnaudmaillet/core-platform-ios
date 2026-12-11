import CoreGraphics

/// Which way a text page turns (#2844): the feed's directions, in both tabs —
/// the next post always below, the previous one always above. Never inverted
/// in Recent: everywhere else in the app, a drag down means going back.
enum TextPageTurn: Equatable, Sendable {
    /// A drag up: the next post.
    case next
    /// A drag down: the previous post.
    case previous
}

/// ⚠️ A DRAG THAT STARTS AT AN END TURNS THE PAGE; ONE THAT REACHES IT DOES
/// NOT (#2844, the owner 2026-12-11). The text page is a page of the feed
/// first, and its list follows iOS's rule for a list inside a pager — the
/// page's entry in the gesture contract (#2840): the list's scroll inside,
/// the feed at its ends.
///
/// - **A locked stream** (`TextPageScrollLock`: every arrival, until the
///   reader asks for more) and **a stream its room holds whole** do not
///   scroll: any vertical drag on them is the feed's page change, following
///   the finger, at once — up the next post, down the previous one; a page
///   opened on its own closes on a swipe up, the end of its one-post feed.
/// - **A stream that scrolls** (once the reader loaded more): a drag that
///   STARTS at its bottom end and heads up goes to the next post; one that
///   starts at its top and heads down, to the previous. A drag that REACHES
///   an end while reading rubber-bands and stays on the post — no post is
///   ever changed by accident mid-read, and there is never a long pull.
/// - **Down goes back only where the feed has a post to give**
///   (`pagesBack`, the feed's router, asked only then): the first post keeps
///   its close.
///
/// Decided once, as the drag begins. Pure, for tests (`TextPageDragRuleTests`).
enum TextPageDragRule {
    /// The turn a drag beginning now makes, nil when the list keeps it.
    /// - Parameters:
    ///   - locked: the page holds its list still (`TextPageScrollLock`).
    ///   - fits: the stream's room holds it whole.
    ///   - atTop: the stream rests at its top end; `atBottom`, at its bottom.
    ///   - isMoving: the stream was still moving (a fling, its bounce) when
    ///     the finger caught it: that drag reached the end, it did not start
    ///     there.
    static func turn(
        locked: Bool = false, fits: Bool, atTop: Bool, atBottom: Bool, isMoving: Bool,
        velocity: CGPoint, translation: CGPoint, pagesBack: @autoclosure () -> Bool
    ) -> TextPageTurn? {
        let vertical = velocity.y != 0 ? velocity.y : translation.y
        guard vertical != 0, abs(velocity.y) >= abs(velocity.x) else { return nil }
        let still = locked || fits
        let startsAtTheEnd = still || !isMoving
        if vertical < 0 {
            return startsAtTheEnd && (still || atBottom) ? .next : nil
        }
        guard startsAtTheEnd, still || atTop else { return nil }
        return pagesBack() ? .previous : nil
    }
}
