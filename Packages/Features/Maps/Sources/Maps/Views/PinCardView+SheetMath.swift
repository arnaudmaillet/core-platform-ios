import CoreGraphics
import Foundation
import MediaCore

// The preview sheet's pure arithmetic — the frame a lined-up sheet holds, its
// resolution on the video's surface, the phase that shows a frame — out of
// `PinCardView`'s file, which may only shrink.
extension PinCardView {
    /// When the lined-up sheet must stop, and on which frame: its last, once
    /// it has played up to it — `after` is the time until frame `last` is on
    /// screen, which is inside that frame whatever part of the current one has
    /// gone by. A video past the window holds the last frame now. Nil for a
    /// video before the window, or a sheet with no clip start. Pure, for tests.
    static func previewHold(videoTime: TimeInterval, sheet: AnimatedIconSheet) -> (frame: Int, after: TimeInterval)? {
        guard let start = sheet.clipTime(ofFrame: 0), sheet.frameCount > 0, videoTime >= start else { return nil }
        let last = sheet.frameCount - 1
        guard let target = sheet.frame(atClipTime: videoTime) else { return (last, 0) }
        return (last, TimeInterval(last - target) * sheet.frameDuration)
    }

    /// A `cell`-pixel picture covering `surface`, in pixels per point. Pure,
    /// for tests.
    static func sheetPixelsPerPoint(cell: CGSize, covering surface: CGSize) -> CGFloat? {
        guard cell.width > 0, cell.height > 0, surface.width > 0, surface.height > 0 else { return nil }
        return min(cell.width / surface.width, cell.height / surface.height)
    }

    /// The phase that puts frame `target` on screen now, given that phase
    /// `currentPhase` shows `now`. Every sheet runs on one shared clock, and a
    /// phase only rotates which frame that clock lands on. Pure, for tests.
    static func phase(showing target: Int, now shown: Int, currentPhase: Int, frameCount: Int) -> Int {
        guard frameCount > 0 else { return currentPhase }
        return ((currentPhase + target - shown) % frameCount + frameCount) % frameCount
    }
}
