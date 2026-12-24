import CoreModels
import CoreStorage
import DesignSystem
import MapsInterface
import UIKit

/// The Text Post page's "On the map" row (#3102): the map's own, over the
/// composer, under a showcase's card when there is one. Words, a voice and a
/// showcase are placed the same way, as a photo is on its publish screen.
extension TextPostComposerViewController {
    /// Room between the row and what it stands on or under.
    private static let gap = Spacing.md

    func installPlaceRow() {
        guard let placeChooser, placeRow == nil else { return }
        let row = placeChooser.makeRow(over: self)
        let plate = UIView()
        plate.backgroundColor = Surface.cardOnPlainPage
        plate.layer.cornerRadius = Spacing.md
        plate.layer.cornerCurve = .continuous
        row.pin(to: plate)
        plate.translatesAutoresizingMaskIntoConstraints = false
        // ⚠️ UNDER THE COMPOSER: its emote and @ suggestions ride just above the
        // field, over this row, and a row drawn on top of them hid the people
        // to mention (#3134). The composer passes on every touch that is not
        // its own, so the row still answers to its taps.
        panel.view.addSubview(plate)
        panel.view.bringSubviewToFront(panel.composeBar)
        // On the composer's input row, riding it with the keyboard, and clear
        // of the page's visibility globe, which floats over that row's end.
        let restsOnRow = plate.bottomAnchor.constraint(
            equalTo: panel.composeBar.inputRowTopAnchor, constant: -Self.gap
        )
        // Low: it never lifts the composer itself.
        restsOnRow.priority = .defaultLow
        NSLayoutConstraint.activate([
            plate.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: Spacing.lg),
            plate.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -Spacing.lg),
            plate.bottomAnchor.constraint(
                lessThanOrEqualTo: panel.composeBar.inputRowTopAnchor, constant: -Self.gap
            ),
            plate.bottomAnchor.constraint(
                lessThanOrEqualTo: panel.composeBar.stakeStationTopAnchor, constant: -Spacing.sm
            ),
            restsOnRow
        ])
        placeRow = plate
        panel.viewModel.draftPlace = { placeChooser.choiceToPublish() }
        placeChooser.onChange = { [weak self] _ in self?.refreshSwipeGuard() }
    }

    /// Whether the open draft was given another place, or level, than it was
    /// kept with.
    func placeDiffers(from saved: PostDraft?) -> Bool {
        guard let kept = saved?.place, let choice = placeChooser?.choice else { return false }
        return choice.place != kept.place || choice.level != kept.level
    }

    /// The post is up: its place is no longer a choice of this page's.
    func dropPlaceRow() {
        placeRow?.removeFromSuperview()
        placeRow = nil
    }

    /// What the row takes from the page above the composer.
    var placeRowBand: CGFloat {
        guard let placeRow else { return 0 }
        let width = view.bounds.width - 2 * Spacing.lg
        return placeRow.systemLayoutSizeFitting(
            CGSize(width: width, height: 0), withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        ).height + Self.gap
    }
}
