import ThreadKit
import UIKit

/// THE CAPTION AND THE SOUND BUBBLE, ONE ROW OF ONE HEIGHT (#3044, the
/// default since #3060): with the actions on the author line, the caption's
/// lines grow to ~20 pt (`CaptionRegister.tallLineHeight`), so its two lines
/// make ~40, and the sound bubble shrinks from the band's ~44 to the same 40,
/// the two centred on one another.
///
/// ```
///   Tried the new ramen place. Worth the queue.          (♪)   40 pt
///   Spotted with @finn.oleary #foodie… 2 days ago              = the caption's 2 lines
/// ```
///
/// - The caption stays two lines at most, the date on line two (#2252); a
///   one-line caption keeps its two-line box, so the bubble stays centred on
///   it.
/// - The bubble's face, spin and tap are unchanged: only its station's size
///   and line move (`SnapChromeActionColumn.applyRowSound`), and the
///   column's glass follows the station as it always does.
/// - A media page under the default layout only: a text page and the
///   classic layout keep their own.
extension SnapChromeView {
    /// The sound bubble's side in the row: the caption's two lines.
    static var rowSoundSide: CGFloat {
        2 * SnapCaptionComposer.CaptionRegister.tallLineHeight
    }

    /// A media page under the default layout (`on`): ♥ ☆ ↗ on the author
    /// line, the column's own ♥ ☆ ↗ hidden, the caption and the sound one
    /// row; off, the page's own (a text page, the classic layout). The
    /// caption is composed again for its new line height.
    func setActionsOnAuthorLine(_ on: Bool) {
        guard on != actionColumn.actionsOnAuthorLine else { return }
        actionColumn.actionsOnAuthorLine = on
        actionColumn.applyRowSound(in: self)
        captionBlockFloor?.constant = captionBlockHeight
        renderCaption()
        setNeedsLayout()
    }

    /// THE PAGE STRIP MIDWAY (#3056, the owner 2026-12-21): with the comment
    /// row at the bottom (`midway`), the strip's centre stands halfway between
    /// the caption's letters and the comment field's top; false puts it back
    /// on its own line (`applyPageBarPlacement`). From the screen's geometry
    /// alone (`SnapChromeGeometry.midwayPageBarCenterOffset`), the line the
    /// picture area stops under (`SnapMediaArea`), never from measured frames.
    func centrePageBar(_ midway: Bool) {
        guard midway else { return applyPageBarPlacement() }
        guard let centre = pageBarCenterConstraint, bounds.height > 0 else { return }
        let offset = SnapChromeGeometry.midwayPageBarCenterOffset(
            safeAreaBottom: marginsSafeAreaBottom, scale: traitCollection.displayScale,
            breathApplied: fixedInsets != nil
        )
        guard abs(centre.constant - offset) > 0.01 else { return }
        centre.constant = offset
        setNeedsLayout()
    }

    /// The screen's frozen safe-area bottom as this chrome's margins hold it,
    /// the breath over the bar taken off: what the midway line and the
    /// footer's row are read from.
    var marginsSafeAreaBottom: CGFloat {
        bounds.maxY - layoutMarginsGuide.layoutFrame.maxY - SnapActionColumn.bottomBreath
    }
}

extension SnapChromeActionColumn {
    /// The sound station's size and line: the band's square on the cover's
    /// line, or — the actions on the author line — 40 pt, centred on the
    /// caption.
    func applyRowSound(in chrome: SnapChromeView) {
        let station = chrome.soundStation
        if rowSound.isEmpty {
            // The chrome's own: the band's square and the cover's line,
            // found once, before these are added.
            stationOwnConstraints = chrome.constraints.filter { constraint in
                constraint.firstItem === station
                    && ([.width, .height, .bottom] as [NSLayoutConstraint.Attribute]).contains(constraint.firstAttribute)
            }
            let side = SnapChromeView.rowSoundSide
            rowSound = [
                station.widthAnchor.constraint(equalToConstant: side),
                station.heightAnchor.constraint(equalToConstant: side),
                station.centerYAnchor.constraint(equalTo: chrome.captionLabel.centerYAnchor),
            ]
        }
        // Off before on: the two never stand together.
        if actionsOnAuthorLine {
            NSLayoutConstraint.deactivate(stationOwnConstraints)
            NSLayoutConstraint.activate(rowSound)
        } else {
            NSLayoutConstraint.deactivate(rowSound)
            NSLayoutConstraint.activate(stationOwnConstraints)
        }
        glassColumn.refresh(animated: false)
    }

}
