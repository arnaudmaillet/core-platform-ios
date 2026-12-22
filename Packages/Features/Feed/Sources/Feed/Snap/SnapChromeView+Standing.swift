import CoreModels
import DesignSystem
import PostGrid
import ThreadKit
import UIKit

/// The media page's label on the viewer's own limited, age-restricted or
/// removed post (#3112): under the navigation bar, at the leading edge.
///
/// ⚠️ ON THE PAGE'S OWN CHROME, AT ITS TOP, and tied to nothing at the bottom:
/// the author line, the caption block, the strip and the bars down there are
/// each other's neighbours and change together. Up here it hangs off the
/// chrome's margins alone, the settled insets the screen hands every page.
extension SnapChromeView {
    /// The label, once the page has worn one.
    var standingLabel: PostStandingLabel? {
        subviews.lazy.compactMap { $0 as? PostStandingLabel }.first
    }

    /// A tap on it is its own, never play / pause.
    var standingRoots: [UIView] { standingLabel.map { [$0] } ?? [] }

    /// Says `standing` over the media; nil takes it off, a recycled page's
    /// included.
    func showStanding(_ standing: PostStanding?, of post: PostID) {
        guard standing != nil || standingLabel != nil else { return }
        (standingLabel ?? makeStandingLabel()).show(standing, of: post)
    }

    private func makeStandingLabel() -> PostStandingLabel {
        let label = PostStandingLabel(ground: .media)
        label.constrain(in: self) { parent in
            label.topAnchor.constraint(equalTo: parent.layoutMarginsGuide.topAnchor, constant: Spacing.sm)
            label.leadingAnchor.constraint(equalTo: parent.layoutMarginsGuide.leadingAnchor, constant: Spacing.lg)
            // Never under the action column.
            label.trailingAnchor.constraint(
                lessThanOrEqualTo: parent.trailingAnchor, constant: -SnapActionColumn.bubbleSize * 2
            )
            label.heightAnchor.constraint(greaterThanOrEqualToConstant: PostStandingLabel.height)
        }
        return label
    }
}
