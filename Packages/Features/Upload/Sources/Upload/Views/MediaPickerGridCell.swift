import DesignSystem
import UIKit

/// A photo of the album's grid at rest: `MediaPickerTileView` in a cell.
final class MediaPickerGridCell: UICollectionViewCell {
    let tile = MediaPickerTileView()

    /// "Larger photos" and "Smaller photos" (#3163), asked for when VoiceOver
    /// reads the tile: which ones there are depends on the level.
    var levelActions: (() -> [UIAccessibilityCustomAction])?

    override init(frame: CGRect) {
        super.init(frame: frame)
        tile.pin(to: contentView)
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func prepareForReuse() {
        super.prepareForReuse()
        tile.reset()
    }

    func configure(
        _ shown: MediaAlbumPageView.Tile, level: MediaGridLevel, standIn: UIImage? = nil, animated: Bool = false
    ) {
        tile.configure(shown, level: level, standIn: standIn, animated: animated)
        accessibilityLabel = shown.item.isVideo ? "Video" : "Photo"
        accessibilityValue = shown.order.map { "Selected, number \($0)" }
    }

    override var accessibilityCustomActions: [UIAccessibilityCustomAction]? {
        get { levelActions?() }
        set { super.accessibilityCustomActions = newValue }
    }
}
