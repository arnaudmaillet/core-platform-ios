import CoreModels
import DesignSystem
import UIKit

/// Whoever opens why a post is limited, age-restricted or removed (#3112).
///
/// Adopted by the shell's tab bar controller and found up the responder chain
/// from the label that was tapped, as `TextEntityOpening` is: a card, the
/// reader and the post's page draw the label without a closure threaded
/// through every host.
@MainActor
public protocol PostStandingOpening: AnyObject {
    func openPostStanding(_ standing: PostStanding, of post: PostID)
}

/// A card that says what moderation imposes on its post, when it is the
/// viewer's own (#3112). `PostCardStaking` keeps it current from the app's
/// store, which holds a standing for no one else's posts.
@MainActor
public protocol PostStandingShowing: UIView {
    func showStanding(_ standing: PostStanding?, of post: PostID)
}

public extension PostStanding {
    /// The mark, filled by its role; never a warning's colour (#3112: calm,
    /// never accusing).
    var symbol: AppSymbol {
        switch self {
        case .limited: .eyeSlash
        case .ageRestricted: .shield
        case .removed: .prohibited
        }
    }
}

/// "Limited reach", "Adults only", "Removed": the label only the author sees,
/// on their post in the reader, on its page and in a list. A tap opens the
/// decision, and the way to appeal it.
public final class PostStandingLabel: UIButton {
    public enum Ground {
        /// A card or a page of the app.
        case page
        /// Over a photo or a video.
        case media
    }

    /// As tall as a card's pills.
    public static var height: CGFloat { PostMetaPillView.height }

    private let ground: Ground
    public private(set) var standing: PostStanding?
    private var post: PostID?

    public init(ground: Ground) {
        self.ground = ground
        super.init(frame: .zero)
        maximumContentSizeCategory = .accessibilityMedium
        addAction(UIAction { [weak self] _ in self?.open() }, for: .primaryActionTriggered)
        setContentCompressionResistancePriority(.required, for: .horizontal)
        setContentHuggingPriority(.required, for: .horizontal)
        isHidden = true
        accessibilityIdentifier = "post.standing"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    public func show(_ standing: PostStanding?, of post: PostID?) {
        self.post = post
        isHidden = standing == nil
        guard standing != self.standing else { return }
        self.standing = standing
        guard let standing else { return }
        var configuration = UIButton.Configuration.filled()
        configuration.cornerStyle = .capsule
        configuration.baseBackgroundColor = ground == .page
            ? .secondarySystemFill : UIColor.black.withAlphaComponent(0.55)
        configuration.baseForegroundColor = ground == .page ? .label : .white
        configuration.image = standing.symbol.image(role: .mark)
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .caption1)
        configuration.imagePadding = Spacing.xs
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 10, bottom: 0, trailing: 10)
        configuration.attributedTitle = AttributedString(standing.label, attributes: AttributeContainer([
            .font: UIFont.scaledFont(forTextStyle: .footnote, weight: .semibold)
        ]))
        configuration.titleLineBreakMode = .byTruncatingTail
        self.configuration = configuration
        accessibilityLabel = standing.label
        accessibilityValue = standing.detail
        accessibilityHint = "Only you see this. Opens why, and how to appeal."
    }

    /// A 44 pt target whatever the capsule's height.
    override public func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        let slack = max(0, (44 - bounds.height) / 2)
        return bounds.insetBy(dx: -4, dy: -slack).contains(point)
    }

    private func open() {
        guard let standing, let post else { return }
        firstController(as: (any PostStandingOpening).self)?.openPostStanding(standing, of: post)
    }
}

/// What a picture's cell wears for the viewer's own post under a restriction
/// (#3112): the glyph in its top corner, and a removed post's picture stepped
/// back. One for the mosaic's tile and the half-width card, so a post says the
/// same thing whichever of the two a grid draws it as.
///
/// ⚠️ ON THE CELL, NOT ITS CONTENT VIEW: the content is what dims, and the mark
/// over it must not. The cell's own `alpha` and `isHidden` stay the flights'.
@MainActor
public final class PostTileStanding {
    private unowned let cell: UICollectionViewCell
    /// Built on first use: most tiles never wear one.
    private(set) var mark: PostStandingMark?

    public init(cell: UICollectionViewCell) {
        self.cell = cell
    }

    /// Nil takes it off: a recycled cell, a decision reversed.
    public func show(_ standing: PostStanding?) {
        cell.contentView.alpha = standing == .removed ? PostStandingMark.removedAlpha : 1
        // A cell that reads as one element says it after the post; one that
        // does not leaves it to the mark, an element of its own.
        if cell.isAccessibilityElement { cell.accessibilityValue = standing.map(PostStandingMark.spoken) }
        guard let standing else {
            mark?.isHidden = true
            return
        }
        let shown = mark ?? PostStandingMark()
        if mark == nil {
            shown.frame.origin = CGPoint(x: PostStandingMark.inset, y: PostStandingMark.inset)
            cell.addSubview(shown)
            mark = shown
        }
        shown.show(standing)
        shown.isHidden = false
    }
}

/// The mark: the glyph alone, on a dark disc. A tap on a tile opens its post,
/// whose label opens the decision.
final class PostStandingMark: UIView {
    static let side: CGFloat = 24
    static let inset: CGFloat = 6
    /// How far a removed post's tile steps back: it keeps its place, dimmed.
    static let removedAlpha: CGFloat = 0.4

    private let glyph = UIImageView()

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: Self.side, height: Self.side))
        backgroundColor = UIColor.black.withAlphaComponent(0.55)
        layer.cornerRadius = Self.side / 2
        isUserInteractionEnabled = false
        glyph.tintColor = .white
        glyph.contentMode = .center
        glyph.frame = bounds
        glyph.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        glyph.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
        addSubview(glyph)
        isAccessibilityElement = true
        accessibilityTraits = .staticText
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    static func spoken(_ standing: PostStanding) -> String {
        "\(standing.label). \(standing.detail)"
    }

    func show(_ standing: PostStanding) {
        glyph.image = standing.symbol.image(role: .mark)
        accessibilityLabel = Self.spoken(standing)
    }
}
