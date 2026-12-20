import UIKit

/// THE CAPTION AND THE SOUND BUBBLE, ONE ROW OF ONE HEIGHT (#3044, behind
/// `-media-actions-beside-follow`, the owner 2026-12-19): with the actions on
/// the author line, the caption's lines grow to ~20 pt
/// (`CaptionRegister.tallLineHeight`), so its two lines make ~40, and the
/// sound bubble shrinks from the band's ~44 to the same 40, the two centred
/// on one another.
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
///   and line move (`SnapChromeActionColumn.besideFollowSound`), and the
///   column's glass follows the station as it always does.
/// - Off the flag, nothing here runs: the page is as it was.
extension SnapChromeView {
    /// The sound bubble's side beside Follow: the caption's two lines.
    static var besideFollowSoundSide: CGFloat {
        2 * SnapCaptionComposer.CaptionRegister.tallLineHeight
    }

    /// The row as #3044 draws it (`on`), or as it was. The caption is
    /// composed again for its new line height.
    func setActionsBesideFollow(_ on: Bool) {
        guard on != actionColumn.actionsBesideFollow else { return }
        actionColumn.actionsBesideFollow = on
        actionColumn.applyBesideFollowSound(in: self)
        captionBlockFloor?.constant = captionBlockHeight
        renderCaption()
        setNeedsLayout()
    }

    /// THE PAGE STRIP MIDWAY (#3056, the owner 2026-12-21): with the comment
    /// row at the bottom, the strip's centre stands halfway between the
    /// caption's letters (its last baseline, `captionLetterDrop`) and the
    /// comment field's top, `fieldTopFromBottom` above this view's bottom;
    /// nil puts it back on its own line (`applyPageBarPlacement`). The
    /// caption and the field are placed from the margins, not from the
    /// strip, so one pass settles it.
    func centrePageBar(fieldTopFromBottom: CGFloat?) {
        guard let fieldTopFromBottom else { return applyPageBarPlacement() }
        guard let centre = pageBarCenterConstraint, bounds.height > 0 else { return }
        let letters = captionLabel.convert(captionLabel.bounds, to: self).maxY - SnapChromeGeometry.captionLetterDrop
        let fieldTop = bounds.maxY - fieldTopFromBottom
        let scale = max(traitCollection.displayScale, 1)
        let offset = ((((letters + fieldTop) / 2) - layoutMarginsGuide.layoutFrame.maxY) * scale).rounded() / scale
        guard abs(centre.constant - offset) > 0.01 else { return }
        centre.constant = offset
        setNeedsLayout()
    }
}

extension SnapChromeActionColumn {
    /// The sound station's size and line: the band's square on the cover's
    /// line, or — beside Follow — 40 pt, centred on the caption.
    func applyBesideFollowSound(in chrome: SnapChromeView) {
        let station = chrome.soundStation
        if besideFollowSound.isEmpty {
            // The chrome's own: the band's square and the cover's line,
            // found once, before these are added.
            stationOwnConstraints = chrome.constraints.filter { constraint in
                constraint.firstItem === station
                    && ([.width, .height, .bottom] as [NSLayoutConstraint.Attribute]).contains(constraint.firstAttribute)
            }
            let side = SnapChromeView.besideFollowSoundSide
            besideFollowSound = [
                station.widthAnchor.constraint(equalToConstant: side),
                station.heightAnchor.constraint(equalToConstant: side),
                station.centerYAnchor.constraint(equalTo: chrome.captionLabel.centerYAnchor),
            ]
        }
        // Off before on: the two never stand together.
        if actionsBesideFollow {
            NSLayoutConstraint.deactivate(stationOwnConstraints)
            NSLayoutConstraint.activate(besideFollowSound)
        } else {
            NSLayoutConstraint.deactivate(besideFollowSound)
            NSLayoutConstraint.activate(stationOwnConstraints)
        }
        glassColumn.refresh(animated: false)
    }

}
