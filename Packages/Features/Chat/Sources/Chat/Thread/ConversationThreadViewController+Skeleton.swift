import DesignSystem
import UIKit

// The first load's skeleton (#1770, #1774, #2893): its day chip's bone, and
// what the screen and its tests read of the bones in the list.
extension ConversationThreadViewController {
    /// The day chip's size, for its bone.
    static let dayBoneSize = CGSize(width: 96, height: 26)

    /// The day chip's bone, centred where the chip will stand (#1774).
    static func skeletonDayRegistration() -> UICollectionView.CellRegistration<UICollectionViewCell, Int> {
        UICollectionView.CellRegistration<UICollectionViewCell, Int> { cell, _, _ in
            cell.contentView.subviews.forEach { $0.removeFromSuperview() }
            let bone = SkeletonBoneView(rounding: .capsule)
            bone.translatesAutoresizingMaskIntoConstraints = false
            cell.contentView.addSubview(bone)
            NSLayoutConstraint.activate([
                bone.topAnchor.constraint(equalTo: cell.contentView.topAnchor, constant: Spacing.xs),
                bone.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor, constant: -Spacing.md),
                bone.centerXAnchor.constraint(equalTo: cell.contentView.centerXAnchor),
                bone.widthAnchor.constraint(equalToConstant: dayBoneSize.width),
                bone.heightAnchor.constraint(equalToConstant: dayBoneSize.height),
            ])
        }
    }

    /// Whether skeleton rows are in the list now.
    var showsBones: Bool { debugSkeletonRowCount > 0 }

    /// Whether the day chip's bone leads the skeleton.
    var debugShowsSkeletonDay: Bool { dataSource.snapshot().itemIdentifiers.contains(.skeletonDay) }

    /// The skeleton rows in the list now.
    var debugSkeletonRowCount: Int {
        dataSource.snapshot().itemIdentifiers.filter { if case .skeleton = $0 { true } else { false } }.count
    }
}
