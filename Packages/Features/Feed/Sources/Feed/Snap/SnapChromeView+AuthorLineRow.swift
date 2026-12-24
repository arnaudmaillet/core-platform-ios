import DesignSystem
import ThreadKit
import UIKit

/// THE MEDIA PAGE'S BLOCK (#3157, the owner 2026-12-24; the default layout's
/// since #3060): one row that is always there, at one place, and the caption
/// over it.
///
/// ```
///   (◦) so good                                  the comment stream
///                                                 ┐
///   Tried the new ramen place. Worth the queue.   │ 0, 1 or 2 lines, over the
///   Spotted with @finn.oleary #foodie             ┘ whole width
///
///   (◉)⊕ Noah Brandt         ♥    ☆    ↗   [♪]    the row: 36 pt high
///        Follows you · 5h   309   40  716
///
///   ━━━━━━━━━━━━━━━ page strip ━━━━━━━━━━━━━━━
/// ```
///
/// - **One gap** (`SnapChromeGeometry.blockGap`), from ink to ink: between the
///   comment's face, the caption's capitals, its last baseline, the row and
///   the strip. Every offset comes from the fonts, so it holds at every text
///   size.
/// - **The row never moves**: it stands on the strip's own place, not on the
///   caption. With no caption nothing is kept over it: only the comments
///   follow the caption's height (it reverses #2252's "always two lines", for
///   this page only). They move with their own page.
/// - **The sound's cover ends the row**: its station stands on the face's
///   centre, and the cover on it bare (#3143, `bareSoundFrame`).
/// - A media page under the default layout only: a text page and the classic
///   layout keep their own constraints, set aside here and put back.
@MainActor
final class SnapMediaBlock {
    /// The row's foot, from the margins line.
    private var rowBottom: NSLayoutConstraint?
    /// The caption's foot, from the row's top.
    private var captionBottom: NSLayoutConstraint?
    private var constraints: [NSLayoutConstraint] = []
    /// What the chrome gave the caption and the sound's station itself.
    private var own: [NSLayoutConstraint] = []

    /// Stands `line` over the page strip of `chrome`.
    func stand(_ line: SnapAuthorLineView, in chrome: UIView) {
        let bottom = line.bottomAnchor.constraint(equalTo: chrome.layoutMarginsGuide.bottomAnchor)
        rowBottom = bottom
        bottom.isActive = true
    }

    /// Stands the caption over the row and the sound's station in it, or
    /// gives both back to the chrome's own constraints.
    func apply(_ on: Bool, to chrome: SnapChromeView) {
        if constraints.isEmpty { build(in: chrome) }
        // Off before on: the two never stand together.
        NSLayoutConstraint.deactivate(on ? own : constraints)
        NSLayoutConstraint.activate(on ? constraints : own)
        place(in: chrome)
    }

    private func build(in chrome: SnapChromeView) {
        let caption = chrome.captionLabel, station = chrome.soundStation, line = chrome.actionColumn.authorLine
        // Found once, before these are added.
        own = chrome.constraints.filter { constraint in
            (constraint.firstItem === station && [.width, .height, .bottom].contains(constraint.firstAttribute))
                || (constraint.firstItem === caption && [.trailing, .bottom].contains(constraint.firstAttribute))
        }
        let bottom = caption.bottomAnchor.constraint(equalTo: line.topAnchor)
        captionBottom = bottom
        constraints = [
            bottom,
            caption.trailingAnchor.constraint(equalTo: chrome.layoutMarginsGuide.trailingAnchor, constant: -Spacing.lg),
            station.widthAnchor.constraint(equalToConstant: SnapChromeView.rowSoundSide),
            station.heightAnchor.constraint(equalToConstant: SnapChromeView.rowSoundSide),
            station.centerYAnchor.constraint(equalTo: line.face.centerYAnchor),
        ]
    }

    /// The block's offsets as the fonts and the caption stand. Idempotent:
    /// read on every pass of the chrome's, which a new text size asks for.
    func place(in chrome: SnapChromeView) {
        guard chrome.actionColumn.actionsOnAuthorLine else { return }
        let ink = chrome.actionColumn.authorLine.inkInsets
        let gap = SnapChromeGeometry.blockGap, drop = SnapChromeGeometry.captionLetterDrop
        set(rowBottom, SnapChromeGeometry.authorRowBottomOffset(
            inkInset: ink.bottom, scale: chrome.traitCollection.displayScale, breathApplied: chrome.fixedInsets != nil
        ))
        set(captionBottom, ink.top - gap + drop)
        // With no caption its box is empty, on its foot: the row is what the
        // comments stand over.
        chrome.commentSurfaces.faceOverCaption = chrome.captionLabel.isHidden
            ? -drop : SnapChromeGeometry.captionRoomOverCapitals(tall: true) - gap
        chrome.commentSurfaces.placeBlockSeats()
    }

    private func set(_ constraint: NSLayoutConstraint?, _ constant: CGFloat) {
        if let constraint, abs(constraint.constant - constant) > 0.01 { constraint.constant = constant }
    }
}

extension SnapChromeView {
    /// The sound station's side in the row: the glass's it had there. The
    /// bare cover stands on its centre.
    static let rowSoundSide: CGFloat = 40

    /// A media page under the default layout (`on`): the post's block
    /// (`SnapMediaBlock`), the column's own ♥ ☆ ↗ hidden; off, the page's own
    /// (a text page, the classic layout). The caption is composed again: with
    /// its date or without, in its own line height.
    func setActionsOnAuthorLine(_ on: Bool) {
        guard on != actionColumn.actionsOnAuthorLine else { return }
        actionColumn.actionsOnAuthorLine = on
        applyCaptionVisibility()
        actionColumn.mediaBlock.apply(on, to: self)
        actionColumn.glassColumn.refresh(animated: false)
        renderCaption()
        setNeedsLayout()
    }

    /// THE PAGE STRIP MIDWAY (#3056, the owner 2026-12-21): with the comment
    /// field at the bottom (`midway`), the strip's centre stands halfway between
    /// the post's block and the toolbar's glass; false puts it back
    /// on its own line (`applyPageBarPlacement`). From the screen's geometry
    /// alone (`SnapChromeGeometry.midwayPageBarCenterOffset`), the line the
    /// picture area stops under (`SnapMediaArea`), never from measured frames.
    func centrePageBar(_ midway: Bool) {
        guard midway else { return applyPageBarPlacement() }
        guard let centre = pageBarCenterConstraint, bounds.height > 0 else { return }
        let offset = SnapChromeGeometry.midwayPageBarCenterOffset(
            scale: traitCollection.displayScale, breathApplied: fixedInsets != nil
        )
        guard abs(centre.constant - offset) > 0.01 else { return }
        centre.constant = offset
        setNeedsLayout()
    }
}
