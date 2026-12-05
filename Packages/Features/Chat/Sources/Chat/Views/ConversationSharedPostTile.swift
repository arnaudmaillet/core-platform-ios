import DesignSystem
import MediaCore
import MediaUI
import UIKit

/// The small tile a conversation row wears when its last message is a shared
/// post (#2722): 28 pt in the app's tile shape (#2673), at the row's trailing
/// end before the time. A media post shows its cover; a text post a glyph on
/// the grey of an empty tile. An unavailable post shows no tile at all.
final class ConversationSharedPostTile: UIView {
    /// The tile's side.
    static let side: CGFloat = 28

    private let imageView = UIImageView()
    private lazy var cover = CoverSlot(view: imageView, size: .px128)
    private let glyphView = UIImageView(image: UIImage(
        systemName: "text.alignleft",
        withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
    ))

    override init(frame: CGRect) {
        super.init(frame: frame)
        let shape = AvatarShape.roundedTile
        layer.cornerRadius = shape.cornerRadius(side: Self.side)
        layer.cornerCurve = shape.cornerCurve
        clipsToBounds = true
        backgroundColor = .tertiarySystemFill
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        glyphView.tintColor = .secondaryLabel
        glyphView.contentMode = .center
        imageView.pin(to: self)
        glyphView.pin(to: self)
        isAccessibilityElement = false
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: Self.side),
            heightAnchor.constraint(equalToConstant: Self.side)
        ])
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Shows `thumb`, or hides the tile for nil.
    func configure(_ thumb: ConversationDisplayModel.SharedPostThumb?, pipeline: ImagePipeline?) {
        isHidden = thumb == nil
        switch thumb {
        case .cover(let url):
            glyphView.isHidden = true
            imageView.isHidden = false
            if let url { cover.load(url, pipeline: pipeline, item: url) } else { cover.reset() }
        case .text:
            cover.reset()
            imageView.isHidden = true
            glyphView.isHidden = false
        case nil:
            cover.reset()
        }
    }

    #if DEBUG
    /// What the tile shows: nil hidden. Tests.
    var debugShows: String? {
        guard !isHidden else { return nil }
        return glyphView.isHidden ? "cover" : "text"
    }
    #endif
}
