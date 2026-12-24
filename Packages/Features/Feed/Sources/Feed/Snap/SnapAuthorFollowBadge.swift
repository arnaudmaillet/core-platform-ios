import DesignSystem
import PostGrid
import UIKit

/// FOLLOW ON THE AUTHOR'S FACE (#3151, the owner 2026-12-24): a "+" in a
/// round pink badge on the media page's face, bottom right, the face cut
/// round it (`BadgedFaceView`). It replaces the word beside the name.
///
/// - **One state**: it is there to follow, or it is not. A follow and a
///   request take it away at once, and the line under the name says
///   "Friends" or "Requested" (the owner, 2026-12-19: no confirmation).
/// - **Hermetic**: a drag begun on it is nobody else's (#3035).
/// - **VoiceOver** keeps a button of its own, "Follow Ava Moreau".
///
/// It takes the touches its line hands it, past its 20 pt and never those
/// nearer the face's centre (`SnapAuthorLineView.followTouchFrame`).
final class SnapAuthorFollowBadge: UIButton {
    /// Told on a tap: the host follows.
    var onFollow: (() -> Void)?
    /// Who it follows, for VoiceOver.
    var personName: String? {
        didSet {
            accessibilityLabel = AuthorFollowOffer.follow.accessibilityLabel(personName: personName, wording: .follow)
        }
    }

    /// `side` across: half of it is the plus.
    init(side: CGFloat) {
        super.init(frame: CGRect(x: 0, y: 0, width: side, height: side))
        var face = UIButton.Configuration.filled()
        face.baseBackgroundColor = Palette.primaryFill
        face.baseForegroundColor = Palette.onPrimary
        face.cornerStyle = .capsule
        face.contentInsets = .zero
        face.image = AppSymbol.plus.image(role: .control, AppSymbol.fixed(side / 2, weight: .bold))
        configuration = face
        accessibilityIdentifier = "feed.snap.author-line.follow"
        addAction(UIAction { [weak self] _ in self?.onFollow?() }, for: .primaryActionTriggered)
        claimTouchesBegunHere()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}
