import LaunchArguments
import ThreadKit

/// THE MEDIA PAGE'S SOUND COVER (#3143, the owner, 2026-12-23): a still
/// rounded square, bare on the picture.
///
/// The turn was what said "this is a sound". A cover is often a photo of a
/// person, so still and round it reads as a second avatar beside the
/// author's; a square is the shape of an album cover.
///
/// `-media-cover-spin` (DEBUG, off by default) brings the round cover and
/// its turn back, together: a square one never turns
/// (`SoundRecordGlass.Bare`). Read as a page is configured, so a switch takes
/// effect on the next page that opens.
enum SnapMediaCover {
    static func shape(spins: Bool = DebugFlags.isOn("-media-cover-spin")) -> SoundRecordGlass.Bare {
        spins ? .record : .square
    }
}
