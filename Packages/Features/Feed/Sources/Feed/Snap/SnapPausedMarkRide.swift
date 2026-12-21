import DesignSystem
import UIKit

/// The stopped mark's ride on a grabbed page while its picture is the
/// flight card's (#3026).
///
/// A grab hands the page's picture to the card (`SnapPageGrab
/// .handMediaToCard`) by fading the media card, and the ▶ lives inside it: on
/// the card for one picture, on its page for a collection. The page itself
/// stays — it is the stage that follows the card, its interface on it — so
/// the mark is moved, the same view, onto that stage just above the media
/// card, over the place it covered: the picture's own rect, whose middle the
/// glyph marks. From there it rides the stage's transform under the card's
/// window, fades with the interface on a commit, and stays put on a cancel.
/// `setDown` puts it back where it came from.
///
/// ⚠️ THE SAME VIEW, never a copy: a second mark could disagree with the
/// first about being shown (a clip that starts mid-grab takes its own mark
/// down, wherever that mark is).
@MainActor
struct PausedMarkRide {
    private let mark: UIView
    private weak var home: UIView?
    /// One picture's mark is pinned to its card; a page's is laid out by frame.
    private let wasPinned: Bool

    /// Lifts the mark the media card is wearing onto the card's own superview,
    /// or nothing when the picture wears none.
    init?(lifting mediaCard: SnapMediaCardView) {
        guard let mark = mediaCard.visiblePausedMark, let home = mark.superview,
              let stage = mediaCard.superview else { return nil }
        self.mark = mark
        self.home = home
        wasPinned = !mark.translatesAutoresizingMaskIntoConstraints
        // Bounds and centre, not frame: the mark may be mid-appear, scaled.
        let centre = home.convert(CGPoint(x: home.bounds.midX, y: home.bounds.midY), to: stage)
        mark.removeFromSuperview()
        mark.translatesAutoresizingMaskIntoConstraints = true
        mark.bounds = CGRect(origin: .zero, size: home.bounds.size)
        mark.center = centre
        stage.insertSubview(mark, aboveSubview: mediaCard)
    }

    /// Back on the picture, above it, as it was laid out there.
    func setDown() {
        mark.removeFromSuperview()
        guard let home else { return }
        if wasPinned {
            mark.pin(to: home)
        } else {
            home.addSubview(mark)
            mark.bounds = CGRect(origin: .zero, size: home.bounds.size)
            mark.center = CGPoint(x: home.bounds.midX, y: home.bounds.midY)
        }
    }
}
