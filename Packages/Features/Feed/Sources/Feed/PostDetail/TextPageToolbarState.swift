import CoreGraphics
import Foundation

/// What a text page's toolbar shows (#2844, the owner 2026-12-11), the sound
/// sheet's and someone's profile's layout:
///
/// ```
///   [↑↓]  [═══ 41 more comments ═══]  [💬]
/// ```
///
/// - **The arrow** takes the reader to either end of what is loaded: ↓ while
///   they are in the list's upper part, ↑ once they have gone down. It is in
///   the bar only when it can be used (#3020, the owner 2026-12-18, which
///   reverses #2844's "greyed, never hidden"): the list unlocked
///   (`TextPageScrollLock`) and taller than its room. Otherwise the bar is
///   `[═══ 41 more comments ═══] [💬]`, and UIKit morphs it as the jump comes
///   or goes (`SnapTextPageToolbar`).
/// - **The centre** loads the next comments into the same list: Popular's
///   next threads appended below, Recent's older page above.
/// - **💬** is the composer's: it holds no state.
///
/// Drawn by the screen's toolbar (`SnapTextPageToolbar`), dressed in place.
struct TextPageToolbarState: Equatable {
    enum Arrow: Equatable {
        /// To the end of what is loaded.
        case down
        /// Back to the top, the post's card.
        case up
    }

    var arrow: Arrow
    /// The jump can be used — and so it is in the bar (#3020).
    var arrowEnabled: Bool
    var moreTitle: String
    var moreEnabled: Bool
    /// The tap is waiting for a page still on its way: the bar's loader in
    /// the word's glyph place, the word kept (#1775).
    var moreBusy: Bool

    /// Before the page has said anything: nothing to scroll, nothing counted.
    static let resting = TextPageToolbarState(
        arrow: .down, arrowEnabled: false, moreTitle: "More comments", moreEnabled: false, moreBusy: false
    )
}

/// The toolbar's arithmetic (#2844). Pure, for tests (`TextPageToolbarRuleTests`).
enum TextPageToolbarRule {
    /// About ten threads per tap of the centre item (the owner, 2026-12-11):
    /// the one place the number is set.
    static let threadsPerLoad = 10

    /// The arrow for a list standing at `offset`, between its `top` and its
    /// `tail` offsets: usable — in the bar (#3020) — only when the list is not
    /// `locked` and they do not meet (it does not all fit); ↓ in the upper
    /// half of the way, ↑ in the lower. Scrolling never changes whether it is
    /// usable: only the lock and the list's length do. Popular opens
    /// at its top (↓), Recent rests at its end (↑ to the oldest loaded): one
    /// rule for both.
    static func arrow(
        offset: CGFloat, top: CGFloat, tail: CGFloat, locked: Bool
    ) -> (arrow: TextPageToolbarState.Arrow, enabled: Bool) {
        let range = tail - top
        guard range > 0.5 else { return (.down, false) }
        guard !locked else { return (offset - top < range / 2 ? .down : .up, false) }
        let progress = (offset - top) / range
        return (progress < 0.5 ? .down : .up, true)
    }

    /// The centre's words: the post's known count less what the list shows.
    /// - Parameters:
    ///   - total: the post's comment count, nil while unknown.
    ///   - shown: the comments the list shows.
    ///   - hasMore: more can be loaded (held, or on the server).
    ///   - hasLoadedMore: the reader loaded at least once already.
    static func moreTitle(
        total: Int64?, shown: Int, hasMore: Bool, hasLoadedMore: Bool
    ) -> (title: String, enabled: Bool) {
        let held = Int64(shown)
        guard hasMore else {
            let all = max(total ?? held, held)
            switch all {
            case ...0: return ("No comments", false)
            case 1: return ("1 comment", false)
            default: return ("All \(all.formatted()) comments", false)
            }
        }
        guard let total, total > held else { return ("More comments", true) }
        let left = total - held
        guard !hasLoadedMore else { return ("Load more · \(left.formatted()) left", true) }
        return (left == 1 ? "1 more comment" : "\(left.formatted()) more comments", true)
    }

    /// Where the list lands after an append: the first new comment's top
    /// `breath` under the stream's top edge, so what was just loaded is what
    /// the reader sees — never past the list's end.
    /// - Parameters:
    ///   - rowMinY: the first new row's top, in content coordinates.
    ///   - topInset: the stream's top inset (its top edge under the bar).
    ///   - tail: the offset that shows the list's last row.
    static func landingOffset(rowMinY: CGFloat, topInset: CGFloat, tail: CGFloat, breath: CGFloat) -> CGFloat {
        let wanted = rowMinY - topInset - breath
        return min(max(wanted, -topInset), max(-topInset, tail))
    }
}
