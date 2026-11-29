import CoreVideo
import Foundation
import Synchronization

/// The look a PREVIEW is being drawn with, readable from the compositor's queue
/// while the main actor changes it.
///
/// ⚠️ **A BOARD, NOT A NEW PLAYER ITEM.** A slider dragged across a video would
/// otherwise rebuild the item — or the reader — sixty times a second. The
/// compositor reads the look from here on every frame, so a change reaches the
/// next composed frame; a paused frame is redrawn by asking the frame reader for
/// the same moment again, never by building a new item.
///
/// ⚠️ **A `Mutex`, BECAUSE THE READER IS ON ANOTHER THREAD.** The compositor
/// runs on AVFoundation's queue and the writer is the main actor; a lock held
/// for one copy of a value is the whole cost.
///
/// The preview only: an export draws the look its plan carries.
public final class VideoLiveLook: Sendable {
    private let current: Mutex<(look: FrameLook, version: Int)>

    public init(_ look: FrameLook) {
        current = Mutex((look: look, version: 0))
    }

    public func set(_ look: FrameLook) {
        current.withLock { $0 = (look: look, version: $0.version + 1) }
    }

    public var look: FrameLook {
        current.withLock { $0.look }
    }

    /// The look, and how many changes it follows — read together, so a frame
    /// can say which change it was drawn after.
    var reading: (look: FrameLook, version: Int) {
        current.withLock { $0 }
    }

    #if DEBUG
    /// ⚠️ **WHICH CHANGE A COMPOSED FRAME WEARS, CARRIED BY THE FRAME ITSELF.**
    /// A playing canvas shows the frames read ahead before a change (at most
    /// `ComposedFrameReader.lookahead`, and whatever AVFoundation composed ahead
    /// of it) — and on a starved machine it shows them late, after the clock
    /// has moved on by any amount. Only the frame knows whether it was composed
    /// before the change or after, so the compositor stamps it.
    private static let versionKey = "VideoLiveLookVersion"

    static func stamp(_ buffer: CVPixelBuffer, version: Int) {
        CVBufferSetAttachment(buffer, versionKey as CFString, NSNumber(value: version), .shouldNotPropagate)
    }

    /// The board version `buffer` was composed with; nil for a frame no board
    /// drew.
    static func debugVersion(of buffer: CVPixelBuffer) -> Int? {
        (CVBufferCopyAttachment(buffer, versionKey as CFString, nil) as? NSNumber)?.intValue
    }

    /// The number of changes the look has had — compared with a frame's stamp.
    var debugVersion: Int { reading.version }
    #endif
}
