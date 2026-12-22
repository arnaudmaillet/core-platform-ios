import Foundation
import MediaPlayback

extension PhotoLibraryCopy {
    /// The copy of a published clip: the exported file.
    ///
    /// ⚠️ **THE LIBRARY KEEPS WHAT THE UPLOAD MAY NOT CARRY (#3099).** The
    /// exported file of a clip nobody cut used to hold its position and its date,
    /// and the author's copy took its place in the library from them. The file
    /// says neither any more, so the copy names the clip they are read from. A
    /// clip put together from pieces, or under a song, never held them: its copy
    /// is still a film made today.
    static func clip(_ exported: URL, of picked: PickedVideo) -> PhotoLibraryCopy {
        .video(exported, shotAs: VideoExporter.exportsTheFileItself(picked.plan) ? picked.sourceURL : nil)
    }
}
