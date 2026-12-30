import Transitions
import UIKit

/// The marker under a page of words (#3229): what its card is at rest, for the
/// flight's fades (`ZoomWordsBlend`).
extension PinCardView {
    /// A photograph — a media marker, a person's face in the row — fills the
    /// card; a text post's marker is a mark on its ground.
    var zoomRestingFace: ZoomRestingFace { face == .media ? .picture : .mark }

    /// The face the map draws for a text post (`MapboxCanvas.wordsPicture`):
    /// its twin wears that very picture, ground included.
    func wearWords(_ picture: UIImage) {
        setFace(.text)
        setIcon(nil)
        setTextAvatar(picture)
    }
}
