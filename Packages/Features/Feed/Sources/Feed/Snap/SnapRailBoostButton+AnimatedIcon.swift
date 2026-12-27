import DesignSystem
import ThreadKit
import UIKit

/// The like pill's heart plays its passage (#3179): over the media page's
/// video the heart is filled at rest, so it takes the passage from fill to
/// fill (#2777). Made by the first tap: a page swiped past has none.
extension SnapRailBoostButton {
    var likeRole: SymbolRole { isOverMedia ? .overMedia : .control }

    /// The viewer's tap on the heart.
    func playLikeIcon() {
        let icon = likeIcon ?? AnimatedButtonIcon(
            .heart, role: likeRole, on: self, configuration: SnapActionColumn.heartConfiguration,
            restInk: .label, onInk: LikesSymbol.tint
        )
        likeIcon = icon
        // What it shows now, still: the tap starts from there.
        icon.show(isOn: spentTotal > 0)
        icon.tapped()
    }
}
