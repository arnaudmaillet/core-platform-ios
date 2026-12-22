import DesignSystem
import UIKit

/// The publish screen's "On the map" card (#3102): the map's own row
/// (`PostPlaceChoosing.makeRow`), a control of its own on a list where
/// nothing is selected.
final class NewPostPlaceCell: UICollectionViewListCell {
    func show(_ row: UIView) {
        guard row.superview !== contentView else { return }
        contentView.subviews.forEach { $0.removeFromSuperview() }
        row.pin(to: contentView)
    }
}
