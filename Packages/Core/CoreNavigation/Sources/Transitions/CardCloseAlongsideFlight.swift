import UIKit

extension InteractiveSlideDismissal {
    /// Arms this driver as the close of a screen that was opened by a hero
    /// FLIGHT, for the pages that flight cannot carry home (`.card`).
    ///
    /// ⚠️ THE PRESENTATION IS CHOSEN AT THE TAP, AND THE FEED IS A PAGER. A
    /// media post opens with a hero; page onto a text post and there is no
    /// media left for that hero to fly. Both zoom grabs refuse a `.card` close
    /// before they look at an axis, the flight's own pop animator declines it
    /// too, and the push has already disclaimed the stack's native edge swipe.
    /// A screen with nothing else attached therefore has NO drag at all on a
    /// text page, and its chevron falls through to UIKit's plain pop — which is
    /// how a profile's Activity tab was filmed: open a clip, page to a text
    /// post, close, and the list comes back on a cut.
    ///
    /// ONE implementation, because there were three hand-written copies of it
    /// (For You's grid, the place page's tiles, and none at all for a profile)
    /// and the missing one is the defect above. Every host gets the same rules
    /// from here:
    ///
    /// * **both axes**, like every other close;
    /// * **arbitrated** against the hero grab, so each side refuses the other's
    ///   kind and exactly one driver claims any drag;
    /// * **the plain push's close** (#3019): a text page leaves as a text page
    ///   pushed natively does — the slide to the right, its vertical closes
    ///   pulls released into that same pop. No window grows or shrinks.
    ///
    /// What stays with the host is its own `install(on:)`, which must come
    /// AFTER the flight took the delegate slot so a `.hero` pop is forwarded
    /// straight back to it.
    public func armAsCardCloseAlongsideFlight(on feed: UIViewController) {
        // Nothing from the last opening survives into this one — see
        // `resetForNewPresentation`.
        resetForNewPresentation()
        arbitratesWithHeroGrab = true
        closesByPull = true
        attach(to: feed, axes: [.horizontal, .vertical])
    }
}
