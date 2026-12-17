import CoreGraphics

/// The dim behind a held grab: black and opaque at rest, under the page, and
/// lifted as the card leaves it — a pure function of the shrink the drag poses
/// (`ZoomDismissInteractionController.grabEase`, #2362).
///
/// What it lifts on is what the page stands on:
/// - **A page on black** (a media page) lifts on the shrink itself: flat at
///   the start, its black the page's own ground around the card, the landing
///   showing only as the drag earns it.
/// - **A page of words** (`ZoomTransitionDestination.zoomPageDrawsWords`)
///   stands on a ground of its own, and black around it is a third colour,
///   neither the page's nor the landing's. On the shrink, a short grab that
///   springs back showed the page on black and never the list it closes onto:
///   the shrink is still under 0.05 at a fifth of the span. Its dim lifts on
///   the travel instead — the shrink's root, the drag's progress from rest,
///   the curve the text window's grab had — so the landing shows, dimmed,
///   from the first point the card leaves.
///
/// ⚠️ A RE-GRAB CATCHES THE DIM WHERE THE CANCEL SPRING WAS PRESENTING IT. The
/// spring moves the dim and the card's scale on one curve, so the dim it
/// presents is linear in the shrink: the curve of a page on black, never a
/// page of words'. That gap is owed like the shrink's own
/// (`ZoomGrabCatch.weight`), so the dim does not step at the catch.
struct ZoomGrabDim: Equatable {
    /// The dim lifts on the drag's travel rather than on the shrink: the page
    /// stands on words.
    let liftsOnTravel: Bool
    /// What the dim presented at a catch minus the curve's value there.
    private(set) var catchOffset: CGFloat = 0

    init(liftsOnTravel: Bool) {
        self.liftsOnTravel = liftsOnTravel
    }

    /// The dim's opacity at `shrink`, `owed` being the share of a catch's gap
    /// still due (`ZoomGrabCatch.weight`; nothing is owed from rest).
    func alpha(forShrink shrink: CGFloat, owed: CGFloat = 0) -> CGFloat {
        min(max(curve(shrink) + catchOffset * owed, 0), 1)
    }

    /// A re-grab caught the cancel spring presenting `presented` at `shrink`.
    mutating func caught(presenting presented: CGFloat, atShrink shrink: CGFloat) {
        catchOffset = liftsOnTravel ? presented - curve(shrink) : 0
    }

    private func curve(_ shrink: CGFloat) -> CGFloat {
        let lift = min(max(shrink, 0), 1)
        return 1 - (liftsOnTravel ? lift.squareRoot() : lift)
    }
}
