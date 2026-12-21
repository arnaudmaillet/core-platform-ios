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

/// ⚠️ A FLOATING SHEET RESTS LOWER THAN ITS DETENT SAYS (measured,
/// 2026-11-03): iOS 26 floats a sheet below its largest detent — the whole
/// sheet scaled to the width left 8 pt in from the screen's sides, its
/// bottom 8 pt above the screen's (traced on the simulator, 2026-12-18:
/// 424 of 440 pt wide, 585.6 of 607.7 pt tall, at two heights). So it stood
/// ~14 pt under the top `restingHeight` reckons, and the room above it
/// outgrew the media. The collapsed detent is the one that puts the FLOATING
/// sheet's top at its cap (`correction`), for every shape.
///
/// ⚠️ KNOWN BEFORE THE SHEET MOVES (#3017, traced on the simulator,
/// 2026-12-18). The correction was read off the first sheet's model frame in
/// its first frames — UIKit floats the sheet only as its animation is set
/// up, after `viewWillAppear` — and laid the whole sheet out again inside
/// the opening, twice (14.0 pt, then 0.5: a floating top does not move
/// point for point with its detent), each time holding the main thread
/// ~30 ms: the sheet climbed 2 to 4 frames over a media that could not
/// follow it. Kept as one number, it was also wrong for the next shape.
/// The geometry is now known before the sheet is presented (`iOS26`), and
/// a sheet that floats otherwise is read once off its frame (`init(sheetFrame:screen:)`)
/// and kept: the correction then holds for every shape.
struct CommentsSheetFloating: Equatable {
    /// The sheet's width against the screen's, 1 for a sheet that does not
    /// float.
    var scale: CGFloat
    /// How far above the screen's bottom edge the sheet stands.
    var inset: CGFloat

    /// iOS 26's floating sheet on an iPhone, as traced.
    static func iOS26(screenWidth: CGFloat) -> CommentsSheetFloating {
        let inset: CGFloat = 8
        return CommentsSheetFloating(scale: (screenWidth - 2 * inset) / max(screenWidth, 1), inset: inset)
    }

    /// Read off a sheet resting at its collapsed detent, its frame in the
    /// window: nil for a frame no floating sheet has.
    init?(sheetFrame frame: CGRect, screen: CGSize) {
        guard screen.width > 0, frame.width > 0 else { return nil }
        let scale: CGFloat = frame.width / screen.width
        let inset: CGFloat = screen.height - frame.maxY
        guard (0.8...1.0001).contains(scale), (-0.5...40).contains(inset) else { return nil }
        self.init(scale: min(scale, 1), inset: max(inset, 0))
    }

    init(scale: CGFloat, inset: CGFloat) {
        self.scale = scale
        self.inset = inset
    }

    /// What the collapsed detent needs on top of `restingHeight` (a custom
    /// detent's, without the bottom safe area `bottomInset`) for the sheet's
    /// top to rest `restingHeight + bottomInset` above the screen's bottom.
    func correction(restingHeight: CGFloat, bottomInset: CGFloat) -> CGFloat {
        (restingHeight + bottomInset - inset) / max(scale, 0.01) - bottomInset - restingHeight
    }

    /// Where the top of a sheet whose detent is `detent` rests, in a screen
    /// `screenHeight` tall.
    func top(detent: CGFloat, bottomInset: CGFloat, screenHeight: CGFloat) -> CGFloat {
        screenHeight - inset - scale * (detent + bottomInset)
    }
}
