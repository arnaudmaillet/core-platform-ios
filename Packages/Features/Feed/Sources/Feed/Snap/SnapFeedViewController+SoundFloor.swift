import CoreModels
import UIKit

// What the screen shows of who holds the sound (#3173).

extension SnapFeedViewController {
    /// The pages on screen, two during a scroll.
    var snapCells: [SnapFeedCell] {
        viewIfLoaded == nil ? [] : collectionView.visibleCells.compactMap { $0 as? SnapFeedCell }
    }

    /// `cell`'s post stays stopped after a call ended the voice it held for: the
    /// stopped mark says so, on whatever shows the picture now — the comments'
    /// preview, the side list's tile, or the page.
    func wearStoppedMark(_ cell: SnapFeedCell) {
        if cell === activeSnapCell {
            if commentsSheet?.previewWearsStoppedMark() == true { return }
            if sideListSession.tileWearsStoppedMark() { return }
        }
        cell.setPausedMarkVisible(true)
    }
}

extension SnapCommentsSheetSession {
    /// The preview wears the stopped mark, when it stands for the picture.
    func previewWearsStoppedMark() -> Bool {
        guard let preview, !preview.isHidden else { return false }
        isMediaPaused = true
        preview.showPaused(true)
        return true
    }
}

extension SnapSideListSession {
    /// The post's tile wears the stopped mark, while the list is open.
    func tileWearsStoppedMark() -> Bool {
        guard let sideList, sideList.isOpen, let id = host.activePostID else { return false }
        sideListPausedPost = id
        sideList.listView.setPausedMark(true, on: id)
        return true
    }
}
