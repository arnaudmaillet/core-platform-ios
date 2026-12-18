import UIKit

/// The comments sheet's detents for one opening, as one pure rule (#2195):
///
/// - **The collapsed height is the shape's** (`collapsedHeight`): the resting
///   height and the floating sheet's correction, nothing the comments do.
/// - **The expanded detent** is offered while the shape offers it and the
///   comments outgrow the collapsed sheet (`isExpandable`) — the only thing
///   a change of content decides.
/// - **Once the expanded detent is selected, it is the only one** (the owner,
///   2026-11-10): a swipe down from there closes the sheet straight to the
///   bottom, UIKit's own dismissal deciding — no gesture of ours, no
///   velocity read. The collapsed height comes back at the next opening, a
///   new rule (or by the preview's own button, `collapseAgain`); a drag
///   back to it is gone, which the owner accepted.
@MainActor
struct CommentsSheetDetents {
    typealias Identifier = UISheetPresentationController.Detent.Identifier
    static let collapsed = Identifier("feed.comments.v2")
    static let expanded = Identifier("feed.comments.v2.expanded")

    /// The shape's height (`SnapCommentsSheetSession.restingHeight`), a
    /// custom detent's: without the bottom safe area.
    let restingHeight: CGFloat
    /// The bottom safe area the sheet stands on, which the content's height
    /// includes.
    let bottomInset: CGFloat
    /// Whether the media's shape offers the expanded detent at all
    /// (`CommentsSheetShape.offersExpandedDetent`).
    let offersExpanded: Bool
    /// The expanded detent has been selected since this opening.
    private(set) var hasExpanded = false

    init(restingHeight: CGFloat, bottomInset: CGFloat, offersExpanded: Bool) {
        self.restingHeight = restingHeight
        self.bottomInset = bottomInset
        self.offersExpanded = offersExpanded
    }

    /// The collapsed detent's height: the shape's, plus what a floating
    /// sheet needs to rest where it says, within what UIKit allows. No
    /// content height comes in.
    func collapsedHeight(capCorrection: CGFloat, maximum: CGFloat) -> CGFloat {
        min(maximum, restingHeight + capCorrection)
    }

    /// Whether the comments (`contentHeight`, the panel's, nil before it is
    /// known) stand taller than the collapsed sheet, over a shape that
    /// offers the expanded detent.
    func isExpandable(contentHeight: CGFloat?, capCorrection: CGFloat) -> Bool {
        guard offersExpanded, let contentHeight else { return false }
        let collapsed: CGFloat = restingHeight + capCorrection + 1
        return contentHeight - bottomInset > collapsed
    }

    /// The sheet's detents, smallest first: the expanded one alone once
    /// selected; otherwise the collapsed one, and the expanded one while the
    /// comments outgrow it.
    func identifiers(contentHeight: CGFloat?, capCorrection: CGFloat) -> [Identifier] {
        if hasExpanded { return [Self.expanded] }
        let expandable = isExpandable(contentHeight: contentHeight, capCorrection: capCorrection)
        return expandable ? [Self.collapsed, Self.expanded] : [Self.collapsed]
    }

    /// A detent selected, by a drag or in code.
    mutating func select(_ identifier: Identifier?) {
        if identifier == Self.expanded, offersExpanded { hasExpanded = true }
    }

    /// The preview's button asked for the collapsed sheet: as at an opening.
    mutating func collapseAgain() {
        hasExpanded = false
    }
}
