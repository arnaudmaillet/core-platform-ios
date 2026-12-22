import CoreModels
import DesignSystem
import MediaCore
import MediaUI
import UIKit

/// The post being edited, on its sheet (#3109): its first picture, small, and
/// what it holds. There to recognise the post by, not to act on.
final class EditPostCoverCell: UICollectionViewListCell {
    private enum Metrics {
        static let height: CGFloat = 96
        /// The shapes a picture is drawn in: a panorama or a very tall screen
        /// capture is cut rather than left a sliver.
        static let aspects: ClosedRange<Double> = 0.6...1.8
        static let corner: CGFloat = 12
    }

    private let picture = UIImageView()
    private let label = UILabel()
    private lazy var cover = CoverSlot(view: picture, size: .px512)
    private var pictureWidth: NSLayoutConstraint!

    override init(frame: CGRect) {
        super.init(frame: frame)
        picture.contentMode = .scaleAspectFill
        picture.clipsToBounds = true
        picture.layer.cornerRadius = Metrics.corner
        picture.layer.cornerCurve = .continuous
        picture.backgroundColor = Surface.mediaGround
        label.font = .appFont(forTextStyle: .subheadline)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .secondaryLabel
        label.numberOfLines = 0

        let row = UIStackView(arrangedSubviews: [picture, label])
        row.spacing = Spacing.md
        row.alignment = .center
        row.pin(to: contentView, insets: NewPostTitleCell.textInsets)
        pictureWidth = picture.widthAnchor.constraint(equalToConstant: Metrics.height)
        let height = picture.heightAnchor.constraint(equalToConstant: Metrics.height)
        height.priority = .defaultHigh
        NSLayoutConstraint.activate([pictureWidth, height])
        isAccessibilityElement = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func configure(_ face: EditedPostFace, item: PostID, pipeline: ImagePipeline) {
        let aspect = min(max(face.coverAspectRatio, Metrics.aspects.lowerBound), Metrics.aspects.upperBound)
        pictureWidth.constant = (Metrics.height * aspect).rounded()
        cover.load(face.coverURL, pipeline: pipeline, item: item)
        label.text = Self.summary(of: face)
        accessibilityLabel = Self.summary(of: face).map { "Your post, \($0)" } ?? "Your post"
    }

    /// "4 photos and videos"; nothing for a single one, which is in view.
    static func summary(of face: EditedPostFace) -> String? {
        guard case .media(let count) = face.content, count > 1 else { return nil }
        return "\(count) photos and videos"
    }
}
